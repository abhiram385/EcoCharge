const crypto = require('crypto');
const { useDb } = require('../testing/db');

const pool = useDb();
const request = require('supertest');
const app = require('../app');
const { runPayouts, periodEnd } = require('../services/payouts');
const { processExports } = require('../services/exports');
const {
  createUser, signIn, createOrg, createRider, rewind,
} = require('../testing/fixtures');

const api = (session, method, url, body) => request(app)[method](`/api${url}`).set(session.auth).send(body);
const one = async (sql, params) => (await pool.query(sql, params)).rows[0];
const balance = async (user) =>
  Number((await one('SELECT wallet_balance FROM users WHERE id = $1', [user.id])).wallet_balance);
// A time by which this week's sales are due to be paid.
const NEXT_WEEK = () => new Date(Date.now() + 7 * 86400000);
const LATER = () => new Date(Date.now() + 9 * 86400000);

let razorpay;
beforeEach(() => {
  process.env.RAZORPAY_KEY_ID = 'rzp_test_key';
  process.env.RAZORPAY_KEY_SECRET = 'secret';
  process.env.RAZORPAY_WEBHOOK_SECRET = 'hook-secret';
  razorpay = jest.spyOn(global, 'fetch').mockImplementation(async () => reply(200, { id: `trf_${crypto.randomUUID().slice(0, 14)}`, status: 'created' }));
});
afterEach(async () => {
  razorpay.mockRestore();
  // Each test starts with nothing left over to send.
  await pool.query('UPDATE retailer_orgs SET payouts_on_hold = TRUE');
});

const reply = (status, body) => ({ ok: status < 300, status, json: async () => body });
const transfersFor = (account) =>
  razorpay.mock.calls
    .filter(([url]) => url.endsWith('/v1/transfers'))
    .map(([, init]) => ({ key: init.headers['X-Transfer-Idempotency'], body: JSON.parse(init.body) }))
    .filter((c) => c.body.account === account);

/// A finished session for `org`, returned with what the rider paid.
async function sale(org, { minutes = 30, rider = null } = {}) {
  const who = rider || (await createRider(pool));
  const started = await api(who.session, 'post', '/sessions/start', {
    stationId: org.station.id, connectorId: org.connector.id, vehicleId: who.vehicle.id,
  }).expect(201);
  const id = started.body.session.id;
  await rewind(pool, id, minutes);
  await api(who.session, 'post', `/sessions/${id}/stop`).expect(200);
  const row = await one('SELECT cost FROM charging_sessions WHERE id = $1', [id]);
  return { id, cost: Number(row.cost), rider: who };
}

const payoutOf = (org) => one('SELECT * FROM payouts WHERE org_id = $1', [org.org.id]);
const owed = async (org) =>
  (await api(org.ownerSession, 'get', `/partner/orgs/${org.org.id}/earnings`).expect(200)).body.balanceOwed;

function webhook(body, { eventId = crypto.randomUUID(), secret = 'hook-secret' } = {}) {
  const raw = JSON.stringify(body);
  return request(app)
    .post('/api/webhooks/razorpay')
    .set('content-type', 'application/json')
    .set('x-razorpay-event-id', eventId)
    .set('x-razorpay-signature', crypto.createHmac('sha256', secret).update(raw).digest('hex'))
    .send(raw);
}
const transferEvent = (event, payout) => ({
  event,
  payload: {
    transfer: {
      entity: {
        id: payout.razorpay_transfer_id || 'trf_hook',
        notes: { payout_id: payout.id, transfer_key: payout.transfer_key },
        error: { description: 'Insufficient balance' },
      },
    },
  },
});

