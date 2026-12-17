const HEADER = ['date', 'type', 'description', 'amount', 'energy_kwh', 'station_name'];

function csvField(value) {
  const str = value === null || value === undefined ? '' : String(value);
  return /[",\n]/.test(str) ? `"${str.replace(/"/g, '""')}"` : str;
}

function buildHistoryCsv({ transactions, sessions }) {
  const rows = [
    ...transactions.map((tx) => ({
      date: tx.created_at,
      type: tx.type,
      description: tx.reference,
      amount: tx.amount,
      energy_kwh: '',
      station_name: '',
    })),
    ...sessions.map((session) => ({
      date: session.started_at,
      type: 'charging_session',
      description: '',
      amount: session.cost,
      energy_kwh: session.energy_kwh,
      station_name: session.station_name,
    })),
  ];

  rows.sort((a, b) => new Date(b.date) - new Date(a.date));

  const lines = [HEADER.join(',')];
  for (const row of rows) {
    lines.push(HEADER.map((key) => csvField(row[key])).join(','));
  }
  return lines.join('\n');
}

module.exports = { buildHistoryCsv };
