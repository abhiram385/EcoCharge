// A short access token, and a long refresh token kept (hashed) per device so it
// can be revoked.
const crypto = require('crypto');
const jwt = require('jsonwebtoken');

const REFRESH_DAYS = 30;

const sha256 = (value) => crypto.createHash('sha256').update(value).digest('hex');

function signAccess({ userId, phone, sessionId }) {
  return jwt.sign({ sub: userId, phone, sid: sessionId }, process.env.JWT_SECRET, {
    algorithm: 'HS256',
    expiresIn: process.env.ACCESS_TOKEN_TTL || '15m',
  });
}

async function issueSession(db, user, deviceLabel) {
  const refreshToken = crypto.randomBytes(32).toString('base64url');
  const { rows } = await db.query(
    'INSERT INTO refresh_tokens (user_id, device_label, token_hash) VALUES ($1, $2, $3) RETURNING id',
    [user.id, deviceLabel ? String(deviceLabel).slice(0, 120) : null, sha256(refreshToken)]
  );
  return {
    token: signAccess({ userId: user.id, phone: user.phone, sessionId: rows[0].id }),
    refreshToken,
  };
}

/// A new access token for a live refresh token, or null.
async function refreshAccess(db, refreshToken) {
  const { rows } = await db.query(
    `UPDATE refresh_tokens rt SET last_used_at = now()
       FROM users u
      WHERE rt.token_hash = $1 AND rt.revoked_at IS NULL AND u.id = rt.user_id
        AND rt.created_at > now() - make_interval(days => $2)
      RETURNING rt.id, u.id AS user_id, u.phone`,
    [sha256(String(refreshToken)), REFRESH_DAYS]
  );
  if (rows.length === 0) return null;
  return signAccess({ userId: rows[0].user_id, phone: rows[0].phone, sessionId: rows[0].id });
}

module.exports = { issueSession, refreshAccess, signAccess, sha256, REFRESH_DAYS };
