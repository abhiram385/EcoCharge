const { useDb } = require('../testing/db');

const pool = useDb();
const request = require('supertest');
const app = require('../app');
const {
  createUser, signIn, createOrg, createRider, createStation,
} = require('../testing/fixtures');

const api = (session, method, url, body) => request(app)[method](`/api${url}`).set(session.auth).send(body);

async function staff() {
  const user = await createUser(pool, { name: 'Staff' });
  await pool.query('INSERT INTO platform_admins (user_id) VALUES ($1)', [user.id]);
  return signIn(pool, user);
}

const application = {
  legalName: 'Volt Traders Pvt Ltd', displayName: 'Volt Traders', address: 'Madhapur',
  outletKinds: ['charging'], gstNumber: '36ABCDE1234F1Z5',
};

test('apply, get approved, add an outlet, get it approved, riders see it', async () => {
  const admin = await staff();
  const owner = await createUser(pool);
  const rider = await createRider(pool);
  let session = await signIn(pool, owner);

  const refused = await api(session, 'post', '/partner/apply', application).expect(403);
  expect(refused.body.code).toBe('step_up_required');
  session = await signIn(pool, owner, { steppedUp: true });
  const orgId = (await api(session, 'post', '/partner/apply', application).expect(201)).body.org.id;
  await api(session, 'post', '/partner/apply', application).expect(409);

  const outlet = { name: 'Volt Madhapur', address: 'Road 9', city: 'Hyderabad', latitude: 17.44, longitude: 78.39 };
  await api(session, 'post', `/partner/orgs/${orgId}/stations`, outlet).expect(409);

  const pending = await api(admin, 'get', '/admin/applications').expect(200);
  expect(pending.body.applications.map((x) => x.id)).toContain(orgId);
  await api(session, 'post', `/admin/applications/${orgId}/approve`).expect(404);
  await api(admin, 'post', `/admin/applications/${orgId}/approve`).expect(200);

  const stationId = (await api(session, 'post', `/partner/orgs/${orgId}/stations`, outlet).expect(201)).body.outlet.id;
  await api(session, 'post', `/partner/stations/${stationId}/submit`).expect(409);
  await api(session, 'post', '/partner/connectors', {
    stationId, connectorType: 'CCS2', powerKw: 60, pricePerKwh: 22,
  }).expect(201);
  await api(session, 'post', `/partner/stations/${stationId}/submit`).expect(200);

  await api(rider.session, 'get', `/stations/${stationId}`).expect(404);
  await api(session, 'patch', `/partner/stations/${stationId}`, { status: 'live' }).expect(409);
  await api(admin, 'post', `/admin/outlets/${stationId}/approve`).expect(200);
  const seen = await api(rider.session, 'get', `/stations/${stationId}`).expect(200);
  expect(seen.body.connectors).toHaveLength(1);

  const audited = await pool.query('SELECT action FROM audit_log WHERE org_id = $1 ORDER BY id', [orgId]);
  expect(audited.rows.map((r) => r.action)).toEqual([
    'org.apply', 'application.approve', 'station.create', 'connector.create', 'station.submit', 'outlet.approve',
  ]);
  await expect(pool.query('DELETE FROM audit_log')).rejects.toThrow(/append-only/);
});

