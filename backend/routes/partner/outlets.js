const express = require('express');
const { pool } = require('../../db/pool');
const { withTransaction } = require('../../db/tx');
const { asyncHandler } = require('../../middleware/asyncHandler');
const { authorize, on } = require('../../auth/permissions');
const { audit } = require('../../services/audit');
const { notify } = require('../../services/notify');
const { resolvePrice } = require('../../services/pricing');
const { text, number, date } = require('../../utils/validate');
const { HttpError } = require('../../utils/httpError');

const router = express.Router();

const CONNECTOR_TYPES = ['CCS2', 'CHAdeMO', 'Type2', 'GBT'];

// The two kinds of outlet share their fields and lifecycle.
const KINDS = {
  stations: { table: 'stations', entity: 'station', resource: 'station', column: 'station_id', outletList: 'stationIds' },
  'swap-points': { table: 'swap_points', entity: 'swap_point', resource: 'swapPoint', column: 'swap_point_id', outletList: 'swapPointIds' },
};

const formatConnector = (c) => ({
  id: c.id,
  stationId: c.station_id,
  connectorType: c.connector_type,
  powerKw: Number(c.power_kw),
  pricePerKwh: Number(c.price_per_kwh),
  status: c.status,
  statusReason: c.status_reason,
  statusUntil: c.status_until,
});

const formatPackType = (p) => ({
  id: p.id,
  swapPointId: p.swap_point_id,
  packType: p.pack_type,
  capacityKwh: Number(p.capacity_kwh),
  pricePerSwap: Number(p.price_per_swap),
  availableCount: p.available_count,
  totalCount: p.total_count,
});

const formatOutlet = (o) => ({
  id: o.id,
  orgId: o.org_id,
  name: o.name,
  address: o.address,
  city: o.city,
  latitude: Number(o.latitude),
  longitude: Number(o.longitude),
  status: o.status,
  isOpen24h: o.is_open_24h,
  openingHours: o.opening_hours,
  amenities: o.amenities || [],
});

/// Reads the editable fields from a request body, validating each one given.
function outletFields(body, { creating }) {
  const fields = {};
  const has = (name) => creating || body[name] !== undefined;
  if (has('name')) fields.name = text(body.name, 'name', { max: 150 });
  if (has('address')) fields.address = text(body.address, 'address', { max: 255 });
  if (has('city')) fields.city = text(body.city, 'city', { max: 100 });
  if (has('latitude')) fields.latitude = number(body.latitude, 'latitude', { min: -90, max: 90 });
  if (has('longitude')) fields.longitude = number(body.longitude, 'longitude', { min: -180, max: 180 });
  if (body.isOpen24h !== undefined) fields.is_open_24h = body.isOpen24h === true;
  if (body.openingHours !== undefined) {
    const hours = body.openingHours;
    if (hours !== null && (typeof hours !== 'object' || JSON.stringify(hours).length > 1000)) {
      throw new HttpError(400, 'openingHours must be a small object, e.g. {"mon": "06:00-22:00"}');
    }
    fields.opening_hours = hours === null ? null : JSON.stringify(hours);
  }
  if (body.amenities !== undefined) {
    if (!Array.isArray(body.amenities) || body.amenities.length > 15) {
      throw new HttpError(400, 'amenities must be a short list');
    }
    fields.amenities = body.amenities.map((a) => text(a, 'amenity', { max: 30 }));
  }
  return fields;
}

async function requireApprovedOrg(client, orgId) {
  const { rows } = await client.query('SELECT status FROM retailer_orgs WHERE id = $1', [orgId]);
  if (!['verified', 'active'].includes(rows[0].status)) {
    throw new HttpError(409, 'Your application has to be approved first');
  }
}

