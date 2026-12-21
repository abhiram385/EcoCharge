const { useDb } = require('../testing/db');

const pool = useDb();
const request = require('supertest');
const app = require('../app');
const { recalculateReliability, uptime, score } = require('../services/reliability');
const { REPORTS } = require('../services/reports');
const { createOrg, createRider, rewind } = require('../testing/fixtures');

const api = (session, method, url, body) => request(app)[method](`/api${url}`).set(session.auth).send(body);
const one = async (sql, params) => (await pool.query(sql, params)).rows[0];

/// One finished session, one swap and one missed booking at a new organisation.
async function busyOrg(label) {
  const org = await createOrg(pool, label);
  const rider = await createRider(pool);
  const id = (await api(rider.session, 'post', '/sessions/start', {
    stationId: org.station.id, connectorId: org.connector.id, vehicleId: rider.vehicle.id,
  }).expect(201)).body.session.id;
  await rewind(pool, id, 30);
  await api(rider.session, 'post', `/sessions/${id}/stop`).expect(200);
  await api(rider.session, 'post', `/swap/${org.swapPoint.id}/redeem`, { packId: org.packType.id }).expect(201);
  await pool.query(
    `INSERT INTO bookings (user_id, station_id, connector_id, slot_start, slot_end, status)
     VALUES ($1, $2, $3, now() - interval '2 days', now() - interval '47 hours', 'no_show')`,
    [rider.user.id, org.station.id, org.connector.id]
  );
  return { org, rider, sessionId: id };
}

test('every report runs, for the owner only, as data and as CSV', async () => {
  const { org } = await busyOrg('reports');
  const rows = {};
  for (const kind of Object.keys(REPORTS)) {
    const url = `/partner/orgs/${org.org.id}/reports/${kind}`;
    const res = await api(org.ownerSession, 'get', url).expect(200);
    rows[kind] = res.body.rows;
    const csv = await api(org.ownerSession, 'get', `${url}?format=csv`).expect(200);
    expect(csv.text.split('\n')[0]).toBe(res.body.columns.join(','));
    await api(org.managerSession, 'get', url).expect(403);
  }
  const minutes = rows['usage-heatmap'].reduce((sum, r) => sum + r.minutes, 0);
  expect(minutes).toBeGreaterThanOrEqual(29);
  expect(minutes).toBeLessThanOrEqual(31);
  expect(rows.sessions[0]).toMatchObject({ sessions: 1, failed: 0 });
  expect(rows.energy[0].kwh).toBeGreaterThan(0);
  expect(rows['no-show-rate'][0]).toMatchObject({ bookings: 1, no_shows: 1, rate_pct: 100 });
  expect(rows['swaps-per-day'][0].swaps).toBe(1);
  expect(rows['outlet-comparison']).toHaveLength(2);
  await api(org.ownerSession, 'get', `/partner/orgs/${org.org.id}/reports/nope`).expect(404);
});

test('uptime and score arithmetic', () => {
  const at = (h) => ({ at: new Date(h * 3600000) });
  expect(uptime([{ down: true, ...at(2) }, { down: false, ...at(4) }], 0, 10 * 3600000)).toBeCloseTo(0.8);
  expect(uptime([{ down: true, ...at(-5) }], 0, 10 * 3600000)).toBeCloseTo(0);
  expect(score({ done: 0, failed: 0, up: 1, incidentDays: 0 })).toBeNull();
  expect(score({ done: 10, failed: 5, up: 1, incidentDays: 0 })).toBe(70);
});

test('reliability replaces the fixed rating, and riders see the operator and tax', async () => {
  const { org, rider } = await busyOrg('score');
  const idle = await createOrg(pool, 'idle');
  await recalculateReliability(pool);
  const row = await one('SELECT reliability_score, rating::float FROM stations WHERE id = $1', [org.station.id]);
  expect(row.reliability_score).toBeGreaterThanOrEqual(99);
  expect(row.rating).toBe(5);
  expect((await one('SELECT reliability_score FROM stations WHERE id = $1', [idle.station.id])).reliability_score).toBeNull();

  await pool.query(
    `INSERT INTO tariffs (connector_id, price, effective_at, approved_at, status)
     VALUES ($1, 30, now() + interval '3 hours', now(), 'scheduled')`,
    [org.connector.id]
  );
  const seen = await api(rider.session, 'get', `/stations/${org.station.id}`).expect(200);
  expect(seen.body.station).toMatchObject({ operatorName: 'Org score', reliability: row.reliability_score });
  expect(seen.body.station.upcomingPrices).toMatchObject([{ connectorId: org.connector.id, price: 30 }]);
  const { priceBreakdown, pricePerKwh } = seen.body.connectors[0];
  expect(priceBreakdown.beforeTax + priceBreakdown.gst).toBeCloseTo(pricePerKwh, 2);
});

