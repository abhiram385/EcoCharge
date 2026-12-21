// Earnings, monthly statements and invoices, all read from the ledger.
const { orgJournals, totals, rupees } = require('./money');
const { periodEnd } = require('./payouts');
const { toPaise } = require('../ledger/ledger');
const { HttpError } = require('../utils/httpError');

const IST = 330 * 60000;
const WEEK = 7 * 86400000;
const istDay = (at) => new Date(new Date(at).getTime() + IST).toISOString().slice(0, 10);
const currentMonth = (now = new Date()) => istDay(now).slice(0, 7);

/// Start and end of an Indian calendar month given as YYYY-MM.
function monthBounds(month) {
  const match = /^(\d{4})-(0[1-9]|1[0-2])$/.exec(month || '');
  if (!match) throw new HttpError(400, 'Month must look like 2026-12');
  const [year, number] = [Number(match[1]), Number(match[2])];
  return {
    from: new Date(Date.UTC(year, number - 1, 1) - IST),
    to: new Date(Date.UTC(year, number, 1) - IST),
  };
}

async function paidOut(db, orgId, { from = null, to = null } = {}) {
  const { rows } = await db.query(
    `SELECT COALESCE(SUM(e.credit - e.debit), 0) AS paid
       FROM ledger_journals j
       JOIN ledger_entries e ON e.journal_id = j.id
       JOIN ledger_accounts a ON a.id = e.account_id AND a.kind = 'gateway_clearing'
      WHERE j.org_id = $1 AND j.kind IN ('payout', 'payout_reversal')
        AND ($2::timestamptz IS NULL OR j.created_at >= $2)
        AND ($3::timestamptz IS NULL OR j.created_at < $3)`,
    [orgId, from, to]
  );
  return toPaise(rows[0].paid);
}

/// What EcoCharge owes the organisation for everything before `before`.
async function balanceOwed(db, orgId, before = null) {
  return totals(await orgJournals(db, orgId, { to: before })).net - (await paidOut(db, orgId, { to: before }));
}

async function outletNames(db, orgId) {
  const { rows } = await db.query(
    'SELECT id, name FROM stations WHERE org_id = $1 UNION ALL SELECT id, name FROM swap_points WHERE org_id = $1',
    [orgId]
  );
  return new Map(rows.map((r) => [r.id, r.name]));
}

function grouped(rows, keyOf) {
  const groups = new Map();
  for (const row of rows) {
    const key = keyOf(row);
    if (!groups.has(key)) groups.set(key, []);
    groups.get(key).push(row);
  }
  return groups;
}

async function earnings(db, orgId, { from, to }) {
  const rows = await orgJournals(db, orgId, { from, to });
  const names = await outletNames(db, orgId);
  return {
    from,
    to,
    totals: rupees(totals(rows)),
    byDay: [...grouped(rows, (r) => istDay(r.created_at))].map(([date, list]) => ({ date, ...rupees(totals(list)) })),
    byOutlet: [...grouped(rows, (r) => r.station_id || r.swap_point_id)].map(([id, list]) => ({
      id, name: names.get(id) || 'Outlet', ...rupees(totals(list)),
    })),
    balanceOwed: (await balanceOwed(db, orgId)) / 100,
    nextPayoutAt: new Date(periodEnd().getTime() + WEEK),
  };
}

async function statement(db, orgId, month) {
  const bounds = monthBounds(month);
  const rows = await orgJournals(db, orgId, bounds);
  const names = await outletNames(db, orgId);
  const opening = await balanceOwed(db, orgId, bounds.from);
  const paid = await paidOut(db, orgId, bounds);
  const sum = totals(rows);
  return {
    month,
    openingBalance: opening / 100,
    totals: rupees(sum),
    paidOut: paid / 100,
    closingBalance: (opening + sum.net - paid) / 100,
    lines: rows.map((r) => ({
      date: r.created_at,
      type: r.kind,
      reference: r.reference_id,
      outlet: names.get(r.station_id || r.swap_point_id) || '',
      ...rupees({
        gross: r.gross, refunded: r.refunded, tax: r.tax, commission: r.commission,
        payable: r.payable, recovered: r.recovered, net: r.net,
      }),
    })),
  };
}

/// The invoice for a finished month is made once and never recalculated.
/// TODO(CA): confirm the form, numbering and tax treatment of the invoice from
/// the retailer to EcoCharge before these are used as tax documents.
async function invoice(db, orgId, month) {
  const bounds = monthBounds(month);
  if (bounds.to > new Date()) throw new HttpError(409, 'An invoice is made after the month has ended');
  const found = () => db.query('SELECT data FROM invoices WHERE org_id = $1 AND month = $2', [orgId, month]);
  const existing = await found();
  if (existing.rows.length > 0) return existing.rows[0].data;

  const org = (await db.query('SELECT * FROM retailer_orgs WHERE id = $1', [orgId])).rows[0];
  const sum = rupees(totals(await orgJournals(db, orgId, bounds)));
  const number = `EC${month.slice(2, 4)}${month.slice(5)}-${orgId.slice(0, 8).toUpperCase()}`;
  const data = {
    number,
    month,
    supplier: { name: org.legal_name, gstNumber: org.gst_number, address: org.address },
    recipient: { name: 'EcoCharge' },
    riderSales: sum.gross,
    riderRefunds: sum.refunded,
    gstOnSales: sum.tax,
    commission: sum.commission,
    amountDue: sum.net,
    note: 'Draft. The tax treatment of this invoice is still to be confirmed by a chartered accountant.',
  };
  await db.query(
    'INSERT INTO invoices (org_id, month, number, data) VALUES ($1, $2, $3, $4) ON CONFLICT (org_id, month) DO NOTHING',
    [orgId, month, number, data]
  );
  return (await found()).rows[0].data;
}

module.exports = { earnings, statement, invoice, monthBounds, currentMonth, balanceOwed };