for (const [path, kind] of Object.entries(KINDS)) {
  // GET /api/partner/orgs/:orgId/stations | swap-points
  router.get(`/orgs/:orgId/${path}`, authorize('outlet.read', on('org', 'orgId')), asyncHandler(async (req, res) => {
    const mine = req.access.outlets ? req.access.outlets[kind.outletList] : null;
    const { rows } = await pool.query(
      `SELECT * FROM ${kind.table} WHERE org_id = $1 AND ($2::uuid[] IS NULL OR id = ANY($2)) ORDER BY name`,
      [req.access.orgId, mine]
    );
    const ids = rows.map((r) => r.id);
    const isStation = kind.table === 'stations';
    const equipment = await pool.query(
      isStation
        ? 'SELECT * FROM connectors WHERE station_id = ANY($1) ORDER BY connector_type, id'
        : 'SELECT * FROM swap_packs WHERE swap_point_id = ANY($1) ORDER BY pack_type, id',
      [ids]
    );
    for (const item of equipment.rows) {
      const field = isStation ? 'price_per_kwh' : 'price_per_swap';
      const target = isStation ? { connectorId: item.id } : { swapPackId: item.id };
      item[field] = (await resolvePrice(pool, target, item[field])).price;
    }
    const outlets = rows.map((row) => ({
      ...formatOutlet(row),
      ...(isStation
        ? { connectors: equipment.rows.filter((c) => c.station_id === row.id).map(formatConnector) }
        : { packTypes: equipment.rows.filter((p) => p.swap_point_id === row.id).map(formatPackType) }),
    }));
    res.json({ outlets });
  }));

  // POST /api/partner/orgs/:orgId/stations | swap-points — starts as a draft.
  router.post(`/orgs/:orgId/${path}`, authorize('outlet.create', on('org', 'orgId')), asyncHandler(async (req, res) => {
    const fields = outletFields(req.body, { creating: true });
    const columns = Object.keys(fields);
    const outlet = await withTransaction(pool, async (client) => {
      await requireApprovedOrg(client, req.access.orgId);
      const { rows } = await client.query(
        `INSERT INTO ${kind.table} (org_id, status, ${columns.join(', ')})
         VALUES ($1, 'draft', ${columns.map((_, i) => `$${i + 2}`).join(', ')}) RETURNING *`,
        [req.access.orgId, ...columns.map((c) => fields[c])]
      );
      await audit(client, {
        actor: req.user.id, orgId: req.access.orgId, action: `${kind.entity}.create`, entity: kind.entity,
        entityId: rows[0].id, after: formatOutlet(rows[0]),
      });
      return rows[0];
    });
    res.status(201).json({ outlet: formatOutlet(outlet) });
  }));

  // PATCH /api/partner/stations/:id | swap-points/:id
  router.patch(`/${path}/:id`, authorize('outlet.update', on(kind.resource)), asyncHandler(async (req, res) => {
    const fields = outletFields(req.body, { creating: false });
    const status = req.body.status;
    if ((status !== undefined || fields.latitude !== undefined || fields.longitude !== undefined)
        && !req.access.can('outlet.locate')) {
      throw new HttpError(403, 'Only the owner can move, pause or close an outlet');
    }
    const outlet = await withTransaction(pool, async (client) => {
      const before = (await client.query(`SELECT * FROM ${kind.table} WHERE id = $1 FOR UPDATE`, [req.params.id])).rows[0];
      if (status !== undefined) {
        // Going live the first time is the admin's approval, not an edit.
        const allowed = { live: ['paused', 'closed'], paused: ['live', 'closed'] }[before.status] || [];
        if (!allowed.includes(status)) throw new HttpError(409, `A ${before.status} outlet can't be set to ${status}`);
        fields.status = status;
      }
      const columns = Object.keys(fields); // fixed names from outletFields, safe to splice in
      if (columns.length === 0) throw new HttpError(400, 'Nothing to change');
      const after = (await client.query(
        `UPDATE ${kind.table} SET ${columns.map((c, i) => `${c} = $${i + 2}`).join(', ')} WHERE id = $1 RETURNING *`,
        [req.params.id, ...columns.map((c) => fields[c])]
      )).rows[0];
      await audit(client, {
        actor: req.user.id, orgId: req.access.orgId, action: `${kind.entity}.update`, entity: kind.entity,
        entityId: after.id, before: formatOutlet(before), after: formatOutlet(after),
      });
      return after;
    });
    res.json({ outlet: formatOutlet(outlet) });
  }));

  // POST /api/partner/stations/:id/submit | swap-points/:id/submit
  router.post(`/${path}/:id/submit`, authorize('outlet.submit', on(kind.resource)), asyncHandler(async (req, res) => {
    const outlet = await withTransaction(pool, async (client) => {
      const equipment = kind.table === 'stations' ? 'connectors' : 'swap_packs';
      const has = await client.query(`SELECT 1 FROM ${equipment} WHERE ${kind.column} = $1 LIMIT 1`, [req.params.id]);
      if (has.rows.length === 0) {
        throw new HttpError(409, kind.table === 'stations' ? 'Add a connector first' : 'Add a pack type first');
      }
      const { rows } = await client.query(
        `UPDATE ${kind.table} SET status = 'pending_review' WHERE id = $1 AND status = 'draft' RETURNING *`,
        [req.params.id]
      );
      if (rows.length === 0) throw new HttpError(409, 'Only a draft can be submitted');
      await audit(client, {
        actor: req.user.id, orgId: req.access.orgId, action: `${kind.entity}.submit`, entity: kind.entity,
        entityId: req.params.id,
      });
      return rows[0];
    });
    res.json({ outlet: formatOutlet(outlet) });
  }));
}

