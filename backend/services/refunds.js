// Money back to a rider's wallet. It goes to the EcoCharge wallet only, and it
// reverses the original sale's tax, commission and retailer share in proportion.
const { withTransaction } = require('../db/tx');
const { postJournal, toPaise, fromPaise } = require('../ledger/ledger');
const { audit } = require('./audit');
const { notify } = require('./notify');
const { HttpError } = require('../utils/httpError');

const TARGETS = {
  session: { table: 'charging_sessions', column: 'session_id', reference: 'session' },
  swap: { table: 'swap_transactions', column: 'swap_id', reference: 'swap' },
};

const failedSessionMaxKwh = () => Number(process.env.FAILED_SESSION_MAX_KWH || 0.5);

/// The original sale, split into its parts, in paise.
async function saleParts(client, type, id) {
  const { rows } = await client.query(
    `SELECT a.kind, e.debit, e.credit, j.station_id, j.swap_point_id
       FROM ledger_journals j
       JOIN ledger_entries e ON e.journal_id = j.id
       JOIN ledger_accounts a ON a.id = e.account_id
      WHERE j.idempotency_key = $1`,
    [`${type}:${id}`]
  );
  const part = (kind, side) => toPaise(rows.find((r) => r.kind === kind)?.[side] || 0);
  return {
    gross: part('rider_wallet', 'debit'),
    tax: part('tax_payable', 'credit'),
    commission: part('platform_revenue', 'credit'),
    stationId: rows[0]?.station_id || null,
    swapPointId: rows[0]?.swap_point_id || null,
  };
}

async function refundedSoFar(client, type, id) {
  const { rows } = await client.query(
    `SELECT COALESCE(SUM(amount), 0) AS total FROM refunds WHERE ${TARGETS[type].column} = $1`,
    [id]
  );
  return toPaise(rows[0].total);
}

/// Writes the refund row, its journal and the rider's history line.
/// With recoverLater, EcoCharge gives the money now and takes the retailer's
/// share out of their next payout.
async function post(client, { type, id, userId, orgId, paise, sale, before, reason, actor, requestKey, recoverLater }) {
  // Shares of the running total, so partial refunds add up to the exact sale.
  const share = (part) => Math.round((part * (before + paise)) / sale.gross) - Math.round((part * before) / sale.gross);
  const tax = share(sale.tax);
  const commission = share(sale.commission);

  const refund = (await client.query(
    `INSERT INTO refunds (org_id, user_id, ${TARGETS[type].column}, amount, reason, created_by, automatic, request_key)
     VALUES ($1, $2, $3, $4, $5, $6, $7, $8) RETURNING *`,
    [orgId, userId, id, fromPaise(paise), reason, actor, recoverLater, requestKey]
  )).rows[0];

  await postJournal(client, {
    kind: recoverLater ? 'auto_refund' : 'refund',
    key: `refund:${refund.id}`,
    referenceType: 'refund',
    referenceId: refund.id,
    orgId,
    stationId: sale.stationId,
    swapPointId: sale.swapPointId,
    entries: [
      { account: 'tax_payable', debit: tax },
      { account: 'platform_revenue', debit: commission },
      { account: recoverLater ? 'refunds' : 'retailer_payable', owner: orgId, debit: paise - tax - commission },
      { account: 'rider_wallet', owner: userId, credit: paise },
    ],
  });
  await client.query(
    `INSERT INTO wallet_transactions (user_id, type, amount, reference, session_id) VALUES ($1, 'refund', $2, $3, $4)`,
    [userId, fromPaise(paise), reason.slice(0, 100), type === 'session' ? id : null]
  );
  await notify(client, userId, {
    kind: 'refund', title: 'Refund received', body: `₹${fromPaise(paise)} has been added back to your wallet.`,
  });
  return refund;
}

/// A partner's refund. `access` is what authorize() resolved: a role without
/// refund.unlimited is held to the organisation's per-transaction and daily caps.
function createRefund(pool, { type, id, paise, reason, actor, access, requestKey = null }) {
  return withTransaction(pool, async (client) => {
    const row = (await client.query(`SELECT * FROM ${TARGETS[type].table} WHERE id = $1 FOR UPDATE`, [id])).rows[0];
    // Takes this person's refunds one at a time, so the daily cap holds.
    await client.query('SELECT 1 FROM org_members WHERE id = $1 FOR UPDATE', [access.memberId]);

    if (requestKey) {
      const repeat = await client.query('SELECT * FROM refunds WHERE org_id = $1 AND request_key = $2', [access.orgId, requestKey]);
      if (repeat.rows.length > 0) return repeat.rows[0];
    }
    if (row.status === 'active') throw new HttpError(409, 'Stop the session before refunding it');

    const sale = await saleParts(client, TARGETS[type].reference, id);
    const before = await refundedSoFar(client, type, id);
    if (paise > sale.gross - before) {
      throw new HttpError(409, `Only ₹${fromPaise(sale.gross - before)} of this can still be refunded`);
    }

    if (!access.can('refund.unlimited')) {
      const { rows } = await client.query(
        `SELECT o.manager_refund_cap_txn AS txn, o.manager_refund_cap_day AS day,
                (SELECT COALESCE(SUM(amount), 0) FROM refunds
                  WHERE org_id = o.id AND created_by = $2 AND ${TARGETS[type].column} = $3) AS on_this,
                (SELECT COALESCE(SUM(amount), 0) FROM refunds
                  WHERE org_id = o.id AND created_by = $2
                    AND created_at >= date_trunc('day', now() AT TIME ZONE 'Asia/Kolkata') AT TIME ZONE 'Asia/Kolkata') AS today
           FROM retailer_orgs o WHERE o.id = $1`,
        [access.orgId, actor, id]
      );
      const cap = rows[0];
      if (toPaise(cap.on_this) + paise > toPaise(cap.txn)) {
        throw new HttpError(403, `You can refund up to ₹${Number(cap.txn)} on one transaction. Ask the owner.`,
          { code: 'refund_limit' });
      }
      if (toPaise(cap.today) + paise > toPaise(cap.day)) {
        throw new HttpError(403, `You can refund up to ₹${Number(cap.day)} a day. Ask the owner.`,
          { code: 'refund_limit' });
      }
    }

    const refund = await post(client, {
      type, id, userId: row.user_id, orgId: access.orgId, paise, sale, before, reason, actor, requestKey,
      recoverLater: false,
    });
    await audit(client, {
      actor, orgId: access.orgId, action: 'refund.create', entity: TARGETS[type].reference, entityId: id,
      after: { amount: paise / 100, reason },
    });
    return refund;
  });
}

/// A charger fault that delivered next to nothing is credited back in full,
/// inside the transaction that ends the session.
async function creditFailedSession(client, session) {
  if (!session.org_id || Number(session.energy_kwh) >= failedSessionMaxKwh()) return null;
  const sale = await saleParts(client, 'session', session.id);
  if (sale.gross <= 0) return null;
  return post(client, {
    type: 'session', id: session.id, userId: session.user_id, orgId: session.org_id,
    paise: sale.gross, sale, before: 0, reason: 'Charging failed', actor: null, requestKey: null, recoverLater: true,
  });
}

module.exports = { createRefund, creditFailedSession };
