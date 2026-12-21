// Running the outlets: live view, force stop, check-in, and swap stock.
const express = require('express');
const { pool } = require('../../db/pool');
const { withTransaction } = require('../../db/tx');
const { asyncHandler } = require('../../middleware/asyncHandler');
const { authorize, on, check } = require('../../auth/permissions');
const { audit } = require('../../services/audit');
const { notify } = require('../../services/notify');
const { riderView, RIDER_COLUMNS } = require('../../services/riderView');
const { resolvePrice } = require('../../services/pricing');
const bookings = require('../../services/bookings');
const inventory = require('../../services/inventory');
const { creditFailedSession } = require('../../services/refunds');
const { finalizeSession } = require('../../utils/sessionFinalize');
const { computeCharge } = require('../../utils/sessionMath');
const { text, number } = require('../../utils/validate');
const { HttpError, isUuid } = require('../../utils/httpError');
const { formatConnector } = require('./outlets');

const router = express.Router();

// Midnight today in India, as a timestamp.
const TODAY_IST = "date_trunc('day', now() AT TIME ZONE 'Asia/Kolkata') AT TIME ZONE 'Asia/Kolkata'";

// GET /api/partner/stations/:id/live — polled every 10 seconds.
router.get('/stations/:id/live', authorize('live.view', on('station')), asyncHandler(async (req, res) => {
  const stationId = req.params.id;
  const station = (await pool.query('SELECT name FROM stations WHERE id = $1', [stationId])).rows[0];
  const connectors = (await pool.query(
    'SELECT * FROM connectors WHERE station_id = $1 ORDER BY connector_type, id',
    [stationId]
  )).rows;

  const active = (await pool.query(
    `SELECT cs.*, c.power_kw, c.price_per_kwh, ${RIDER_COLUMNS}
       FROM charging_sessions cs
       JOIN connectors c ON c.id = cs.connector_id
       JOIN users u ON u.id = cs.user_id
       LEFT JOIN vehicles v ON v.id = cs.vehicle_id
      WHERE cs.station_id = $1 AND cs.status = 'active'`,
    [stationId]
  )).rows;

  const upcoming = (await pool.query(
    `SELECT b.id, b.connector_id, b.slot_start, b.slot_end, b.checked_in_at, ${RIDER_COLUMNS}
       FROM bookings b JOIN users u ON u.id = b.user_id LEFT JOIN vehicles v ON v.id = b.vehicle_id
      WHERE b.station_id = $1 AND b.status = 'confirmed'
        AND b.slot_end > now() AND b.slot_start < now() + interval '24 hours'
      ORDER BY b.slot_start`,
    [stationId]
  )).rows;

  const recent = (await pool.query(
    `SELECT cs.*, ${RIDER_COLUMNS},
            COALESCE((SELECT SUM(amount) FROM refunds r WHERE r.session_id = cs.id), 0) AS refunded
       FROM charging_sessions cs JOIN users u ON u.id = cs.user_id LEFT JOIN vehicles v ON v.id = cs.vehicle_id
      WHERE cs.station_id = $1 AND cs.status <> 'active' AND cs.stopped_at > now() - interval '24 hours'
      ORDER BY cs.stopped_at DESC LIMIT 20`,
    [stationId]
  )).rows;

  const takings = (await pool.query(
    `SELECT COALESCE(SUM(cs.cost), 0)
            - COALESCE((SELECT SUM(r.amount) FROM refunds r JOIN charging_sessions x ON x.id = r.session_id
                         WHERE x.station_id = $1 AND r.created_at >= ${TODAY_IST}), 0) AS total
       FROM charging_sessions cs WHERE cs.station_id = $1 AND cs.stopped_at >= ${TODAY_IST}`,
    [stationId]
  )).rows[0];

  const now = new Date();
  res.json({
    station: { id: stationId, name: station.name },
    takingsToday: Number(takings.total),
    connectors: connectors.map((c) => {
      const row = active.find((s) => s.connector_id === c.id);
      if (!row) return { ...formatConnector(c), session: null };
      const charge = computeCharge(row, now);
      return {
        ...formatConnector(c),
        session: {
          id: row.id,
          startedAt: row.started_at,
          energyKwh: Number(charge.energyKwh.toFixed(2)),
          cost: charge.cost,
          batteryPct: Number(charge.batteryPct.toFixed(1)),
          targetPct: row.auto_stop_pct ?? 100,
          rider: riderView(row),
        },
      };
    }),
    bookings: upcoming.map((b) => ({
      id: b.id,
      connectorId: b.connector_id,
      slotStart: b.slot_start,
      slotEnd: b.slot_end,
      checkedInAt: b.checked_in_at,
      canCheckIn: !b.checked_in_at && now >= bookings.windowStart(b) && now <= bookings.windowEnd(b),
      canMarkNoShow: !b.checked_in_at && now >= bookings.windowEnd(b),
      rider: riderView(b),
    })),
    recentSessions: recent.map((s) => ({
      id: s.id,
      stoppedAt: s.stopped_at,
      status: s.status,
      stopReason: s.stop_reason,
      energyKwh: Number(s.energy_kwh),
      cost: Number(s.cost),
      refunded: Number(s.refunded),
      unpaid: Number(s.unpaid_amount),
      rider: riderView(s),
    })),
  });
}));

