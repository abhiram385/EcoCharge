const { normalizeRegNumber } = require('./regNumber');

describe('normalizeRegNumber', () => {
  it('spaces a standard plate', () => {
    expect(normalizeRegNumber('mp04ab1234')).toBe('MP 04 AB 1234');
    expect(normalizeRegNumber('DL-3-CAB-1234')).toBe('DL 03 CAB 1234');
  });

  it('accepts a Bharat series plate', () => {
    expect(normalizeRegNumber('22bh1234aa')).toBe('22 BH 1234 AA');
  });

  it('rejects anything else', () => {
    for (const bad of ['', 'ABC', '1234', 'XX04AB1234', 'MP04AB123', 'MP04AB12345', 'MP041234', 'MP 04 AB 12 34 X']) {
      expect(normalizeRegNumber(bad)).toBeNull();
    }
  });
});
