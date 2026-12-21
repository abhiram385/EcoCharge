// Who may do what. This is the only file that looks at a role; routes ask
// authorize(action, resource) and, for finer points, req.access.can(action).
// Roles are read from the database on every request.
const { pool } = require('../db/pool');
const { HttpError, isUuid } = require('../utils/httpError');

const OWNER = 'retailer';
const MANAGER = 'retail_manager';
const BOTH = [OWNER, MANAGER];
const STEP_UP_MINUTES = 5;

// Roles that only reach the outlets assigned to them.
const SCOPED_ROLES = new Set([MANAGER]);

// read: still allowed while the organisation is suspended.
// admin: EcoCharge staff may do it for any organisation.
// stepUp: needs a one-time code from the last 5 minutes.
const PERMISSIONS = {
  'org.apply': { roles: null, stepUp: true },
  'org.read': { roles: BOTH, read: true },
  'org.viewFinancials': { roles: [OWNER], read: true },
  'org.update': { roles: [OWNER], stepUp: true },
  'org.payoutAccount': { roles: [OWNER], stepUp: true },
  'team.read': { roles: [OWNER], read: true },
  'team.manage': { roles: [OWNER] },
  'outlet.read': { roles: BOTH, read: true },
  'outlet.create': { roles: [OWNER] },
  'outlet.update': { roles: BOTH },
  'outlet.locate': { roles: [OWNER] }, // move it, pause or close it
  'outlet.submit': { roles: [OWNER] },
  'equipment.add': { roles: [OWNER] }, // connectors and pack types carry a price
  'connector.update': { roles: BOTH },
  'connector.status': { roles: BOTH },
  'live.view': { roles: BOTH, admin: true, read: true },
  'session.forceStop': { roles: BOTH, admin: true },
  'booking.manage': { roles: BOTH },
  'inventory.view': { roles: BOTH, read: true },
  'inventory.manage': { roles: BOTH },
  'tariff.view': { roles: BOTH, read: true },
  'tariff.propose': { roles: BOTH },
  'tariff.set': { roles: [OWNER] },
  'refund.create': { roles: BOTH },
  'refund.unlimited': { roles: [OWNER] },
  'refund.list': { roles: [OWNER], read: true },
  'earnings.read': { roles: [OWNER], read: true },
  'statements.read': { roles: [OWNER], read: true },
  'audit.read': { roles: [OWNER], read: true },
  'reports.read': { roles: [OWNER], read: true },
  'incident.read': { roles: BOTH, read: true },
  'incident.update': { roles: BOTH },
  'review.read': { roles: BOTH, read: true },
  'review.reply': { roles: [OWNER] },
  'ticket.read': { roles: BOTH, read: true },
  'ticket.update': { roles: BOTH },
};

const roleCan = (role, action) => Boolean(PERMISSIONS[action].roles?.includes(role));
const actionsFor = (role) => Object.keys(PERMISSIONS).filter((action) => roleCan(role, action));

// ---------- Where a resource lives ----------

const viaStation = (from, idColumn) => `
  SELECT s.org_id, s.id AS station_id, NULL::uuid AS swap_point_id
    FROM ${from} WHERE ${idColumn} = $1`;

const LOCATE = {
  org: 'SELECT id AS org_id FROM retailer_orgs WHERE id = $1',
  station: 'SELECT org_id, id AS station_id FROM stations WHERE id = $1',
  swapPoint: 'SELECT org_id, id AS swap_point_id FROM swap_points WHERE id = $1',
  member: "SELECT org_id FROM org_members WHERE id = $1 AND status <> 'removed'",
  connector: viaStation('connectors c JOIN stations s ON s.id = c.station_id', 'c.id'),
  swapPack: `SELECT sp.org_id, sp.id AS swap_point_id FROM swap_packs p
               JOIN swap_points sp ON sp.id = p.swap_point_id WHERE p.id = $1`,
  session: viaStation('charging_sessions x JOIN stations s ON s.id = x.station_id', 'x.id'),
  booking: viaStation('bookings x JOIN stations s ON s.id = x.station_id', 'x.id'),
  swap: `SELECT sp.org_id, sp.id AS swap_point_id FROM swap_transactions x
           JOIN swap_points sp ON sp.id = x.swap_point_id WHERE x.id = $1`,
  tariff: `SELECT COALESCE(s.org_id, sp.org_id) AS org_id, s.id AS station_id, sp.id AS swap_point_id
             FROM tariffs t
             LEFT JOIN connectors c ON c.id = t.connector_id
             LEFT JOIN stations s ON s.id = c.station_id
             LEFT JOIN swap_packs p ON p.id = t.swap_pack_id
             LEFT JOIN swap_points sp ON sp.id = p.swap_point_id
            WHERE t.id = $1`,
  incident: 'SELECT org_id, station_id, swap_point_id FROM incidents WHERE id = $1',
  review: `SELECT COALESCE(s.org_id, sp.org_id) AS org_id, r.station_id, r.swap_point_id
             FROM reviews r
             LEFT JOIN stations s ON s.id = r.station_id
             LEFT JOIN swap_points sp ON sp.id = r.swap_point_id
            WHERE r.id = $1`,
  // A desk belongs to the whole organisation, so no outlet is named.
  ticket: 'SELECT org_id FROM care_tickets WHERE id = $1',
};

