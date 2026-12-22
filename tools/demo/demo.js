// Local demo server with made-up data, for trying the app. The data resets on every start.
// Sign in with 9812345678; the code is shown on screen.
const path = require('path');
const fs = require('fs');
const os = require('os');
const root = path.join(__dirname, '../../backend');
const PORT = Number(process.env.DEMO_PORT || 4999);
const DB_PORT = Number(process.env.DEMO_DB_PORT || 55499);
const need = require('module').createRequire(path.join(root, 'package.json'));

(async () => {
  const { default: EmbeddedPostgres } = await import(need.resolve('embedded-postgres'));
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'ecocharge-live-'));
  const pg = new EmbeddedPostgres({ databaseDir: dir, user: 'postgres', password: 'postgres', port: DB_PORT,
    persistent: false, onLog: () => {}, onError: () => {} });
  await pg.initialise();
  await pg.start();
  const url = `postgres://postgres:postgres@127.0.0.1:${DB_PORT}/postgres`;
  Object.assign(process.env, { DATABASE_URL: url, DIRECT_DATABASE_URL: url, JWT_SECRET: 'local-live-run',
    EXPOSE_OTP_IN_RESPONSE: 'true', PORT: String(PORT) });
  const { Client } = need('pg');
  const c = new Client({ connectionString: url });
  await c.connect();
  await require(`${root}/db/migrate`).migrate(c, { log: () => {} });
  await c.end();

  const { pool } = require(`${root}/db/pool`);
  const { createOrg, createRider } = require(`${root}/testing/fixtures`);
  const org = await createOrg(pool, 'Demo');
  const owner = (await pool.query("SELECT user_id FROM org_members WHERE org_id = $1 AND role = 'retailer'", [org.org.id])).rows[0];
  await pool.query("UPDATE users SET phone = '+919812345678' WHERE id = $1", [owner.user_id]);
  await pool.query("UPDATE org_members SET invited_phone = '+919812345678' WHERE org_id = $1 AND user_id = $2", [org.org.id, owner.user_id]);
  const rider = await createRider(pool);
  const request = need('supertest');
  const app = require(`${root}/app`);
  await request(app).post('/api/sessions/start').set(rider.session.auth)
    .send({ stationId: org.station.id, connectorId: org.connector.id, vehicleId: rider.vehicle.id }).expect(201);
  // Some history, so the partner screens have something to show.
  const { rewind } = require(`${root}/testing/fixtures`);
  const past = await createRider(pool, { name: 'Sana Rao' });
  const as = (who, method, url, body) => request(app)[method](`/api${url}`).set(who.auth).send(body);
  await pool.query("UPDATE retailer_orgs SET address = '12 Test Road, Hyderabad' WHERE id = $1", [org.org.id]);
  const second = (await pool.query(
    "INSERT INTO connectors (station_id, connector_type, power_kw, price_per_kwh) VALUES ($1, 'CCS2', 30, 18) RETURNING id",
    [org.station.id])).rows[0];
  const done = (await as(past.session, 'post', '/sessions/start',
    { stationId: org.station.id, connectorId: second.id, vehicleId: past.vehicle.id }).expect(201)).body.session.id;
  await rewind(pool, done, 30);
  await as(past.session, 'post', `/sessions/${done}/stop`).expect(200);
  await as(past.session, 'post', `/swap/${org.swapPoint.id}/redeem`, { packId: org.packType.id }).expect(201);
  await as(past.session, 'post', '/reviews', { stationId: org.station.id, stars: 4, body: 'Quick and easy to find' }).expect(201);
  await as(past.session, 'post', '/incidents', { stationId: org.station.id, kind: 'blocked', notes: 'A car was parked in the bay' }).expect(201);
  await as(past.session, 'put', '/care/tickets/t1', { vehicleId: past.vehicle.id, description: 'Range has dropped', deskId: org.org.id }).expect(200);
  await as(past.session, 'put', '/care/consents', { vehicleId: past.vehicle.id, deskId: org.org.id, granted: true }).expect(200);
  await as(org.managerSession, 'post', '/partner/tariffs', { connectorId: second.id, price: 22 }).expect(201);
  await as(past.session, 'post', '/bookings', { stationId: org.station.id, connectorId: second.id, vehicleId: past.vehicle.id,
    slotStart: new Date(Date.now() + 3 * 3600000).toISOString(), slotEnd: new Date(Date.now() + 4 * 3600000).toISOString() }).expect(201);
  await require(`${root}/services/reliability`).recalculateReliability(pool);
  // A car, a scooter and wallet money for the owner, to try the rider side.
  const { postJournal } = require(`${root}/ledger/ledger`);
  const { withTransaction } = require(`${root}/db/tx`);
  await pool.query(
    `INSERT INTO vehicles (user_id, make, model, connector_type, reg_number, battery_capacity_kwh, battery_level_pct, swap_capable)
     VALUES ($1, 'Tata', 'Nexon', 'CCS2', 'TS 09 CD 5678', 40, 35, false),
            ($1, 'Ather', '450X', 'Type2', 'TS 10 EF 9012', 3.5, 20, true)`, [owner.user_id]);
  await withTransaction(pool, (client) => postJournal(client, { kind: 'topup', key: 'demo-topup', entries: [
    { account: 'gateway_clearing', debit: 100000 }, { account: 'rider_wallet', owner: owner.user_id, credit: 100000 }] }));
  // One number per role. The customer gets the history above, plus the vehicles and money.
  const buyer = (await pool.query("SELECT user_id FROM care_tickets LIMIT 1")).rows[0].user_id;
  await pool.query("UPDATE users SET phone = '+919800000001' WHERE id = $1", [buyer]);
  await pool.query('UPDATE vehicles SET user_id = $1 WHERE user_id = $2', [buyer, owner.user_id]);
  await withTransaction(pool, (client) => postJournal(client, { kind: 'topup', key: 'demo-buyer', entries: [
    { account: 'gateway_clearing', debit: 100000 }, { account: 'rider_wallet', owner: buyer, credit: 100000 }] }));
  const maker = (await pool.query("INSERT INTO users (phone) VALUES ('+919800000003') RETURNING id")).rows[0].id;
  await pool.query('INSERT INTO manufacturers (user_id) VALUES ($1)', [maker]);
  const boss = (await pool.query("INSERT INTO users (phone, name) VALUES ('+919800000009', 'Super Admin') RETURNING id")).rows[0].id;
  await pool.query('INSERT INTO platform_admins (user_id) VALUES ($1)', [boss]);
  // This computer only: the sign-in codes are on show. The emulator still reaches
  // it, through its 10.0.2.2 alias for this machine.
  app.listen(PORT, '127.0.0.1', () => console.log('READY'));
})().catch((e) => { console.error(e); process.exit(1); });
