/// A number typed into a clinical field: a temperature, a weight, a heart
/// rate, a volume.
///
/// `double.tryParse` reads "39.8" and returns null for "39,8", the decimal
/// comma a French- or Arabic-region keyboard types; the forms then saved the
/// row without the value, and a temperature, glucose or weight was dropped
/// with nothing said (the 2026-10-09 review). Here both separators are read,
/// and a field that holds something unreadable is named by [unreadable], so
/// the form refuses it instead of saving without it.
abstract final class ClinicalNumber {
  /// The number in [text], with a decimal point or a decimal comma; null when
  /// [text] is empty or is not one number.
  static double? parse(String text) {
    var t = text.trim().replaceAll(' ', '');
    if (t.isEmpty) return null;
    final commas = ','.allMatches(t).length;
    if (commas > 1 || (commas == 1 && t.contains('.'))) return null;
    t = t.replaceAll(',', '.');
    final v = double.tryParse(t);
    return v != null && v.isFinite ? v : null;
  }

  /// The whole number in [text] ("92", "92,0"); null when empty, not a number,
  /// or not whole - a heart rate of 92.5 is a slip, not a reading.
  static int? parseWhole(String text) {
    final v = parse(text);
    if (v == null || v != v.truncateToDouble()) return null;
    return v.toInt();
  }

  /// The labels of the fields that hold something but not a number:
  /// [decimals] may be fractional, [wholes] must be whole. Empty when every
  /// field is empty or readable.
  static List<String> unreadable({
    Map<String, String> decimals = const {},
    Map<String, String> wholes = const {},
  }) =>
      [
        for (final e in decimals.entries)
          if (e.value.trim().isNotEmpty && parse(e.value) == null) e.key,
        for (final e in wholes.entries)
          if (e.value.trim().isNotEmpty && parseWhole(e.value) == null) e.key,
      ];

  /// What a form says when [labels] could not be read. Nothing was saved.
  static String unreadableMessage(List<String> labels) =>
      'Not a number: ${labels.join(', ')}. Correct ${labels.length == 1 ? 'it' : 'them'} '
      'and save again; nothing was saved.';
}
