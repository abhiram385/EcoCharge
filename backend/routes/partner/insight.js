// Reports, reviews, incidents and the service desk queue.
const express = require('express');
const { pool } = require('../../db/pool');
const { withTransaction } = require('../../db/tx');
const { asyncHandler } = require('../../middleware/asyncHandler');
const { authorize, on } = require('../../auth/permissions');
const { audit } = require('../../services/audit');
const { notify } = require('../../services/notify');
const { riderView, RIDER_COLUMNS } = require('../../services/riderView');
const { REPORTS, run } = require('../../services/reports');
const { deliver } = require('../../services/exports');
const { text, date } = require('../../utils/validate');
const { HttpError } = require('../../utils/httpError');

const router = express.Router();

const byOrgQuery = (req) => ({ type: 'org', id: req.query.orgId });
// Owners see every outlet (nulls); managers only their own.
const scopeOf = (access) => [access.outlets?.stationIds ?? null, access.outlets?.swapPointIds ?? null];

// GET /api/partner/orgs/:orgId/reports/:kind?from=&to=&format=csv — last 30 days by default.
router.get('/orgs/:orgId/reports/:kind', authorize('reports.read', on('org', 'orgId')), asyncHandler(async (req, res) => {
  const { kind } = req.params;
  if (!Object.hasOwn(REPORTS, kind)) {
    throw new HttpError(404, `Reports are: ${Object.keys(REPORTS).join(', ')}`);
  }
  const to = date(req.query.to, 'to', { required: false }) || new Date();
  const from = date(req.query.from, 'from', { required: false }) || new Date(to.getTime() - 30 * 86400000);
  const params = { report: kind, from: from.toISOString(), to: to.toISOString() };
  if (req.query.format === 'csv') return deliver(pool, req, res, 'report', params);
  res.json({ kind, from, to, columns: REPORTS[kind].columns, rows: await run(pool, kind, req.access.orgId, params) });
}));

// ---------- Reviews ----------

// GET /api/partner/reviews?orgId=
router.get('/reviews', authorize('review.read', byOrgQuery), asyncHandler(async (req, res) => {
  const { rows } = await pool.query(
    `SELECT r.*, COALESCE(s.name, sp.name) AS outlet, u.name AS rider_name
       FROM reviews r
       LEFT JOIN stations s ON s.id = r.station_id
       LEFT JOIN swap_points sp ON sp.id = r.swap_point_id
       JOIN users u ON u.id = r.user_id
      WHERE COALESCE(s.org_id, sp.org_id) = $1
        AND ($2::uuid[] IS NULL OR r.station_id = ANY($2) OR r.swap_point_id = ANY($3))
      ORDER BY r.created_at DESC LIMIT 200`,
    [req.access.orgId, ...scopeOf(req.access)]
  );
  res.json({
    reviews: rows.map((r) => ({
      id: r.id, outlet: r.outlet, stars: r.stars, body: r.body, reply: r.retailer_reply,
      createdAt: r.created_at, rider: riderView(r).firstName,
    })),
  });
}));

// POST /api/partner/reviews/:id/reply { reply } — once.
router.post('/reviews/:id/reply', authorize('review.reply', on('review')), asyncHandler(async (req, res) => {
  const reply = text(req.body.reply, 'reply', { max: 500 });
  await withTransaction(pool, async (client) => {
    const { rows } = await client.query(
      'UPDATE reviews SET retailer_reply = $2, replied_at = now() WHERE id = $1 AND retailer_reply IS NULL RETURNING user_id',
      [req.params.id, reply]
    );
    if (rows.length === 0) throw new HttpError(409, 'This review already has a reply');
    await audit(client, {
      actor: req.user.id, orgId: req.access.orgId, action: 'review.reply', entity: 'review', entityId: req.params.id,
      after: { reply },
    });
    await notify(client, rows[0].user_id, { kind: 'review', title: 'Reply to your review', body: reply });
  });
  res.json({ replied: true });
}));

// ---------- Incidents ----------

// GET /api/partner/incidents?orgId=
router.get('/incidents', authorize('incident.read', byOrgQuery), asyncHandler(async (req, res) => {
  const { rows } = await pool.query(
    `SELECT i.*, COALESCE(s.name, sp.name) AS outlet, ${RIDER_COLUMNS}
       FROM incidents i
       LEFT JOIN stations s ON s.id = i.station_id
       LEFT JOIN swap_points sp ON sp.id = i.swap_point_id
       LEFT JOIN users u ON u.id = i.reported_by
       LEFT JOIN charging_sessions cs ON cs.id = i.session_id
       LEFT JOIN vehicles v ON v.id = cs.vehicle_id
      WHERE i.org_id = $1 AND ($2::uuid[] IS NULL OR i.station_id = ANY($2) OR i.swap_point_id = ANY($3))
      ORDER BY (i.status = 'resolved'), i.created_at DESC LIMIT 200`,
    [req.access.orgId, ...scopeOf(req.access)]
  );
  res.json({
    incidents: rows.map((r) => ({
      id: r.id, outlet: r.outlet, kind: r.kind, status: r.status, notes: r.notes, resolution: r.resolution,
      createdAt: r.created_at, rider: r.rider_phone ? riderView(r) : null,
    })),
  });
}));

