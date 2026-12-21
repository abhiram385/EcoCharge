// Riders reviewing outlets they have used.
const express = require('express');
const { pool } = require('../db/pool');
const { requireAuth } = require('../middleware/auth');
const { asyncHandler } = require('../middleware/asyncHandler');
const { notifyOutletTeam } = require('../services/notify');
const { outletFrom } = require('../services/outlets');
const { number, text } = require('../utils/validate');
const { HttpError } = require('../utils/httpError');

const router = express.Router();
router.use(requireAuth);

// GET /api/reviews?stationId= | swapPointId=
router.get('/', asyncHandler(async (req, res) => {
  const outlet = await outletFrom(pool, req.query);
  const { rows } = await pool.query(
    `SELECT r.*, u.name FROM reviews r JOIN users u ON u.id = r.user_id
      WHERE r.${outlet.column} = $1 ORDER BY r.created_at DESC LIMIT 50`,
    [outlet.id]
  );
  res.json({
    reviews: rows.map((r) => ({
      id: r.id,
      name: (r.name || '').trim().split(/\s+/)[0] || 'Rider',
      stars: r.stars,
      body: r.body,
      reply: r.retailer_reply,
      createdAt: r.created_at,
      mine: r.user_id === req.user.id,
    })),
  });
}));

// POST /api/reviews { stationId | swapPointId, stars, body? } — one per outlet; sending again replaces it.
router.post('/', asyncHandler(async (req, res) => {
  const outlet = await outletFrom(pool, req.body);
  const stars = number(req.body.stars, 'stars', { min: 1, max: 5 });
  if (!Number.isInteger(stars)) throw new HttpError(400, 'stars must be a whole number from 1 to 5');
  const body = text(req.body.body, 'body', { max: 1000, required: false });

  const used = await pool.query(
    outlet.column === 'station_id'
      ? "SELECT 1 FROM charging_sessions WHERE user_id = $1 AND station_id = $2 AND status <> 'active' LIMIT 1"
      : 'SELECT 1 FROM swap_transactions WHERE user_id = $1 AND swap_point_id = $2 LIMIT 1',
    [req.user.id, outlet.id]
  );
  if (used.rows.length === 0) throw new HttpError(403, 'You can review an outlet after using it');

  const { rows } = await pool.query(
    `INSERT INTO reviews (user_id, ${outlet.column}, stars, body) VALUES ($1, $2, $3, $4)
     ON CONFLICT (user_id, ${outlet.column}) WHERE ${outlet.column} IS NOT NULL
     DO UPDATE SET stars = EXCLUDED.stars, body = EXCLUDED.body
     RETURNING id`,
    [req.user.id, outlet.id, stars, body]
  );
  if (outlet.orgId) {
    await notifyOutletTeam(pool, { orgId: outlet.orgId }, {
      kind: 'review', title: 'New review', body: `${outlet.name}: ${stars} out of 5.`,
    });
  }
  res.status(201).json({ review: { id: rows[0].id, stars, body } });
}));

module.exports = router;
