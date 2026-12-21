// Adds one row to the append-only audit log. Pass the transaction's client so
// the entry is written only if the change is.
async function audit(db, { actor, orgId = null, action, entity, entityId = null, before = null, after = null }) {
  await db.query(
    `INSERT INTO audit_log (actor_user_id, org_id, action, entity, entity_id, before, after)
     VALUES ($1, $2, $3, $4, $5, $6, $7)`,
    [actor || null, orgId, action, entity, entityId && String(entityId),
      before && JSON.stringify(before), after && JSON.stringify(after)]
  );
}

module.exports = { audit };
