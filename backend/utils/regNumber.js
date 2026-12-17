// Indian registration numbers. Two layouts are in use:
//   standard  MP 04 AB 1234  (state, RTO district, series, number)
//   Bharat    22 BH 1234 AA  (year, "BH", number, series)
const STATE_CODES = 'AN AP AR AS BR CG CH DD DL DN GA GJ HP HR JH JK KA KL LA LD MH ML MN MP MZ NL OD OR PB PY RJ SK TG TN TR TS UA UK UP WB'.split(' ');

// Returns the plate spaced the usual way, or null if it isn't a valid one.
function normalizeRegNumber(input) {
  const compact = String(input).toUpperCase().replace(/[\s-]/g, '');

  const bharat = compact.match(/^(\d{2})BH(\d{4})([A-Z]{1,2})$/);
  if (bharat) return `${bharat[1]} BH ${bharat[2]} ${bharat[3]}`;

  const standard = compact.match(/^([A-Z]{2})(\d{1,2})([A-Z]{1,3})(\d{4})$/);
  if (standard && STATE_CODES.includes(standard[1])) {
    return `${standard[1]} ${standard[2].padStart(2, '0')} ${standard[3]} ${standard[4]}`;
  }
  return null;
}

module.exports = { normalizeRegNumber };
