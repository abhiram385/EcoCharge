// Retailer A's manager, using retailer B's ids, on every partner endpoint.
const { useDb } = require('../testing/db');

const pool = useDb();
const request = require('supertest');
const app = require('../app');
const partner = require('../routes/partner');
const { createOrg, createRider } = require('../testing/fixtures');

// Endpoints that name no organisation's resource.
const UNSCOPED = ['GET /me', 'POST /apply'];

// route -> (B) => [url, body]
const CASES = {
  'GET /orgs/:orgId': (b) => [`/orgs/${b.org.id}`],
  'PATCH /orgs/:orgId': (b) => [`/orgs/${b.org.id}`, { displayName: 'Mine now' }],
  'GET /orgs/:orgId/members': (b) => [`/orgs/${b.org.id}/members`],
  'POST /orgs/:orgId/members': (b) => [`/orgs/${b.org.id}/members`, { phone: '+919876500000' }],
  'PATCH /members/:id': (b) => [`/members/${b.managerMember.id}`, { stationIds: [] }],
  'DELETE /members/:id': (b) => [`/members/${b.managerMember.id}`],
  'POST /invites/:id/accept': (b) => [`/invites/${b.invite.id}/accept`],
  'GET /orgs/:orgId/stations': (b) => [`/orgs/${b.org.id}/stations`],
  'POST /orgs/:orgId/stations': (b) => [`/orgs/${b.org.id}/stations`, { name: 'x' }],
  'PATCH /stations/:id': (b) => [`/stations/${b.station.id}`, { name: 'x' }],
  'POST /stations/:id/submit': (b) => [`/stations/${b.station.id}/submit`],
  'GET /orgs/:orgId/swap-points': (b) => [`/orgs/${b.org.id}/swap-points`],
  'POST /orgs/:orgId/swap-points': (b) => [`/orgs/${b.org.id}/swap-points`, { name: 'x' }],
  'PATCH /swap-points/:id': (b) => [`/swap-points/${b.swapPoint.id}`, { name: 'x' }],
  'POST /swap-points/:id/submit': (b) => [`/swap-points/${b.swapPoint.id}/submit`],
  'POST /swap-points/:id/pack-types': (b) => [`/swap-points/${b.swapPoint.id}/pack-types`, {}],
  'POST /connectors': (b) => ['/connectors', { stationId: b.station.id }],
  'PATCH /connectors/:id': (b) => [`/connectors/${b.connector.id}`, { powerKw: 10 }],
  'POST /connectors/:id/status': (b) => [`/connectors/${b.connector.id}/status`, { status: 'offline' }],
  'GET /stations/:id/live': (b) => [`/stations/${b.station.id}/live`],
  'POST /sessions/:id/force-stop': (b) => [`/sessions/${b.session}/force-stop`, { reason: 'x' }],
  'POST /bookings/:id/check-in': (b) => [`/bookings/${b.booking}/check-in`],
  'POST /bookings/:id/no-show': (b) => [`/bookings/${b.booking}/no-show`],
  'GET /swap-points/:id/inventory': (b) => [`/swap-points/${b.swapPoint.id}/inventory`],
  'POST /packs/scan': (b) => ['/packs/scan', { serial: b.serial, action: 'quarantine', swapPointId: b.swapPoint.id }],
  'GET /tariffs': (b) => [`/tariffs?orgId=${b.org.id}`],
  'POST /tariffs': (b) => ['/tariffs', { connectorId: b.connector.id, price: 25 }],
  'POST /tariffs/:id/approve': (b) => [`/tariffs/${b.tariff}/approve`],
  'POST /tariffs/:id/reject': (b) => [`/tariffs/${b.tariff}/reject`],
  'POST /orgs/:orgId/payout-account': (b) => [`/orgs/${b.org.id}/payout-account`, { razorpayLinkedAccountId: 'acc_mine' }],
  'GET /orgs/:orgId/earnings': (b) => [`/orgs/${b.org.id}/earnings`],
  'GET /orgs/:orgId/payouts': (b) => [`/orgs/${b.org.id}/payouts`],
  'GET /orgs/:orgId/statements/:month': (b) => [`/orgs/${b.org.id}/statements/2026-12`],
  'GET /orgs/:orgId/invoices/:month': (b) => [`/orgs/${b.org.id}/invoices/2026-11`],
  'GET /orgs/:orgId/audit': (b) => [`/orgs/${b.org.id}/audit`],
  'POST /refunds': (b) => ['/refunds', { sessionId: b.session, amount: 1, reason: 'x' }],
  'GET /refunds': (b) => [`/refunds?orgId=${b.org.id}`],
  'GET /orgs/:orgId/reports/:kind': (b) => [`/orgs/${b.org.id}/reports/energy`],
  'GET /reviews': (b) => [`/reviews?orgId=${b.org.id}`],
  'POST /reviews/:id/reply': (b) => [`/reviews/${b.review}/reply`, { reply: 'x' }],
  'GET /incidents': (b) => [`/incidents?orgId=${b.org.id}`],
  'PATCH /incidents/:id': (b) => [`/incidents/${b.incident}`, { status: 'resolved' }],
  'GET /care/tickets': (b) => [`/care/tickets?orgId=${b.org.id}`],
  'PATCH /care/tickets/:id': (b) => [`/care/tickets/${b.ticket}`, { status: 'closed' }],
};

