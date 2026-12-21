// Weekly payouts. A week runs to Monday 00:00 India time. Each ledger journal is
// claimed by at most one payout, and each attempt has its own idempotency key,
// so running this twice, or late, pays once.
const { withTransaction } = require('../db/tx');
const { postJournal, toPaise, fromPaise } = require('../ledger/ledger');
const { orgJournals, totals } = require('./money');
const { createTransfer } = require('./razorpayRoute');
const { notifyOutletTeam } = require('./notify');

const IST = 330 * 60000;
const DAY = 86400000;
const MAX_ATTEMPTS = 5;

/// The most recent Monday 00:00 in India, at or before `now`.
function periodEnd(now = new Date()) {
  const local = new Date(now.getTime() + IST);
  const sinceMonday = (local.getUTCDay() + 6) % 7;
  return new Date(Date.UTC(local.getUTCFullYear(), local.getUTCMonth(), local.getUTCDate() - sinceMonday) - IST);
}

/// Claims everything unpaid before the week's end for one organisation.
function createPayout(pool, orgId, end) {
  return withTransaction(pool, async (client) => {
    const org = (await client.query('SELECT * FROM retailer_orgs WHERE id = $1 FOR UPDATE', [orgId])).rows[0];
    if (org.payouts_on_hold || !org.razorpay_linked_account_id) return null;
    const done = await client.query('SELECT 1 FROM payouts WHERE org_id = $1 AND period_end = $2', [orgId, end]);
    if (done.rows.length > 0) return null;

    const rows = await orgJournals(client, orgId, { to: end, unpaidOnly: true });
    const sum = totals(rows);
    // Nothing owed (or more refunded than earned): it all carries forward.
    if (sum.net <= 0) return null;

    const payout = (await client.query(
      `INSERT INTO payouts
         (org_id, period_start, period_end, gross, tax, commission, refunds, recovered, net, transfer_account)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10) RETURNING *`,
      [orgId, rows[0].created_at, end, fromPaise(sum.gross), fromPaise(sum.tax), fromPaise(sum.commission),
        fromPaise(sum.refunded), fromPaise(sum.recovered), fromPaise(sum.net), org.razorpay_linked_account_id]
    )).rows[0];
    await client.query(
      'INSERT INTO payout_items (journal_id, payout_id) SELECT unnest($1::uuid[]), $2',
      [rows.map((r) => r.id), payout.id]
    );
    return payout;
  });
}

const amounts = (payout) => ({ net: toPaise(payout.net), recovered: toPaise(payout.recovered) });

/// Records that the money has left. Safe to call again for the same attempt.
async function markTransferred(client, payoutId, key, transferId) {
  const { rows } = await client.query(
    `UPDATE payouts SET status = 'transferred', razorpay_transfer_id = $3, last_error = NULL, updated_at = now()
      WHERE id = $1 AND transfer_key = $2 AND status = 'pending' RETURNING *`,
    [payoutId, key, transferId]
  );
  if (rows.length === 0) return false;
  const payout = rows[0];
  const { net, recovered } = amounts(payout);
  await postJournal(client, {
    kind: 'payout', key: `payout:${key}`, referenceType: 'payout', referenceId: payout.id, orgId: payout.org_id,
    entries: [
      { account: 'retailer_payable', owner: payout.org_id, debit: net + recovered },
      { account: 'gateway_clearing', credit: net },
      { account: 'refunds', owner: payout.org_id, credit: recovered },
    ],
  });
  await notifyOutletTeam(client, { orgId: payout.org_id }, {
    kind: 'payout', title: 'Payout sent', body: `₹${fromPaise(net)} is on its way to your bank.`,
  });
  return true;
}

