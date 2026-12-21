// Battery packs, one row each. Callers lock the pack-type rows first and the
// pack second, always in that order, so two changes can't deadlock.
const crypto = require('crypto');
const { notifyOutletTeam } = require('./notify');
const { HttpError } = require('../utils/httpError');

const minHealthPct = () => Number(process.env.PACK_MIN_SOH_PCT || 80);
const lowStockAt = () => Number(process.env.LOW_STOCK_THRESHOLD || 2);

/// Locks pack types in id order and returns their rows keyed by id.
async function lockPackTypes(client, ids) {
  const { rows } = await client.query(
    'SELECT * FROM swap_packs WHERE id = ANY($1) ORDER BY id FOR UPDATE',
    [[...new Set(ids.filter(Boolean))]]
  );
  return new Map(rows.map((r) => [r.id, r]));
}

async function recordMovement(client, packId, from, to, actor) {
  await client.query(
    'INSERT INTO pack_movements (pack_id, from_state, to_state, actor_user_id) VALUES ($1, $2, $3, $4)',
    [packId, from, to, actor]
  );
}

async function movePack(client, pack, to, actor, { swapPointId, swapPackId, healthPct } = {}) {
  const { rows } = await client.query(
    `UPDATE packs SET state = $2, swap_point_id = $3, swap_pack_id = $4, state_of_health_pct = $5, updated_at = now()
      WHERE id = $1 RETURNING *`,
    [pack.id, to, swapPointId || pack.swap_point_id, swapPackId || pack.swap_pack_id,
      healthPct ?? pack.state_of_health_pct]
  );
  await recordMovement(client, pack.id, pack.state, to, actor);
  return rows[0];
}

/// Tells the team when a pack type has just run low.
async function alertLowStock(client, before) {
  const { rows } = await client.query(
    `SELECT p.pack_type, p.available_count, sp.id AS swap_point_id, sp.name, sp.org_id
       FROM swap_packs p JOIN swap_points sp ON sp.id = p.swap_point_id WHERE p.id = $1`,
    [before.id]
  );
  const now = rows[0];
  if (!now.org_id || now.available_count > lowStockAt() || before.available_count <= lowStockAt()) return;
  await notifyOutletTeam(client, { orgId: now.org_id, swapPointId: now.swap_point_id }, {
    kind: 'low_stock',
    title: 'Low stock',
    body: `${now.name}: ${now.available_count} charged ${now.pack_type} packs left.`,
  });
}

/// The pack this vehicle took out last is the one that comes back.
async function lastPackOut(db, userId, vehicleId) {
  const { rows } = await db.query(
    `SELECT p.id, p.swap_pack_id FROM swap_transactions t JOIN packs p ON p.id = t.pack_out_id
      WHERE t.user_id = $1 AND t.vehicle_id = $2 ORDER BY t.created_at DESC, t.id LIMIT 1`,
    [userId, vehicleId]
  );
  return rows[0] || null;
}

/// The trade at a swap: the rider takes a charged pack and leaves theirs.
/// `packType` is the locked swap_packs row plus org_id.
async function exchange(client, { packType, userId, last }) {
  const out = (await client.query(
    `SELECT * FROM packs
      WHERE swap_pack_id = $1 AND state = 'charged' AND NOT flagged_stolen AND state_of_health_pct >= $2
      ORDER BY updated_at, serial LIMIT 1 FOR UPDATE SKIP LOCKED`,
    [packType.id, minHealthPct()]
  )).rows[0];
  if (!out) return null;
  await movePack(client, out, 'in_vehicle', userId);

  let incoming = null;
  if (last) {
    const held = (await client.query("SELECT * FROM packs WHERE id = $1 AND state = 'in_vehicle' FOR UPDATE", [last.id])).rows[0];
    if (held) {
      const fit = !held.flagged_stolen && held.state_of_health_pct >= minHealthPct();
      incoming = await movePack(client, held, fit ? 'charging' : 'quarantined', userId, {
        swapPointId: packType.swap_point_id, swapPackId: packType.id,
      });
    }
  }
  // EcoCharge's own points have nobody to scan returns in, so an unknown pack
  // is registered as it arrives. At partner points the operator scans it.
  if (!incoming && !packType.org_id) {
    incoming = (await client.query(
      `INSERT INTO packs (serial, swap_point_id, swap_pack_id, state) VALUES ($1, $2, $3, 'charging') RETURNING *`,
      [`UNREG-${crypto.randomBytes(6).toString('hex').toUpperCase()}`, packType.swap_point_id, packType.id]
    )).rows[0];
    await recordMovement(client, incoming.id, null, 'charging', userId);
  }
  await alertLowStock(client, packType);
  return { outId: out.id, inId: incoming?.id || null };
}