// POST /api/partner/sessions/:id/force-stop { reason, fault? }
router.post('/sessions/:id/force-stop', authorize('session.forceStop', on('session')), asyncHandler(async (req, res) => {
  const reason = text(req.body.reason, 'reason');
  const fault = req.body.fault === true;
  const row = (await pool.query(
    `SELECT cs.*, c.power_kw, c.price_per_kwh, s.name AS station_name
       FROM charging_sessions cs
       JOIN connectors c ON c.id = cs.connector_id JOIN stations s ON s.id = cs.station_id
      WHERE cs.id = $1`,
    [req.params.id]
  )).rows[0];
  if (row.status !== 'active') throw new HttpError(409, 'This session has already ended');

  const charge = computeCharge(row);
  let credited = 0;
  const result = await finalizeSession(pool, {
    sessionId: row.id,
    userId: row.user_id,
    connectorId: row.connector_id,
    energyKwh: charge.energyKwh,
    cost: charge.cost,
    status: fault ? 'error' : 'stopped',
    stopReason: reason,
    stoppedBy: req.user.id,
    partial: true, // a charger must be stoppable whatever the wallet holds
    afterwards: async (client, session) => {
      // A charger that failed before delivering anything useful costs nothing.
      const credit = fault ? await creditFailedSession(client, session) : null;
      credited = credit ? Number(credit.amount) : 0;
      await audit(client, {
        actor: req.user.id, orgId: req.access.orgId, action: 'session.force_stop', entity: 'session',
        entityId: session.id, after: { reason, fault, energyKwh: Number(session.energy_kwh), cost: Number(session.cost), credited },
      });
      await notify(client, row.user_id, {
        kind: 'session',
        title: 'Charging stopped by the station',
        body: `${row.station_name} stopped your session: ${reason}. ${
          credited ? 'You have not been charged.' : `You were charged ₹${Number(session.cost).toFixed(2)}.`}`,
      });
    },
  });
  if (!result.ok) throw new HttpError(409, 'This session has already ended');
  res.json({
    session: {
      id: result.session.id,
      status: result.session.status,
      energyKwh: Number(result.session.energy_kwh),
      cost: Number(result.session.cost),
      unpaid: Number(result.session.unpaid_amount),
      credited,
      stopReason: result.session.stop_reason,
    },
  });
}));

// POST /api/partner/bookings/:id/check-in — from the rider's QR code or the list.
router.post('/bookings/:id/check-in', authorize('booking.manage', on('booking')), asyncHandler(async (req, res) => {
  const booking = await bookings.checkIn(pool, req.params.id);
  await audit(pool, {
    actor: req.user.id, orgId: req.access.orgId, action: 'booking.check_in', entity: 'booking', entityId: booking.id,
  });
  res.json({ booking: { id: booking.id, checkedInAt: booking.checked_in_at, stationName: booking.station_name } });
}));

// POST /api/partner/bookings/:id/no-show
router.post('/bookings/:id/no-show', authorize('booking.manage', on('booking')), asyncHandler(async (req, res) => {
  const fee = await bookings.markNoShow(pool, req.params.id);
  await audit(pool, {
    actor: req.user.id, orgId: req.access.orgId, action: 'booking.no_show', entity: 'booking',
    entityId: req.params.id, after: { fee },
  });
  res.json({ booking: { id: req.params.id, status: 'no_show' }, fee });
}));

// ---------- Swap stock ----------

const formatPack = (p) => ({
  id: p.id,
  serial: p.serial,
  swapPackId: p.swap_pack_id,
  swapPointId: p.swap_point_id,
  state: p.state,
  stateOfHealthPct: p.state_of_health_pct,
  flaggedStolen: p.flagged_stolen,
});

