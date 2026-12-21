require('dotenv').config();
const fs = require('fs');
const path = require('path');

const MIGRATIONS_DIR = path.join(__dirname, 'migrations');

/// Applies every pending migration on the given client, each in its own
/// transaction. `upTo` stops after that file (used to test upgrades).
async function migrate(client, { log = console.log, upTo } = {}) {
  await client.query(`
    CREATE TABLE IF NOT EXISTS schema_migrations (
      version TEXT PRIMARY KEY,
      applied_at TIMESTAMPTZ NOT NULL DEFAULT now()
    )
  `);

  const applied = new Set(
    (await client.query('SELECT version FROM schema_migrations')).rows.map((r) => r.version)
  );

  const pending = fs
    .readdirSync(MIGRATIONS_DIR)
    .filter((f) => f.endsWith('.sql'))
    .sort()
    .filter((f) => !applied.has(f) && (!upTo || f <= upTo));
  if (pending.length === 0) {
    log('No pending migrations.');
    return;
  }

  for (const file of pending) {
    const sql = fs.readFileSync(path.join(MIGRATIONS_DIR, file), 'utf8');
    log(`Applying ${file}...`);
    try {
      await client.query('BEGIN');
      await client.query(sql);
      await client.query('INSERT INTO schema_migrations (version) VALUES ($1)', [file]);
      await client.query('COMMIT');
    } catch (err) {
      await client.query('ROLLBACK');
      log(`Migration ${file} failed and was rolled back: ${err.message}`);
      throw err;
    }
  }

  log(`Applied ${pending.length} migration(s).`);
}

async function run() {
  const { pool } = require('./pool');
  const client = await pool.connect();
  try {
    await migrate(client);
  } finally {
    client.release();
    await pool.end();
  }
}

if (require.main === module) {
  run().catch((err) => {
    console.error('Migration run aborted:', err.message);
    process.exit(1);
  });
}

module.exports = { migrate };