// POST /api/partner/swap-points/:id/pack-types { packType, capacityKwh, pricePerSwap }
router.post('/swap-points/:id/pack-types', authorize('equipment.add', on('swapPoint')), asyncHandler(async (req, res) => {
  const values = [
    req.params.id,
    text(req.body.packType, 'packType', { max: 30 }),
    number(req.body.capacityKwh, 'capacityKwh', { min: 0.1, max: 500 }),
    number(req.body.pricePerSwap, 'pricePerSwap', { min: 1, max: 9999 }),
  ];
  const packType = await withTransaction(pool, async (client) => {
    const { rows } = await client.query(
      `INSERT INTO swap_packs (swap_point_id, pack_type, capacity_kwh, price_per_swap)
       VALUES ($1, $2, $3, $4) RETURNING *`,
      values
    );
    await audit(client, {
      actor: req.user.id, orgId: req.access.orgId, action: 'pack_type.create', entity: 'swap_pack',
      entityId: rows[0].id, after: formatPackType(rows[0]),
    });
    return rows[0];
  });
  res.status(201).json({ packType: formatPackType(packType) });
}));

// ---------- Connectors ----------

function connectorType(value) {
  if (!CONNECTOR_TYPES.includes(value)) {
    throw new HttpError(400, `connectorType must be one of ${CONNECTOR_TYPES.join(', ')}`);
  }
  return value;
}

// POST /api/partner/connectors { stationId, connectorType, powerKw, pricePerKwh }
router.post('/connectors',
  authorize('equipment.add', (req) => ({ type: 'station', id: req.body.stationId })),
  asyncHandler(async (req, res) => {
    const values = [
      req.body.stationId,
      connectorType(req.body.connectorType),
      number(req.body.powerKw, 'powerKw', { min: 0.5, max: 1000 }),
      number(req.body.pricePerKwh, 'pricePerKwh', { min: 1, max: 500 }),
    ];
    const connector = await withTransaction(pool, async (client) => {
      const { rows } = await client.query(
        `INSERT INTO connectors (station_id, connector_type, power_kw, price_per_kwh)
         VALUES ($1, $2, $3, $4) RETURNING *`,
        values
      );
      await audit(client, {
        actor: req.user.id, orgId: req.access.orgId, action: 'connector.create', entity: 'connector',
        entityId: rows[0].id, after: formatConnector(rows[0]),
      });
      return rows[0];
    });
    res.status(201).json({ connector: formatConnector(connector) });
  }));

async function lockIdleConnector(client, id) {
  const { rows } = await client.query('SELECT * FROM connectors WHERE id = $1 FOR UPDATE', [id]);
  const busy = await client.query(
    "SELECT 1 FROM charging_sessions WHERE connector_id = $1 AND status = 'active'",
    [id]
  );
  if (rows[0].status === 'occupied' || busy.rows.length > 0) {
    throw new HttpError(409, 'A session is running on this connector. Stop it first.');
  }
  return rows[0];
}

