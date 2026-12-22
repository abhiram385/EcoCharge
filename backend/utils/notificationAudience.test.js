const { useDb } = require('../testing/db');

const pool = useDb();
const request = require('supertest');
const app = require('../app');
const { notify, notifyOutletTeam } = require('../services/notify');
const { createOrg } = require('../testing/fixtures');

it('keeps business alerts out of the customer list for the same number', async () => {
  const org = await createOrg(pool, 'Audience');
  const { rows } = await pool.query("SELECT user_id FROM org_members WHERE org_id = $1 AND role = 'retailer'", [org.org.id]);
  await notify(pool, rows[0].user_id, { kind: 'refund', title: 'Mine', body: 'x' });
  await notifyOutletTeam(pool, { orgId: org.org.id }, { kind: 'review', title: 'Business', body: 'x' });
  const titles = async (audience) =>
    (await request(app).get(`/api/notifications?audience=${audience}`).set(org.ownerSession.auth).expect(200))
      .body.notifications.map((n) => n.title);
  expect(await titles('customer')).toEqual(['Mine']);
  expect(await titles('retailer')).toEqual(['Business']);
});
