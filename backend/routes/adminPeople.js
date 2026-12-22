// Super admin only: who is a manufacturer or a retailer. Mounted under /api/admin,
// whose router has already checked that the caller is a platform admin.
const express = require('express');
const { pool } = require('../db/pool');
const { withTransaction } = require('../db/tx');
const { asyncHandler } = require('../middleware/asyncHandler');
const { audit } = require('../services/audit');
const { toE164 } = require('../utils/sms');
const { text } = require('../utils/validate');
const { HttpError, isUuid } = require('../utils/httpError');

const router = express.Router();
const KINDS = ['charging', 'swapping', 'service'];

function phoneOf(value) {
  if (typeof value !== 'string' || !/^\+?[\d\s-]{10,18}$/.test(value.trim())) {
    throw new HttpError(400, 'Enter a phone number, such as +919876543210');
  }
  return toE164(value);
}

/// The account for this number, created if they have never signed in.
/// A name the person already has is never overwritten.
async function userFor(client, phone, name) {
  await client.query('INSERT INTO users (phone, name) VALUES ($1, $2) ON CONFLICT (phone) DO NOTHING', [phone, name]);
  return (await client.query('SELECT id, name FROM users WHERE phone = $1', [phone])).rows[0];
}

router.get('/manufacturers', asyncHandler(async (req, res) => {
  const { rows } = await pool.query(
    'SELECT u.id, u.name, u.phone FROM manufacturers m JOIN users u ON u.id = m.user_id ORDER BY m.created_at'
  );
  res.json({ manufacturers: rows });
}));

router.post('/manufacturers', asyncHandler(async (req, res) => {
  const phone = phoneOf(req.body.phone);
  const name = text(req.body.name, 'name', { max: 60 });
  await withTransaction(pool, async (client) => {
    const user = await userFor(client, phone, name);
    const added = await client.query(
      'INSERT INTO manufacturers (user_id) VALUES ($1) ON CONFLICT DO NOTHING RETURNING user_id', [user.id]
    );
    if (added.rows.length === 0) throw new HttpError(409, 'That number is already a manufacturer');
    await audit(client, { actor: req.user.id, action: 'manufacturer.add', entity: 'user', entityId: user.id });
  });
  res.status(201).json({ added: true });
}));

router.delete('/manufacturers/:userId', asyncHandler(async (req, res) => {
  await withTransaction(pool, async (client) => {
    const result = isUuid(req.params.userId)
      ? await client.query('DELETE FROM manufacturers WHERE user_id = $1', [req.params.userId])
      : { rowCount: 0 };
    if (result.rowCount === 0) throw new HttpError(404, 'Not found');
    await audit(client, { actor: req.user.id, action: 'manufacturer.remove', entity: 'user', entityId: req.params.userId });
  });
  res.json({ removed: true });
}));

router.get('/retailers', asyncHandler(async (req, res) => {
  const { rows } = await pool.query(
    `SELECT o.id, o.display_name AS "businessName", o.status, u.name, m.invited_phone AS phone
       FROM retailer_orgs o
       JOIN org_members m ON m.org_id = o.id AND m.role = 'retailer' AND m.status <> 'removed'
       LEFT JOIN users u ON u.id = m.user_id
      ORDER BY o.created_at`
  );
  res.json({ retailers: rows });
}));

// An admin adding a retailer is the approval, so it starts as verified.
router.post('/retailers', asyncHandler(async (req, res) => {
  const phone = phoneOf(req.body.phone);
  const name = text(req.body.name, 'name', { max: 60 });
  const businessName = text(req.body.businessName, 'businessName', { max: 120 });
  const address = text(req.body.address, 'address', { max: 300 });
  const kinds = req.body.outletKinds;
  if (!Array.isArray(kinds) || kinds.length === 0 || kinds.some((k) => !KINDS.includes(k))) {
    throw new HttpError(400, `outletKinds must list one or more of: ${KINDS.join(', ')}`);
  }
  const id = await withTransaction(pool, async (client) => {
    await client.query('SELECT pg_advisory_xact_lock(hashtext($1))', [`apply:${phone}`]);
    const user = await userFor(client, phone, name);
    const existing = await client.query(
      `SELECT 1 FROM org_members m JOIN retailer_orgs o ON o.id = m.org_id
        WHERE m.user_id = $1 AND m.role = 'retailer' AND m.status = 'active' AND lower(o.display_name) = lower($2)`,
      [user.id, businessName]
    );
    if (existing.rows.length > 0) throw new HttpError(409, 'That number already owns a business with this name');
    const org = (await client.query(
      `INSERT INTO retailer_orgs (legal_name, display_name, address, outlet_kinds, status, verified_by, verified_at)
       VALUES ($1, $1, $2, $3, 'verified', $4, now()) RETURNING id`,
      [businessName, address, [...new Set(kinds)], req.user.id]
    )).rows[0];
    await client.query(
      `INSERT INTO org_members (org_id, user_id, invited_phone, role, status, invited_by, joined_at)
       VALUES ($1, $2, $3, 'retailer', 'active', $4, now())`,
      [org.id, user.id, phone, req.user.id]
    );
    await audit(client, { actor: req.user.id, orgId: org.id, action: 'org.create', entity: 'org', entityId: org.id });
    return org.id;
  });
  res.status(201).json({ id });
}));

// Retailers are never deleted: their money and history must stay on record.
for (const [path, from, to] of [['suspend', 'verified', 'suspended'], ['restore', 'suspended', 'verified']]) {
  router.post(`/retailers/:id/${path}`, asyncHandler(async (req, res) => {
    await withTransaction(pool, async (client) => {
      const result = isUuid(req.params.id)
        ? await client.query(
            'UPDATE retailer_orgs SET status = $2, status_reason = $3 WHERE id = $1 AND status = $4',
            [req.params.id, to, to === 'suspended' ? 'Suspended by EcoCharge' : null, from]
          )
        : { rowCount: 0 };
      if (result.rowCount === 0) throw new HttpError(409, `Only a ${from} business can be changed this way`);
      await audit(client, { actor: req.user.id, orgId: req.params.id, action: `org.${path}`, entity: 'org', entityId: req.params.id });
    });
    res.json({ status: to });
  }));
}

module.exports = router;
