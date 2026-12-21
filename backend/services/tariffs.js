// Scheduling price changes. A change starts at an IST hour boundary that is
// still in the future, and one of more than 50% has to be confirmed.
const { resolvePrice, hourBoundaryAtOrAfter } = require('./pricing');
const { HttpError } = require('../utils/httpError');

const TARGETS = {
  connectorId: { table: 'connectors', column: 'connector_id', base: 'price_per_kwh' },
  swapPackId: { table: 'swap_packs', column: 'swap_pack_id', base: 'price_per_swap' },
};

const targetOf = (row) =>
  row.connector_id ? { connectorId: row.connector_id } : { swapPackId: row.swap_pack_id };

/// Locks the connector or pack type, so changes to one price queue up.
async function lockTarget(client, target) {
  const key = target.connectorId ? 'connectorId' : 'swapPackId';
  const { table, column, base } = TARGETS[key];
  const { rows } = await client.query(`SELECT ${base} AS base FROM ${table} WHERE id = $1 FOR UPDATE`, [target[key]]);
  return { column, id: target[key], base: Number(rows[0].base) };
}

const earliestStart = (now = new Date()) => hourBoundaryAtOrAfter(new Date(now.getTime() + 1));

async function confirmIfLarge(client, target, base, { price, timeBands, effectiveAt, confirmed }) {
  const current = (await resolvePrice(client, target, base, effectiveAt)).price;
  const large = [price, ...timeBands.map((b) => Number(b.price))].some((p) => Math.abs(p - current) > current * 0.5);
  if (large && !confirmed) {
    throw new HttpError(409, `That changes the price by more than 50% from ₹${current.toFixed(2)}. Confirm to go ahead.`,
      { code: 'confirm_large_change', currentPrice: current });
  }
}

/// Only one approved tariff per start time: the newer one wins.
async function retireSameStart(client, locked, tariff) {
  await client.query(
    `UPDATE tariffs SET status = 'superseded'
      WHERE ${locked.column} = $1 AND id <> $2 AND effective_at = $3 AND approved_at IS NOT NULL`,
    [locked.id, tariff.id, tariff.effective_at]
  );
}

async function createTariff(client, { target, price, effectiveAt, timeBands, userId, approve, confirmed }) {
  const locked = await lockTarget(client, target);
  const earliest = earliestStart();
  if (effectiveAt && effectiveAt < earliest) {
    throw new HttpError(400, 'A price change starts at the next hour at the earliest');
  }
  const startsAt = effectiveAt ? hourBoundaryAtOrAfter(effectiveAt) : earliest;
  await confirmIfLarge(client, target, locked.base, { price, timeBands, effectiveAt: startsAt, confirmed });

  const { rows } = await client.query(
    `INSERT INTO tariffs (${locked.column}, price, effective_at, time_bands, proposed_by, approved_by, approved_at, status)
     VALUES ($1, $2, $3, $4, $5, $6, CASE WHEN $6::uuid IS NULL THEN NULL ELSE now() END, $7) RETURNING *`,
    [locked.id, price, startsAt, JSON.stringify(timeBands), userId, approve ? userId : null,
      approve ? 'scheduled' : 'proposed']
  );
  if (approve) await retireSameStart(client, locked, rows[0]);
  return rows[0];
}

async function approveTariff(client, id, { userId, confirmed }) {
  const found = (await client.query('SELECT * FROM tariffs WHERE id = $1', [id])).rows[0];
  const locked = await lockTarget(client, targetOf(found));
  // Read again now that the target is locked: someone may have just decided it.
  const tariff = (await client.query('SELECT * FROM tariffs WHERE id = $1 FOR UPDATE', [id])).rows[0];
  if (tariff.status !== 'proposed') throw new HttpError(409, 'This proposal has already been decided');

  const earliest = earliestStart();
  const startsAt = tariff.effective_at < earliest ? earliest : tariff.effective_at;
  await confirmIfLarge(client, targetOf(tariff), locked.base, {
    price: Number(tariff.price), timeBands: tariff.time_bands, effectiveAt: startsAt, confirmed,
  });
  const { rows } = await client.query(
    `UPDATE tariffs SET status = 'scheduled', approved_by = $2, approved_at = now(), effective_at = $3
      WHERE id = $1 RETURNING *`,
    [id, userId, startsAt]
  );
  await retireSameStart(client, locked, rows[0]);
  return rows[0];
}

/// Keeps the status column current. Prices never depend on this having run.
async function activateTariffs(pool, now = new Date()) {
  const { rowCount } = await pool.query(
    "UPDATE tariffs SET status = 'active' WHERE status = 'scheduled' AND effective_at <= $1",
    [now]
  );
  await pool.query(
    `UPDATE tariffs t SET status = 'superseded'
      WHERE t.status = 'active' AND EXISTS (
        SELECT 1 FROM tariffs n
         WHERE n.status = 'active' AND n.effective_at > t.effective_at
           AND n.connector_id IS NOT DISTINCT FROM t.connector_id
           AND n.swap_pack_id IS NOT DISTINCT FROM t.swap_pack_id)`
  );
  return rowCount;
}

module.exports = { createTariff, approveTariff, activateTariffs, earliestStart };
