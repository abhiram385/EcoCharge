const { buildHistoryCsv } = require('./historyExport');

describe('buildHistoryCsv', () => {
  it('returns just the header row when there is no history', () => {
    const csv = buildHistoryCsv({ transactions: [], sessions: [] });
    expect(csv).toBe('date,type,description,amount,energy_kwh,station_name');
  });

  it('formats a wallet transaction row with energy_kwh and station_name blank', () => {
    const csv = buildHistoryCsv({
      transactions: [
        { type: 'topup', amount: '500.00', reference: 'pay_ABC123', created_at: '2026-09-01T10:00:00.000Z' },
      ],
      sessions: [],
    });
    const lines = csv.split('\n');
    expect(lines[1]).toBe('2026-09-01T10:00:00.000Z,topup,pay_ABC123,500.00,,');
  });

  it('formats a charging session row as type charging_session with amount=cost', () => {
    const csv = buildHistoryCsv({
      transactions: [],
      sessions: [
        {
          started_at: '2026-09-02T08:00:00.000Z',
          cost: '150.00',
          energy_kwh: '10.000',
          station_name: 'Koramangala Hub',
        },
      ],
    });
    const lines = csv.split('\n');
    expect(lines[1]).toBe('2026-09-02T08:00:00.000Z,charging_session,,150.00,10.000,Koramangala Hub');
  });

  it('sorts rows from both sources by date, most recent first', () => {
    const csv = buildHistoryCsv({
      transactions: [
        { type: 'topup', amount: '500.00', reference: 'pay_OLD', created_at: '2026-09-01T00:00:00.000Z' },
        { type: 'topup', amount: '200.00', reference: 'pay_NEW', created_at: '2026-09-05T00:00:00.000Z' },
      ],
      sessions: [
        {
          started_at: '2026-09-03T00:00:00.000Z',
          cost: '75.00',
          energy_kwh: '5.000',
          station_name: 'Indiranagar Hub',
        },
      ],
    });
    const lines = csv.split('\n');
    expect(lines[1]).toContain('pay_NEW');
    expect(lines[2]).toContain('Indiranagar Hub');
    expect(lines[3]).toContain('pay_OLD');
  });

  it('quotes and escapes fields containing commas or double quotes', () => {
    const csv = buildHistoryCsv({
      transactions: [],
      sessions: [
        {
          started_at: '2026-09-02T08:00:00.000Z',
          cost: '150.00',
          energy_kwh: '10.000',
          station_name: 'Hub, "Downtown"',
        },
      ],
    });
    const lines = csv.split('\n');
    expect(lines[1]).toBe('2026-09-02T08:00:00.000Z,charging_session,,150.00,10.000,"Hub, ""Downtown"""');
  });
});
