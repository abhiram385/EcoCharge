const { environmentProblems, assertEnvironment } = require('./environment');

const prod = {
  APP_ENV: 'prod',
  NODE_ENV: 'production',
  JWT_SECRET: 'a-real-secret',
  SMS_PROVIDER: 'smsgateway',
  EXPOSE_OTP_IN_RESPONSE: 'false',
  RAZORPAY_KEY_ID: 'rzp_test_key',
};

test('a server without APP_ENV starts as before', () => {
  expect(environmentProblems({ EXPOSE_OTP_IN_RESPONSE: 'true' })).toEqual([]);
});

test('a misspelt environment is refused', () => {
  expect(environmentProblems({ APP_ENV: 'production' })).toHaveLength(1);
});

test('correct prod and uat settings are accepted', () => {
  expect(environmentProblems(prod)).toEqual([]);
  expect(environmentProblems({ ...prod, APP_ENV: 'uat', SMS_PROVIDER: 'console' })).toEqual([]);
});

test.each([
  ['EXPOSE_OTP_IN_RESPONSE', 'true'],
  ['JWT_SECRET', 'replace_this_with_a_long_random_secret'],
  ['JWT_SECRET', undefined],
  ['NODE_ENV', 'development'],
])('uat and prod refuse %s=%s', (key, value) => {
  for (const APP_ENV of ['uat', 'prod']) {
    const problems = environmentProblems({ ...prod, APP_ENV, [key]: value });
    expect(problems).toHaveLength(1);
    expect(problems[0]).toContain(key);
  }
});

test('prod refuses to log codes instead of sending them', () => {
  expect(environmentProblems({ ...prod, SMS_PROVIDER: undefined })).toHaveLength(1);
});

test('only prod may hold a live payment key', () => {
  const live = { RAZORPAY_KEY_ID: 'rzp_live_key' };
  expect(environmentProblems({ ...prod, ...live })).toEqual([]);
  for (const APP_ENV of ['dev', 'test', 'uat']) {
    expect(environmentProblems({ ...prod, ...live, APP_ENV })).toHaveLength(1);
  }
});

test('dev may show codes on screen', () => {
  expect(environmentProblems({ APP_ENV: 'dev', EXPOSE_OTP_IN_RESPONSE: 'true' })).toEqual([]);
});

test('a refusal lists every problem', () => {
  expect(() => assertEnvironment({ APP_ENV: 'prod' })).toThrow(/JWT_SECRET[\s\S]*NODE_ENV[\s\S]*SMS_PROVIDER/);
});
