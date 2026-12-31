// Which environment this server is (APP_ENV), and the settings each one must
// not run with. An unset APP_ENV is allowed, so older deployments keep working.
const ENVIRONMENTS = ['dev', 'test', 'uat', 'prod'];

function environmentProblems(env = process.env) {
  const name = env.APP_ENV;
  if (!name) return [];
  if (!ENVIRONMENTS.includes(name)) {
    return [`APP_ENV is "${name}"; it must be one of ${ENVIRONMENTS.join(', ')}`];
  }

  const problems = [];
  if (name !== 'prod' && (env.RAZORPAY_KEY_ID || '').startsWith('rzp_live_')) {
    problems.push('RAZORPAY_KEY_ID is a live key; only prod may use one');
  }
  if (name === 'uat' || name === 'prod') {
    if (!env.JWT_SECRET || env.JWT_SECRET.startsWith('replace_')) {
      problems.push('JWT_SECRET is not set');
    }
    if (env.EXPOSE_OTP_IN_RESPONSE === 'true') {
      problems.push('EXPOSE_OTP_IN_RESPONSE is true, so anyone could sign in as anyone');
    }
    if (env.NODE_ENV !== 'production') problems.push('NODE_ENV must be production');
  }
  if (name === 'prod' && (env.SMS_PROVIDER || 'console') === 'console') {
    problems.push('SMS_PROVIDER is console, so sign-in codes would never be sent');
  }
  return problems;
}

function assertEnvironment(env = process.env) {
  const problems = environmentProblems(env);
  if (problems.length) {
    throw new Error(`Not starting. Fix these settings:\n- ${problems.join('\n- ')}`);
  }
}

module.exports = { environmentProblems, assertEnvironment };
