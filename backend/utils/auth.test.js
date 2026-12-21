const { useDb } = require('../testing/db');

const pool = useDb();
const sent = {};
jest.mock('./sms', () => ({
  ...jest.requireActual('./sms'),
  sendOtpSms: jest.fn(async (phone, code) => { sent[phone] = code; }),
}));

const request = require('supertest');
const jwt = require('jsonwebtoken');
const app = require('../app');
const { hashOtp } = require('../auth/otpStore');
const { nextPhone, createUser, signIn } = require('../testing/fixtures');

const ask = (phone, ip) => {
  const call = request(app).post('/api/auth/request-otp');
  if (ip) call.set('X-Forwarded-For', ip);
  return call.send({ phone });
};
const verify = (phone, code) => request(app).post('/api/auth/verify-otp').send({ phone, code });
const me = (token) => request(app).get('/api/auth/me').set('Authorization', `Bearer ${token}`);
const wrong = (code) => (code === '111111' ? '222222' : '111111');

// Each test is its own caller, so the per-IP limit doesn't carry across.
beforeAll(() => app.set('trust proxy', 1));
let ip = 0;
const freshIp = () => `10.0.0.${(ip += 1)}`;

test('codes are stored only as hashes and are not returned', async () => {
  const phone = nextPhone();
  const res = await ask(phone, freshIp()).expect(200);
  expect(res.body.devOtp).toBeUndefined();

  const { rows } = await pool.query('SELECT code, code_hash FROM otp_codes WHERE phone = $1', [phone]);
  expect(rows).toEqual([{ code: null, code_hash: hashOtp(phone, sent[phone]) }]);
});

test('a phone gets 3 codes per 10 minutes, even when asked all at once', async () => {
  const phone = nextPhone();
  const results = await Promise.all(Array.from({ length: 6 }, () => ask(phone, freshIp())));
  expect(results.map((r) => r.status).sort()).toEqual([200, 200, 200, 429, 429, 429]);
});

test('an address gets 10 codes per hour', async () => {
  const from = freshIp();
  for (let i = 0; i < 10; i += 1) await ask(nextPhone(), from).expect(200);
  await ask(nextPhone(), from).expect(429);
});

test('5 wrong tries lock the phone, including for the right code', async () => {
  const phone = nextPhone();
  await ask(phone, freshIp()).expect(200);
  for (let i = 0; i < 4; i += 1) await verify(phone, wrong(sent[phone])).expect(400);
  await verify(phone, wrong(sent[phone])).expect(429);
  await verify(phone, sent[phone]).expect(429);
  await ask(phone, freshIp()).expect(429);

  const { rows } = await pool.query(
    "SELECT locked_until - now() BETWEEN interval '14 minutes' AND interval '15 minutes' AS ok FROM otp_locks WHERE phone = $1",
    [phone]
  );
  expect(rows[0].ok).toBe(true);
});

test('signing in gives a 15 minute token and a refresh token that renews it', async () => {
  const phone = nextPhone();
  await ask(phone, freshIp()).expect(200);
  const res = await verify(phone, sent[phone]).expect(200);
  const { exp, iat, sid } = jwt.decode(res.body.token);
  expect(exp - iat).toBe(900);
  expect(sid).toBeDefined();

  const { rows } = await pool.query('SELECT token_hash FROM refresh_tokens WHERE id = $1', [sid]);
  expect(rows[0].token_hash).not.toBe(res.body.refreshToken);

  const renewed = await request(app).post('/api/auth/refresh').send({ refreshToken: res.body.refreshToken }).expect(200);
  await me(renewed.body.token).expect(200);
});

test('a revoked device is locked out on its very next request', async () => {
  const user = await createUser(pool);
  const phoneA = await signIn(pool, user);
  const phoneB = await signIn(pool, user);
  await me(phoneB.token).expect(200);

  const list = await request(app).get('/api/auth/devices').set(phoneA.auth).expect(200);
  expect(list.body.devices).toHaveLength(2);
  await request(app).delete(`/api/auth/devices/${phoneB.sessionId}`).set(phoneA.auth).expect(200);

  await me(phoneB.token).expect(401);
  await request(app).post('/api/auth/refresh').send({ refreshToken: phoneB.refreshToken }).expect(401);
  await me(phoneA.token).expect(200);
});

test("one user can't revoke another's device", async () => {
  const mine = await signIn(pool, await createUser(pool));
  const theirs = await signIn(pool, await createUser(pool));
  await request(app).delete(`/api/auth/devices/${theirs.sessionId}`).set(mine.auth).expect(404);
  await me(theirs.token).expect(200);
});

test('tokens from before devices were tracked are refused', async () => {
  const user = await createUser(pool);
  const old = jwt.sign({ sub: user.id, phone: user.phone }, process.env.JWT_SECRET, { expiresIn: '30d' });
  await me(old).expect(401);
});

test('step-up needs its own fresh code; a login code will not do', async () => {
  const user = await createUser(pool);
  const session = await signIn(pool, user);
  await request(app).post('/api/auth/step-up').set(session.auth).send({}).expect(200);
  const code = sent[user.phone];
  await verify(user.phone, code).expect(400);
  await request(app).post('/api/auth/step-up').set(session.auth).send({ code }).expect(200);

  const { rows } = await pool.query('SELECT stepped_up_at FROM refresh_tokens WHERE id = $1', [session.sessionId]);
  expect(rows[0].stepped_up_at).not.toBeNull();
});
