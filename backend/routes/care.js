// Battery care tickets kept on the server, and the owner's consent for a service
// desk to see a vehicle's health.
const express = require('express');
const { pool } = require('../db/pool');
const { requireAuth } = require('../middleware/auth');
const { asyncHandler } = require('../middleware/asyncHandler');
const { notifyOutletTeam } = require('../services/notify');
const { text } = require('../utils/validate');
const { HttpError, isUuid } = require('../utils/httpError');

const router = express.Router();
router.use(requireAuth);

const GRADES = ['advice', 'serviceSoon', 'stopSafely'];
const OPEN_DESKS = "status IN ('verified', 'active') AND 'service_desk' = ANY(outlet_kinds)";

async function desk(id) {
  const { rows } = isUuid(id)
    ? await pool.query(`SELECT id FROM retailer_orgs WHERE id = $1 AND ${OPEN_DESKS}`, [id])
    : { rows: [] };
  if (rows.length === 0) throw new HttpError(404, 'Service desk not found');
  return rows[0].id;
}

async function myVehicle(userId, id) {
  const { rows } = isUuid(id)
    ? await pool.query('SELECT id FROM vehicles WHERE id = $1 AND user_id = $2', [id, userId])
    : { rows: [] };
  if (rows.length === 0) throw new HttpError(404, 'Vehicle not found');
  return rows[0].id;
}

const formatTicket = (t) => ({
  id: t.client_id,
  vehicleId: t.vehicle_id,
  description: t.description,
  status: t.status,
  deskId: t.org_id,
  deskNote: t.desk_note,
  openedAt: t.opened_at,
});

// GET /api/care/desks
router.get('/desks', asyncHandler(async (req, res) => {
  const { rows } = await pool.query(
    `SELECT id, display_name, address FROM retailer_orgs WHERE ${OPEN_DESKS} ORDER BY display_name`
  );
  res.json({ desks: rows.map((r) => ({ id: r.id, name: r.display_name, address: r.address })) });
}));

// GET /api/care/tickets — also which desks may see which vehicle.
router.get('/tickets', asyncHandler(async (req, res) => {
  const tickets = await pool.query(
    'SELECT * FROM care_tickets WHERE user_id = $1 ORDER BY opened_at DESC LIMIT 200',
    [req.user.id]
  );
  const consents = await pool.query(
    `SELECT c.vehicle_id, c.org_id FROM care_consents c JOIN vehicles v ON v.id = c.vehicle_id
      WHERE v.user_id = $1 AND c.revoked_at IS NULL`,
    [req.user.id]
  );
  res.json({
    tickets: tickets.rows.map(formatTicket),
    consents: consents.rows.map((c) => ({ vehicleId: c.vehicle_id, deskId: c.org_id })),
  });
}));

// PUT /api/care/tickets/:id { vehicleId, description, alertGrade?, deskId?, closed? }
// :id is the phone's own ticket id, so it can be sent again safely.
router.put('/tickets/:id', asyncHandler(async (req, res) => {
  const clientId = text(req.params.id, 'id', { max: 64 });
  const vehicleId = await myVehicle(req.user.id, req.body.vehicleId);
  const description = text(req.body.description, 'description', { max: 1000 });
  const grade = GRADES.includes(req.body.alertGrade) ? req.body.alertGrade : null;
  const deskId = req.body.deskId ? await desk(req.body.deskId) : null;
  const closed = req.body.closed === true;

  const before = (await pool.query(
    'SELECT org_id FROM care_tickets WHERE user_id = $1 AND client_id = $2',
    [req.user.id, clientId]
  )).rows[0];
  if (before?.org_id && deskId && before.org_id !== deskId) {
    throw new HttpError(409, 'This ticket is already with another service desk');
  }
  // The rider can close a ticket; only the desk reopens or progresses it.
  const { rows } = await pool.query(
    `INSERT INTO care_tickets (client_id, user_id, vehicle_id, org_id, description, alert_grade, status, closed_at)
     VALUES ($1, $2, $3, $4, $5, $6, CASE WHEN $7 THEN 'closed' ELSE 'open' END, CASE WHEN $7 THEN now() END)
     ON CONFLICT (user_id, client_id) DO UPDATE SET
       org_id = COALESCE(care_tickets.org_id, EXCLUDED.org_id),
       status = CASE WHEN $7 THEN 'closed' ELSE care_tickets.status END,
       closed_at = CASE WHEN $7 THEN COALESCE(care_tickets.closed_at, now()) ELSE care_tickets.closed_at END
     RETURNING *`,
    [clientId, req.user.id, vehicleId, deskId, description, grade, closed]
  );
  if (deskId && !before?.org_id) {
    await notifyOutletTeam(pool, { orgId: deskId }, { kind: 'ticket', title: 'New service ticket', body: description.slice(0, 120) });
  }
  res.json({ ticket: formatTicket(rows[0]) });
}));

// PUT /api/care/consents { vehicleId, deskId, granted }
router.put('/consents', asyncHandler(async (req, res) => {
  const vehicleId = await myVehicle(req.user.id, req.body.vehicleId);
  if (req.body.granted === true) {
    const deskId = await desk(req.body.deskId);
    await pool.query(
      `INSERT INTO care_consents (vehicle_id, org_id) VALUES ($1, $2)
       ON CONFLICT (vehicle_id, org_id) DO UPDATE SET granted_at = now(), revoked_at = NULL`,
      [vehicleId, deskId]
    );
  } else if (isUuid(req.body.deskId)) {
    // Withdrawing works even if the desk has since closed.
    await pool.query(
      'UPDATE care_consents SET revoked_at = now() WHERE vehicle_id = $1 AND org_id = $2 AND revoked_at IS NULL',
      [vehicleId, req.body.deskId]
    );
  }
  res.json({ granted: req.body.granted === true });
}));

module.exports = router;
