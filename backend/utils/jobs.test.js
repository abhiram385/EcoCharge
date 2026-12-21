const { useDb } = require('../testing/db');

const pool = useDb();
const { startJobs } = require('../jobs/queue');

test('pg-boss starts on the database and runs a queued job straight away', async () => {
  let ran;
  const done = new Promise((resolve) => { ran = resolve; });
  const boss = await startJobs(pool, {
    connectionString: process.env.DATABASE_URL,
    jobs: [{ name: 'probe', cron: '* * * * *', run: async () => ran(true) }],
  });
  try {
    await expect(done).resolves.toBe(true);
  } finally {
    await boss.stop({ graceful: false });
  }
});

test('jobs stay off without a direct connection string', async () => {
  const warn = jest.spyOn(console, 'warn').mockImplementation(() => {});
  await expect(startJobs(pool)).resolves.toBeNull();
  warn.mockRestore();
});
