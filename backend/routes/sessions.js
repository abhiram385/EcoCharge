const express = require('express');
const { pool } = require('../db/pool');
const { requireAuth } = require('../middleware/auth');
const { checkVehicleConnectorCompatible } = require('../utils/vehicleCompat');
const { asyncHandler } = require('../middleware/asyncHandler');
const {
  computeBatteryPct,
  randomStartBatteryPct,
  isValidAutoStopPct,
  BATTERY_CAPACITY_KWH,
} = require('../utils/batterySimulation');
const { finalizeSession } = require('../utils/sessionFinalize');
const { computeCharge } = require('../utils/sessionMath');
const { resolvePrice } = require('../services/pricing');
const { visible } = require('../services/visibility');
const { isUuid } = require('../utils/httpError');

const router = express.Router();
router.use(requireAuth);

// POST /api/sessions/start { stationId, connectorId, vehicleId, bookingId? }
router.post('/start', asyncHandler(async (req, res) => {
  const { stationId, connectorId, vehicleId, bookingId, autoStopPct } = req.body;

  if (!stationId || !connectorId) {
    return res.status(400).json({ error: 'stationId and connectorId are required' });
  }

  let normalizedAutoStopPct = null;
  if (autoStopPct !== undefined && autoStopPct !== null) {
    normalizedAutoStopPct = Number(autoStopPct);
    if (!isValidAutoStopPct(normalizedAutoStopPct)) {
      return res.status(400).json({ error: 'autoStopPct must be a whole number from 1 to 100' });
    }
  }

  const connector = await pool.query(
    `SELECT c.*, s.org_id, ${visible('s')} AS open_to_riders
       FROM connectors c JOIN stations s ON s.id = c.station_id
      WHERE c.id = $1 AND c.station_id = $2`,
    [connectorId, stationId]
  );
  if (connector.rows.length === 0 || connector.rows[0].open_to_riders === false) {
    return res.status(404).json({ error: 'Connector not found' });
  }
  if (connector.rows[0].status !== 'available') {
    return res.status(409).json({ error: 'Connector is not available right now' });
  }

  const compat = await checkVehicleConnectorCompatible(pool, {
    vehicleId: vehicleId || null,
    userId: req.user.id,
    connectorType: connector.rows[0].connector_type,
  });
  if (!compat.ok) {
    return res.status(compat.error === 'Vehicle not found' ? 404 : 409).json({ error: compat.error });
  }

  // Snapshot the vehicle's actual battery capacity onto the session at
  // start time, mirroring how start_battery_pct is randomly assigned once
  // and stored rather than re-derived on every read — a session's battery
  // math stays fixed for its whole lifetime even if the vehicle record is
  // later edited or deleted. Sessions with no vehicle attached keep the
  // flat BATTERY_CAPACITY_KWH default.
  let sessionCapacityKwh = BATTERY_CAPACITY_KWH;
  // Start from the level the app shows for this vehicle. Only a session with no
  // vehicle has nothing to go on and gets a made-up one.
  let startPct = null;
  if (vehicleId) {
    // The compat check above already confirmed this vehicle exists and
    // belongs to this user, so a row is guaranteed here.
    const vehicleRow = await pool.query('SELECT battery_capacity_kwh, battery_level_pct FROM vehicles WHERE id = $1 AND user_id = $2', [
      vehicleId,
      req.user.id,
    ]);
    sessionCapacityKwh = Number(vehicleRow.rows[0].battery_capacity_kwh);
    startPct = Number(vehicleRow.rows[0].battery_level_pct);
  }
  if (startPct === null) startPct = randomStartBatteryPct();
  if (startPct >= 100) {
    return res.status(409).json({ error: 'This battery is already full' });
  }
  if (normalizedAutoStopPct !== null && normalizedAutoStopPct <= startPct) {
    return res.status(400).json({ error: `The battery is at ${startPct}%. Choose a higher level to stop at.` });
  }

  const existingActive = await pool.query(
    "SELECT id FROM charging_sessions WHERE user_id = $1 AND status = 'active'",
    [req.user.id]
  );
  if (existingActive.rows.length > 0) {
    return res.status(409).json({ error: 'You already have an active charging session' });
  }

  // A booking on this connector for now is used whether or not the app names it,
  // so its hold is released and it isn't later marked a no-show.
  if (bookingId && !isUuid(bookingId)) {
    return res.status(400).json({ error: 'That booking can\'t be used now' });
  }
  const booking = (await pool.query(
    `SELECT id, price_per_kwh_snapshot, tariff_id FROM bookings
      WHERE user_id = $1 AND connector_id = $2 AND status = 'confirmed'
        AND slot_start - interval '15 minutes' <= now() AND slot_end > now()
        AND (hold_amount IS NULL OR checked_in_at IS NOT NULL OR slot_start + interval '15 minutes' > now())
        AND ($3::uuid IS NULL OR id = $3::uuid)
      ORDER BY slot_start LIMIT 1`,
    [req.user.id, connectorId, bookingId || null]
  )).rows[0];
  if (bookingId && !booking) {
    return res.status(409).json({ error: 'That booking can\'t be used now' });
  }

  // The price is fixed here for the whole session: the booked price if there is
  // one, otherwise the price in force right now.
  const quoted = booking?.price_per_kwh_snapshot != null
    ? { price: Number(booking.price_per_kwh_snapshot), tariffId: booking.tariff_id }
    : await resolvePrice(pool, { connectorId }, connector.rows[0].price_per_kwh);

  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    const session = await client.query(
      `INSERT INTO charging_sessions
         (user_id, booking_id, station_id, connector_id, vehicle_id, status, start_battery_pct, auto_stop_pct,
          battery_capacity_kwh, price_per_kwh_snapshot, power_kw_snapshot, tariff_id, org_id)
       VALUES ($1, $2, $3, $4, $5, 'active', $6, $7, $8, $9, $10, $11, $12) RETURNING *`,
      [
        req.user.id,
        booking?.id || null,
        stationId,
        connectorId,
        vehicleId || null,
        startPct,
        normalizedAutoStopPct,
        sessionCapacityKwh,
        Number.isFinite(quoted.price) ? quoted.price : null,
        connector.rows[0].power_kw ?? null,
        quoted.tariffId,
        connector.rows[0].org_id || null,
      ]
    );
    const taken = await client.query(
      "UPDATE connectors SET status = 'occupied' WHERE id = $1 AND status = 'available'",
      [connectorId]
    );
    if (taken.rowCount === 0) {
      await client.query('ROLLBACK');
      return res.status(409).json({ error: 'Connector is not available right now' });
    }
    if (booking) {
      await client.query('UPDATE bookings SET checked_in_at = COALESCE(checked_in_at, now()) WHERE id = $1', [booking.id]);
    }
    await client.query('COMMIT');
    res.status(201).json({ session: formatSession(session.rows[0], connector.rows[0]) });
  } catch (err) {
    await client.query('ROLLBACK');
    if (err.code === '23505') {
      // unique_violation on idx_sessions_one_active_per_connector/_per_user —
      // the pre-check above raced with a concurrent /start call; the DB
      // constraint is what actually closes it.
      return res.status(409).json({ error: 'This connector just became unavailable, or you already have an active session' });
    }
    throw err;
  } finally {
    client.release();
  }
}));

