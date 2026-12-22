const express = require('express');
const { pool } = require('../db/pool');
const { requireAuth } = require('../middleware/auth');
const { asyncHandler } = require('../middleware/asyncHandler');
const { HttpError, isUuid } = require('../utils/httpError');

const router = express.Router();
router.use(requireAuth);

// API name -> column.
const PREFERENCES = {
  sms: 'sms',
  bookingUpdates: 'booking_updates',
  lowStock: 'low_stock',
  payouts: 'payouts',
  reviews: 'reviews',
};

const formatPreferences = (row) =>
  Object.fromEntries(Object.entries(PREFERENCES).map(([name, column]) => [name, row ? row[column] : true]));

// GET /api/notifications
router.get('/', asyncHandler(async (req, res) => {
  const { rows } = await pool.query(
    `SELECT * FROM notifications WHERE user_id = $1 AND ($2::text IS NULL OR audience = $2)
      ORDER BY created_at DESC LIMIT 50`,
    [req.user.id, ['customer', 'retailer'].includes(req.query.audience) ? req.query.audience : null]
  );
  res.json({
    notifications: rows.map((r) => ({
      id: r.id, kind: r.kind, title: r.title, body: r.body, read: r.read_at !== null, createdAt: r.created_at,
    })),
  });
}));

// POST /api/notifications/:id/read
router.post('/:id/read', asyncHandler(async (req, res) => {
  const result = isUuid(req.params.id)
    ? await pool.query(
        'UPDATE notifications SET read_at = COALESCE(read_at, now()) WHERE id = $1 AND user_id = $2',
        [req.params.id, req.user.id]
      )
    : { rowCount: 0 };
  if (result.rowCount === 0) throw new HttpError(404, 'Not found');
  res.json({ read: true });
}));

// GET /api/notifications/preferences
router.get('/preferences', asyncHandler(async (req, res) => {
  const { rows } = await pool.query('SELECT * FROM notification_preferences WHERE user_id = $1', [req.user.id]);
  res.json({ preferences: formatPreferences(rows[0]) });
}));

// PATCH /api/notifications/preferences { sms?, bookingUpdates?, lowStock?, payouts?, reviews? }
router.patch('/preferences', asyncHandler(async (req, res) => {
  const given = Object.entries(PREFERENCES).filter(([name]) => typeof req.body[name] === 'boolean');
  await pool.query('INSERT INTO notification_preferences (user_id) VALUES ($1) ON CONFLICT DO NOTHING', [req.user.id]);
  for (const [name, column] of given) {
    await pool.query(`UPDATE notification_preferences SET ${column} = $2 WHERE user_id = $1`, [req.user.id, req.body[name]]);
  }
  const { rows } = await pool.query('SELECT * FROM notification_preferences WHERE user_id = $1', [req.user.id]);
  res.json({ preferences: formatPreferences(rows[0]) });
}));

module.exports = router;
