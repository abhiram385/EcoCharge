const express = require('express');
const { pool } = require('../../db/pool');
const { withTransaction } = require('../../db/tx');
const { asyncHandler } = require('../../middleware/asyncHandler');
const { authorize, on, actionsFor, isPlatformAdmin, assignedOutlets } = require('../../auth/permissions');
const { audit } = require('../../services/audit');
const { notify } = require('../../services/notify');
const { sendSms, toE164 } = require('../../utils/sms');
const { text, number } = require('../../utils/validate');
const { HttpError, isUuid } = require('../../utils/httpError');

const router = express.Router();

const OUTLET_KINDS = ['charging', 'swap', 'service_desk'];
const GSTIN = /^\d{2}[A-Z]{5}\d{4}[A-Z][A-Z\d]Z[A-Z\d]$/;

function gstNumber(value) {
  if (!value) return null;
  const gst = String(value).toUpperCase().trim();
  if (!GSTIN.test(gst)) throw new HttpError(400, 'That GST number is not in the 15-character format');
  return gst;
}

function outletKinds(value) {
  if (!Array.isArray(value) || value.length === 0 || value.some((k) => !OUTLET_KINDS.includes(k))) {
    throw new HttpError(400, `outletKinds must list one or more of: ${OUTLET_KINDS.join(', ')}`);
  }
  return [...new Set(value)];
}

function formatOrg(row, { financials = false } = {}) {
  return {
    id: row.id,
    legalName: row.legal_name,
    displayName: row.display_name,
    gstNumber: row.gst_number,
    address: row.address,
    outletKinds: row.outlet_kinds,
    status: row.status,
    statusReason: row.status_reason,
    managerRefundCapTxn: Number(row.manager_refund_cap_txn),
    managerRefundCapDay: Number(row.manager_refund_cap_day),
    noShowFee: Number(row.no_show_fee),
    bookingHoldAmount: row.booking_hold_amount === null ? null : Number(row.booking_hold_amount),
    ...(financials
      ? {
          commissionBps: row.commission_bps,
          razorpayLinkedAccountId: row.razorpay_linked_account_id,
          payoutsOnHold: row.payouts_on_hold,
        }
      : {}),
  };
}

// POST /api/partner/apply { legalName, displayName, gstNumber?, address, outletKinds }
router.post('/apply', authorize('org.apply'), asyncHandler(async (req, res) => {
  const values = [
    text(req.body.legalName, 'legalName'),
    text(req.body.displayName, 'displayName', { max: 120 }),
    gstNumber(req.body.gstNumber),
    text(req.body.address, 'address', { max: 300 }),
    outletKinds(req.body.outletKinds),
  ];
  const org = await withTransaction(pool, async (client) => {
    // One application at a time per person.
    await client.query('SELECT pg_advisory_xact_lock(hashtext($1))', [`apply:${req.user.id}`]);
    const pending = await client.query(
      `SELECT 1 FROM org_members m JOIN retailer_orgs o ON o.id = m.org_id
        WHERE m.user_id = $1 AND m.role = 'retailer' AND m.status = 'active' AND o.status = 'applied'`,
      [req.user.id]
    );
    if (pending.rows.length > 0) throw new HttpError(409, 'You already have an application waiting for review');

    const created = (await client.query(
      `INSERT INTO retailer_orgs (legal_name, display_name, gst_number, address, outlet_kinds)
       VALUES ($1, $2, $3, $4, $5) RETURNING *`,
      values
    )).rows[0];
    const phone = (await client.query('SELECT phone FROM users WHERE id = $1', [req.user.id])).rows[0].phone;
    await client.query(
      `INSERT INTO org_members (org_id, user_id, invited_phone, role, status, joined_at)
       VALUES ($1, $2, $3, 'retailer', 'active', now())`,
      [created.id, req.user.id, toE164(phone)]
    );
    await audit(client, {
      actor: req.user.id, orgId: created.id, action: 'org.apply', entity: 'org', entityId: created.id,
      after: formatOrg(created),
    });
    return created;
  });
  res.status(201).json({ org: formatOrg(org) });
}));

