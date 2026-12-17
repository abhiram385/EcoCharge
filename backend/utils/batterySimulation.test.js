const {
  computeBatteryPct,
  randomStartBatteryPct,
  isValidAutoStopPct,
} = require('./batterySimulation');

describe('randomStartBatteryPct', () => {
  it('returns an integer between 15 and 55 inclusive', () => {
    for (let i = 0; i < 200; i++) {
      const v = randomStartBatteryPct();
      expect(Number.isInteger(v)).toBe(true);
      expect(v).toBeGreaterThanOrEqual(15);
      expect(v).toBeLessThanOrEqual(55);
    }
  });
});

describe('computeBatteryPct', () => {
  it('adds energy delivered as a percentage of capacity to the starting level', () => {
    // 20 kWh into a 40kWh battery = +50 percentage points
    expect(computeBatteryPct(20, 20)).toBe(70);
  });

  it('caps at 100 even if energy exceeds capacity', () => {
    expect(computeBatteryPct(50, 100)).toBe(100);
  });

  it('handles zero energy delivered', () => {
    expect(computeBatteryPct(35, 0)).toBe(35);
  });

  it('uses a custom capacity when provided', () => {
    // 2 kWh into a 4kWh battery = +50 percentage points
    expect(computeBatteryPct(20, 2, 4)).toBe(70);
  });

  it('defaults to the global BATTERY_CAPACITY_KWH when no capacity is given', () => {
    expect(computeBatteryPct(20, 20)).toBe(computeBatteryPct(20, 20, 40));
  });

  it('caps at 100 with a custom capacity too', () => {
    expect(computeBatteryPct(50, 10, 4)).toBe(100);
  });
});

describe('isValidAutoStopPct', () => {
  it('accepts any whole percentage from 1 to 100', () => {
    for (const v of [1, 10, 15, 74, 85, 100]) {
      expect(isValidAutoStopPct(v)).toBe(true);
    }
  });

  it('rejects fractions, out of range values and non-numbers', () => {
    for (const v of [0, 101, 72.5, -5, NaN, '80', null]) {
      expect(isValidAutoStopPct(v)).toBe(false);
    }
  });
});
