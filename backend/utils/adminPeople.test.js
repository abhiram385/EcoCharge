const { useDb } = require('../testing/db');

const pool = useDb();
const request = require('supertest');
const app = require('../app');
const { createRider } = require('../testing/fixtures');

it('lets only a super admin add and remove manufacturers and retailers', async () => {
  const admin = await createRider(pool);
  const other = await createRider(pool);
  await pool.query('INSERT INTO platform_admins (user_id) VALUES ($1)', [admin.user.id]);
  const as = (who, method, url, body) => request(app)[method](`/api/admin${url}`).set(who.session.auth).send(body);

  const maker = { phone: '98765 00001', name: 'Bas' };
  const shop = { phone: '+919876500002', name: 'Ravi', businessName: 'Ravi EV', address: 'Hyderabad', outletKinds: ['charging'] };
  await as(other, 'post', '/manufacturers', maker).expect(404);
  await as(other, 'get', '/retailers').expect(404);
  await request(app).post('/api/admin/retailers').send(shop).expect(401);

  await as(admin, 'post', '/manufacturers', maker).expect(201);
  await as(admin, 'post', '/manufacturers', maker).expect(409);
  const [listed] = (await as(admin, 'get', '/manufacturers').expect(200)).body.manufacturers;
  expect(listed.phone).toBe('+919876500001');
  await as(admin, 'delete', `/manufacturers/${listed.id}`).expect(200);

  const { id } = (await as(admin, 'post', '/retailers', shop).expect(201)).body;
  await as(admin, 'post', '/retailers', shop).expect(409);
  await as(admin, 'post', `/retailers/${id}/suspend`).expect(200);
  await as(admin, 'post', `/retailers/${id}/restore`).expect(200);
  expect((await as(admin, 'get', '/retailers').expect(200)).body.retailers).toEqual([
    { id, businessName: 'Ravi EV', status: 'verified', name: 'Ravi', phone: '+919876500002' },
  ]);
});