async function locate(db, target) {
  if (!target || !isUuid(target.id)) return null;
  const { rows } = await db.query(LOCATE[target.type], [target.id]);
  return rows[0]?.org_id ? rows[0] : null;
}

// ---------- The check ----------

const notFound = () => new HttpError(404, 'Not found');

async function isPlatformAdmin(db, userId) {
  const { rows } = await db.query('SELECT 1 FROM platform_admins WHERE user_id = $1', [userId]);
  return rows.length > 0;
}

async function assignedOutlets(db, memberId) {
  const { rows } = await db.query('SELECT station_id, swap_point_id FROM member_outlets WHERE member_id = $1', [memberId]);
  return {
    stationIds: rows.map((r) => r.station_id).filter(Boolean),
    swapPointIds: rows.map((r) => r.swap_point_id).filter(Boolean),
  };
}

function requireFreshStepUp(user) {
  const at = user.steppedUpAt && new Date(user.steppedUpAt).getTime();
  if (!at || Date.now() - at > STEP_UP_MINUTES * 60000) {
    throw new HttpError(403, 'Confirm with a one-time code to continue', { code: 'step_up_required' });
  }
}

/// Resolves to the caller's access to `target`, or throws 404 (not yours),
/// 403 (your role can't) or 403 step_up_required.
async function check(db, user, action, target) {
  const rule = PERMISSIONS[action];
  if (!rule) throw new Error(`Unknown action ${action}`);
  if (rule.roles === null) {
    if (rule.stepUp) requireFreshStepUp(user);
    return { can: () => false };
  }

  const place = await locate(db, target);
  if (!place) throw notFound();

  const member = (await db.query(
    `SELECT m.id, m.role, o.status AS org_status
       FROM org_members m JOIN retailer_orgs o ON o.id = m.org_id
      WHERE m.org_id = $1 AND m.user_id = $2 AND m.status = 'active'`,
    [place.org_id, user.id]
  )).rows[0];

  if (!member) {
    if (rule.admin && (await isPlatformAdmin(db, user.id))) {
      return { orgId: place.org_id, role: 'platform_admin', memberId: null, outlets: null, can: (a) => Boolean(PERMISSIONS[a].admin) };
    }
    throw notFound();
  }

  const outlets = SCOPED_ROLES.has(member.role) ? await assignedOutlets(db, member.id) : null;
  if (outlets) {
    if (place.station_id && !outlets.stationIds.includes(place.station_id)) throw notFound();
    if (place.swap_point_id && !outlets.swapPointIds.includes(place.swap_point_id)) throw notFound();
  }
  if (!rule.roles.includes(member.role)) throw new HttpError(403, "Your role can't do this");
  if (rule.stepUp) requireFreshStepUp(user);
  if (member.org_status === 'suspended' && !rule.read) {
    throw new HttpError(403, 'This organisation is suspended');
  }

  return {
    orgId: place.org_id,
    role: member.role,
    memberId: member.id,
    outlets,
    can: (other) => roleCan(member.role, other),
  };
}

/// Express middleware. `resource(req)` returns { type, id }; see on().
function authorize(action, resource) {
  return (req, res, next) => {
    Promise.resolve(resource ? resource(req) : null)
      .then((target) => check(pool, req.user, action, target))
      .then((access) => {
        req.access = access;
        next();
      })
      .catch(next);
  };
}

/// on('station') reads req.params.id; on('org', 'orgId') reads req.params.orgId.
const on = (type, param = 'id') => (req) => ({ type, id: req.params[param] });

/// EcoCharge staff only. Anyone else sees nothing there.
function authorizeAdmin(req, res, next) {
  isPlatformAdmin(pool, req.user.id)
    .then((admin) => next(admin ? undefined : notFound()))
    .catch(next);
}

module.exports = { PERMISSIONS, authorize, authorizeAdmin, check, on, actionsFor, isPlatformAdmin, assignedOutlets };
