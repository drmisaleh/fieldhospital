/// A patient's medical record number: eight digits, a seven-digit serial and
/// a check digit, e.g. `10000011`.
///
/// The database issues it (20261223100000, `patients.mrn`) and never changes
/// it; the app only shows it and searches by it. The check digit is mod 11
/// over weights 8..2, the same as `public.mrn_check_digit`: it catches every
/// single mistyped digit and every swap of two neighbouring digits.
abstract final class MedicalRecordNumber {
  static final RegExp _serial = RegExp(r'^[0-9]{7}$');
  static final RegExp _mrn = RegExp(r'^[1-9][0-9]{7}$');
  static final RegExp _separators = RegExp(r'[\s-]');
  static final RegExp _digits = RegExp(r'^[0-9]+$');

  /// The check digit for a seven-digit [serial], or null when it has none
  /// (its remainder makes 10, so the database skips the serial) or is not
  /// seven digits.
  static int? checkDigit(String serial) {
    if (!_serial.hasMatch(serial)) return null;
    var sum = 0;
    for (var i = 0; i < 7; i++) {
      sum += (serial.codeUnitAt(i) - 0x30) * (8 - i);
    }
    final remainder = sum % 11;
    if (remainder == 0) return 0;
    if (remainder == 1) return null;
    return 11 - remainder;
  }

  /// Whether [mrn] is eight digits, does not start with 0, and ends in the
  /// check digit of the first seven.
  static bool isValid(String? mrn) {
    if (mrn == null || !_mrn.hasMatch(mrn)) return false;
    return checkDigit(mrn.substring(0, 7)) == mrn.codeUnitAt(7) - 0x30;
  }

  /// The digits of a search [query] typed as a record number - spaces and
  /// hyphens dropped, as someone reading one off a wristband may type them -
  /// or null when the query is not digits.
  static String? digitsOf(String query) {
    final digits = query.replaceAll(_separators, '');
    return _digits.hasMatch(digits) ? digits : null;
  }

  /// The record number on its own, for a "MRN: ..." field. A patient not
  /// yet saved has none.
  static String value(String? mrn) =>
      (mrn == null || mrn.isEmpty) ? 'not issued' : mrn;

  /// How a record number is printed beside a patient: `MRN 10000011`.
  static String label(String? mrn) => 'MRN ${value(mrn)}';
}