describe('refunds', () => {
  test('a manager is held to the limits; the owner is not', async () => {
    const org = await createOrg(pool, 'caps');
    await pool.query(
      'UPDATE retailer_orgs SET manager_refund_cap_txn = 50, manager_refund_cap_day = 80 WHERE id = $1',
      [org.org.id]
    );
    const first = await sale(org, { minutes: 30 });
    const second = await sale(org, { minutes: 30 });
    expect(first.cost).toBeGreaterThan(60);
    const before = await balance(first.rider.user);
    const refund = (session, sessionId, amount, requestId) =>
      api(session, 'post', '/partner/refunds', { sessionId, amount, reason: 'Slow charger', requestId });

    await refund(org.managerSession, first.id, 51).expect(403);
    await api(org.managerSession, 'post', '/partner/refunds', { sessionId: first.id, amount: 10 }).expect(400);
    await refund(org.managerSession, first.id, 30, 'tap-1').expect(201);
    await refund(org.managerSession, first.id, 30, 'tap-1').expect(201); // sent twice, refunded once
    expect(await balance(first.rider.user)).toBeCloseTo(before + 30, 2);
    await refund(org.managerSession, first.id, 30).expect(403); // 60 on one transaction
    await refund(org.managerSession, second.id, 50).expect(201);
    await refund(org.managerSession, second.id, 1).expect(403); // 81 in one day

    await refund(org.ownerSession, first.id, first.cost).expect(409); // more than is left
    await refund(org.ownerSession, first.id, Number((first.cost - 30).toFixed(2))).expect(201);

    // Fully refunded in two parts, the split reverses exactly.
    const net = await one(
      `SELECT SUM(e.credit - e.debit)::float AS net FROM ledger_entries e
         JOIN ledger_journals j ON j.id = e.journal_id JOIN ledger_accounts a ON a.id = e.account_id
        WHERE a.kind = 'retailer_payable' AND a.owner_id = $1
          AND (j.idempotency_key = $2 OR j.reference_id IN (SELECT id::text FROM refunds WHERE session_id = $3))`,
      [org.org.id, `session:${first.id}`, first.id]
    );
    expect(net.net).toBeCloseTo(0, 2);
  });

  test('a failed charge is credited at once and taken from the next payout', async () => {
    const org = await createOrg(pool, 'fault');
    const good = await sale(org);
    const rider = await createRider(pool);
    const id = (await api(rider.session, 'post', '/sessions/start', {
      stationId: org.station.id, connectorId: org.connector.id, vehicleId: rider.vehicle.id,
    }).expect(201)).body.session.id;
    // Twelve seconds of charging: far too little to count as delivered.
    await pool.query("UPDATE charging_sessions SET started_at = now() - interval '12 seconds' WHERE id = $1", [id]);

    const before = await owed(org);
    const res = await api(org.managerSession, 'post', `/partner/sessions/${id}/force-stop`, {
      reason: 'Charger tripped', fault: true,
    }).expect(200);
    expect(res.body.session.status).toBe('error');
    expect(res.body.session.credited).toBe(res.body.session.cost);
    expect(await balance(rider.user)).toBe(1000);
    // The retailer's share of the failed session cancels out.
    expect(await owed(org)).toBeCloseTo(before, 2);
    expect(good.cost).toBeGreaterThan(0);

    await runPayouts(pool, NEXT_WEEK());
    const payout = await payoutOf(org);
    expect(Number(payout.net)).toBeCloseTo(before, 2);
    expect(Number(payout.recovered)).toBeGreaterThan(0);
    expect(await owed(org)).toBeCloseTo(0, 2);
  });
});

