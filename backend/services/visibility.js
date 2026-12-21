// Riders see an outlet only once it is live and its organisation is in good
// standing. EcoCharge's own outlets (no organisation) only need to be live.
const visible = (alias) => `(${alias}.status = 'live' AND (${alias}.org_id IS NULL OR EXISTS (
  SELECT 1 FROM retailer_orgs ro WHERE ro.id = ${alias}.org_id AND ro.status IN ('verified', 'active'))))`;

module.exports = { visible };
