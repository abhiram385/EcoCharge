// What each ledger journal means for a retailer. Payouts, earnings and
// statements all read the ledger through this, so they can't disagree.
const { toPaise } = require('../ledger/ledger');

const EARNING_KINDS = ['sale', 'refund', 'auto_refund'];

/// One row per journal of this organisation, amounts in paise.
/// gross: paid by the rider. refunded: given back to the rider. tax, commission
/// and payable: signed, negative on a refund. recovered: an automatic credit
/// EcoCharge fronted, to be taken from the next payout.
async function orgJournals(db, orgId, { from = null, to = null, unpaidOnly = false } = {}) {
  const { rows } = await db.query(
    `SELECT j.id, j.kind, j.reference_type, j.reference_id, j.station_id, j.swap_point_id, j.created_at,
            COALESCE(SUM(e.debit) FILTER (WHERE a.kind = 'rider_wallet'), 0) AS gross,
            COALESCE(SUM(e.credit) FILTER (WHERE a.kind = 'rider_wallet'), 0) AS refunded,
            COALESCE(SUM(e.credit - e.debit) FILTER (WHERE a.kind = 'tax_payable'), 0) AS tax,
            COALESCE(SUM(e.credit - e.debit) FILTER (WHERE a.kind = 'platform_revenue'), 0) AS commission,
            COALESCE(SUM(e.credit - e.debit) FILTER (WHERE a.kind = 'retailer_payable'), 0) AS payable,
            COALESCE(SUM(e.debit - e.credit) FILTER (WHERE a.kind = 'refunds'), 0) AS recovered
       FROM ledger_journals j
       JOIN ledger_entries e ON e.journal_id = j.id
       JOIN ledger_accounts a ON a.id = e.account_id
      WHERE j.org_id = $1 AND j.kind = ANY($2)
        AND ($3::timestamptz IS NULL OR j.created_at >= $3)
        AND ($4::timestamptz IS NULL OR j.created_at < $4)
        AND (NOT $5 OR NOT EXISTS (SELECT 1 FROM payout_items p WHERE p.journal_id = j.id))
      GROUP BY j.id ORDER BY j.created_at, j.id`,
    [orgId, EARNING_KINDS, from, to, unpaidOnly]
  );
  return rows.map((r) => {
    const payable = toPaise(r.payable);
    const recovered = toPaise(r.recovered);
    return {
      ...r,
      gross: toPaise(r.gross),
      refunded: toPaise(r.refunded),
      tax: toPaise(r.tax),
      commission: toPaise(r.commission),
      payable,
      recovered,
      net: payable - recovered,
    };
  });
}

const SUMMED = ['gross', 'refunded', 'tax', 'commission', 'payable', 'recovered', 'net'];

function totals(rows) {
  const sum = Object.fromEntries(SUMMED.map((key) => [key, 0]));
  for (const row of rows) for (const key of SUMMED) sum[key] += row[key];
  return sum;
}

/// Paise to rupees, for responses.
const rupees = (sum) => Object.fromEntries(Object.entries(sum).map(([key, paise]) => [key, paise / 100]));

module.exports = { orgJournals, totals, rupees };
