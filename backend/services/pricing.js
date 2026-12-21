// What something costs at a given moment: the newest approved tariff that has
// taken effect by then, adjusted for its off-peak bands, else the base price.
// Bands and hour boundaries are in Indian Standard Time.

const IST_MINUTES = 330;
const HOUR = 3600000;

const istMinutes = (at) => {
  const d = new Date(at.getTime() + IST_MINUTES * 60000);
  return d.getUTCHours() * 60 + d.getUTCMinutes();
};

/// The first IST hour boundary at or after `at`.
const hourBoundaryAtOrAfter = (at) =>
  new Date(Math.ceil((at.getTime() + IST_MINUTES * 60000) / HOUR) * HOUR - IST_MINUTES * 60000);

const toMinutes = (hhmm) => Number(hhmm.slice(0, 2)) * 60 + Number(hhmm.slice(3));
const HHMM = /^([01]\d|2[0-3]):[0-5]\d$/;

/// [{ start: '22:00', end: '06:00', price }] — a band may cross midnight.
function validTimeBands(bands) {
  return Array.isArray(bands) && bands.length <= 6 && bands.every(
    (b) => b && HHMM.test(b.start) && HHMM.test(b.end) && b.start !== b.end && Number(b.price) > 0
  );
}

function priceInBands(tariff, at) {
  const now = istMinutes(at);
  for (const band of tariff.time_bands || []) {
    const start = toMinutes(band.start);
    const end = toMinutes(band.end);
    const inside = start < end ? now >= start && now < end : now >= start || now < end;
    if (inside) return Number(band.price);
  }
  return Number(tariff.price);
}

const targetColumn = (target) => (target.connectorId ? 'connector_id' : 'swap_pack_id');
const targetId = (target) => target.connectorId || target.swapPackId;

async function tariffAt(db, target, at) {
  const { rows } = await db.query(
    `SELECT * FROM tariffs
      WHERE ${targetColumn(target)} = $1 AND approved_at IS NOT NULL AND effective_at <= $2
      ORDER BY effective_at DESC, approved_at DESC LIMIT 1`,
    [targetId(target), at]
  );
  return rows[0] || null;
}

/// { price, tariffId } in force for a connector or swap pack at `at`.
async function resolvePrice(db, target, basePrice, at = new Date()) {
  const tariff = await tariffAt(db, target, at);
  return tariff
    ? { price: priceInBands(tariff, at), tariffId: tariff.id }
    : { price: Number(basePrice), tariffId: null };
}

/// Approved changes that haven't started yet.
async function upcomingPrices(db, column, ids) {
  if (ids.length === 0) return [];
  const { rows } = await db.query(
    `SELECT ${column} AS target_id, price, effective_at, time_bands FROM tariffs
      WHERE ${column} = ANY($1) AND approved_at IS NOT NULL AND status <> 'superseded'
        AND effective_at > now()
      ORDER BY effective_at`,
    [ids]
  );
  return rows.map((r) => ({
    targetId: r.target_id,
    price: Number(r.price),
    effectiveAt: r.effective_at,
    timeBands: r.time_bands,
  }));
}

module.exports = { resolvePrice, upcomingPrices, priceInBands, hourBoundaryAtOrAfter, validTimeBands };