// GET /api/partner/me — memberships, pending invites, and whether this is staff.
router.get('/me', asyncHandler(async (req, res) => {
  const user = (await pool.query('SELECT phone FROM users WHERE id = $1', [req.user.id])).rows[0];
  const { rows } = await pool.query(
    `SELECT m.id, m.org_id, m.role, m.status, o.display_name, o.status AS org_status, o.status_reason
       FROM org_members m JOIN retailer_orgs o ON o.id = m.org_id
      WHERE (m.user_id = $1 AND m.status = 'active') OR (m.invited_phone = $2 AND m.status = 'invited')
      ORDER BY o.display_name`,
    [req.user.id, toE164(user.phone)]
  );
  const memberships = [];
  for (const row of rows) {
    memberships.push({
      id: row.id,
      orgId: row.org_id,
      orgName: row.display_name,
      orgStatus: row.org_status,
      orgStatusReason: row.status_reason,
      role: row.role,
      status: row.status,
      // For hiding buttons in the app; the server checks again on every call.
      can: row.status === 'active' ? actionsFor(row.role) : [],
      outlets: row.status === 'active' ? await assignedOutlets(pool, row.id) : null,
    });
  }
  res.json({
    memberships,
    isAdmin: await isPlatformAdmin(pool, req.user.id),
    isManufacturer: (await pool.query('SELECT 1 FROM manufacturers WHERE user_id = $1', [req.user.id])).rows.length > 0,
  });
}));

// GET /api/partner/orgs/:orgId
router.get('/orgs/:orgId', authorize('org.read', on('org', 'orgId')), asyncHandler(async (req, res) => {
  const { rows } = await pool.query('SELECT * FROM retailer_orgs WHERE id = $1', [req.access.orgId]);
  res.json({ org: formatOrg(rows[0], { financials: req.access.can('org.viewFinancials') }) });
}));

// PATCH /api/partner/orgs/:orgId
router.patch('/orgs/:orgId', authorize('org.update', on('org', 'orgId')), asyncHandler(async (req, res) => {
  const b = req.body;
  const changes = {};
  if (b.legalName !== undefined) changes.legal_name = text(b.legalName, 'legalName');
  if (b.displayName !== undefined) changes.display_name = text(b.displayName, 'displayName', { max: 120 });
  if (b.gstNumber !== undefined) changes.gst_number = gstNumber(b.gstNumber);
  if (b.address !== undefined) changes.address = text(b.address, 'address', { max: 300 });
  if (b.outletKinds !== undefined) changes.outlet_kinds = outletKinds(b.outletKinds);
  if (b.managerRefundCapTxn !== undefined) {
    changes.manager_refund_cap_txn = number(b.managerRefundCapTxn, 'managerRefundCapTxn', { max: 100000 });
  }
  if (b.managerRefundCapDay !== undefined) {
    changes.manager_refund_cap_day = number(b.managerRefundCapDay, 'managerRefundCapDay', { max: 1000000 });
  }
  if (b.noShowFee !== undefined) changes.no_show_fee = number(b.noShowFee, 'noShowFee', { max: 500 });
  if (b.bookingHoldAmount !== undefined) {
    changes.booking_hold_amount = number(b.bookingHoldAmount, 'bookingHoldAmount', { max: 2000, required: false });
  }
  const columns = Object.keys(changes); // fixed names from above, safe to splice in
  if (columns.length === 0) throw new HttpError(400, 'Nothing to change');

  const org = await withTransaction(pool, async (client) => {
    const before = (await client.query('SELECT * FROM retailer_orgs WHERE id = $1 FOR UPDATE', [req.access.orgId])).rows[0];
    const after = (await client.query(
      `UPDATE retailer_orgs SET ${columns.map((c, i) => `${c} = $${i + 2}`).join(', ')} WHERE id = $1 RETURNING *`,
      [req.access.orgId, ...columns.map((c) => changes[c])]
    )).rows[0];
    await audit(client, {
      actor: req.user.id, orgId: after.id, action: 'org.update', entity: 'org', entityId: after.id,
      before: formatOrg(before), after: formatOrg(after),
    });
    return after;
  });
  res.json({ org: formatOrg(org, { financials: true }) });
}));

