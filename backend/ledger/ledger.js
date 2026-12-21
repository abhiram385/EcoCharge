// The only place money moves. Amounts are integer paise here and NUMERIC in the
// database. users.wallet_balance is a cached copy of each rider_wallet account
// and is updated by the same post.

const toPaise = (rupees) => Math.round(Number(rupees) * 100);
const fromPaise = (paise) => (paise / 100).toFixed(2);

const gstPct = () => Number(process.env.GST_RATE_PCT || 18);

/// Splits a tax-inclusive sale. commissionBps of null means EcoCharge owns the
/// outlet, so everything after tax is platform revenue.
/// TODO(CA): confirm the tax treatment of the retailer-to-EcoCharge invoice;
/// this treats the whole GST on the rider sale as EcoCharge's liability.
function splitSale(grossPaise, { commissionBps, taxPct = gstPct() }) {
  const tax = Math.round((grossPaise * taxPct) / (100 + taxPct));
  const taxable = grossPaise - tax;
  if (commissionBps === null || commissionBps === undefined) {
    return { tax, commission: taxable, payable: 0 };
  }
  const commission = Math.round((taxable * commissionBps) / 10000);
  return { tax, commission, payable: taxable - commission };
}

async function accountId(client, kind, ownerId = null) {
  await client.query(
    'INSERT INTO ledger_accounts (kind, owner_id) VALUES ($1, $2) ON CONFLICT DO NOTHING',
    [kind, ownerId]
  );
  const { rows } = await client.query(
    'SELECT id FROM ledger_accounts WHERE kind = $1 AND owner_id IS NOT DISTINCT FROM $2',
    [kind, ownerId]
  );
  return rows[0]?.id;
}

/// Posts one journal on the caller's transaction. A key that has been used
/// before posts nothing and returns { posted: false }.
/// entries: [{ account, owner?, debit?, credit? }] in paise.
async function postJournal(client, journal) {
  const {
    kind, key, referenceType = null, referenceId = null,
    orgId = null, stationId = null, swapPointId = null, entries,
  } = journal;
  const lines = entries.filter((e) => (e.debit || 0) !== 0 || (e.credit || 0) !== 0);
  const debits = lines.reduce((sum, e) => sum + (e.debit || 0), 0);
  const credits = lines.reduce((sum, e) => sum + (e.credit || 0), 0);
  if (debits !== credits) {
    throw new Error(`Journal ${key} does not balance: ${debits} debit, ${credits} credit`);
  }
  if (lines.length === 0) return { posted: false };

  const inserted = await client.query(
    `INSERT INTO ledger_journals
       (kind, reference_type, reference_id, idempotency_key, org_id, station_id, swap_point_id)
     VALUES ($1, $2, $3, $4, $5, $6, $7)
     ON CONFLICT (idempotency_key) DO NOTHING RETURNING id`,
    [kind, referenceType, referenceId, key, orgId, stationId, swapPointId]
  );
  if (inserted.rows.length === 0) return { posted: false };
  const journalId = inserted.rows[0].id;

  for (const line of lines) {
    const account = await accountId(client, line.account, line.owner || null);
    await client.query(
      'INSERT INTO ledger_entries (journal_id, account_id, debit, credit) VALUES ($1, $2, $3, $4)',
      [journalId, account, fromPaise(line.debit || 0), fromPaise(line.credit || 0)]
    );
    if (line.account === 'rider_wallet') {
      await client.query(
        'UPDATE users SET wallet_balance = wallet_balance + $1, updated_at = now() WHERE id = $2',
        [fromPaise((line.credit || 0) - (line.debit || 0)), line.owner]
      );
    }
  }
  return { posted: true, journalId };
}

module.exports = { postJournal, splitSale, toPaise, fromPaise, gstPct, accountId };
