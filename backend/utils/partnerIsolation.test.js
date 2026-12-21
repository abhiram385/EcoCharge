// Retailer A's manager, using retailer B's ids, on every partner endpoint.
const { useDb } = require('../testing/db');

const pool = useDb();
const request = require('supertest');
const app = require('../app');
const partner = require('../routes/partner');
const { createOrg } = require('../testing/fixtures');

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
            (SELECT count(*)::int FROM audit_log WHERE org_id = $1) AS audited`,
    [b.org.id, b.station.id, b.connector.id]
  );
  expect(rows[0]).toEqual({ org: 'Org B', members: 3, station: 'B Station', connector: 'available', audited: 0 });
});
