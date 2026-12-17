const crypto = require('crypto');

const BATTERY_CAPACITY_KWH = 40;

function randomStartBatteryPct() {
  return crypto.randomInt(15, 56); // 15–55 inclusive (upper bound is exclusive)
}

function computeBatteryPct(startBatteryPct, energyKwh, capacityKwh = BATTERY_CAPACITY_KWH) {
  const pct = Number(startBatteryPct) + (Number(energyKwh) / Number(capacityKwh)) * 100;
  return Math.min(100, pct);
}

function isValidAutoStopPct(value) {
  return Number.isInteger(value) && value >= 1 && value <= 100;
}

module.exports = {
  BATTERY_CAPACITY_KWH,
  randomStartBatteryPct,
  computeBatteryPct,
  isValidAutoStopPct,
};
