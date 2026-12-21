// CSV that is safe to open in a spreadsheet: a cell starting with = + - @ (or a
// tab or return) is run as a formula by Excel and friends, and names typed by a
// retailer or rider end up in these files.
const PLAIN_NUMBER = /^-?\d+(\.\d+)?$/;

function csvField(value) {
  if (value === null || value === undefined) return '';
  let text = value instanceof Date ? value.toISOString() : String(value);
  if (/^[=+\-@\t\r]/.test(text) && !PLAIN_NUMBER.test(text)) text = `'${text}`;
  return /[",\n\r]/.test(text) ? `"${text.replace(/"/g, '""')}"` : text;
}

/// header: column names; rows: objects keyed by those names.
function toCsv(header, rows) {
  return [header.join(','), ...rows.map((row) => header.map((key) => csvField(row[key])).join(','))].join('\n');
}

module.exports = { csvField, toCsv };
