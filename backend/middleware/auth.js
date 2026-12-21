const jwt = require('jsonwebtoken');
const { pool } = require('../db/pool');
const { isUuid } = require('../utils/httpError');
const { REFRESH_DAYS } = require('../auth/tokens');

const refuse = (res, code, error) => res.status(401).json({ error, code });

async function requireAuth(req, res, next) {
  const header = req.headers.authorization || '';
  const token = header.startsWith('Bearer ') ? header.slice(7) : null;
  if (!token) return refuse(res, 'sign_in_again', 'Missing authentication token');

  let payload;
  try {
    payload = jwt.verify(token, process.env.JWT_SECRET, { algorithms: ['HS256'] });
  } catch (err) {
    return refuse(res, err.name === 'TokenExpiredError' ? 'token_expired' : 'sign_in_again', 'Invalid or expired token');
  }
  // Tokens from before devices were tracked can't be revoked, so they end here.
  if (!isUuid(payload.sid)) return refuse(res, 'sign_in_again', 'Please sign in again');

  try {
    const { rows } = await pool.query(
      `SELECT stepped_up_at FROM refresh_tokens
        WHERE id = $1 AND user_id = $2 AND revoked_at IS NULL
          AND created_at > now() - make_interval(days => $3)`,
      [payload.sid, payload.sub, REFRESH_DAYS]
    );
    if (rows.length === 0) return refuse(res, 'sign_in_again', 'This device has been signed out');
    req.user = {
      id: payload.sub,
      phone: payload.phone,
      sessionId: payload.sid,
      steppedUpAt: rows[0].stepped_up_at,
    };
    next();
  } catch (err) {
    next(err);
  }
}

module.exports = { requireAuth };