test('a manager joins by phone, runs only assigned outlets, and is out as soon as removed', async () => {
  const org = await createOrg(pool, 'team');
  const other = await createStation(pool, org.org.id, { name: 'Unassigned' });
  const person = await createUser(pool);
  const session = await signIn(pool, person);

  const invite = await api(org.ownerSession, 'post', `/partner/orgs/${org.org.id}/members`, {
    phone: person.phone, stationIds: [org.station.id],
  }).expect(201);
  await api(org.ownerSession, 'post', `/partner/orgs/${org.org.id}/members`, { phone: person.phone }).expect(409);

  const before = await api(session, 'get', '/partner/me').expect(200);
  expect(before.body.memberships).toMatchObject([{ status: 'invited', can: [] }]);
  await api(session, 'get', `/partner/orgs/${org.org.id}`).expect(404);
  await api(session, 'post', `/partner/invites/${invite.body.member.id}/accept`).expect(200);

  const list = await api(session, 'get', `/partner/orgs/${org.org.id}/stations`).expect(200);
  expect(list.body.outlets.map((o) => o.name)).toEqual(['team Station']);
  await api(session, 'patch', `/partner/stations/${org.station.id}`, { name: 'Renamed' }).expect(200);
  await api(session, 'patch', `/partner/stations/${other.station.id}`, { name: 'x' }).expect(404);
  await api(session, 'patch', `/partner/stations/${org.station.id}`, { status: 'closed' }).expect(403);
  await api(session, 'get', `/partner/orgs/${org.org.id}/members`).expect(403);
  await api(session, 'post', '/partner/connectors', { stationId: org.station.id }).expect(403);

  await api(org.ownerSession, 'delete', `/partner/members/${invite.body.member.id}`).expect(200);
  await api(session, 'get', `/partner/orgs/${org.org.id}/stations`).expect(404);
});

test('one phone can own one organisation and manage for another', async () => {
  const first = await createOrg(pool, 'first');
  const second = await createOrg(pool, 'second');
  const invite = await api(second.ownerSession, 'post', `/partner/orgs/${second.org.id}/members`, {
    phone: first.owner.phone,
  }).expect(201);
  await api(first.ownerSession, 'post', `/partner/invites/${invite.body.member.id}/accept`).expect(200);
  const me = await api(first.ownerSession, 'get', '/partner/me').expect(200);
  expect(me.body.memberships.map((m) => m.role).sort()).toEqual(['retail_manager', 'retailer']);
});

test('maintenance cancels affected bookings, releases holds and tells the riders', async () => {
  const org = await createOrg(pool, 'maint');
  const rider = await createRider(pool);
  const book = (from) =>
    pool.query(
      `INSERT INTO bookings (user_id, station_id, connector_id, slot_start, slot_end, hold_amount)
       VALUES ($1, $2, $3, now() + $4::interval, now() + $4::interval + interval '30 minutes', 50) RETURNING id`,
      [rider.user.id, org.station.id, org.connector.id, from]
    ).then((r) => r.rows[0].id);
  const soon = await book('2 hours');
  const later = await book('3 days');

  const url = `/partner/connectors/${org.connector.id}/status`;
  await api(org.managerSession, 'post', url, { status: 'maintenance' }).expect(400);
  const res = await api(org.managerSession, 'post', url, {
    status: 'maintenance', reason: 'Cable damaged', until: new Date(Date.now() + 86400000).toISOString(),
  }).expect(200);
  expect(res.body.cancelledBookings).toBe(1);

  const { rows } = await pool.query('SELECT id, status, hold_amount::float AS hold FROM bookings WHERE user_id = $1', [rider.user.id]);
  expect(rows).toEqual(expect.arrayContaining([
    { id: soon, status: 'cancelled', hold: 0 },
    { id: later, status: 'confirmed', hold: 50 },
  ]));
  const notes = await api(rider.session, 'get', '/notifications').expect(200);
  expect(notes.body.notifications[0]).toMatchObject({ kind: 'booking_cancelled', read: false });

  await api(rider.session, 'post', '/bookings', {
    stationId: org.station.id, connectorId: org.connector.id,
    slotStart: new Date(Date.now() + 3600000).toISOString(), slotEnd: new Date(Date.now() + 5400000).toISOString(),
  }).expect(409);
});

test('a running session blocks maintenance', async () => {
  const org = await createOrg(pool, 'busy');
  const rider = await createRider(pool);
  await api(rider.session, 'post', '/sessions/start', {
    stationId: org.station.id, connectorId: org.connector.id, vehicleId: rider.vehicle.id,
  }).expect(201);
  await api(org.ownerSession, 'post', `/partner/connectors/${org.connector.id}/status`, { status: 'offline' }).expect(409);
});
