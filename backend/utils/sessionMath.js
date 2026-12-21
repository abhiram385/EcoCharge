// Energy and cost of a session, worked out from timestamps and the price and
// power stored when it started. Never depends on when a job happened to run.
const { computeBatteryPct } = require('./batterySimulation');

const MAX_SESSION_KWH = 100; // cap for demo

function computeCharge(row, at = new Date()) {
  const power = Number(row.power_kw_snapshot ?? row.power_kw);
  const price = Number(row.price_per_kwh_snapshot ?? row.price_per_kwh);
  const capacity = Number(row.battery_capacity_kwh);
  const start = Number(row.start_battery_pct);
  const startedAt = new Date(row.started_at).getTime();

  // auto_stop_pct of null means "charge to 100%".
  const targetPct = row.auto_stop_pct ?? 100;
  const limitKwh = Math.min((Math.max(0, targetPct - start) / 100) * capacity, MAX_SESSION_KWH);
  const elapsedKwh = (Math.max(0, at.getTime() - startedAt) / 3600000) * power;
  const reachedTarget = elapsedKwh >= limitKwh;
  // Nothing past the target is delivered, so nothing past it is billed.
  const energyKwh = reachedTarget ? limitKwh : elapsedKwh;

  return {
    energyKwh,
    cost: Number((energyKwh * price).toFixed(2)),
    powerKw: power,
    pricePerKwh: price,
    batteryPct: computeBatteryPct(start, energyKwh, capacity),
    reachedTarget,
    targetReachedAt: reachedTarget ? new Date(startedAt + (limitKwh / power) * 3600000) : null,
  };
}

module.exports = { computeCharge, MAX_SESSION_KWH };