// PATCH /api/partner/connectors/:id { connectorType?, powerKw? }
router.patch('/connectors/:id', authorize('connector.update', on('connector')), asyncHandler(async (req, res) => {
  if (req.body.pricePerKwh !== undefined) {
    throw new HttpError(400, 'Prices are changed with a tariff, so running sessions are not affected');
  }
  const type = req.body.connectorType === undefined ? null : connectorType(req.body.connectorType);
  const power = number(req.body.powerKw, 'powerKw', { min: 0.5, max: 1000, required: false });
  if (type === null && power === null) throw new HttpError(400, 'Nothing to change');

  const connector = await withTransaction(pool, async (client) => {
    const before = await lockIdleConnector(client, req.params.id);
    const { rows } = await client.query(
      `UPDATE connectors SET connector_type = COALESCE($2, connector_type), power_kw = COALESCE($3, power_kw)
        WHERE id = $1 RETURNING *`,
      [req.params.id, type, power]
    );
    await audit(client, {
      actor: req.user.id, orgId: req.access.orgId, action: 'connector.update', entity: 'connector',
      entityId: req.params.id, before: formatConnector(before), after: formatConnector(rows[0]),
    });
    return rows[0];
  });
  res.json({ connector: formatConnector(connector) });
}));

/// Cancels confirmed bookings that start before the connector is expected back,
/// releases their holds and tells the riders.
async function cancelBookings(client, connectorId, until, reason) {
  const { rows } = await client.query(
    `UPDATE bookings b SET status = 'cancelled', hold_amount = CASE WHEN hold_amount IS NULL THEN NULL ELSE 0 END
       FROM stations s
      WHERE s.id = b.station_id AND b.connector_id = $1 AND b.status = 'confirmed'
        AND b.slot_start < $2 AND b.slot_end > now()
      RETURNING b.id, b.user_id, b.slot_start, s.name AS station_name`,
    [connectorId, until]
  );
  for (const row of rows) {
    const when = new Date(row.slot_start).toLocaleString('en-IN', { timeZone: 'Asia/Kolkata', dateStyle: 'medium', timeStyle: 'short' });
    await notify(client, row.user_id, {
      kind: 'booking_cancelled',
      title: 'Booking cancelled',
      body: `Your ${when} slot at ${row.station_name} was cancelled (${reason}). Any hold has been released.`,
    });
  }
  return rows.length;
}

// POST /api/partner/connectors/:id/status { status, reason?, until? }
router.post('/connectors/:id/status', authorize('connector.status', on('connector')), asyncHandler(async (req, res) => {
  const { status } = req.body;
  if (!['available', 'offline', 'maintenance'].includes(status)) {
    throw new HttpError(400, 'status must be available, offline or maintenance');
  }
  const maintenance = status === 'maintenance';
  const reason = text(req.body.reason, 'reason', { required: maintenance });
  const until = date(req.body.until, 'until', { required: maintenance });
  if (maintenance && until <= new Date()) throw new HttpError(400, 'until must be in the future');

  const result = await withTransaction(pool, async (client) => {
    const before = await lockIdleConnector(client, req.params.id);
    const { rows } = await client.query(
      'UPDATE connectors SET status = $2, status_reason = $3, status_until = $4 WHERE id = $1 RETURNING *',
      [req.params.id, status, status === 'available' ? null : reason, status === 'available' ? null : until]
    );
    const cancelled = maintenance ? await cancelBookings(client, req.params.id, until, reason) : 0;
    await audit(client, {
      actor: req.user.id, orgId: req.access.orgId, action: 'connector.status', entity: 'connector',
      entityId: req.params.id, before: formatConnector(before),
      after: { ...formatConnector(rows[0]), cancelledBookings: cancelled },
    });
    return { connector: formatConnector(rows[0]), cancelledBookings: cancelled };
  });
  res.json(result);
}));

module.exports = { router, formatOutlet, formatConnector, formatPackType, KINDS };
