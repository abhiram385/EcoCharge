// Login and step-up codes: stored only as keyed hashes, rate limited per phone
// and per IP, and a phone is locked after repeated wrong tries. Everything is
// counted in Postgres so limits survive a restart.
const crypto = require('crypto');
const { generateOtp } = require('../utils/otp');
const { HttpError } = require('../utils/httpError');
const { withTransaction } = require('../db/tx');

const PER_PHONE_PER_10_MIN = 3;
const PER_IP_PER_HOUR = 10;
const MAX_WRONG_TRIES = 5;
const LOCK_MINUTES = 15;

const hashOtp = (phone, code) =>
  crypto
    .createHmac('sha256', process.env.OTP_PEPPER || process.env.JWT_SECRET)
    .update(`${phone}:${code}`)
    .digest('hex');

const locked = () =>
  new HttpError(429, 'Too many wrong codes. This number is locked for 15 minutes.');

/// Makes and stores a new code, or throws 429.
function issueOtp(pool, { phone, ip, purpose }) {
  return withTransaction(pool, async (client) => {
    // Held to commit, so parallel requests can't all pass the count.
    await client.query('SELECT pg_advisory_xact_lock(hashtext($1))', [`otp-phone:${phone}`]);
    await client.query('SELECT pg_advisory_xact_lock(hashtext($1))', [`otp-ip:${ip}`]);

    const lock = await client.query('SELECT 1 FROM otp_locks WHERE phone = $1 AND locked_until > now()', [phone]);
    if (lock.rows.length > 0) throw locked();

    const { rows } = await client.query(
      `SELECT
         count(*) FILTER (WHERE phone = $1 AND created_at > now() - interval '10 minutes') AS by_phone,
         count(*) FILTER (WHERE request_ip = $2 AND created_at > now() - interval '1 hour') AS by_ip
       FROM otp_codes
       WHERE (phone = $1 OR request_ip = $2) AND created_at > now() - interval '1 hour'`,
      [phone, ip]
    );
    if (Number(rows[0].by_phone) >= PER_PHONE_PER_10_MIN || Number(rows[0].by_ip) >= PER_IP_PER_HOUR) {
      throw new HttpError(429, 'Too many OTP requests. Please try again later.');
    }

    const code = generateOtp();
    const minutes = Number(process.env.OTP_EXPIRY_MINUTES || 5);
    await client.query(
      `INSERT INTO otp_codes (phone, code_hash, purpose, request_ip, expires_at)
       VALUES ($1, $2, $3, $4, now() + make_interval(mins => $5))`,
      [phone, hashOtp(phone, code), purpose, ip, minutes]
    );
    return code;
  });
}

/// Uses up a matching code, or throws 400 (wrong) / 429 (locked).
async function checkOtp(pool, { phone, code, purpose }) {
  const outcome = await withTransaction(pool, async (client) => {
    // The row lock makes guesses for one phone queue up.
    await client.query('INSERT INTO otp_locks (phone) VALUES ($1) ON CONFLICT DO NOTHING', [phone]);
    const lock = await client.query(
      'SELECT failed_attempts, locked_until > now() AS locked FROM otp_locks WHERE phone = $1 FOR UPDATE',
      [phone]
    );
    if (lock.rows[0].locked) return 'locked';

    const used = await client.query(
      `UPDATE otp_codes SET consumed = TRUE
        WHERE id = (SELECT id FROM otp_codes
                     WHERE phone = $1 AND code_hash = $2 AND purpose = $3
                       AND consumed = FALSE AND expires_at > now()
                     ORDER BY created_at DESC LIMIT 1)
        RETURNING id`,
      [phone, hashOtp(phone, String(code)), purpose]
    );
    if (used.rows.length > 0) {
      await client.query('UPDATE otp_locks SET failed_attempts = 0, locked_until = NULL WHERE phone = $1', [phone]);
      return 'ok';
    }

    const failed = lock.rows[0].failed_attempts + 1;
    if (failed >= MAX_WRONG_TRIES) {
      await client.query(
        `UPDATE otp_locks SET failed_attempts = 0, locked_until = now() + make_interval(mins => $2)
          WHERE phone = $1`,
        [phone, LOCK_MINUTES]
      );
      await client.query('UPDATE otp_codes SET consumed = TRUE WHERE phone = $1', [phone]);
      return 'locked';
    }
    await client.query('UPDATE otp_locks SET failed_attempts = $2 WHERE phone = $1', [phone, failed]);
    return 'wrong';
  });

  // Thrown after the commit, so the failed try is kept.
  if (outcome === 'locked') throw locked();
  if (outcome === 'wrong') throw new HttpError(400, 'Invalid or expired OTP');
}

module.exports = { issueOtp, checkOtp, hashOtp };
