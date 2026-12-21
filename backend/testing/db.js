// Gives a test file its own copy of the migrated database. Call useDb() before
// requiring anything that loads db/pool.
const crypto = require('crypto');
const { Client } = require('pg');

const UNBALANCED = `
  SELECT journal_id FROM ledger_entries GROUP BY journal_id HAVING SUM(debit) <> SUM(credit)`;

async function assertLedgerBalanced(pool) {
  const perJournal = await pool.query(UNBALANCED);
  expect(perJournal.rows).toEqual([]);
  const overall = await pool.query(
    'SELECT COALESCE(SUM(debit), 0) = COALESCE(SUM(credit), 0) AS ok FROM ledger_entries'
  );
  expect(overall.rows[0].ok).toBe(true);
  // The cached balance on each rider must equal their wallet account.
  const drift = await pool.query(`
    SELECT u.id, u.wallet_balance, COALESCE(SUM(e.credit - e.debit), 0) AS ledger
      FROM users u
      LEFT JOIN ledger_accounts a ON a.kind = 'rider_wallet' AND a.owner_id = u.id
      LEFT JOIN ledger_entries e ON e.account_id = a.id
     GROUP BY u.id HAVING u.wallet_balance <> COALESCE(SUM(e.credit - e.debit), 0)`);
  expect(drift.rows).toEqual([]);
}

function testEnv() {
  Object.assign(process.env, {
    JWT_SECRET: 'test-secret',
    SMS_PROVIDER: 'console',
    EXPOSE_OTP_IN_RESPONSE: 'false',
    NODE_ENV: 'test',
    DATABASE_SSL: 'false',
    PGPOOL_MAX: '20',
  });
  delete process.env.DIRECT_DATABASE_URL;
}

function useDb() {
  testEnv();
  const name = `t_${crypto.randomBytes(8).toString('hex')}`;
  const url = new URL(process.env.PG_ADMIN_URL);
  url.pathname = `/${name}`;
  process.env.DATABASE_URL = url.toString();
  const { pool } = require('../db/pool');

  const admin = async (sql) => {
    const client = new Client({ connectionString: process.env.PG_ADMIN_URL });
    await client.connect();
    try {
      await client.query(sql);
    } finally {
      await client.end();
    }
  };

  beforeAll(async () => {
    for (let attempt = 0; ; attempt += 1) {
      try {
        await admin(`CREATE DATABASE ${name} TEMPLATE eco_template`);
        return;
      } catch (err) {
        // Another test file may be copying the template at this instant.
        if (attempt > 20) throw err;
        await new Promise((r) => setTimeout(r, 200));
      }
    }
  }, 30000);

  afterAll(async () => {
    try {
      await assertLedgerBalanced(pool);
    } finally {
      await pool.end();
      await admin(`DROP DATABASE IF EXISTS ${name} WITH (FORCE)`);
    }
  }, 30000);

  return pool;
}

module.exports = { useDb, assertLedgerBalanced, testEnv };
