// An outlet's reliability over the last 30 days: 60% sessions that did not fail,
// 30% time in service, 10% days without a reported problem. It replaces the old
// fixed rating; `rating` is the same figure out of 5.
const DAYS = 30;
const DAY = 86400000;

/// Share of [from, to) during which the thing was up. changes: [{ down, at }] in order.
function uptime(changes, from, to) {
  let down = false;
  let since = from;
  let total = 0;
  for (const change of changes) {
    const at = Math.min(Math.max(new Date(change.at).getTime(), from), to);
    if (down) total += at - since;
    down = change.down;
    since = at;
  }
  if (down) total += to - since;
  return 1 - total / (to - from);
}

const mean = (list) => (list.length ? list.reduce((a, b) => a + b, 0) / list.length : 1);

function score({ done, failed, up, incidentDays }) {
  if (done === 0 && incidentDays === 0) return null;
  const success = done === 0 ? 1 : (done - failed) / done;
  const calm = Math.max(0, 1 - incidentDays / DAYS);
  return Math.round(100 * (0.6 * success + 0.3 * up + 0.1 * calm));
}

async function byOutlet(pool, sql, params) {
  const { rows } = await pool.query(sql, params);
  const map = new Map();
  for (const row of rows) {
    if (!map.has(row.outlet)) map.set(row.outlet, []);
    map.get(row.outlet).push(row);
  }
  return map;
}

const incidentDays = (column) => `
  SELECT ${column} AS outlet, count(DISTINCT (created_at AT TIME ZONE 'Asia/Kolkata')::date)::int AS days
    FROM incidents WHERE ${column} IS NOT NULL AND created_at >= $1 GROUP BY 1`;

const KINDS = [
  {
    table: 'stations',
    activity: `SELECT station_id AS outlet, count(*)::int AS done, count(*) FILTER (WHERE status = 'error')::int AS failed
                 FROM charging_sessions WHERE status <> 'active' AND stopped_at >= $1 GROUP BY 1`,
    // Each connector's in/out-of-service changes.
    changes: `SELECT c.station_id AS outlet, c.id AS unit, l.is_down AS down, l.at
                FROM connectors c LEFT JOIN connector_status_log l ON l.connector_id = c.id
               ORDER BY c.id, l.at, l.id`,
    incidents: incidentDays('station_id'),
  },
  {
    table: 'swap_points',
    activity: `SELECT swap_point_id AS outlet, count(*)::int AS done, 0 AS failed
                 FROM swap_transactions WHERE created_at >= $1 GROUP BY 1`,
    // A pack type is "down" while it has no charged pack to give.
    changes: `SELECT p.swap_point_id AS outlet, p.id AS unit, e.available_count = 0 AS down, e.at
                FROM swap_packs p LEFT JOIN swap_stock_events e ON e.swap_pack_id = p.id
               ORDER BY p.id, e.at, e.id`,
    incidents: incidentDays('swap_point_id'),
  },
];

async function recalculateReliability(pool, now = new Date()) {
  const to = now.getTime();
  const from = to - DAYS * DAY;
  for (const kind of KINDS) {
    const activity = await byOutlet(pool, kind.activity, [new Date(from)]);
    const changes = await byOutlet(pool, kind.changes, []);
    const incidents = await byOutlet(pool, kind.incidents, [new Date(from)]);
    const outlets = await pool.query(`SELECT id FROM ${kind.table}`);
    for (const { id } of outlets.rows) {
      const units = new Map();
      for (const row of changes.get(id) || []) {
        if (!units.has(row.unit)) units.set(row.unit, []);
        if (row.at) units.get(row.unit).push(row);
      }
      const value = score({
        done: activity.get(id)?.[0].done || 0,
        failed: activity.get(id)?.[0].failed || 0,
        up: mean([...units.values()].map((list) => uptime(list, from, to))),
        incidentDays: incidents.get(id)?.[0].days || 0,
      });
      await pool.query(
        `UPDATE ${kind.table} SET reliability_score = $2::smallint, rating = ROUND($2::numeric / 20, 1) WHERE id = $1`,
        [id, value]
      );
    }
  }
}

module.exports = { recalculateReliability, uptime, score };