// ---------- Team ----------

/// The outlet ids a manager is to run, each checked to belong to this org.
async function orgOutlets(client, orgId, body) {
  const list = (value) => (Array.isArray(value) ? [...new Set(value)] : []);
  const stationIds = list(body.stationIds);
  const swapPointIds = list(body.swapPointIds);
  for (const [table, ids] of [['stations', stationIds], ['swap_points', swapPointIds]]) {
    if (ids.length === 0) continue;
    if (!ids.every(isUuid)) throw new HttpError(404, 'Outlet not found');
    const { rows } = await client.query(`SELECT id FROM ${table} WHERE org_id = $1 AND id = ANY($2)`, [orgId, ids]);
    if (rows.length !== ids.length) throw new HttpError(404, 'Outlet not found');
  }
  return { stationIds, swapPointIds };
}

async function assign(client, memberId, { stationIds, swapPointIds }) {
  await client.query('DELETE FROM member_outlets WHERE member_id = $1', [memberId]);
  for (const id of stationIds) {
    await client.query('INSERT INTO member_outlets (member_id, station_id) VALUES ($1, $2)', [memberId, id]);
  }
  for (const id of swapPointIds) {
    await client.query('INSERT INTO member_outlets (member_id, swap_point_id) VALUES ($1, $2)', [memberId, id]);
  }
}

// GET /api/partner/orgs/:orgId/members
router.get('/orgs/:orgId/members', authorize('team.read', on('org', 'orgId')), asyncHandler(async (req, res) => {
  const { rows } = await pool.query(
    `SELECT m.*, u.name FROM org_members m LEFT JOIN users u ON u.id = m.user_id
      WHERE m.org_id = $1 AND m.status <> 'removed' ORDER BY m.created_at`,
    [req.access.orgId]
  );
  const members = [];
  for (const row of rows) {
    members.push({
      id: row.id,
      name: row.name,
      phone: row.invited_phone,
      role: row.role,
      status: row.status,
      joinedAt: row.joined_at,
      outlets: await assignedOutlets(pool, row.id),
    });
  }
  res.json({ members });
}));

// POST /api/partner/orgs/:orgId/members { phone, stationIds?, swapPointIds? } — invite a manager
router.post('/orgs/:orgId/members', authorize('team.manage', on('org', 'orgId')), asyncHandler(async (req, res) => {
  const raw = String(req.body.phone || '').replace(/[\s-]/g, '');
  if (!/^\+?[1-9]\d{7,14}$/.test(raw)) throw new HttpError(400, 'Enter a valid phone number');
  const phone = toE164(raw);

  let member;
  try {
    member = await withTransaction(pool, async (client) => {
      const outlets = await orgOutlets(client, req.access.orgId, req.body);
      const created = (await client.query(
        `INSERT INTO org_members (org_id, invited_phone, role, invited_by)
         VALUES ($1, $2, 'retail_manager', $3) RETURNING *`,
        [req.access.orgId, phone, req.user.id]
      )).rows[0];
      await assign(client, created.id, outlets);
      await audit(client, {
        actor: req.user.id, orgId: req.access.orgId, action: 'member.invite', entity: 'member',
        entityId: created.id, after: { phone, ...outlets },
      });
      return created;
    });
  } catch (err) {
    if (err.code === '23505') throw new HttpError(409, 'That number is already on the team or invited');
    throw err;
  }

  const org = (await pool.query('SELECT display_name FROM retailer_orgs WHERE id = $1', [req.access.orgId])).rows[0];
  sendSms(phone, `${org.display_name} has invited you to manage their EcoCharge outlets. Sign in to the app with this number to accept.`)
    .catch((err) => console.error('[invite] SMS failed:', err.message));
  res.status(201).json({ member: { id: member.id, phone, role: member.role, status: member.status } });
}));

