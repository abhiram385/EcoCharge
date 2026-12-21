// A rider reporting a problem at an outlet.
const express = require('express');
const { pool } = require('../db/pool');
const { requireAuth } = require('../middleware/auth');
const { asyncHandler } = require('../middleware/asyncHandler');
const { notifyOutletTeam } = require('../services/notify');
const { outletFrom } = require('../services/outlets');
const { text } = require('../utils/validate');
const { HttpError, isUuid } = require('../utils/httpError');

const router = express.Router();
router.use(requireAuth);

const KINDS = ['charger_fault', 'payment', 'safety', 'blocked', 'other'];
const PER_DAY = 5;

// POST /api/incidents { stationId | swapPointId, kind, notes, sessionId? }
router.post('/', asyncHandler(async (req, res) => {
  const outlet = await outletFrom(pool, req.body);
  const { kind, sessionId } = req.body;
  if (!KINDS.includes(kind)) throw new HttpError(400, `kind must be one of ${KINDS.join(', ')}`);
  const notes = text(req.body.notes, 'notes', { max: 1000 });
  if (sessionId) {
    const mine = isUuid(sessionId) && outlet.column === 'station_id'
      ? await pool.query(
          'SELECT 1 FROM charging_sessions WHERE id = $1 AND user_id = $2 AND station_id = $3',
          [sessionId, req.user.id, outlet.id]
        )
      : { rows: [] };
    if (mine.rows.length === 0) throw new HttpError(404, 'Session not found');
  }
  // Reports affect an outlet's score, so one person can't file them without end.
  const today = await pool.query(
    "SELECT count(*)::int AS n FROM incidents WHERE reported_by = $1 AND created_at > now() - interval '1 day'",
    [req.user.id]
  );
  if (today.rows[0].n >= PER_DAY) throw new HttpError(429, 'You have sent several reports today. Try again tomorrow.');

  const { rows } = await pool.query(
    `INSERT INTO incidents (org_id, ${outlet.column}, session_id, reported_by, kind, notes)
     VALUES ($1, $2, $3, $4, $5, $6) RETURNING id, status`,
    [outlet.orgId, outlet.id, sessionId || null, req.user.id, kind, notes]
  );
  if (outlet.orgId) {
    const place = outlet.column === 'station_id' ? { stationId: outlet.id } : { swapPointId: outlet.id };
    await notifyOutletTeam(pool, { orgId: outlet.orgId, ...place }, {
      kind: 'incident', title: kind === 'safety' ? 'Safety report' : 'Problem reported', body: `${outlet.name}: ${notes.slice(0, 120)}`,
    });
  }
  res.status(201).json({ incident: rows[0] });
}));

module.exports = router;