const liveView = (row, stationName, charge) => ({
  id: row.id,
  stationId: row.station_id,
  stationName,
  connectorId: row.connector_id,
  status: row.status,
  startedAt: row.started_at,
  powerKw: charge.powerKw,
  pricePerKwh: charge.pricePerKwh,
  energyKwh: Number(charge.energyKwh.toFixed(2)),
  cost: charge.cost,
  batteryPct: Number(charge.batteryPct.toFixed(1)),
  startBatteryPct: row.start_battery_pct,
  autoStopPct: row.auto_stop_pct,
  batteryCapacityKwh: Number(row.battery_capacity_kwh),
});

const activeSessionSql = `
  SELECT cs.*, c.power_kw, c.price_per_kwh, s.name AS station_name
    FROM charging_sessions cs
    JOIN connectors c ON c.id = cs.connector_id
    JOIN stations s ON s.id = cs.station_id
   WHERE cs.user_id = $1 AND cs.status = 'active'`;

// GET /api/sessions/active
router.get('/active', asyncHandler(async (req, res) => {
  const { rows } = await pool.query(`${activeSessionSql} LIMIT 1`, [req.user.id]);

  if (rows.length === 0) {
    return res.json({ session: null });
  }

  const row = rows[0];
  const charge = computeCharge(row);
  let autoStopBlocked = null;
  if (charge.reachedTarget) {
    const result = await finalizeSession(pool, {
      sessionId: row.id,
      userId: req.user.id,
      connectorId: row.connector_id,
      energyKwh: charge.energyKwh,
      cost: charge.cost,
      stoppedAt: charge.targetReachedAt,
      stopReason: 'target_reached',
    });
    if (result.ok) {
      return res.json({ session: formatSession(result.session), autoStopped: true });
    }
    if (result.alreadyFinalized) {
      // A concurrent poll/manual-stop already finalized this session
      // between our read and the finalize attempt; it's no longer active.
      return res.json({ session: null });
    }
    // Insufficient balance to auto-charge: fall through and report the
    // still-active session rather than force-stopping without payment,
    // but flag why it's stuck so the client can surface it instead of
    // silently treating this as a normal in-progress session.
    autoStopBlocked = {
      blockedReason: result.error,
      requiredCost: result.cost,
      walletBalance: result.balance,
    };
  }

  res.json({
    session: {
      ...liveView(row, row.station_name, charge),
      ...(autoStopBlocked ? { autoStopBlocked: true, ...autoStopBlocked } : {}),
    },
  });
}));

