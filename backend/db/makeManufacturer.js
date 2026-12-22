// Gives an existing user access to the manufacturer console:
//   npm run db:make-manufacturer -- +919876543210
require('dotenv').config();
const { pool } = require('./pool');

async function run() {
  const phone = process.argv[2];
  if (!phone) throw new Error('Usage: npm run db:make-manufacturer -- <phone as used to sign in>');
  const { rows } = await pool.query(
    `INSERT INTO manufacturers (user_id) SELECT id FROM users WHERE phone = $1
     ON CONFLICT DO NOTHING RETURNING user_id`,
    [phone]
  );
  console.log(rows.length ? `${phone} is now a manufacturer.` : 'No change: unknown number, or already a manufacturer.');
  await pool.end();
}

run().catch((err) => {
  console.error(err.message);
  process.exit(1);
});
