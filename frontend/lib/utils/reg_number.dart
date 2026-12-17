/// Indian registration numbers. Kept in step with backend/utils/regNumber.js.
///   standard  MP 04 AB 1234  (state, RTO district, series, number)
///   Bharat    22 BH 1234 AA  (year, "BH", number, series)
library;

const _stateCodes = {
  'AN', 'AP', 'AR', 'AS', 'BR', 'CG', 'CH', 'DD', 'DL', 'DN', 'GA', 'GJ', 'HP', 'HR', 'JH', 'JK', 'KA', 'KL', 'LA',
  'LD', 'MH', 'ML', 'MN', 'MP', 'MZ', 'NL', 'OD', 'OR', 'PB', 'PY', 'RJ', 'SK', 'TG', 'TN', 'TR', 'TS', 'UA', 'UK',
  'UP', 'WB',
};

const regNumberError = 'Use the format MP 04 AB 1234 (or 22 BH 1234 AA)';

/// The plate spaced the usual way, or null if it isn't a valid one.
String? normalizeRegNumber(String input) {
  final compact = input.toUpperCase().replaceAll(RegExp(r'[\s-]'), '');

  final bharat = RegExp(r'^(\d{2})BH(\d{4})([A-Z]{1,2})$').firstMatch(compact);
  if (bharat != null) return '${bharat[1]} BH ${bharat[2]} ${bharat[3]}';

  final standard = RegExp(r'^([A-Z]{2})(\d{1,2})([A-Z]{1,3})(\d{4})$').firstMatch(compact);
  if (standard != null && _stateCodes.contains(standard[1])) {
    return '${standard[1]} ${standard[2]!.padLeft(2, '0')} ${standard[3]} ${standard[4]}';
  }
  return null;
}
