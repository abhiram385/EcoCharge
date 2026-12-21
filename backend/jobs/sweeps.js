// Background work as plain functions of `now`. Each one is safe to run twice and
// works from timestamps, so a server that slept for hours catches up correctly.
const { computeCharge } = require('../utils/sessionMath');
const { finalizeSession } = require('../utils/sessionFinalize');
const { sendPendingSms } = require('../services/notify');
const { sweepBookings } = require('../services/bookings');
const { activateTariffs } = require('../services/tariffs');
const { chargePlatformPacks } = require('../services/inventory');
const { processExports } = require('../services/exports');

/// Ends sessions that have reached their target, billed up to that moment.
async function autoStopSessions(pool, now = new Date()) {
  const { rows } = await pool.query(
    `SELECT cs.*, c.power_kw, c.price_per_kwh
       FROM charging_sessions cs JOIN connectors c ON c.id = cs.connector_id
      WHERE cs.status = 'active'`
  );
  let stopped = 0;
  for (const row of rows) {
    const charge = computeCharge(row, now);
    if (!charge.reachedTarget) continue;
    const result = await finalizeSession(pool, {
      sessionId: row.id,
      userId: row.user_id,
      connectorId: row.connector_id,
      energyKwh: charge.energyKwh,
      cost: charge.cost,
      stoppedAt: charge.targetReachedAt,
      stopReason: 'target_reached',
    });
    if (result.ok) stopped += 1;
  }
  return stopped;
}

const MINUTE_SWEEPS = [
  ['auto-stop', autoStopSessions],
  ['bookings', sweepBookings],
  ['tariffs', activateTariffs],
  ['platform-packs', chargePlatformPacks],
  ['exports', processExports],
  ['notifications', sendPendingSms],
];

/// Runs every minute-level sweep; one failing doesn't stop the others.
async function runMinuteSweeps(pool, now = new Date()) {
  for (const [name, sweep] of MINUTE_SWEEPS) {
    try {
      await sweep(pool, now);
    } catch (err) {
      console.error(`[jobs] ${name} failed:`, err.message);
    }
  }
}

module.exports = { autoStopSessions, runMinuteSweeps, MINUTE_SWEEPS };