/// Records a definite failure, reversing the books if the money had been recorded
/// as sent.
async function markFailed(client, payoutId, key, reason) {
  const { rows } = await client.query(
    'SELECT * FROM payouts WHERE id = $1 AND transfer_key = $2 FOR UPDATE',
    [payoutId, key]
  );
  const payout = rows[0];
  if (!payout || !['pending', 'transferred'].includes(payout.status)) return false;
  if (payout.status === 'transferred') {
    const { net, recovered } = amounts(payout);
    await postJournal(client, {
      kind: 'payout_reversal', key: `payout_reversal:${key}`, referenceType: 'payout', referenceId: payout.id,
      orgId: payout.org_id,
      entries: [
        { account: 'gateway_clearing', debit: net },
        { account: 'refunds', owner: payout.org_id, debit: recovered },
        { account: 'retailer_payable', owner: payout.org_id, credit: net + recovered },
      ],
    });
  }
  await client.query(
    "UPDATE payouts SET status = 'failed', last_error = $2, updated_at = now() WHERE id = $1",
    [payoutId, String(reason).slice(0, 500)]
  );
  return true;
}

/// Puts a failed payout back in the queue with a fresh idempotency key and the
/// organisation's current linked account.
async function retryPayout(db, payoutId) {
  const { rows } = await db.query(
    `UPDATE payouts p SET status = 'pending', transfer_key = uuid_generate_v4(), razorpay_transfer_id = NULL,
            transfer_account = o.razorpay_linked_account_id, updated_at = now()
       FROM retailer_orgs o
      WHERE o.id = p.org_id AND p.id = $1 AND p.status = 'failed' AND o.razorpay_linked_account_id IS NOT NULL
      RETURNING p.*`,
    [payoutId]
  );
  return rows[0] || null;
}

async function sendPayout(pool, payout) {
  let transfer;
  try {
    transfer = await createTransfer({
      account: payout.transfer_account, paise: toPaise(payout.net), key: payout.transfer_key, payoutId: payout.id,
    });
  } catch (err) {
    await pool.query('UPDATE payouts SET attempts = attempts + 1, updated_at = now() WHERE id = $1', [payout.id]);
    if (err.definite) {
      await withTransaction(pool, (client) => markFailed(client, payout.id, payout.transfer_key, err.message));
    } else {
      // Unknown outcome: stays pending, and the next run repeats the same request.
      await pool.query('UPDATE payouts SET last_error = $2 WHERE id = $1', [payout.id, err.message.slice(0, 500)]);
    }
    return false;
  }
  await pool.query('UPDATE payouts SET attempts = attempts + 1 WHERE id = $1', [payout.id]);
  return withTransaction(pool, (client) =>
    transfer.status === 'failed'
      ? markFailed(client, payout.id, payout.transfer_key, transfer.error?.description || 'Transfer failed')
      : markTransferred(client, payout.id, payout.transfer_key, transfer.id));
}

/// The scheduled job: make last week's payouts, retry yesterday's failures and
/// send whatever is pending.
async function runPayouts(pool, now = new Date()) {
  const end = periodEnd(now);
  const due = await pool.query(
    `SELECT DISTINCT j.org_id FROM ledger_journals j
      WHERE j.org_id IS NOT NULL AND j.kind IN ('sale', 'refund', 'auto_refund') AND j.created_at < $1
        AND NOT EXISTS (SELECT 1 FROM payout_items p WHERE p.journal_id = j.id)`,
    [end]
  );
  for (const { org_id: orgId } of due.rows) await createPayout(pool, orgId, end);

  const failed = await pool.query(
    "SELECT id FROM payouts WHERE status = 'failed' AND attempts < $1 AND updated_at < $2",
    [MAX_ATTEMPTS, new Date(now.getTime() - DAY)]
  );
  for (const { id } of failed.rows) await retryPayout(pool, id);

  const pending = await pool.query(
    `SELECT p.* FROM payouts p JOIN retailer_orgs o ON o.id = p.org_id
      WHERE p.status = 'pending' AND NOT o.payouts_on_hold ORDER BY p.created_at`
  );
  let sent = 0;
  for (const payout of pending.rows) if (await sendPayout(pool, payout)) sent += 1;
  return sent;
}

module.exports = { runPayouts, createPayout, sendPayout, retryPayout, markTransferred, markFailed, periodEnd };
