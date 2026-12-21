const crypto = require('crypto');
const { useDb } = require('../testing/db');

const pool = useDb();
const request = require('supertest');
const app = require('../app');
const { postJournal, splitSale } = require('../ledger/ledger');
const { postSale } = require('../services/wallet');
const { withTransaction } = require('../db/tx');
const { autoStopSessions } = require('../jobs/sweeps');
const { createOrg, createRider, createStation, rewind } = require('../testing/fixtures');

const balanceOf = async (userId) =>
  Number((await pool.query('SELECT wallet_balance FROM users WHERE id = $1', [userId])).rows[0].wallet_balance);

const start = (rider, at, extra = {}) =>
  request(app).post('/api/sessions/start').set(rider.session.auth)
    .send({ stationId: at.station.id, connectorId: at.connector.id, vehicleId: rider.vehicle.id, ...extra });

test('a ₹118 sale: rider 118, tax 18, platform 10, retailer 90', async () => {
  expect(splitSale(11800, { commissionBps: 1000 })).toEqual({ tax: 1800, commission: 1000, payable: 9000 });

  const { org } = await createOrg(pool, 'worked');
  const rider = await createRider(pool, { balance: 500 });
  await withTransaction(pool, (client) =>
    postSale(client, {
      userId: rider.user.id, paise: 11800, orgId: org.id, key: 'worked-example',
      walletType: 'charge_debit', reference: 'charging_session',
    }));

  const { rows } = await pool.query(
    `SELECT a.kind, e.debit::float AS debit, e.credit::float AS credit
       FROM ledger_entries e JOIN ledger_accounts a ON a.id = e.account_id
       JOIN ledger_journals j ON j.id = e.journal_id
      WHERE j.idempotency_key = 'worked-example' ORDER BY a.kind`
  );
  expect(rows).toEqual([
    { kind: 'platform_revenue', debit: 0, credit: 10 },
    { kind: 'retailer_payable', debit: 0, credit: 90 },
    { kind: 'rider_wallet', debit: 118, credit: 0 },
    { kind: 'tax_payable', debit: 0, credit: 18 },
  ]);
  expect(await balanceOf(rider.user.id)).toBe(382);
});

test('the database refuses a journal that does not balance', async () => {
  await expect(
    withTransaction(pool, async (client) => {
      const journal = await client.query(
        "INSERT INTO ledger_journals (kind, idempotency_key) VALUES ('bad', 'bad-1') RETURNING id"
      );
      await client.query(
        `INSERT INTO ledger_entries (journal_id, account_id, debit, credit)
         SELECT $1, id, 5, 0 FROM ledger_accounts LIMIT 1`,
        [journal.rows[0].id]
      );
    })
  ).rejects.toThrow(/does not balance/);
});

test('journals cannot be edited or deleted', async () => {
  await expect(pool.query('DELETE FROM ledger_entries')).rejects.toThrow(/append-only/);
  await expect(pool.query('UPDATE ledger_journals SET kind = kind')).rejects.toThrow(/append-only/);
});

test('a replayed journal key posts once', async () => {
  const rider = await createRider(pool, { balance: 0 });
  const post = () =>
    withTransaction(pool, (client) =>
      postJournal(client, {
        kind: 'topup', key: 'replayed',
        entries: [
          { account: 'gateway_clearing', debit: 5000 },
          { account: 'rider_wallet', owner: rider.user.id, credit: 5000 },
        ],
      }));
  const results = await Promise.all([post(), post(), post()]);
  expect(results.filter((r) => r.posted)).toHaveLength(1);
  expect(await balanceOf(rider.user.id)).toBe(50);
});

test('two confirmations of one top-up credit the wallet once', async () => {
  process.env.RAZORPAY_KEY_SECRET = 'key-secret';
  const rider = await createRider(pool, { balance: 0 });
  await pool.query(
    "INSERT INTO payment_orders (user_id, amount, gateway_order_id) VALUES ($1, 300, 'order_1')",
    [rider.user.id]
  );
  const signature = crypto.createHmac('sha256', 'key-secret').update('order_1|pay_1').digest('hex');
  const confirm = () =>
    request(app).post('/api/wallet/topup/verify').set(rider.session.auth)
      .send({ orderId: 'order_1', paymentId: 'pay_1', signature });

  const results = await Promise.all([confirm(), confirm()]);
  expect(results.every((r) => r.status < 300)).toBe(true);
  expect(await balanceOf(rider.user.id)).toBe(300);
});

test('a price change during a session leaves its bill unchanged', async () => {
  const at = await createOrg(pool, 'price');
  const rider = await createRider(pool, { balance: 1000, level: 20 });
  const { body } = await start(rider, at, { autoStopPct: 45 }).expect(201);

  await pool.query('UPDATE connectors SET price_per_kwh = 90 WHERE id = $1', [at.connector.id]);
  await pool.query(
    `INSERT INTO tariffs (connector_id, price, effective_at, approved_at, status)
     VALUES ($1, 75, now(), now(), 'active')`,
    [at.connector.id]
  );
  await rewind(pool, body.session.id, 60);

  // 20% to 45% of 40 kWh is 10 kWh, at the ₹20 in force when it started.
  const stopped = await request(app).post(`/api/sessions/${body.session.id}/stop`).set(rider.session.auth).expect(200);
  expect(stopped.body.session).toMatchObject({ cost: 200, energyKwh: 10 });
  expect(await balanceOf(rider.user.id)).toBe(800);
});

test('the server stops a session at its target without the rider polling', async () => {
  const at = await createStation(pool);
  const rider = await createRider(pool, { balance: 1000 });
  const { body } = await start(rider, at, { autoStopPct: 45 }).expect(201);
  await rewind(pool, body.session.id, 600); // asleep for ten hours

  expect(await autoStopSessions(pool)).toBe(1);
  expect(await autoStopSessions(pool)).toBe(0);

  const { rows } = await pool.query(
    `SELECT status, stop_reason, cost::float AS cost,
            round(extract(epoch FROM stopped_at - started_at)) AS seconds
       FROM charging_sessions WHERE id = $1`,
    [body.session.id]
  );
  // 10 kWh at 50 kW is 12 minutes, however late the job ran.
  expect(rows[0]).toEqual({ status: 'completed', stop_reason: 'target_reached', cost: 200, seconds: '720' });
});

test('money held for a booking cannot be spent elsewhere', async () => {
  const at = await createOrg(pool, 'held');
  const rider = await createRider(pool, { balance: 160 });
  await pool.query(
    `INSERT INTO bookings (user_id, station_id, connector_id, slot_start, slot_end, hold_amount)
     VALUES ($1, $2, $3, now() + interval '2 days', now() + interval '2 days 1 hour', 50)`,
    [rider.user.id, at.station.id, at.connector.id]
  );
  const res = await request(app).post(`/api/swap/${at.swapPoint.id}/redeem`).set(rider.session.auth)
    .send({ packId: at.packType.id }).expect(402);
  expect(res.body.balance).toBe(110);
});

test('an auto-stop target below what has been delivered is refused', async () => {
  const at = await createStation(pool);
  const rider = await createRider(pool, { balance: 1000 });
  const { body } = await start(rider, at).expect(201);
  await rewind(pool, body.session.id, 12); // 10 kWh, so the battery is at 45%
  await request(app).patch(`/api/sessions/${body.session.id}/auto-stop`).set(rider.session.auth)
    .send({ autoStopPct: 21 }).expect(400);
});
