// Razorpay Route events. Signed, and each event id is applied once.
const crypto = require('crypto');
const express = require('express');
const { pool } = require('../db/pool');
const { withTransaction } = require('../db/tx');
const { asyncHandler } = require('../middleware/asyncHandler');
const { markTransferred, markFailed } = require('../services/payouts');
const { settlementTransfers } = require('../services/razorpayRoute');
const { isUuid } = require('../utils/httpError');

const router = express.Router();

function signed(rawBody, signature, secret) {
  const expected = Buffer.from(crypto.createHmac('sha256', secret).update(rawBody || '').digest('hex'));
  const given = Buffer.from(String(signature || ''));
  return given.length === expected.length && crypto.timingSafeEqual(given, expected);
}

// POST /api/webhooks/razorpay
router.post('/razorpay', asyncHandler(async (req, res) => {
  const secret = process.env.RAZORPAY_WEBHOOK_SECRET;
  if (!secret) return res.status(503).json({ error: 'Razorpay webhooks are not configured' });
  if (!signed(req.rawBody, req.get('x-razorpay-signature'), secret)) {
    return res.status(401).json({ error: 'Bad or missing webhook signature' });
  }
  const eventId = req.get('x-razorpay-event-id');
  if (!eventId) return res.status(400).json({ error: 'Missing event id' });

  const { event, payload } = req.body;
  // Asked before the transaction; if it fails Razorpay delivers the event again.
  const settled = event === 'settlement.processed'
    ? await settlementTransfers(payload.settlement.entity.id)
    : [];

  const applied = await withTransaction(pool, async (client) => {
    const fresh = await client.query(
      'INSERT INTO webhook_events (event_id) VALUES ($1) ON CONFLICT DO NOTHING RETURNING event_id',
      [eventId.slice(0, 100)]
    );
    if (fresh.rows.length === 0) return false;

    if (event === 'transfer.processed' || event === 'transfer.failed') {
      const transfer = payload.transfer.entity;
      const { payout_id: payoutId, transfer_key: key } = transfer.notes || {};
      // The key names the attempt, so news of an older one changes nothing.
      if (isUuid(payoutId) && isUuid(key)) {
        if (event === 'transfer.processed') await markTransferred(client, payoutId, key, transfer.id);
        else await markFailed(client, payoutId, key, transfer.error?.description || 'Transfer failed');
      }
    } else if (event === 'settlement.processed' && settled.length > 0) {
      await client.query(
        `UPDATE payouts SET status = 'settled', updated_at = now()
          WHERE razorpay_transfer_id = ANY($1) AND status = 'transferred'`,
        [settled]
      );
    }
    return true;
  });
  res.json({ received: true, duplicate: !applied });
}));

module.exports = router;