function routesOf(router) {
  return router.stack.flatMap((layer) => {
    if (layer.route) {
      return Object.keys(layer.route.methods).map((m) => `${m.toUpperCase()} ${layer.route.path}`);
    }
    return layer.handle.stack ? routesOf(layer.handle) : [];
  });
}

let a;
let b;
beforeAll(async () => {
  a = await createOrg(pool, 'A');
  b = await createOrg(pool, 'B');
  b.invite = (await pool.query(
    "INSERT INTO org_members (org_id, invited_phone, role) VALUES ($1, '+919876599999', 'retail_manager') RETURNING *",
    [b.org.id]
  )).rows[0];

  const rider = await createRider(pool);
  const one = async (sql, params) => (await pool.query(sql, params)).rows[0];
  b.booking = (await one(
    `INSERT INTO bookings (user_id, station_id, connector_id, slot_start, slot_end, hold_amount)
     VALUES ($1, $2, $3, now(), now() + interval '1 hour', 50) RETURNING id`,
    [rider.user.id, b.station.id, b.connector.id]
  )).id;
  b.session = (await one(
    'INSERT INTO charging_sessions (user_id, station_id, connector_id) VALUES ($1, $2, $3) RETURNING id',
    [rider.user.id, b.station.id, b.connector.id]
  )).id;
  b.serial = (await one('SELECT serial FROM packs WHERE swap_point_id = $1 LIMIT 1', [b.swapPoint.id])).serial;
  b.tariff = (await one(
    `INSERT INTO tariffs (connector_id, price, effective_at) VALUES ($1, 22, now() + interval '2 hours') RETURNING id`,
    [b.connector.id]
  )).id;
  b.review = (await one(
    'INSERT INTO reviews (user_id, station_id, stars) VALUES ($1, $2, 4) RETURNING id', [rider.user.id, b.station.id]
  )).id;
  b.incident = (await one(
    "INSERT INTO incidents (org_id, station_id, kind, notes) VALUES ($1, $2, 'other', 'x') RETURNING id",
    [b.org.id, b.station.id]
  )).id;
  b.ticket = (await one(
    `INSERT INTO care_tickets (client_id, user_id, vehicle_id, org_id, description)
     VALUES ('c1', $1, $2, $3, 'noise') RETURNING id`,
    [rider.user.id, rider.vehicle.id, b.org.id]
  )).id;
});

test('every partner endpoint is covered here', () => {
  const uncovered = routesOf(partner).filter((r) => !CASES[r] && !UNSCOPED.includes(r));
  expect(uncovered).toEqual([]);
  expect(Object.keys(CASES).filter((r) => !routesOf(partner).includes(r))).toEqual([]);
});

test.each(Object.keys(CASES))("A's manager gets 404 from %s with B's ids", async (route) => {
  const [method] = route.split(' ');
  const [url, body] = CASES[route](b);
  const res = await request(app)[method.toLowerCase()](`/api/partner${url}`)
    .set(a.managerSession.auth)
    .send(body);
  expect({ status: res.status, body: res.body }).toEqual({ status: 404, body: { error: 'Not found' } });
});

test("none of that changed B's records", async () => {
  const { rows } = await pool.query(
    `SELECT (SELECT display_name FROM retailer_orgs WHERE id = $1) AS org,
            (SELECT count(*)::int FROM org_members WHERE org_id = $1 AND status <> 'removed') AS members,
            (SELECT name FROM stations WHERE id = $2) AS station,
            (SELECT status FROM connectors WHERE id = $3) AS connector,
            (SELECT count(*)::int FROM packs WHERE state = 'quarantined') AS quarantined,
            (SELECT status FROM charging_sessions WHERE station_id = $2) AS session,
            (SELECT count(*)::int FROM audit_log WHERE org_id = $1) AS audited`,
    [b.org.id, b.station.id, b.connector.id]
  );
  expect(rows[0]).toEqual({ org: 'Org B', members: 3, station: 'B Station', connector: 'available', quarantined: 0, session: 'active', audited: 0 });
});