// GET /api/partner/swap-points/:id/inventory
router.get('/swap-points/:id/inventory', authorize('inventory.view', on('swapPoint')), asyncHandler(async (req, res) => {
  const id = req.params.id;
  const types = (await pool.query('SELECT * FROM swap_packs WHERE swap_point_id = $1 ORDER BY pack_type, id', [id])).rows;
  const packs = (await pool.query(
    "SELECT * FROM packs WHERE swap_point_id = $1 AND state <> 'retired' ORDER BY state, serial",
    [id]
  )).rows;
  const swaps = (await pool.query(
    `SELECT t.id, t.cost, t.created_at, ${RIDER_COLUMNS},
            COALESCE((SELECT SUM(amount) FROM refunds r WHERE r.swap_id = t.id), 0) AS refunded
       FROM swap_transactions t JOIN users u ON u.id = t.user_id LEFT JOIN vehicles v ON v.id = t.vehicle_id
      WHERE t.swap_point_id = $1 AND t.created_at > now() - interval '24 hours'
      ORDER BY t.created_at DESC LIMIT 20`,
    [id]
  )).rows;
  const takings = (await pool.query(
    `SELECT COALESCE(SUM(cost), 0) AS total FROM swap_transactions WHERE swap_point_id = $1 AND created_at >= ${TODAY_IST}`,
    [id]
  )).rows[0];

  const packTypes = [];
  for (const t of types) {
    const { price } = await resolvePrice(pool, { swapPackId: t.id }, t.price_per_swap);
    packTypes.push({
      id: t.id,
      packType: t.pack_type,
      capacityKwh: Number(t.capacity_kwh),
      pricePerSwap: price,
      availableCount: t.available_count,
      totalCount: t.total_count,
      lowStock: t.available_count <= inventory.lowStockAt(),
    });
  }
  res.json({
    packTypes,
    packs: packs.map(formatPack),
    takingsToday: Number(takings.total),
    recentSwaps: swaps.map((s) => ({
      id: s.id, createdAt: s.created_at, cost: Number(s.cost), refunded: Number(s.refunded), rider: riderView(s),
    })),
  });
}));

const SCAN_ACTIONS = ['receive', 'mark_charged', 'quarantine', 'retire'];

/// The swap point a scan is about. A pack out in a vehicle can be received
/// anywhere, so there the scanning point decides.
async function scanTarget(req) {
  const serial = typeof req.body.serial === 'string' ? req.body.serial.trim().slice(0, 64) : '';
  const pack = serial
    ? (await pool.query('SELECT id, swap_point_id, swap_pack_id, state FROM packs WHERE serial = $1', [serial])).rows[0]
    : null;
  req.scan = { serial, pack };
  if (pack && !(pack.state === 'in_vehicle' && req.body.action === 'receive')) {
    return { type: 'swapPoint', id: pack.swap_point_id };
  }
  return { type: 'swapPoint', id: req.body.swapPointId };
}

// POST /api/partner/packs/scan { serial, action, swapPointId?, swapPackId?, stateOfHealthPct? }
router.post('/packs/scan', authorize('inventory.manage', scanTarget), asyncHandler(async (req, res) => {
  const { serial, pack } = req.scan;
  const { action, swapPointId } = req.body;
  if (!serial) throw new HttpError(400, 'serial is required');
  if (!SCAN_ACTIONS.includes(action)) throw new HttpError(400, `action must be one of ${SCAN_ACTIONS.join(', ')}`);
  const healthPct = number(req.body.stateOfHealthPct, 'stateOfHealthPct', { max: 100, required: false });

  let swapPackId = null;
  if (action === 'receive' && swapPointId) {
    // The receiving point must be the caller's too, in the same organisation.
    const there = await check(pool, req.user, 'inventory.manage', { type: 'swapPoint', id: swapPointId });
    if (there.orgId !== req.access.orgId) throw new HttpError(404, 'Not found');
    const wanted = isUuid(req.body.swapPackId) ? req.body.swapPackId : null;
    const types = (await pool.query('SELECT id, pack_type FROM swap_packs WHERE swap_point_id = $1', [swapPointId])).rows;
    swapPackId = (wanted ? types.find((t) => t.id === wanted) : types.length === 1 ? types[0] : null)?.id;
    if (!swapPackId) throw new HttpError(wanted ? 404 : 400, wanted ? 'Not found' : 'swapPackId is required');
  } else if (!pack) {
    throw new HttpError(400, 'swapPointId is required to receive a new pack');
  }

  const updated = await withTransaction(pool, async (client) => {
    const result = await inventory.scan(client, {
      serial, action, actor: req.user.id, healthPct, seen: pack || null,
      swapPointId: action === 'receive' ? swapPointId || null : null, swapPackId,
    });
    await audit(client, {
      actor: req.user.id, orgId: req.access.orgId, action: `pack.${action}`, entity: 'pack',
      entityId: result.id, after: formatPack(result),
    });
    return result;
  });
  res.json({ pack: formatPack(updated) });
}));

module.exports = { router, formatPack };