describe('payouts', () => {
  test('a week is paid once, however many times the job runs', async () => {
    const org = await createOrg(pool, 'weekly');
    await sale(org);
    const due = await owed(org);
    await runPayouts(pool, new Date()); // the week isn't over
    expect(await payoutOf(org)).toBeUndefined();
    await Promise.all([runPayouts(pool, NEXT_WEEK()), runPayouts(pool, NEXT_WEEK())]);
    await runPayouts(pool, NEXT_WEEK());

    const { rows } = await pool.query('SELECT * FROM payouts WHERE org_id = $1', [org.org.id]);
    expect(rows).toHaveLength(1);
    expect(rows[0].status).toBe('transferred');
    expect(Number(rows[0].net)).toBeCloseTo(due, 2);
    const calls = transfersFor('acc_test_weekly');
    expect(new Set(calls.map((c) => c.key)).size).toBe(1); // duplicates carry one key
    expect(calls[0].key).toMatch(/^[0-9a-f-]{36}$/);
    expect(calls[0].body).toMatchObject({ amount: Math.round(due * 100), currency: 'INR' });
    const journals = await pool.query("SELECT 1 FROM ledger_journals WHERE kind = 'payout' AND org_id = $1", [org.org.id]);
    expect(journals.rows).toHaveLength(1);
    expect(await owed(org)).toBeCloseTo(0, 2);
  });

  test('an unknown outcome is retried with the same key; a refusal with a new one', async () => {
    const org = await createOrg(pool, 'retry');
    await sale(org);
    razorpay.mockImplementation(async () => { throw new Error('socket hang up'); });
    await runPayouts(pool, NEXT_WEEK());
    expect((await payoutOf(org)).status).toBe('pending');

    razorpay.mockImplementation(async () => reply(400, { error: { description: 'Insufficient balance' } }));
    await runPayouts(pool, NEXT_WEEK());
    expect(await payoutOf(org)).toMatchObject({ status: 'failed', last_error: 'Insufficient balance' });

    razorpay.mockImplementation(async () => reply(200, { id: 'trf_retried', status: 'created' }));
    await runPayouts(pool, new Date()); // too soon to retry
    expect((await payoutOf(org)).status).toBe('failed');
    await runPayouts(pool, LATER());
    expect(await payoutOf(org)).toMatchObject({ status: 'transferred', razorpay_transfer_id: 'trf_retried' });

    const keys = transfersFor('acc_test_retry').map((c) => c.key);
    expect(keys).toHaveLength(3);
    expect(keys[1]).toBe(keys[0]);
    expect(keys[2]).not.toBe(keys[0]);
  });

  test('a payout on hold, or a live key, sends nothing', async () => {
    const org = await createOrg(pool, 'held');
    await sale(org);
    await pool.query('UPDATE retailer_orgs SET payouts_on_hold = TRUE WHERE id = $1', [org.org.id]);
    await runPayouts(pool, NEXT_WEEK());
    expect(await payoutOf(org)).toBeUndefined();

    await pool.query('UPDATE retailer_orgs SET payouts_on_hold = FALSE WHERE id = $1', [org.org.id]);
    process.env.RAZORPAY_KEY_ID = 'rzp_live_key';
    await runPayouts(pool, NEXT_WEEK());
    expect(transfersFor('acc_test_held')).toHaveLength(0);
    expect((await payoutOf(org)).status).toBe('pending');
  });

  test('webhooks: bad signatures refused, replays ignored, late failure reversed', async () => {
    const org = await createOrg(pool, 'hook');
    await sale(org);
    const due = await owed(org);
    await runPayouts(pool, NEXT_WEEK());
    const payout = await payoutOf(org);
    const failed = transferEvent('transfer.failed', payout);

    await webhook(failed, { secret: 'wrong' }).expect(401);
    const eventId = 'evt_fail_1';
    expect((await webhook(failed, { eventId }).expect(200)).body.duplicate).toBe(false);
    expect((await webhook(failed, { eventId }).expect(200)).body.duplicate).toBe(true);
    expect((await payoutOf(org)).status).toBe('failed');
    expect(await owed(org)).toBeCloseTo(due, 2);
    const reversals = await pool.query("SELECT 1 FROM ledger_journals WHERE kind = 'payout_reversal' AND org_id = $1", [org.org.id]);
    expect(reversals.rows).toHaveLength(1);

    await runPayouts(pool, LATER());
    const retried = await payoutOf(org);
    expect(retried.status).toBe('transferred');
    // News of the old attempt arriving late changes nothing.
    await webhook(transferEvent('transfer.failed', payout)).expect(200);
    expect((await payoutOf(org)).status).toBe('transferred');

    razorpay.mockImplementation(async () => reply(200, { items: [{ id: retried.razorpay_transfer_id }] }));
    await webhook({ event: 'settlement.processed', payload: { settlement: { entity: { id: 'setl_1' } } } }).expect(200);
    expect((await payoutOf(org)).status).toBe('settled');
  });

  test('a week ends on Monday midnight in India', () => {
    const monday = new Date('2026-12-20T18:30:00Z'); // 00:00 on 21 December IST
    expect(periodEnd(new Date('2026-12-24T12:00:00Z'))).toEqual(monday);
    expect(periodEnd(monday)).toEqual(monday);
    expect(periodEnd(new Date(monday.getTime() - 1))).toEqual(new Date('2026-12-13T18:30:00Z'));
  });
});

