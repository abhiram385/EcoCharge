const app = require('./app');
const { pool } = require('./db/pool');
const { startJobs } = require('./jobs/queue');

const PORT = process.env.PORT || 4000;
app.listen(PORT, () => {
  console.log(`EcoCharge backend running on port ${PORT}`);
});

startJobs(pool).catch((err) => console.error('[jobs] could not start:', err.message));