/// Only managers can be reassigned or removed; the owner stays.
async function lockManager(client, id) {
  const { rows } = await client.query(
    "SELECT * FROM org_members WHERE id = $1 AND status <> 'removed' FOR UPDATE",
    [id]
  );
  if (rows.length === 0) throw new HttpError(404, 'Not found');
  if (rows[0].invited_by === null) throw new HttpError(409, "The owner's access can't be changed here");
  return rows[0];
}

// PATCH /api/partner/members/:id { stationIds, swapPointIds }
router.patch('/members/:id', authorize('team.manage', on('member')), asyncHandler(async (req, res) => {
  const outlets = await withTransaction(pool, async (client) => {
    const member = await lockManager(client, req.params.id);
    const next = await orgOutlets(client, member.org_id, req.body);
    const before = await assignedOutlets(client, member.id);
    await assign(client, member.id, next);
    await audit(client, {
      actor: req.user.id, orgId: member.org_id, action: 'member.assign', entity: 'member',
      entityId: member.id, before, after: next,
    });
    return next;
  });
  res.json({ outlets });
}));

// DELETE /api/partner/members/:id — their next request is refused.
router.delete('/members/:id', authorize('team.manage', on('member')), asyncHandler(async (req, res) => {
  await withTransaction(pool, async (client) => {
    const member = await lockManager(client, req.params.id);
    await client.query("UPDATE org_members SET status = 'removed', removed_at = now() WHERE id = $1", [member.id]);
    await client.query('DELETE FROM member_outlets WHERE member_id = $1', [member.id]);
    await audit(client, {
      actor: req.user.id, orgId: member.org_id, action: 'member.remove', entity: 'member',
      entityId: member.id, before: { phone: member.invited_phone, status: member.status },
    });
  });
  res.json({ removed: true });
}));

// POST /api/partner/invites/:id/accept — only the invited phone can.
router.post('/invites/:id/accept', asyncHandler(async (req, res) => {
  const user = (await pool.query('SELECT phone, name FROM users WHERE id = $1', [req.user.id])).rows[0];
  const member = await withTransaction(pool, async (client) => {
    const found = isUuid(req.params.id)
      ? await client.query(
          "SELECT * FROM org_members WHERE id = $1 AND invited_phone = $2 AND status = 'invited' FOR UPDATE",
          [req.params.id, toE164(user.phone)]
        )
      : { rows: [] };
    if (found.rows.length === 0) throw new HttpError(404, 'Not found');
    const taken = await client.query(
      "SELECT 1 FROM org_members WHERE org_id = $1 AND user_id = $2 AND status = 'active'",
      [found.rows[0].org_id, req.user.id]
    );
    if (taken.rows.length > 0) throw new HttpError(409, 'You are already on this team');

    const updated = (await client.query(
      "UPDATE org_members SET status = 'active', user_id = $2, joined_at = now() WHERE id = $1 RETURNING *",
      [req.params.id, req.user.id]
    )).rows[0];
    await audit(client, {
      actor: req.user.id, orgId: updated.org_id, action: 'member.accept', entity: 'member', entityId: updated.id,
    });
    if (updated.invited_by) {
      await notify(client, updated.invited_by, {
        kind: 'team', audience: 'retailer', title: 'Invite accepted', body: `${user.name || 'Your manager'} has joined your team.`,
      });
    }
    return updated;
  });
  res.json({ membership: { id: member.id, orgId: member.org_id, role: member.role, status: member.status } });
}));

module.exports = { router, formatOrg };
