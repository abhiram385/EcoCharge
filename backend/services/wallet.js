// What a rider can spend, and selling something to them. EcoCharge is always
// the seller: a rider's money only ever moves from their wallet to EcoCharge,
// which then owes the retailer as a supplier.
const { postJournal, splitSale, toPaise, fromPaise } = require('../ledger/ledger');

/// Locks the rider's row, so two sales can't both spend the same rupees.
/// Money held for bookings can't be spent, except the booking being used now.
async function lockWallet(client, userId, { exceptBookingId = null, exceptSessionId = null } = {}) {
  const user = await client.query('SELECT wallet_balance FROM users WHERE id = $1 FOR UPDATE', [userId]);
  const held = await client.query(
    `SELECT COALESCE(SUM(hold_amount), 0) AS held FROM bookings
      WHERE user_id = $1 AND hold_amount > 0
        AND id IS DISTINCT FROM $2
        AND id IS DISTINCT FROM (SELECT booking_id FROM charging_sessions WHERE id = $3)`,
    [userId, exceptBookingId, exceptSessionId]
  );
  const balance = toPaise(user.rows[0].wallet_balance);
  return { balance, spendable: balance - toPaise(held.rows[0]?.held || 0) };
}

async function commissionFor(client, orgId) {
  if (!orgId) return null;
  const { rows } = await client.query('SELECT commission_bps FROM retailer_orgs WHERE id = $1', [orgId]);
  return rows[0].commission_bps;
}

/// Debits the rider and splits the money into tax, commission and what the
/// retailer is owed. walletType and reference appear in the rider's history.
async function postSale(client, sale) {
  const { userId, paise, orgId, stationId, swapPointId, key, referenceType, referenceId } = sale;
  if (paise <= 0) return { posted: false };
  const split = splitSale(paise, { commissionBps: await commissionFor(client, orgId) });

  const result = await postJournal(client, {
    kind: 'sale', key, referenceType, referenceId, orgId, stationId, swapPointId,
    entries: [
      { account: 'rider_wallet', owner: userId, debit: paise },
      { account: 'tax_payable', credit: split.tax },
      { account: 'platform_revenue', credit: split.commission },
      { account: 'retailer_payable', owner: orgId, credit: split.payable },
    ],
  });

  await client.query(
    `INSERT INTO wallet_transactions (user_id, type, amount, reference, session_id)
     VALUES ($1, $2, $3, $4, $5)`,
    [userId, sale.walletType, fromPaise(paise), sale.reference, sale.sessionId || null]
  );
  return result;
}

module.exports = { lockWallet, postSale, commissionFor };
