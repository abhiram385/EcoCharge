const { computeBatteryPct } = require('./batterySimulation');
const { lockWallet, postSale } = require('../services/wallet');
const { toPaise, fromPaise } = require('../ledger/ledger');

/// Ends a session and takes payment, exactly once.
///
/// With partial = true (a force stop) the session ends even if the wallet can't
/// cover it: what can be taken is taken and the rest is recorded as unpaid.
/// afterwards(client, session) runs inside the same transaction.
async function finalizeSession(pool, {
  sessionId, userId, connectorId, energyKwh, cost,
  status = 'completed', stoppedAt = null, stopReason = null, stoppedBy = null,
  partial = false, afterwards = null,
}) {
  const client = await pool.connect();
  try {
    await client.query('BEGIN');

    const wallet = await lockWallet(client, userId, { exceptSessionId: sessionId });
    const costPaise = toPaise(cost);
    let chargePaise = costPaise;
    if (wallet.spendable < costPaise) {
      if (!partial) {
        await client.query('ROLLBACK');
        return {
          ok: false,
          error: 'Insufficient wallet balance. Please top up.',
          cost,
          balance: Math.max(0, wallet.spendable) / 100,
        };
      }
      chargePaise = Math.max(0, wallet.spendable);
    }

    const updatedSession = await client.query(
      `UPDATE charging_sessions
       SET status = $1, stopped_at = COALESCE($2, now()), energy_kwh = $3, cost = $4,
           unpaid_amount = $5, stop_reason = $6, stopped_by = $7
       WHERE id = $8 AND status = 'active' RETURNING *`,
      [status, stoppedAt, energyKwh.toFixed(3), fromPaise(chargePaise),
        fromPaise(costPaise - chargePaise), stopReason, stoppedBy, sessionId]
    );

    if (updatedSession.rows.length === 0) {
      // Someone else (a concurrent poll/stop) already finalized this session
      // between our read and this write. Do not debit the wallet again.
      await client.query('ROLLBACK');
      return { ok: false, error: 'Session already finalized', alreadyFinalized: true };
    }
    const session = updatedSession.rows[0];

    await postSale(client, {
      userId,
      paise: chargePaise,
      orgId: session.org_id || null,
      stationId: session.station_id || null,
      key: `session:${sessionId}`,
      referenceType: 'session',
      referenceId: sessionId,
      walletType: 'charge_debit',
      reference: 'charging_session',
      sessionId,
    });

    await client.query("UPDATE connectors SET status = 'available' WHERE id = $1 AND status = 'occupied'", [connectorId]);
    if (session.booking_id) {
      await client.query(
        `UPDATE bookings SET status = 'completed', hold_amount = 0 WHERE id = $1 AND status = 'confirmed'`,
        [session.booking_id]
      );
    }

    if (session.vehicle_id) {
      const finalPct = Math.round(
        computeBatteryPct(session.start_battery_pct, session.energy_kwh, session.battery_capacity_kwh)
      );
      await client.query('UPDATE vehicles SET battery_level_pct = $1 WHERE id = $2', [finalPct, session.vehicle_id]);
    }

    if (afterwards) await afterwards(client, session);

    await client.query('COMMIT');
    return { ok: true, session };
  } catch (err) {
    await client.query('ROLLBACK');
    throw err;
  } finally {
    client.release();
  }
}

module.exports = { finalizeSession };
