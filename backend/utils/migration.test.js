// Upgrading a database that already has riders, balances and bookings.
const { Client } = require('pg');
const { migrate } = require('../db/migrate');
const { assertLedgerBalanced } = require('../testing/db');

test('existing balances enter the ledger and old rows are left as they were', async () => {
  const admin = new Client({ connectionString: process.env.PG_ADMIN_URL });
  await admin.connect();
  const name = `t_upgrade_${process.pid}`;
  await admin.query(`CREATE DATABASE ${name}`);
  const url = new URL(process.env.PG_ADMIN_URL);
  url.pathname = `/${name}`;
  const db = new Client({ connectionString: url.toString() });
  await db.connect();
  const quiet = { log: () => {} };

  try {
    await migrate(db, { ...quiet, upTo: '0006_payment_orders.sql' });
    await db.query("INSERT INTO users (phone, wallet_balance) VALUES ('+919000000001', 275.50), ('+919000000002', 0)");
    await db.query("INSERT INTO stations (name, latitude, longitude) VALUES ('Old', 17, 78)");
    await db.query(
      `INSERT INTO connectors (station_id, connector_type, power_kw, price_per_kwh)
       SELECT id, 'CCS2', 50, 18 FROM stations`
    );
    await db.query(
      `INSERT INTO bookings (user_id, station_id, connector_id, slot_start, slot_end)
       SELECT u.id, c.station_id, c.id, now() - interval '3 days', now() - interval '3 days' + interval '1 hour'
         FROM users u, connectors c WHERE u.phone = '+919000000001'`
    );
    await db.query(
      `INSERT INTO swap_points (name, latitude, longitude) VALUES ('Old swap', 17, 78)`
    );
    await db.query(
      `INSERT INTO swap_packs (swap_point_id, pack_type, capacity_kwh, price_per_swap, available_count, total_count)
       SELECT id, 'Type2', 3.5, 149, 2, 6 FROM swap_points`
    );
    await db.query(
      "INSERT INTO otp_codes (phone, code, expires_at) VALUES ('+919000000001', '123456', now() + interval '5 minutes')"
    );

    await migrate(db, quiet);

    await assertLedgerBalanced(db);
    expect((await db.query('SELECT status, org_id FROM stations')).rows).toEqual([{ status: 'live', org_id: null }]);
    expect((await db.query('SELECT status, hold_amount FROM bookings')).rows)
      .toEqual([{ status: 'confirmed', hold_amount: null }]);
    expect((await db.query('SELECT available_count, total_count FROM swap_packs')).rows)
      .toEqual([{ available_count: 2, total_count: 6 }]);
    expect((await db.query('SELECT code, consumed FROM otp_codes')).rows).toEqual([{ code: null, consumed: true }]);
  } finally {
    await db.end();
    await admin.query(`DROP DATABASE ${name} WITH (FORCE)`);
    await admin.end();
  }
});
