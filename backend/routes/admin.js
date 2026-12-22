// EcoCharge staff: approve retailers and their outlets.
const express = require('express');
const { pool } = require('../db/pool');
const { withTransaction } = require('../db/tx');
const { requireAuth } = require('../middleware/auth');
const { asyncHandler } = require('../middleware/asyncHandler');
const { authorizeAdmin } = require('../auth/permissions');
const { audit } = require('../services/audit');
const { notifyOutletTeam } = require('../services/notify');
const { formatOrg } = require('./partner/orgs');
const { formatOutlet, KINDS } = require('./partner/outlets');
const { formatPack } = require('./partner/operations');
const inventory = require('../services/inventory');
const { retryPayout, sendPayout } = require('../services/payouts');
const { text } = require('../utils/validate');
const { HttpError, isUuid } = require('../utils/httpError');

const router = express.Router();
router.use(requireAuth, authorizeAdmin);
router.use(require('./adminPeople'));

// GET /api/admin/applications
router.get('/applications', asyncHandler(async (req, res) => {
  const { rows } = await pool.query(
    `SELECT o.*, u.phone AS owner_phone FROM retailer_orgs o
       JOIN org_members m ON m.org_id = o.id AND m.role = 'retailer' AND m.status = 'active'
       JOIN users u ON u.id = m.user_id
      WHERE o.status = 'applied' ORDER BY o.created_at`
  );
  res.json({ applications: rows.map((r) => ({ ...formatOrg(r), ownerPhone: r.owner_phone })) });
}));

async function decide(req, res, { status, action, reason }) {
  if (!isUuid(req.params.id)) throw new HttpError(404, 'Not found');
  const org = await withTransaction(pool, async (client) => {
    const { rows } = await client.query(
      `UPDATE retailer_orgs SET status = $2, status_reason = $3,
              verified_by = $4, verified_at = now()
        WHERE id = $1 AND status = 'applied' RETURNING *`,
      [req.params.id, status, reason, req.user.id]
    );
    if (rows.length === 0) throw new HttpError(409, 'There is no pending application with that id');
    await audit(client, {
      actor: req.user.id, orgId: req.params.id, action, entity: 'org', entityId: req.params.id,
      before: { status: 'applied' }, after: { status, reason },
    });
    await notifyOutletTeam(client, { orgId: req.params.id }, {
      kind: 'application',
      title: status === 'verified' ? 'Application approved' : 'Application rejected',
      body: status === 'verified'
        ? `${rows[0].display_name} is approved. You can now add your outlets.`
        : `${rows[0].display_name} was not approved: ${reason}`,
    });
    return rows[0];
  });
  res.json({ org: formatOrg(org) });
}

// POST /api/admin/applications/:id/approve
router.post('/applications/:id/approve', asyncHandler((req, res) =>
  decide(req, res, { status: 'verified', action: 'application.approve', reason: null })));

// POST /api/admin/applications/:id/reject { reason }
router.post('/applications/:id/reject', asyncHandler((req, res) =>
  decide(req, res, { status: 'suspended', action: 'application.reject', reason: text(req.body.reason, 'reason') })));

// GET /api/admin/outlets — waiting for review
router.get('/outlets', asyncHandler(async (req, res) => {
  const outlets = [];
  for (const kind of Object.values(KINDS)) {
    const { rows } = await pool.query(
      `SELECT t.*, o.display_name FROM ${kind.table} t JOIN retailer_orgs o ON o.id = t.org_id
        WHERE t.status = 'pending_review' ORDER BY t.created_at`
    );
    outlets.push(...rows.map((r) => ({ ...formatOutlet(r), kind: kind.entity, orgName: r.display_name })));
  }
  res.json({ outlets });
}));

async function reviewOutlet(req, res, { status, reason }) {
  if (!isUuid(req.params.id)) throw new HttpError(404, 'Not found');
  const outlet = await withTransaction(pool, async (client) => {
    for (const kind of Object.values(KINDS)) {
      const { rows } = await client.query(
        `UPDATE ${kind.table} SET status = $2 WHERE id = $1 AND status = 'pending_review' RETURNING *`,
        [req.params.id, status]
      );
      if (rows.length === 0) continue;
      const orgId = rows[0].org_id;
      if (status === 'live') {
        await client.query("UPDATE retailer_orgs SET status = 'active' WHERE id = $1 AND status = 'verified'", [orgId]);
      }
      await audit(client, {
        actor: req.user.id, orgId, action: status === 'live' ? 'outlet.approve' : 'outlet.reject',
        entity: kind.entity, entityId: req.params.id, after: { status, reason },
      });
      await notifyOutletTeam(client, { orgId, [kind.entity === 'station' ? 'stationId' : 'swapPointId']: req.params.id }, {
        kind: 'application',
        title: status === 'live' ? 'Outlet approved' : 'Outlet needs changes',
        body: status === 'live' ? `${rows[0].name} is now visible to riders.` : `${rows[0].name}: ${reason}`,
      });
      return { ...formatOutlet(rows[0]), kind: kind.entity };
    }
    throw new HttpError(409, 'There is no outlet with that id waiting for review');
  });
  res.json({ outlet });
}

