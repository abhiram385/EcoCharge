// What riders are told about an outlet, and finding one from a request.
const { visible } = require('./visibility');
const { gstPct, toPaise } = require('../ledger/ledger');
const { upcomingPrices } = require('./pricing');
const { HttpError, isUuid } = require('../utils/httpError');

/// { id, column, name, orgId } from { stationId } or { swapPointId }, for outlets riders can see.
async function outletFrom(db, source) {
  const station = source.stationId;
  const id = station || source.swapPointId;
  if (!id || (station && source.swapPointId)) throw new HttpError(400, 'Give either stationId or swapPointId');
  const table = station ? 'stations' : 'swap_points';
  const { rows } = isUuid(id)
    ? await db.query(`SELECT id, name, org_id FROM ${table} o WHERE o.id = $1 AND ${visible('o')}`, [id])
    : { rows: [] };
  if (rows.length === 0) throw new HttpError(404, 'Outlet not found');
  return { id, column: station ? 'station_id' : 'swap_point_id', name: rows[0].name, orgId: rows[0].org_id };
}

/// Prices include GST; this shows how much of one is tax.
function taxBreakdown(price) {
  const paise = toPaise(price);
  const gst = Math.round((paise * gstPct()) / (100 + gstPct()));
  return { beforeTax: (paise - gst) / 100, gst: gst / 100, gstPct: gstPct() };
}

/// Operator, reliability and review figures for a rider's detail page.
async function outletExtras(db, column, row) {
  const org = row.org_id
    ? (await db.query('SELECT display_name FROM retailer_orgs WHERE id = $1', [row.org_id])).rows[0]
    : null;
  const reviews = (await db.query(
    `SELECT ROUND(AVG(stars), 1)::float AS stars, count(*)::int AS n FROM reviews WHERE ${column} = $1`,
    [row.id]
  )).rows[0];
  return {
    operatorName: org?.display_name || 'EcoCharge',
    reliability: row.reliability_score ?? null,
    reviewStars: reviews.stars,
    reviewCount: reviews.n,
  };
}

/// Approved price changes still to come, for the given connectors or pack types.
async function priceChanges(db, column, ids) {
  return (await upcomingPrices(db, column, ids)).map((c) => ({
    [column === 'connector_id' ? 'connectorId' : 'packId']: c.targetId,
    price: c.price,
    effectiveAt: c.effectiveAt,
    timeBands: c.timeBands,
  }));
}

module.exports = { outletFrom, outletExtras, taxBreakdown, priceChanges };
