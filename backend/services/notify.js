// In-app notifications, optionally also sent as SMS by a background sweep.
const { sendSms, toE164 } = require('../utils/sms');

// kind -> the preference that switches it off.
const PREFERENCE = {
  booking_cancelled: 'booking_updates',
  no_show: 'booking_updates',
  low_stock: 'low_stock',
  payout: 'payouts',
  review: 'reviews',
};

async function notify(db, userId, { kind, title, body, audience = 'customer' }) {
  const { rows } = await db.query('SELECT * FROM notification_preferences WHERE user_id = $1', [userId]);
  const prefs = rows[0];
  const column = PREFERENCE[kind];
  if (prefs && column && prefs[column] === false) return;
  await db.query(
    'INSERT INTO notifications (user_id, kind, title, body, send_sms, audience) VALUES ($1, $2, $3, $4, $5, $6)',
    [userId, kind, title, body, prefs ? prefs.sms : true, audience]
  );
}

/// The owners of an organisation, and any manager assigned to this outlet.
async function notifyOutletTeam(db, { orgId, stationId = null, swapPointId = null }, message) {
  const { rows } = await db.query(
    `SELECT DISTINCT m.user_id FROM org_members m
       LEFT JOIN member_outlets mo ON mo.member_id = m.id
      WHERE m.org_id = $1 AND m.status = 'active'
        AND (m.role = 'retailer' OR mo.station_id = $2 OR mo.swap_point_id = $3)`,
    [orgId, stationId, swapPointId]
  );
  for (const row of rows) await notify(db, row.user_id, { ...message, audience: 'retailer' });
}

/// Sends the SMS copy of notifications not yet sent. Claimed first, so two
/// runs never text someone twice.
async function sendPendingSms(pool) {
  const { rows } = await pool.query(
    `UPDATE notifications n SET sms_sent_at = now()
       FROM users u
      WHERE u.id = n.user_id AND n.id IN (
        SELECT id FROM notifications WHERE send_sms AND sms_sent_at IS NULL
         ORDER BY created_at LIMIT 20 FOR UPDATE SKIP LOCKED)
      RETURNING n.body, u.phone`
  );
  for (const row of rows) {
    try {
      await sendSms(toE164(row.phone), `EcoCharge: ${row.body}`);
    } catch (err) {
      console.error('[notify] SMS failed:', err.message);
    }
  }
  return rows.length;
}

module.exports = { notify, notifyOutletTeam, sendPendingSms };
