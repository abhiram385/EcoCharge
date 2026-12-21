// pg-boss on the same Postgres, over the direct (unpooled) connection: it relies
// on session features that a transaction pooler doesn't keep.
const PgBoss = require('pg-boss');
const { runMinuteSweeps } = require('./sweeps');
const { runPayouts } = require('../services/payouts');
const { recalculateReliability } = require('../services/reliability');

const JOBS = [
  { name: 'minute-sweeps', cron: '* * * * *', run: runMinuteSweeps },
  // Payouts are weekly; checking hourly means a sleeping server catches up.
  { name: 'payouts', cron: '5 * * * *', run: runPayouts },
  // 20:30 UTC is 02:00 in India.
  { name: 'reliability', cron: '30 20 * * *', run: recalculateReliability },
];

async function startJobs(pool, { connectionString = process.env.DIRECT_DATABASE_URL, jobs = JOBS } = {}) {
  if (!connectionString) {
    console.warn('[jobs] DIRECT_DATABASE_URL is not set: auto-stop, no-show, payouts and other jobs are OFF');
    return null;
  }
  const useSsl = process.env.DATABASE_SSL !== undefined
    ? process.env.DATABASE_SSL === 'true'
    : process.env.NODE_ENV === 'production';
  const boss = new PgBoss({ connectionString, ssl: useSsl ? { rejectUnauthorized: false } : false, max: 3 });
  boss.on('error', (err) => console.error('[jobs]', err.message));
  await boss.start();

  for (const job of jobs) {
    await boss.createQueue(job.name, { name: job.name, policy: 'stately' });
    // Queued before the worker starts, so its first poll picks it up: catch up
    // straight away on anything missed while the server was asleep.
    await boss.send(job.name, {});
    await boss.work(job.name, { pollingIntervalSeconds: 30 }, async () => {
      await job.run(pool, new Date());
    });
    await boss.schedule(job.name, job.cron);
  }
  return boss;
}

module.exports = { startJobs, JOBS };
