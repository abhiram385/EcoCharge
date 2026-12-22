const express = require('express');
const { pool } = require('../../db/pool');
const { withTransaction } = require('../../db/tx');
const { asyncHandler } = require('../../middleware/asyncHandler');
const { authorize, on } = require('../../auth/permissions');
const { audit } = require('../../services/audit');
const { notify, notifyOutletTeam } = require('../../services/notify');
const { resolvePrice, validTimeBands } = require('../../services/pricing');
const { createTariff, approveTariff, earliestStart } = require('../../services/tariffs');
const { number, date } = require('../../utils/validate');
const { HttpError } = require('../../utils/httpError');

const router = express.Router();

const formatTariff = (t) => ({
  id: t.id,
  connectorId: t.connector_id,
  swapPackId: t.swap_pack_id,
  price: Number(t.price),
  effectiveAt: t.effective_at,
  timeBands: t.time_bands,
  status: t.status,
});

// GET /api/partner/tariffs?orgId= — every price, what's coming, and proposals.
router.get('/tariffs',
  authorize('tariff.view', (req) => ({ type: 'org', id: req.query.orgId })),
  asyncHandler(async (req, res) => {
    const scope = req.access.outlets;
    const connectors = (await pool.query(
      `SELECT c.id, c.connector_type, c.price_per_kwh AS base, s.name AS outlet
         FROM connectors c JOIN stations s ON s.id = c.station_id
        WHERE s.org_id = $1 AND ($2::uuid[] IS NULL OR s.id = ANY($2)) ORDER BY s.name, c.connector_type, c.id`,
      [req.access.orgId, scope?.stationIds ?? null]
    )).rows;
    const packs = (await pool.query(
      `SELECT p.id, p.pack_type, p.price_per_swap AS base, sp.name AS outlet
         FROM swap_packs p JOIN swap_points sp ON sp.id = p.swap_point_id
        WHERE sp.org_id = $1 AND ($2::uuid[] IS NULL OR sp.id = ANY($2)) ORDER BY sp.name, p.pack_type, p.id`,
      [req.access.orgId, scope?.swapPointIds ?? null]
    )).rows;
    const tariffs = (await pool.query(
      `SELECT * FROM tariffs
        WHERE (connector_id = ANY($1) OR swap_pack_id = ANY($2))
          AND (status = 'proposed' OR (status <> 'superseded' AND effective_at > now()))
        ORDER BY effective_at, created_at`,
      [connectors.map((c) => c.id), packs.map((p) => p.id)]
    )).rows;

    const items = [];
    for (const c of connectors) {
      const { price } = await resolvePrice(pool, { connectorId: c.id }, c.base);
      items.push({
        connectorId: c.id, label: `${c.outlet} · ${c.connector_type}`, unit: 'kWh', price,
        changes: tariffs.filter((t) => t.connector_id === c.id).map(formatTariff),
      });
    }
    for (const p of packs) {
      const { price } = await resolvePrice(pool, { swapPackId: p.id }, p.base);
      items.push({
        swapPackId: p.id, label: `${p.outlet} · ${p.pack_type} pack`, unit: 'swap', price,
        changes: tariffs.filter((t) => t.swap_pack_id === p.id).map(formatTariff),
      });
    }
    res.json({ items, earliestStart: earliestStart() });
  }));

const bodyTarget = (req) =>
  req.body.connectorId ? { type: 'connector', id: req.body.connectorId } : { type: 'swapPack', id: req.body.swapPackId };

// POST /api/partner/tariffs { connectorId | swapPackId, price, effectiveAt?, timeBands?, confirmLargeChange? }
// The owner's takes effect; a manager's waits for approval.
router.post('/tariffs', authorize('tariff.propose', bodyTarget), asyncHandler(async (req, res) => {
  const { connectorId, swapPackId } = req.body;
  if (Boolean(connectorId) === Boolean(swapPackId)) throw new HttpError(400, 'Give either connectorId or swapPackId');
  const price = number(req.body.price, 'price', { min: 1, max: 9999 });
  const effectiveAt = date(req.body.effectiveAt, 'effectiveAt', { required: false });
  const timeBands = req.body.timeBands ?? [];
  if (!validTimeBands(timeBands)) {
    throw new HttpError(400, 'timeBands must be a list like [{"start":"22:00","end":"06:00","price":12}]');
  }
  const approve = req.access.can('tariff.set');

  const tariff = await withTransaction(pool, async (client) => {
    const created = await createTariff(client, {
      target: connectorId ? { connectorId } : { swapPackId }, price, effectiveAt, timeBands,
      userId: req.user.id, approve, confirmed: req.body.confirmLargeChange === true,
    });
    await audit(client, {
      actor: req.user.id, orgId: req.access.orgId, action: approve ? 'tariff.set' : 'tariff.propose',
      entity: 'tariff', entityId: created.id, after: formatTariff(created),
    });
    if (!approve) {
      await notifyOutletTeam(client, { orgId: req.access.orgId }, {
        kind: 'tariff', title: 'Price change to approve', body: `A manager has proposed a new price of ₹${price}.`,
      });
    }
    return created;
  });
  res.status(201).json({ tariff: formatTariff(tariff) });
}));

// POST /api/partner/tariffs/:id/approve { confirmLargeChange? }
router.post('/tariffs/:id/approve', authorize('tariff.set', on('tariff')), asyncHandler(async (req, res) => {
  const tariff = await withTransaction(pool, async (client) => {
    const approved = await approveTariff(client, req.params.id, {
      userId: req.user.id, confirmed: req.body.confirmLargeChange === true,
    });
    await audit(client, {
      actor: req.user.id, orgId: req.access.orgId, action: 'tariff.approve', entity: 'tariff',
      entityId: approved.id, after: formatTariff(approved),
    });
    await notify(client, approved.proposed_by, {
      kind: 'tariff', audience: 'retailer', title: 'Price approved', body: `Your price of ₹${Number(approved.price)} was approved.`,
    });
    return approved;
  });
  res.json({ tariff: formatTariff(tariff) });
}));

// POST /api/partner/tariffs/:id/reject
router.post('/tariffs/:id/reject', authorize('tariff.set', on('tariff')), asyncHandler(async (req, res) => {
  const tariff = await withTransaction(pool, async (client) => {
    const { rows } = await client.query(
      "UPDATE tariffs SET status = 'superseded' WHERE id = $1 AND status = 'proposed' RETURNING *",
      [req.params.id]
    );
    if (rows.length === 0) throw new HttpError(409, 'This proposal has already been decided');
    await audit(client, {
      actor: req.user.id, orgId: req.access.orgId, action: 'tariff.reject', entity: 'tariff', entityId: req.params.id,
    });
    return rows[0];
  });
  res.json({ tariff: formatTariff(tariff) });
}));

module.exports = { router };
