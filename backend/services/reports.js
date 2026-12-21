// Owner reports. Every one takes ($1 organisation, $2 from, $3 to) and returns
// flat rows, so the app and the CSV export treat them alike. Days and hours are
// Indian time.
const IST = (column) => `(${column} AT TIME ZONE 'Asia/Kolkata')`;
const DAY_OF = (column) => `to_char(${IST(column)}, 'YYYY-MM-DD')`;

const STATION_SESSIONS = `
  FROM charging_sessions cs JOIN stations s ON s.id = cs.station_id
 WHERE s.org_id = $1 AND cs.started_at >= $2 AND cs.started_at < $3`;

const REPORTS = {
  // Minutes each connector was in use, by weekday (1 = Monday) and hour.
  'usage-heatmap': {
    columns: ['station', 'connector', 'connector_id', 'weekday', 'hour', 'minutes'],
    sql: `
      SELECT s.name AS station, c.connector_type AS connector, c.id AS connector_id,
             EXTRACT(ISODOW FROM h)::int AS weekday, EXTRACT(HOUR FROM h)::int AS hour,
             ROUND(SUM(EXTRACT(EPOCH FROM
               LEAST(${IST('COALESCE(cs.stopped_at, now())')}, h + interval '1 hour')
               - GREATEST(${IST('cs.started_at')}, h))) / 60)::int AS minutes
        FROM charging_sessions cs
        JOIN stations s ON s.id = cs.station_id
        JOIN connectors c ON c.id = cs.connector_id
        CROSS JOIN LATERAL generate_series(
          date_trunc('hour', ${IST('cs.started_at')}), ${IST('COALESCE(cs.stopped_at, now())')}, interval '1 hour') AS h
       WHERE s.org_id = $1 AND cs.started_at >= $2 AND cs.started_at < $3
       GROUP BY s.name, c.connector_type, c.id, 4, 5
       ORDER BY s.name, c.id, 4, 5`,
  },
  energy: {
    columns: ['date', 'station', 'kwh'],
    sql: `SELECT ${DAY_OF('cs.started_at')} AS date, s.name AS station, SUM(cs.energy_kwh)::float AS kwh
          ${STATION_SESSIONS} GROUP BY 1, s.id, s.name ORDER BY 1, 2`,
  },
  sessions: {
    columns: ['date', 'station', 'sessions', 'failed'],
    sql: `SELECT ${DAY_OF('cs.started_at')} AS date, s.name AS station, count(*)::int AS sessions,
                 count(*) FILTER (WHERE cs.status = 'error')::int AS failed
          ${STATION_SESSIONS} GROUP BY 1, s.id, s.name ORDER BY 1, 2`,
  },
  'no-show-rate': {
    columns: ['station', 'bookings', 'no_shows', 'rate_pct'],
    sql: `
      SELECT s.name AS station, count(*)::int AS bookings,
             count(*) FILTER (WHERE b.status = 'no_show')::int AS no_shows,
             ROUND(100.0 * count(*) FILTER (WHERE b.status = 'no_show') / count(*), 1)::float AS rate_pct
        FROM bookings b JOIN stations s ON s.id = b.station_id
       WHERE s.org_id = $1 AND b.slot_start >= $2 AND b.slot_start < $3 AND b.status IN ('completed', 'no_show')
       GROUP BY s.id, s.name ORDER BY s.name`,
  },
  'swaps-per-day': {
    columns: ['date', 'swap_point', 'swaps'],
    sql: `SELECT ${DAY_OF('t.created_at')} AS date, sp.name AS swap_point, count(*)::int AS swaps
            FROM swap_transactions t JOIN swap_points sp ON sp.id = t.swap_point_id
           WHERE sp.org_id = $1 AND t.created_at >= $2 AND t.created_at < $3
           GROUP BY 1, sp.id, sp.name ORDER BY 1, 2`,
  },
  'stockout-minutes': {
    columns: ['swap_point', 'pack_type', 'minutes'],
    sql: `
      WITH spans AS (
        SELECT swap_pack_id, available_count, at,
               LEAD(at) OVER (PARTITION BY swap_pack_id ORDER BY at, id) AS until
          FROM swap_stock_events)
      SELECT sp.name AS swap_point, p.pack_type,
             ROUND(COALESCE(SUM(GREATEST(0, EXTRACT(EPOCH FROM
               LEAST(COALESCE(e.until, now()), $3) - GREATEST(e.at, $2)))), 0) / 60)::int AS minutes
        FROM swap_packs p
        JOIN swap_points sp ON sp.id = p.swap_point_id
        LEFT JOIN spans e ON e.swap_pack_id = p.id AND e.available_count = 0
       WHERE sp.org_id = $1
       GROUP BY sp.name, p.id, p.pack_type ORDER BY sp.name, p.pack_type`,
  },
  'outlet-comparison': {
    columns: ['outlet', 'type', 'takings', 'sessions', 'kwh', 'swaps', 'no_shows', 'reliability', 'stars'],
    sql: `
      SELECT s.name AS outlet, 'station' AS type,
             COALESCE(x.takings, 0)::float AS takings, COALESCE(x.sessions, 0)::int AS sessions,
             COALESCE(x.kwh, 0)::float AS kwh, 0 AS swaps,
             (SELECT count(*)::int FROM bookings b WHERE b.station_id = s.id AND b.status = 'no_show'
                 AND b.slot_start >= $2 AND b.slot_start < $3) AS no_shows,
             s.reliability_score AS reliability,
             (SELECT ROUND(AVG(stars), 1)::float FROM reviews r WHERE r.station_id = s.id) AS stars
        FROM stations s
        LEFT JOIN (SELECT station_id, SUM(cost) AS takings, count(*) AS sessions, SUM(energy_kwh) AS kwh
                     FROM charging_sessions WHERE started_at >= $2 AND started_at < $3 GROUP BY 1) x
          ON x.station_id = s.id
       WHERE s.org_id = $1
      UNION ALL
      SELECT sp.name, 'swap point', COALESCE(y.takings, 0)::float, 0, 0, COALESCE(y.swaps, 0)::int, 0,
             sp.reliability_score,
             (SELECT ROUND(AVG(stars), 1)::float FROM reviews r WHERE r.swap_point_id = sp.id)
        FROM swap_points sp
        LEFT JOIN (SELECT swap_point_id, SUM(cost) AS takings, count(*) AS swaps
                     FROM swap_transactions WHERE created_at >= $2 AND created_at < $3 GROUP BY 1) y
          ON y.swap_point_id = sp.id
       WHERE sp.org_id = $1
       ORDER BY takings DESC, outlet`,
  },
};

const run = async (db, kind, orgId, { from, to }) =>
  (await db.query(REPORTS[kind].sql, [orgId, from, to])).rows;

const size = async (db, kind, orgId, { from, to }) =>
  (await db.query(`SELECT count(*)::int AS n FROM (${REPORTS[kind].sql}) AS report`, [orgId, from, to])).rows[0].n;

module.exports = { REPORTS, run, size };
