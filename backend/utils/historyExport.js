const { toCsv } = require('./csv');

const HEADER = ['date', 'type', 'description', 'amount', 'energy_kwh', 'station_name'];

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

  return toCsv(HEADER, rows);
}

module.exports = { buildHistoryCsv };
