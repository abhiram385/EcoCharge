// Users, organisations and outlets for integration tests.
let phoneSeq = 0;
const nextPhone = () => `+9198${String(10000000 + (phoneSeq += 1))}`;

async function createUser(pool, { name = 'Test User', balance = 0, phone = nextPhone() } = {}) {
  const { rows } = await pool.query('INSERT INTO users (phone, name) VALUES ($1, $2) RETURNING *', [phone, name]);
  if (balance > 0) await credit(pool, rows[0].id, balance);
  return rows[0];
}

/// Puts money in a wallet the way a top-up does, so the ledger agrees.
async function credit(pool, userId, rupees) {
  const { postJournal } = require('../ledger/ledger');
  const { withTransaction } = require('../db/tx');
  await withTransaction(pool, (client) =>
    postJournal(client, {
      kind: 'topup',
      key: `test-topup:${userId}:${Math.random()}`,
      entries: [
        { account: 'gateway_clearing', debit: rupees * 100 },
        { account: 'rider_wallet', owner: userId, credit: rupees * 100 },
      ],
    }));
}

async function signIn(pool, user, { steppedUp = false } = {}) {
  const { issueSession } = require('../auth/tokens');
  const session = await issueSession(pool, user, 'test');
  const sessionId = require('jsonwebtoken').decode(session.token).sid;
  if (steppedUp) {
    await pool.query('UPDATE refresh_tokens SET stepped_up_at = now() WHERE id = $1', [sessionId]);
  }
  return { ...session, sessionId, auth: { Authorization: `Bearer ${session.token}` } };
}

async function createStation(pool, orgId = null, { price = 20, power = 50, name = 'Test Station' } = {}) {
  const station = (await pool.query(
    `INSERT INTO stations (name, address, city, latitude, longitude, org_id, status)
     VALUES ($1, 'Road 1', 'Hyderabad', 17.4, 78.4, $2, 'live') RETURNING *`,
    [name, orgId]
  )).rows[0];
  const connector = (await pool.query(
    `INSERT INTO connectors (station_id, connector_type, power_kw, price_per_kwh)
     VALUES ($1, 'CCS2', $2, $3) RETURNING *`,
    [station.id, power, price]
  )).rows[0];
  return { station, connector };
}

async function createSwapPoint(pool, orgId = null, { price = 150, charged = 3, total = 4 } = {}) {
  const swapPoint = (await pool.query(
    `INSERT INTO swap_points (name, address, city, latitude, longitude, org_id, status)
     VALUES ('Test Swap', 'Road 2', 'Hyderabad', 17.41, 78.41, $1, 'live') RETURNING *`,
    [orgId]
  )).rows[0];
  const packType = (await pool.query(
    `INSERT INTO swap_packs (swap_point_id, pack_type, capacity_kwh, price_per_swap, available_count, total_count)
     VALUES ($1, 'Type2', 3.5, $2, $3, $4) RETURNING *`,
    [swapPoint.id, price, charged, total]
  )).rows[0];
  return { swapPoint, packType };
}

async function createVehicle(pool, userId, { level = 20, type = 'CCS2', capacity = 40, swapCapable = false } = {}) {
  return (await pool.query(
    `INSERT INTO vehicles (user_id, make, model, connector_type, reg_number, battery_capacity_kwh, battery_level_pct, swap_capable)
     VALUES ($1, 'Tata', 'Nexon', $2, 'TS 09 AB 1234', $3, $4, $5) RETURNING *`,
    [userId, type, capacity, level, swapCapable]
  )).rows[0];
}

async function addMember(pool, orgId, user, role, outlets = {}) {
  const member = (await pool.query(
    `INSERT INTO org_members (org_id, user_id, invited_phone, role, status, joined_at)
     VALUES ($1, $2, $3, $4, 'active', now()) RETURNING *`,
    [orgId, user.id, user.phone, role]
  )).rows[0];
  if (outlets.stationId) {
    await pool.query('INSERT INTO member_outlets (member_id, station_id) VALUES ($1, $2)', [member.id, outlets.stationId]);
  }
  if (outlets.swapPointId) {
    await pool.query('INSERT INTO member_outlets (member_id, swap_point_id) VALUES ($1, $2)', [member.id, outlets.swapPointId]);
  }
  return member;
}

/// One organisation with an owner, a manager, a station and a swap point.
async function createOrg(pool, label, { commissionBps = 1000 } = {}) {
  const org = (await pool.query(
    `INSERT INTO retailer_orgs (legal_name, display_name, outlet_kinds, status, commission_bps, razorpay_linked_account_id)
     VALUES ($1, $1, ARRAY['charging','swap','service_desk'], 'active', $2, $3) RETURNING *`,
    [`Org ${label}`, commissionBps, `acc_test_${label}`]
  )).rows[0];
  const { station, connector } = await createStation(pool, org.id, { name: `${label} Station` });
  const { swapPoint, packType } = await createSwapPoint(pool, org.id);
  const owner = await createUser(pool, { name: `${label} Owner` });
  const manager = await createUser(pool, { name: `${label} Manager` });
  const ownerMember = await addMember(pool, org.id, owner, 'retailer');
  const managerMember = await addMember(pool, org.id, manager, 'retail_manager', {
    stationId: station.id,
    swapPointId: swapPoint.id,
  });
  return {
    org, station, connector, swapPoint, packType, owner, manager, ownerMember, managerMember,
    ownerSession: await signIn(pool, owner, { steppedUp: true }),
    managerSession: await signIn(pool, manager, { steppedUp: true }),
  };
}

async function createRider(pool, { balance = 1000, name = 'Ravi Kumar', level = 20 } = {}) {
  const user = await createUser(pool, { name, balance });
  const vehicle = await createVehicle(pool, user.id, { level });
  return { user, vehicle, session: await signIn(pool, user) };
}

/// Moves a session's start into the past, as if it had been charging that long.
const rewind = (pool, sessionId, minutes) =>
  pool.query(
    'UPDATE charging_sessions SET started_at = now() - make_interval(mins => $2) WHERE id = $1',
    [sessionId, minutes]
  );

module.exports = {
  nextPhone, createUser, credit, signIn, createStation, createSwapPoint, createVehicle,
  addMember, createOrg, createRider, rewind,
};
