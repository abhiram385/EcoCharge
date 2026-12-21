// The owner's money: payout account, earnings, payouts, statements, invoices,
// refunds (managers too, within limits) and the audit log.
const express = require('express');
const { pool } = require('../../db/pool');
const { asyncHandler } = require('../../middleware/asyncHandler');
const { authorize, on } = require('../../auth/permissions');
const { audit } = require('../../services/audit');
const { createRefund } = require('../../services/refunds');
const { earnings, statement, invoice, monthBounds, currentMonth } = require('../../services/statements');
const { deliver } = require('../../services/exports');
const { createLinkedAccount, RazorpayError } = require('../../services/razorpayRoute');
const { toPaise } = require('../../ledger/ledger');
const { text, number, date } = require('../../utils/validate');
const { HttpError } = require('../../utils/httpError');

const router = express.Router();

const BANK_FIELD = /account_?number|ifsc|iban|bank|upi|vpa/i;
const DETAILS = ['email', 'phone', 'businessType', 'category', 'subcategory', 'street', 'city', 'state', 'postalCode'];

// POST /api/partner/orgs/:orgId/payout-account
// { razorpayLinkedAccountId } to attach one, or the business details to open one.
// Bank details are given to Razorpay directly and never come here.
router.post('/orgs/:orgId/payout-account', authorize('org.payoutAccount', on('org', 'orgId')), asyncHandler(async (req, res) => {
  if (Object.keys(req.body).some((key) => BANK_FIELD.test(key))) {
    throw new HttpError(400, 'Never send bank details here. Razorpay collects and holds them.');
  }
  let accountId = req.body.razorpayLinkedAccountId;
  if (accountId !== undefined) {
    if (typeof accountId !== 'string' || !/^acc_\w{1,30}$/.test(accountId)) {
      throw new HttpError(400, 'A Razorpay linked account id starts with acc_');
    }
  } else {
    const details = Object.fromEntries(DETAILS.map((name) => [name, text(req.body[name], name)]));
    const org = (await pool.query('SELECT * FROM retailer_orgs WHERE id = $1', [req.access.orgId])).rows[0];
    if (org.razorpay_linked_account_id) throw new HttpError(409, 'There is already a payout account');
    try {
      accountId = await createLinkedAccount({ ...details, legalName: org.legal_name });
    } catch (err) {
      if (err instanceof RazorpayError) throw new HttpError(err.definite ? 400 : 502, err.message);
      throw err;
    }
  }
  const before = (await pool.query(
    'SELECT razorpay_linked_account_id AS id FROM retailer_orgs WHERE id = $1',
    [req.access.orgId]
  )).rows[0];
  await pool.query('UPDATE retailer_orgs SET razorpay_linked_account_id = $2 WHERE id = $1', [req.access.orgId, accountId]);
  await audit(pool, {
    actor: req.user.id, orgId: req.access.orgId, action: 'org.payout_account', entity: 'org', entityId: req.access.orgId,
    before: { razorpayLinkedAccountId: before.id }, after: { razorpayLinkedAccountId: accountId },
  });
  res.json({ razorpayLinkedAccountId: accountId });
}));

// GET /api/partner/orgs/:orgId/earnings?from=&to= — this month if not given.
router.get('/orgs/:orgId/earnings', authorize('earnings.read', on('org', 'orgId')), asyncHandler(async (req, res) => {
  const month = monthBounds(currentMonth());
  const from = date(req.query.from, 'from', { required: false }) || month.from;
  const to = date(req.query.to, 'to', { required: false }) || month.to;
  res.json(await earnings(pool, req.access.orgId, { from, to }));
}));