// POST /api/sessions/:id/stop
router.post('/:id/stop', asyncHandler(async (req, res) => {
  const { rows } = isUuid(req.params.id)
    ? await pool.query(`${activeSessionSql} AND cs.id = $2`, [req.user.id, req.params.id])
    : { rows: [] };

  if (rows.length === 0) {
    return res.status(404).json({ error: 'Active session not found' });
  }

  const row = rows[0];
  const charge = computeCharge(row);
  const result = await finalizeSession(pool, {
    sessionId: row.id,
    userId: req.user.id,
    connectorId: row.connector_id,
    energyKwh: charge.energyKwh,
    cost: charge.cost,
    stopReason: 'rider_stopped',
    stoppedBy: req.user.id,
  });

  if (!result.ok) {
    if (result.alreadyFinalized) {
      return res.status(409).json({ error: result.error, alreadyFinalized: true });
    }
    return res.status(402).json({ error: result.error, cost: result.cost, balance: result.balance });
  }

  res.json({ session: formatSession(result.session) });
}));

// PATCH /api/sessions/:id/auto-stop { autoStopPct }
router.patch('/:id/auto-stop', asyncHandler(async (req, res) => {
  const { autoStopPct } = req.body;

  let normalizedAutoStopPct = null;
  if (autoStopPct !== undefined && autoStopPct !== null) {
    normalizedAutoStopPct = Number(autoStopPct);
    if (!isValidAutoStopPct(normalizedAutoStopPct)) {
      return res.status(400).json({ error: 'autoStopPct must be a whole number from 1 to 100' });
    }
  }

  const found = isUuid(req.params.id)
    ? await pool.query(`${activeSessionSql} AND cs.id = $2`, [req.user.id, req.params.id])
    : { rows: [] };
  if (found.rows.length === 0) {
    return res.status(404).json({ error: 'Active session not found' });
  }
  // Billing stops at the target, so a target below what has already been
  // delivered would give that energy away.
  const current = Math.floor(computeCharge(found.rows[0]).batteryPct);
  if (normalizedAutoStopPct !== null && normalizedAutoStopPct < current) {
    return res.status(400).json({ error: `The battery is already at ${current}%. Choose a higher level.` });
  }

  const updated = await pool.query(
    `UPDATE charging_sessions SET auto_stop_pct = $1
      WHERE id = $2 AND user_id = $3 AND status = 'active' RETURNING *`,
    [normalizedAutoStopPct, req.params.id, req.user.id]
  );
  if (updated.rows.length === 0) {
    return res.status(404).json({ error: 'Active session not found' });
  }
  const row = { ...found.rows[0], ...updated.rows[0] };
  res.json({ session: liveView(row, row.station_name, computeCharge(row)) });
}));

// GET /api/sessions/history
router.get('/history', asyncHandler(async (req, res) => {
  const { rows } = await pool.query(
    `SELECT cs.*, s.name AS station_name
     FROM charging_sessions cs JOIN stations s ON s.id = cs.station_id
     WHERE cs.user_id = $1 AND cs.status != 'active'
     ORDER BY cs.started_at DESC LIMIT 50`,
    [req.user.id]
  );
  res.json({ sessions: rows.map((r) => formatSession(r)) });
}));

function formatSession(row, connector) {
  return {
    id: row.id,
    stationId: row.station_id,
    stationName: row.station_name,
    connectorId: row.connector_id,
    status: row.status,
    startedAt: row.started_at,
    stoppedAt: row.stopped_at,
    energyKwh: Number(row.energy_kwh),
    cost: Number(row.cost),
    powerKw: connector ? Number(row.power_kw_snapshot ?? connector.power_kw) : undefined,
    pricePerKwh: connector ? Number(row.price_per_kwh_snapshot ?? connector.price_per_kwh) : undefined,
    batteryPct: Number(computeBatteryPct(row.start_battery_pct, row.energy_kwh, row.battery_capacity_kwh).toFixed(1)),
    startBatteryPct: row.start_battery_pct,
    autoStopPct: row.auto_stop_pct,
    batteryCapacityKwh: Number(row.battery_capacity_kwh),
  };
}

module.exports = router;
