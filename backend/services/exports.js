// Spreadsheet downloads. Up to 500 rows come back straight away; bigger ones are
// built in the background and fetched from a link that lasts a day.
const crypto = require('crypto');
const { withTransaction } = require('../db/tx');
const { statement, monthBounds } = require('./statements');
const reports = require('./reports');
const { toCsv } = require('../utils/csv');

const INLINE_ROWS = 500;
const LINK_HOURS = 24;
const sha256 = (value) => crypto.createHash('sha256').update(value).digest('hex');

// kind -> who may have it, how big it is, and how to build it.
const EXPORTS = {
  report: {
    permission: 'reports.read',
    filename: ({ report }) => `ecocharge-${report}.csv`,
    count: (db, orgId, params) => reports.size(db, params.report, orgId, params),
    build: async (db, orgId, params) => ({
      header: reports.REPORTS[params.report].columns,
      rows: await reports.run(db, params.report, orgId, params),
    }),
  },
  statement: {
    permission: 'statements.read',
    filename: ({ month }) => `ecocharge-statement-${month}.csv`,
    count: async (db, orgId, { month }) => {
      const { from, to } = monthBounds(month);
      const { rows } = await db.query(
        `SELECT count(*)::int AS n FROM ledger_journals
          WHERE org_id = $1 AND kind IN ('sale', 'refund', 'auto_refund') AND created_at >= $2 AND created_at < $3`,
        [orgId, from, to]
      );
      return rows[0].n;
    },
    build: async (db, orgId, { month }) => ({
      header: ['date', 'type', 'reference', 'outlet', 'gross', 'refunded', 'tax', 'commission', 'payable', 'recovered', 'net'],
      rows: (await statement(db, orgId, month)).lines,
    }),
  },
  audit: {
    permission: 'audit.read',
    filename: () => 'ecocharge-audit-log.csv',
    count: async (db, orgId) =>
      (await db.query('SELECT count(*)::int AS n FROM audit_log WHERE org_id = $1', [orgId])).rows[0].n,
    build: async (db, orgId) => {
      const { rows } = await db.query(
        `SELECT a.created_at AS date, u.name AS person, a.action, a.entity, a.entity_id, a.before, a.after
           FROM audit_log a LEFT JOIN users u ON u.id = a.actor_user_id
          WHERE a.org_id = $1 ORDER BY a.id DESC LIMIT 100000`,
        [orgId]
      );
      return {
        header: ['date', 'person', 'action', 'entity', 'entity_id', 'before', 'after'],
        rows: rows.map((r) => ({ ...r, before: r.before && JSON.stringify(r.before), after: r.after && JSON.stringify(r.after) })),
      };
    },
  },
};

function sendCsv(res, filename, content) {
  res.set('Content-Type', 'text/csv; charset=utf-8');
  res.set('Content-Disposition', `attachment; filename="${filename}"`);
  res.send(content);
}

/// Answers a partner's export request; req.access has already been checked.
async function deliver(pool, req, res, kind, params = {}) {
  const spec = EXPORTS[kind];
  const orgId = req.access.orgId;
  if ((await spec.count(pool, orgId, params)) <= INLINE_ROWS) {
    const { header, rows } = await spec.build(pool, orgId, params);
    return sendCsv(res, spec.filename(params), toCsv(header, rows));
  }
  const token = crypto.randomBytes(24).toString('base64url');
  const { rows } = await pool.query(
    `INSERT INTO export_jobs (org_id, requested_by, kind, params, token_hash, expires_at)
     VALUES ($1, $2, $3, $4, $5, now() + make_interval(hours => $6)) RETURNING id`,
    [orgId, req.user.id, kind, params, sha256(token), LINK_HOURS]
  );
  res.status(202).json({
    exportId: rows[0].id,
    url: `/api/exports/${rows[0].id}?token=${token}`,
    message: 'This is a big export. The link works in a minute or so, for one day.',
  });
  // Started now as well as by the sweep, so it doesn't depend on the job queue.
  setImmediate(() => processExports(pool).catch((err) => console.error('[exports]', err.message)));
}

/// Builds every waiting export and forgets expired ones.
async function processExports(pool) {
  await pool.query('DELETE FROM export_jobs WHERE expires_at < now()');
  let built = 0;
  for (;;) {
    const done = await withTransaction(pool, async (client) => {
      const job = (await client.query(
        "SELECT * FROM export_jobs WHERE status = 'pending' ORDER BY created_at LIMIT 1 FOR UPDATE SKIP LOCKED"
      )).rows[0];
      if (!job) return true;
      const { header, rows } = await EXPORTS[job.kind].build(client, job.org_id, job.params);
      await client.query("UPDATE export_jobs SET status = 'ready', content = $2 WHERE id = $1", [job.id, toCsv(header, rows)]);
      built += 1;
      return false;
    });
    if (done) return built;
  }
}

module.exports = { EXPORTS, deliver, processExports, sendCsv, sha256 };
