const express = require('express');
const { pool } = require('../db/pool');
const { requireAuth } = require('../middleware/auth');
const { asyncHandler } = require('../middleware/asyncHandler');
const { buildHistoryCsv } = require('../utils/historyExport');

const router = express.Router();
router.use(requireAuth);

// GET /api/history/export — the user's full payment + charging history as a
// single CSV, capped well above any real personal usage rather than the
// 50-row LIMIT the in-app history views use.
router.get('/export', asyncHandler(async (req, res) => {
  const [transactions, sessions] = await Promise.all([
    pool.query(
      'SELECT type, amount, reference, created_at FROM wallet_transactions WHERE user_id = $1 ORDER BY created_at DESC LIMIT 5000',
      [req.user.id]
    ),
    pool.query(
      `SELECT cs.started_at, cs.cost, cs.energy_kwh, s.name AS station_name
       FROM charging_sessions cs JOIN stations s ON s.id = cs.station_id
       WHERE cs.user_id = $1 AND cs.status != 'active'
       ORDER BY cs.started_at DESC LIMIT 5000`,
      [req.user.id]
    ),
  ]);

  const csv = buildHistoryCsv({ transactions: transactions.rows, sessions: sessions.rows });
  const filename = `ecocharge-history-${new Date().toISOString().slice(0, 10)}.csv`;
  res.set('Content-Type', 'text/csv');
  res.set('Content-Disposition', `attachment; filename="${filename}"`);
  res.send(csv);
}));

module.exports = router;
