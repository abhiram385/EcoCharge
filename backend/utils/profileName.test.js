const { useDb } = require('../testing/db');

const pool = useDb();
const request = require('supertest');
const app = require('../app');
const { createRider } = require('../testing/fixtures');

it('saves the signed-in name and refuses a blank one', async () => {
  const rider = await createRider(pool);
  const patch = (body) => request(app).patch('/api/auth/me').set(rider.session.auth).send(body);
  await patch({ name: '   ' }).expect(400);
  await patch({ name: 'x'.repeat(61) }).expect(400);
  expect((await patch({ name: '  Asha  ' }).expect(200)).body.user.name).toBe('Asha');
  await request(app).patch('/api/auth/me').send({ name: 'Nobody' }).expect(401);
});