// GET /api/partner/orgs/:orgId/payouts
router.get('/orgs/:orgId/payouts', authorize('earnings.read', on('org', 'orgId')), asyncHandler(async (req, res) => {
  const { rows } = await pool.query(
    'SELECT * FROM payouts WHERE org_id = $1 ORDER BY period_end DESC LIMIT 100',
    [req.access.orgId]
  );
  res.json({
    payouts: rows.map((p) => ({
      id: p.id,
      periodStart: p.period_start,
      periodEnd: p.period_end,
      gross: Number(p.gross),
      tax: Number(p.tax),
      commission: Number(p.commission),
      refunds: Number(p.refunds),
      recovered: Number(p.recovered),
      net: Number(p.net),
      status: p.status,
      transferId: p.razorpay_transfer_id,
      error: p.status === 'failed' ? p.last_error : null,
    })),
  });
}));

// GET /api/partner/orgs/:orgId/statements/:month?format=csv
router.get('/orgs/:orgId/statements/:month', authorize('statements.read', on('org', 'orgId')), asyncHandler(async (req, res) => {
  const { month } = req.params;
  monthBounds(month); // 400 early for a bad month
  if (req.query.format === 'csv') return deliver(pool, req, res, 'statement', { month });
  res.json(await statement(pool, req.access.orgId, month));
}));

// GET /api/partner/orgs/:orgId/invoices/:month
router.get('/orgs/:orgId/invoices/:month', authorize('statements.read', on('org', 'orgId')), asyncHandler(async (req, res) => {
  res.json({ invoice: await invoice(pool, req.access.orgId, req.params.month) });
}));

// GET /api/partner/orgs/:orgId/audit?before=&format=csv
router.get('/orgs/:orgId/audit', authorize('audit.read', on('org', 'orgId')), asyncHandler(async (req, res) => {
  if (req.query.format === 'csv') return deliver(pool, req, res, 'audit');
  const before = number(req.query.before, 'before', { max: Number.MAX_SAFE_INTEGER, required: false });
  const { rows } = await pool.query(
    `SELECT a.*, u.name FROM audit_log a LEFT JOIN users u ON u.id = a.actor_user_id
      WHERE a.org_id = $1 AND ($2::bigint IS NULL OR a.id < $2) ORDER BY a.id DESC LIMIT 100`,
    [req.access.orgId, before]
  );
  res.json({
    entries: rows.map((r) => ({
      id: Number(r.id), at: r.created_at, person: r.name, action: r.action, entity: r.entity,
      entityId: r.entity_id, before: r.before, after: r.after,
    })),
  });
}));

const formatRefund = (r) => ({
  id: r.id,
  sessionId: r.session_id,
  swapId: r.swap_id,
  amount: Number(r.amount),
  reason: r.reason,
  automatic: r.automatic,
  createdAt: r.created_at,
});

// POST /api/partner/refunds { sessionId | swapId, amount, reason, requestId? }
router.post('/refunds',
  authorize('refund.create', (req) =>
    req.body.swapId ? { type: 'swap', id: req.body.swapId } : { type: 'session', id: req.body.sessionId }),
  asyncHandler(async (req, res) => {
    const { sessionId, swapId } = req.body;
    if (Boolean(sessionId) === Boolean(swapId)) throw new HttpError(400, 'Give either sessionId or swapId');
    const paise = toPaise(number(req.body.amount, 'amount', { min: 0.01, max: 100000 }));
    const refund = await createRefund(pool, {
      type: sessionId ? 'session' : 'swap',
      id: sessionId || swapId,
      paise,
      reason: text(req.body.reason, 'reason'),
      actor: req.user.id,
      access: req.access,
      requestKey: text(req.body.requestId, 'requestId', { max: 64, required: false }),
    });
    res.status(201).json({ refund: formatRefund(refund) });
  }));

// GET /api/partner/refunds?orgId=
router.get('/refunds',
  authorize('refund.list', (req) => ({ type: 'org', id: req.query.orgId })),
  asyncHandler(async (req, res) => {
    const { rows } = await pool.query(
      `SELECT r.*, u.name AS by_name FROM refunds r LEFT JOIN users u ON u.id = r.created_by
        WHERE r.org_id = $1 ORDER BY r.created_at DESC LIMIT 200`,
      [req.access.orgId]
    );
    res.json({ refunds: rows.map((r) => ({ ...formatRefund(r), by: r.by_name })) });
  }));

module.exports = { router };