const refuse = (message) => new HttpError(409, message);

/// A partner's scan of one pack. `point` and `packType` say where it is being
/// received; both are already checked to belong to the caller.
async function scan(client, { serial, action, actor, healthPct, seen, swapPointId, swapPackId }) {
  const packId = seen?.id;
  const types = await lockPackTypes(client, [seen?.swap_pack_id, swapPackId]);

  if (!packId) {
    if (action !== 'receive') throw new HttpError(404, 'Not found');
    const state = healthPct !== null && healthPct < minHealthPct() ? 'quarantined' : 'charging';
    const { rows } = await client.query(
      `INSERT INTO packs (serial, swap_point_id, swap_pack_id, state, state_of_health_pct)
       VALUES ($1, $2, $3, $4, $5) ON CONFLICT (serial) DO NOTHING RETURNING *`,
      [serial, swapPointId, swapPackId, state, healthPct ?? 100]
    );
    if (rows.length === 0) throw refuse('This pack has just been scanned');
    await recordMovement(client, rows[0].id, null, state, actor);
    return rows[0];
  }

  const pack = (await client.query('SELECT * FROM packs WHERE id = $1 FOR UPDATE', [packId])).rows[0];
  const health = healthPct ?? pack.state_of_health_pct;
  const unfit = health < minHealthPct();
  // Permission was checked against where the pack was. If it has moved or
  // changed since, someone else got there first.
  if (pack.state !== seen.state || pack.swap_point_id !== seen.swap_point_id) {
    throw refuse('This pack has just been scanned');
  }
  if (pack.state === 'retired') throw refuse('This pack is retired');

  let to;
  let move = {};
  if (action === 'receive') {
    const here = swapPointId || pack.swap_point_id;
    if (pack.state !== 'in_vehicle' && here === pack.swap_point_id) throw refuse('This pack is already in stock here');
    to = pack.flagged_stolen || unfit || pack.state === 'quarantined' ? 'quarantined' : 'charging';
    move = { swapPointId: here, swapPackId: swapPackId || pack.swap_pack_id };
  } else if (action === 'mark_charged') {
    if (pack.flagged_stolen) throw refuse('This pack is flagged stolen and can never be released');
    if (pack.state !== 'charging') throw refuse(`Only a charging pack can be marked charged; this one is ${pack.state}`);
    to = unfit ? 'quarantined' : 'charged';
  } else if (action === 'quarantine') {
    if (pack.state === 'quarantined') throw refuse('This pack is already in quarantine');
    to = 'quarantined';
  } else {
    if (pack.state === 'in_vehicle') throw refuse('This pack is out in a vehicle');
    to = 'retired';
  }

  const updated = await movePack(client, pack, to, actor, { ...move, healthPct: health });
  const before = types.get(pack.swap_pack_id);
  if (before) await alertLowStock(client, before);
  return updated;
}

/// Marks a pack stolen for good and pulls it from stock if it is on a shelf.
async function flagStolen(client, packId, actor) {
  const seen = (await client.query('SELECT swap_pack_id FROM packs WHERE id = $1', [packId])).rows[0];
  if (!seen) throw new HttpError(404, 'Not found');
  await lockPackTypes(client, [seen.swap_pack_id]);
  const pack = (await client.query('SELECT * FROM packs WHERE id = $1 FOR UPDATE', [packId])).rows[0];
  const to = ['in_vehicle', 'retired'].includes(pack.state) ? pack.state : 'quarantined';
  const { rows } = await client.query(
    'UPDATE packs SET flagged_stolen = TRUE, state = $2, updated_at = now() WHERE id = $1 RETURNING *',
    [packId, to]
  );
  if (to !== pack.state) await recordMovement(client, packId, pack.state, to, actor);
  return rows[0];
}

/// At EcoCharge's own points, a returned pack is charged after a set time.
async function chargePlatformPacks(pool, now = new Date()) {
  const minutes = Number(process.env.PLATFORM_PACK_CHARGE_MINUTES || 60);
  const { rows } = await pool.query(
    `UPDATE packs p SET state = 'charged', updated_at = $1
       FROM swap_points sp
      WHERE sp.id = p.swap_point_id AND sp.org_id IS NULL AND p.state = 'charging'
        AND NOT p.flagged_stolen AND p.state_of_health_pct >= $2
        AND p.updated_at <= $1::timestamptz - make_interval(mins => $3)
      RETURNING p.id`,
    [now, minHealthPct(), minutes]
  );
  for (const row of rows) await recordMovement(pool, row.id, 'charging', 'charged', null);
  return rows.length;
}

module.exports = { exchange, lastPackOut, scan, flagStolen, chargePlatformPacks, lockPackTypes, minHealthPct, lowStockAt };