// POST /api/admin/outlets/:id/approve
router.post('/outlets/:id/approve', asyncHandler((req, res) => reviewOutlet(req, res, { status: 'live', reason: null })));

// POST /api/admin/outlets/:id/reject { reason } — back to draft
router.post('/outlets/:id/reject', asyncHandler((req, res) =>
  reviewOutlet(req, res, { status: 'draft', reason: text(req.body.reason, 'reason') })));

// GET /api/admin/packs?serial=
router.get('/packs', asyncHandler(async (req, res) => {
  const { rows } = await pool.query(
    'SELECT * FROM packs WHERE ($1::text IS NULL AND flagged_stolen) OR serial = $1 ORDER BY serial LIMIT 200',
    [req.query.serial || null]
  );
  res.json({ packs: rows.map(formatPack) });
}));

// POST /api/admin/packs/:id/flag-stolen — permanent.
router.post('/packs/:id/flag-stolen', asyncHandler(async (req, res) => {
  if (!isUuid(req.params.id)) throw new HttpError(404, 'Not found');
  const pack = await withTransaction(pool, async (client) => {
    const flagged = await inventory.flagStolen(client, req.params.id, req.user.id);
    const point = (await client.query('SELECT org_id, name FROM swap_points WHERE id = $1', [flagged.swap_point_id])).rows[0];
    await audit(client, {
      actor: req.user.id, orgId: point.org_id, action: 'pack.flag_stolen', entity: 'pack', entityId: flagged.id,
      after: formatPack(flagged),
    });
    if (point.org_id) {
      await notifyOutletTeam(client, { orgId: point.org_id, swapPointId: flagged.swap_point_id }, {
        kind: 'stolen', title: 'Stolen pack', body: `Pack ${flagged.serial} is flagged stolen. Do not hand it out.`,
      });
    }
    return flagged;
  });
  res.json({ pack: formatPack(pack) });
}));

// POST /api/admin/orgs/:id/payouts-hold { hold }
router.post('/orgs/:id/payouts-hold', asyncHandler(async (req, res) => {
  if (!isUuid(req.params.id)) throw new HttpError(404, 'Not found');
  const hold = req.body.hold === true;
  const { rows } = await pool.query(
    'UPDATE retailer_orgs SET payouts_on_hold = $2 WHERE id = $1 RETURNING id',
    [req.params.id, hold]
  );
  if (rows.length === 0) throw new HttpError(404, 'Not found');
  await audit(pool, {
    actor: req.user.id, orgId: req.params.id, action: 'org.payouts_hold', entity: 'org', entityId: req.params.id,
    after: { hold },
  });
  res.json({ payoutsOnHold: hold });
}));

// GET /api/admin/payouts — the ones that failed
router.get('/payouts', asyncHandler(async (req, res) => {
  const { rows } = await pool.query(
    `SELECT p.id, p.net, p.attempts, p.last_error, p.period_end, o.display_name
       FROM payouts p JOIN retailer_orgs o ON o.id = p.org_id WHERE p.status = 'failed' ORDER BY p.updated_at DESC`
  );
  res.json({
    payouts: rows.map((r) => ({
      id: r.id, orgName: r.display_name, net: Number(r.net), attempts: r.attempts, error: r.last_error, periodEnd: r.period_end,
    })),
  });
}));

// POST /api/admin/payouts/:id/retry
router.post('/payouts/:id/retry', asyncHandler(async (req, res) => {
  if (!isUuid(req.params.id)) throw new HttpError(404, 'Not found');
  const payout = await retryPayout(pool, req.params.id);
  if (!payout) throw new HttpError(409, 'Only a failed payout with a payout account can be retried');
  await audit(pool, {
    actor: req.user.id, orgId: payout.org_id, action: 'payout.retry', entity: 'payout', entityId: payout.id,
  });
  await sendPayout(pool, payout);
  const { rows } = await pool.query('SELECT status, last_error FROM payouts WHERE id = $1', [payout.id]);
  res.json({ status: rows[0].status, error: rows[0].last_error });
}));

module.exports = router;