// PATCH /api/partner/incidents/:id { status, resolution? }
router.patch('/incidents/:id', authorize('incident.update', on('incident')), asyncHandler(async (req, res) => {
  const { status } = req.body;
  if (!['open', 'investigating', 'resolved'].includes(status)) {
    throw new HttpError(400, 'status must be open, investigating or resolved');
  }
  const resolution = text(req.body.resolution, 'resolution', { max: 500, required: false });
  await withTransaction(pool, async (client) => {
    const { rows } = await client.query(
      `UPDATE incidents SET status = $2, resolution = COALESCE($3, resolution), updated_at = now()
        WHERE id = $1 RETURNING reported_by`,
      [req.params.id, status, resolution]
    );
    await audit(client, {
      actor: req.user.id, orgId: req.access.orgId, action: 'incident.update', entity: 'incident',
      entityId: req.params.id, after: { status, resolution },
    });
    if (status === 'resolved' && rows[0].reported_by) {
      await notify(client, rows[0].reported_by, {
        kind: 'incident', title: 'Your report is resolved', body: resolution || 'Thank you for telling us.',
      });
    }
  });
  res.json({ status });
}));

// ---------- Service desk ----------

// GET /api/partner/care/tickets?orgId= — battery health only with the owner's consent.
router.get('/care/tickets', authorize('ticket.read', byOrgQuery), asyncHandler(async (req, res) => {
  const { rows } = await pool.query(
    `SELECT t.*, ${RIDER_COLUMNS}, v.battery_level_pct, v.battery_capacity_kwh,
            (c.vehicle_id IS NOT NULL) AS consented,
            (SELECT count(*)::int FROM charging_sessions s
              WHERE s.vehicle_id = t.vehicle_id AND s.started_at > now() - interval '30 days') AS sessions_30d,
            (SELECT COALESCE(SUM(energy_kwh), 0)::float FROM charging_sessions s
              WHERE s.vehicle_id = t.vehicle_id AND s.started_at > now() - interval '30 days') AS kwh_30d
       FROM care_tickets t
       JOIN users u ON u.id = t.user_id
       JOIN vehicles v ON v.id = t.vehicle_id
       LEFT JOIN care_consents c ON c.vehicle_id = t.vehicle_id AND c.org_id = t.org_id AND c.revoked_at IS NULL
      WHERE t.org_id = $1
      ORDER BY (t.status = 'closed'), t.opened_at LIMIT 200`,
    [req.access.orgId]
  );
  res.json({
    tickets: rows.map((t) => ({
      id: t.id,
      description: t.description,
      status: t.status,
      deskNote: t.desk_note,
      openedAt: t.opened_at,
      rider: riderView(t),
      health: t.consented
        ? {
            alertGrade: t.alert_grade,
            batteryLevelPct: Number(t.battery_level_pct),
            batteryCapacityKwh: Number(t.battery_capacity_kwh),
            sessionsLast30Days: t.sessions_30d,
            kwhLast30Days: t.kwh_30d,
          }
        : null,
    })),
  });
}));

// PATCH /api/partner/care/tickets/:id { status, note? }
router.patch('/care/tickets/:id', authorize('ticket.update', on('ticket')), asyncHandler(async (req, res) => {
  const { status } = req.body;
  if (!['open', 'in_progress', 'closed'].includes(status)) {
    throw new HttpError(400, 'status must be open, in_progress or closed');
  }
  const note = text(req.body.note, 'note', { max: 500, required: false });
  await withTransaction(pool, async (client) => {
    const { rows } = await client.query(
      `UPDATE care_tickets SET status = $2::varchar, desk_note = COALESCE($3, desk_note),
              closed_at = CASE WHEN $2::varchar = 'closed' THEN now() ELSE NULL END
        WHERE id = $1 RETURNING user_id`,
      [req.params.id, status, note]
    );
    await audit(client, {
      actor: req.user.id, orgId: req.access.orgId, action: 'ticket.update', entity: 'ticket',
      entityId: req.params.id, after: { status, note },
    });
    await notify(client, rows[0].user_id, {
      kind: 'ticket', title: 'Service ticket updated',
      body: `Your ticket is now ${status.replace('_', ' ')}.${note ? ` ${note}` : ''}`,
    });
  });
  res.json({ status });
}));

module.exports = { router };
