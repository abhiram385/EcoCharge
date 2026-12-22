const express = require('express');
const { pool } = require('../db/pool');
const { sendOtpSms } = require('../utils/sms');
const { requireAuth } = require('../middleware/auth');
const { asyncHandler } = require('../middleware/asyncHandler');
const { issueOtp, checkOtp } = require('../auth/otpStore');
const { issueSession, refreshAccess, sha256 } = require('../auth/tokens');
const { HttpError, isUuid } = require('../utils/httpError');

const router = express.Router();

// Off unless explicitly switched on: whoever can read the response can sign in
// as that phone number.
const isDevOtpAllowed = () => process.env.EXPOSE_OTP_IN_RESPONSE === 'true';

function isValidPhone(phone) {
  return typeof phone === 'string' && /^\+?[1-9]\d{7,14}$/.test(phone);
}

async function sendCode(req, res, phone, purpose) {
  const code = await issueOtp(pool, { phone, ip: req.ip, purpose });
  try {
    await sendOtpSms(phone, code);
  } catch (err) {
    console.error('[OTP] Failed to send SMS:', err.message);
    throw new HttpError(502, 'Failed to send OTP. Please try again.');
  }
  res.json({ message: 'OTP sent successfully', devOtp: isDevOtpAllowed() ? code : undefined });
}

const formatUser = (user) => ({
  id: user.id,
  phone: user.phone,
  name: user.name,
  email: user.email,
  walletBalance: Number(user.wallet_balance),
});

// POST /api/auth/request-otp { phone }
router.post('/request-otp', asyncHandler(async (req, res) => {
  const { phone } = req.body;
  if (!isValidPhone(phone)) {
    throw new HttpError(400, 'Enter a valid phone number in international format, e.g. +919876543210');
  }
  await sendCode(req, res, phone, 'login');
}));

// POST /api/auth/verify-otp { phone, code, name?, deviceLabel? }
router.post('/verify-otp', asyncHandler(async (req, res) => {
  const { phone, code, name, deviceLabel } = req.body;
  if (!isValidPhone(phone) || !code) {
    throw new HttpError(400, 'Phone and OTP code are required');
  }
  await checkOtp(pool, { phone, code, purpose: 'login' });

  await pool.query('INSERT INTO users (phone, name) VALUES ($1, $2) ON CONFLICT (phone) DO NOTHING', [
    phone,
    name || null,
  ]);
  const { rows } = await pool.query('SELECT * FROM users WHERE phone = $1', [phone]);
  const session = await issueSession(pool, rows[0], deviceLabel || req.get('user-agent'));

  res.json({ ...session, user: formatUser(rows[0]) });
}));

// POST /api/auth/refresh { refreshToken }
router.post('/refresh', asyncHandler(async (req, res) => {
  const token = req.body.refreshToken ? await refreshAccess(pool, req.body.refreshToken) : null;
  if (!token) return res.status(401).json({ error: 'Please sign in again', code: 'sign_in_again' });
  res.json({ token });
}));

// POST /api/auth/logout { refreshToken } — works even once the access token has expired.
router.post('/logout', asyncHandler(async (req, res) => {
  if (req.body.refreshToken) {
    await pool.query(
      'UPDATE refresh_tokens SET revoked_at = now() WHERE token_hash = $1 AND revoked_at IS NULL',
      [sha256(String(req.body.refreshToken))]
    );
  }
  res.json({ loggedOut: true });
}));

// GET /api/auth/me — rehydrate current user (fixes client-side bootstrap gap)
router.get('/me', requireAuth, asyncHandler(async (req, res) => {
  const { rows } = await pool.query('SELECT * FROM users WHERE id = $1', [req.user.id]);
  if (rows.length === 0) throw new HttpError(401, 'User no longer exists');
  res.json({ user: formatUser(rows[0]) });
}));

// PATCH /api/auth/me { name } — only ever the signed-in person's own name.
router.patch('/me', requireAuth, asyncHandler(async (req, res) => {
  const name = typeof req.body.name === 'string' ? req.body.name.trim() : '';
  if (!name || name.length > 60) throw new HttpError(400, 'Enter a name of up to 60 characters');
  const { rows } = await pool.query('UPDATE users SET name = $1 WHERE id = $2 RETURNING *', [name, req.user.id]);
  res.json({ user: formatUser(rows[0]) });
}));

// POST /api/auth/step-up {}        sends a code to the signed-in phone
// POST /api/auth/step-up { code }  marks this device as freshly verified
router.post('/step-up', requireAuth, asyncHandler(async (req, res) => {
  const { rows } = await pool.query('SELECT phone FROM users WHERE id = $1', [req.user.id]);
  const { phone } = rows[0];
  if (!req.body.code) return sendCode(req, res, phone, 'step_up');

  await checkOtp(pool, { phone, code: req.body.code, purpose: 'step_up' });
  await pool.query('UPDATE refresh_tokens SET stepped_up_at = now() WHERE id = $1', [req.user.sessionId]);
  res.json({ steppedUp: true, validForSeconds: 300 });
}));

// GET /api/auth/devices
router.get('/devices', requireAuth, asyncHandler(async (req, res) => {
  const { rows } = await pool.query(
    `SELECT id, device_label, created_at, last_used_at FROM refresh_tokens
      WHERE user_id = $1 AND revoked_at IS NULL ORDER BY last_used_at DESC`,
    [req.user.id]
  );
  res.json({
    devices: rows.map((r) => ({
      id: r.id,
      label: r.device_label,
      createdAt: r.created_at,
      lastUsedAt: r.last_used_at,
      current: r.id === req.user.sessionId,
    })),
  });
}));

// DELETE /api/auth/devices/:id
router.delete('/devices/:id', requireAuth, asyncHandler(async (req, res) => {
  const result = isUuid(req.params.id)
    ? await pool.query(
        'UPDATE refresh_tokens SET revoked_at = now() WHERE id = $1 AND user_id = $2 AND revoked_at IS NULL',
        [req.params.id, req.user.id]
      )
    : { rowCount: 0 };
  if (result.rowCount === 0) throw new HttpError(404, 'Device not found');
  res.json({ revoked: true });
}));

module.exports = router;