describe('payout account, statements and exports', () => {
  test('bank details are refused and only the linked account id is kept', async () => {
    const org = await createOrg(pool, 'bank');
    const url = `/partner/orgs/${org.org.id}/payout-account`;
    await api(org.ownerSession, 'post', url, { accountNumber: '123', ifsc: 'X' }).expect(400);
    await api(org.managerSession, 'post', url, { razorpayLinkedAccountId: 'acc_abc' }).expect(403);
    await api(org.ownerSession, 'post', url, { razorpayLinkedAccountId: 'acc_abc' }).expect(200);
    const stale = await signIn(pool, org.owner);
    expect((await api(stale, 'post', url, { razorpayLinkedAccountId: 'acc_abc' }).expect(403)).body.code)
      .toBe('step_up_required');
  });

  test('a statement downloads as CSV that no spreadsheet will execute', async () => {
    const org = await createOrg(pool, 'csv');
    await sale(org);
    await pool.query("UPDATE stations SET name = '=HYPERLINK(1)' WHERE id = $1", [org.station.id]);
    const month = new Date(Date.now() + 330 * 60000).toISOString().slice(0, 7);
    const url = `/partner/orgs/${org.org.id}/statements/${month}`;
    const json = await api(org.ownerSession, 'get', url).expect(200);
    expect(json.body.closingBalance).toBeCloseTo(json.body.totals.net, 2);
    const csv = await api(org.ownerSession, 'get', `${url}?format=csv`).expect(200);
    expect(csv.text).toContain(",'=HYPERLINK(1),");
    await api(org.managerSession, 'get', url).expect(403);
    await api(org.ownerSession, 'get', `/partner/orgs/${org.org.id}/invoices/${month}`).expect(409);
    const last = await api(org.ownerSession, 'get', `/partner/orgs/${org.org.id}/invoices/2025-01`).expect(200);
    expect(last.body.invoice.note).toMatch(/chartered accountant/);
  });

  test('over 500 rows the export is built later and fetched by link', async () => {
    const org = await createOrg(pool, 'big');
    await pool.query(
      `INSERT INTO audit_log (actor_user_id, org_id, action, entity, entity_id)
       SELECT $1, $2, 'test', 'org', $3 FROM generate_series(1, 501)`,
      [org.owner.id, org.org.id, org.org.id]
    );
    const res = await api(org.ownerSession, 'get', `/partner/orgs/${org.org.id}/audit?format=csv`).expect(202);
    await processExports(pool);
    await new Promise((resolve) => setTimeout(resolve, 200));
    await request(app).get(res.body.url.replace(/token=.*/, 'token=nope')).expect(404);
    const file = await request(app).get(res.body.url).expect(200);
    expect(file.text.split('\n')).toHaveLength(502);

    // The link stops working when the person loses access.
    await pool.query("UPDATE org_members SET status = 'removed' WHERE id = $1", [org.ownerMember.id]);
    await request(app).get(res.body.url).expect(404);
  });
});
