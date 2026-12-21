// Holds, check-in and no-shows. Every deadline is worked out from the slot
// times, so a sweep that runs late reaches the same answer.
const { withTransaction } = require('../db/tx');
const { lockWallet, postSale } = require('./wallet');
const { notify } = require('./notify');
const { toPaise } = require('../ledger/ledger');
const { HttpError } = require('../utils/httpError');

const WINDOW_MINUTES = 15;

const holdFor = (orgHold) => Number(orgHold ?? process.env.BOOKING_HOLD_AMOUNT ?? 50);

const windowEnd = (booking) => new Date(new Date(booking.slot_start).getTime() + WINDOW_MINUTES * 60000);
const windowStart = (booking) => new Date(new Date(booking.slot_start).getTime() - WINDOW_MINUTES * 60000);

async function lockBooking(client, id) {
  const { rows } = await client.query(
    `SELECT b.*, s.org_id, s.name AS station_name, o.no_show_fee,
            EXISTS (SELECT 1 FROM charging_sessions cs WHERE cs.booking_id = b.id) AS used
       FROM bookings b JOIN stations s ON s.id = b.station_id
       LEFT JOIN retailer_orgs o ON o.id = s.org_id
      WHERE b.id = $1 FOR UPDATE OF b`,
    [id]
  );
  return rows[0];
}

/// No fee if the rider couldn't have used the connector anyway.
async function connectorWasBlocked(client, booking) {
  const { rows } = await client.query(
    `SELECT 1 FROM connectors WHERE id = $1 AND status IN ('offline', 'maintenance')
     UNION ALL
     SELECT 1 FROM charging_sessions
      WHERE connector_id = $1 AND user_id <> $2 AND started_at < $4 AND COALESCE(stopped_at, 'infinity') > $3`,
    [booking.connector_id, booking.user_id, booking.slot_start, windowEnd(booking)]
  );
  return rows.length > 0;
}

/// Marks a locked booking as missed, releases the hold and takes any fee.
async function applyNoShow(client, booking) {
  await client.query("UPDATE bookings SET status = 'no_show', hold_amount = 0 WHERE id = $1", [booking.id]);
  let fee = Math.min(toPaise(booking.no_show_fee || 0), toPaise(booking.hold_amount || 0));
  if (fee > 0 && (await connectorWasBlocked(client, booking))) fee = 0;
  if (fee > 0) {
    const wallet = await lockWallet(client, booking.user_id);
    fee = Math.min(fee, Math.max(0, wallet.spendable));
    await postSale(client, {
      userId: booking.user_id, paise: fee, orgId: booking.org_id, stationId: booking.station_id,
      key: `noshow:${booking.id}`, referenceType: 'booking', referenceId: booking.id,
      walletType: 'no_show_fee', reference: 'no_show',
    });
  }
  await notify(client, booking.user_id, {
    kind: 'no_show',
    title: 'Missed booking',
    body: `You missed your slot at ${booking.station_name}. ${fee > 0 ? `A ₹${(fee / 100).toFixed(2)} fee was charged.` : 'No fee was charged.'}`,
  });
  return fee / 100;
}

/// A partner marking a no-show by hand, allowed only once the window has passed.
function markNoShow(pool, bookingId, now = new Date()) {
  return withTransaction(pool, async (client) => {
    const booking = await lockBooking(client, bookingId);
    if (booking.status !== 'confirmed') throw new HttpError(409, `This booking is already ${booking.status}`);
    if (booking.checked_in_at || booking.used) throw new HttpError(409, 'The rider has checked in');
    if (now < windowEnd(booking)) {
      throw new HttpError(409, 'The rider still has time: wait until 15 minutes after the slot starts');
    }
    return applyNoShow(client, booking);
  });
}

function checkIn(pool, bookingId, now = new Date()) {
  return withTransaction(pool, async (client) => {
    const booking = await lockBooking(client, bookingId);
    if (booking.status !== 'confirmed') throw new HttpError(409, `This booking is ${booking.status}`);
    if (booking.checked_in_at) return booking;
    if (now < windowStart(booking) || now > windowEnd(booking)) {
      throw new HttpError(409, 'Check-in is open from 15 minutes before to 15 minutes after the slot starts');
    }
    const { rows } = await client.query('UPDATE bookings SET checked_in_at = now() WHERE id = $1 RETURNING *', [bookingId]);
    return { ...booking, ...rows[0] };
  });
}

/// A rider cancelling. Once the window has passed it is a missed slot, whether
/// or not the sweep has run yet. Returns the booking row, or null if there is
/// no confirmed booking of theirs with that id.
function cancelByRider(pool, bookingId, userId, now = new Date()) {
  return withTransaction(pool, async (client) => {
    const booking = await lockBooking(client, bookingId);
    if (!booking || booking.user_id !== userId || booking.status !== 'confirmed') return null;
    const missed = booking.hold_amount !== null && !booking.checked_in_at && !booking.used && now >= windowEnd(booking);
    if (missed) {
      await applyNoShow(client, booking);
      return { ...booking, status: 'no_show' };
    }
    const { rows } = await client.query(
      `UPDATE bookings SET status = 'cancelled', hold_amount = CASE WHEN hold_amount IS NULL THEN NULL ELSE 0 END
        WHERE id = $1 RETURNING *`,
      [bookingId]
    );
    return rows[0];
  });
}

/// Automatic no-shows, and tidying up slots that were checked in but never used.
/// Bookings from before holds existed (hold_amount NULL) are left alone.
async function sweepBookings(pool, now = new Date()) {
  const due = await pool.query(
    `SELECT b.id FROM bookings b
      WHERE b.status = 'confirmed' AND b.hold_amount IS NOT NULL AND b.checked_in_at IS NULL
        AND b.slot_start <= $1::timestamptz - make_interval(mins => $2)
        AND NOT EXISTS (SELECT 1 FROM charging_sessions cs WHERE cs.booking_id = b.id)`,
    [now, WINDOW_MINUTES]
  );
  let missed = 0;
  for (const { id } of due.rows) {
    await withTransaction(pool, async (client) => {
      const booking = await lockBooking(client, id);
      if (booking.status !== 'confirmed' || booking.checked_in_at || booking.used) return;
      await applyNoShow(client, booking);
      missed += 1;
    });
  }
  await pool.query(
    `UPDATE bookings b SET status = 'completed', hold_amount = 0
      WHERE b.status = 'confirmed' AND b.hold_amount IS NOT NULL AND b.checked_in_at IS NOT NULL AND b.slot_end <= $1
        AND NOT EXISTS (SELECT 1 FROM charging_sessions cs WHERE cs.booking_id = b.id AND cs.status = 'active')`,
    [now]
  );
  return missed;
}

module.exports = { sweepBookings, markNoShow, checkIn, cancelByRider, holdFor, windowStart, windowEnd, WINDOW_MINUTES };