test('reviews need a visit and get one reply', async () => {
  const { org, rider } = await busyOrg('reviews');
  const stranger = await createRider(pool);
  await api(stranger.session, 'post', '/reviews', { stationId: org.station.id, stars: 1 }).expect(403);
  await api(rider.session, 'post', '/reviews', { stationId: org.station.id, stars: 6 }).expect(400);
  await api(rider.session, 'post', '/reviews', { stationId: org.station.id, stars: 2 }).expect(201);
  const id = (await api(rider.session, 'post', '/reviews', { stationId: org.station.id, stars: 4, body: 'Good' })
    .expect(201)).body.review.id;
  const listed = await api(stranger.session, 'get', `/reviews?stationId=${org.station.id}`).expect(200);
  expect(listed.body.reviews).toMatchObject([{ name: 'Ravi', stars: 4, body: 'Good' }]);

  await api(org.managerSession, 'post', `/partner/reviews/${id}/reply`, { reply: 'x' }).expect(403);
  await api(org.ownerSession, 'post', `/partner/reviews/${id}/reply`, { reply: 'Thanks' }).expect(200);
  await api(org.ownerSession, 'post', `/partner/reviews/${id}/reply`, { reply: 'Again' }).expect(409);
});

test('a reported problem reaches the team with the rider masked', async () => {
  const { org, rider, sessionId } = await busyOrg('incident');
  await api(rider.session, 'post', '/incidents', {
    stationId: org.station.id, kind: 'charger_fault', notes: 'Cable hot', sessionId,
  }).expect(201);
  const list = await api(org.managerSession, 'get', `/partner/incidents?orgId=${org.org.id}`).expect(200);
  expect(list.body.incidents).toMatchObject([{ notes: 'Cable hot', rider: { firstName: 'Ravi' } }]);
  expect(JSON.stringify(list.body)).not.toContain(rider.user.phone);
  await api(org.managerSession, 'patch', `/partner/incidents/${list.body.incidents[0].id}`, {
    status: 'resolved', resolution: 'Replaced',
  }).expect(200);
});

test('a service desk sees battery health only while the owner allows it', async () => {
  const org = await createOrg(pool, 'desk');
  const rider = await createRider(pool);
  const desks = await api(rider.session, 'get', '/care/desks').expect(200);
  expect(desks.body.desks.map((d) => d.id)).toContain(org.org.id);

  const body = { vehicleId: rider.vehicle.id, description: 'Range dropped', alertGrade: 'serviceSoon' };
  await api(rider.session, 'put', '/care/tickets/t-1', body).expect(200);
  const queue = () => api(org.managerSession, 'get', `/partner/care/tickets?orgId=${org.org.id}`).expect(200);
  expect((await queue()).body.tickets).toHaveLength(0); // not sent to the desk yet

  await api(rider.session, 'put', '/care/tickets/t-1', { ...body, deskId: org.org.id }).expect(200);
  await api(rider.session, 'put', '/care/tickets/t-1', { ...body, deskId: org.org.id }).expect(200);
  let tickets = (await queue()).body.tickets;
  expect(tickets).toHaveLength(1);
  expect(tickets[0].health).toBeNull();

  const consent = (granted) =>
    api(rider.session, 'put', '/care/consents', { vehicleId: rider.vehicle.id, deskId: org.org.id, granted }).expect(200);
  await consent(true);
  tickets = (await queue()).body.tickets;
  expect(tickets[0].health).toMatchObject({ alertGrade: 'serviceSoon', batteryLevelPct: 20 });
  await consent(false);
  expect((await queue()).body.tickets[0].health).toBeNull();

  const other = await createRider(pool);
  await api(other.session, 'put', '/care/tickets/t-9', body).expect(404);
  await api(org.managerSession, 'patch', `/partner/care/tickets/${tickets[0].id}`, { status: 'in_progress' }).expect(200);
  const mine = await api(rider.session, 'get', '/care/tickets').expect(200);
  expect(mine.body.tickets[0]).toMatchObject({ id: 't-1', status: 'in_progress', deskId: org.org.id });
});
