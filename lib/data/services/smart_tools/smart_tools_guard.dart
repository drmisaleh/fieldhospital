import 'smart_list_parser.dart';

/// Pre-signature clinical safety check for SmartTools.
///
/// Prevents clinicians from signing notes that contain raw, unresolved
/// template choices (e.g. `{mild|moderate|severe}`).
abstract final class SmartToolsGuard {
  /// Returns a map of section names to the count of unresolved SmartLists
  /// within each section.
  static Map<String, int> unresolvedBySection(
    Map<String, String> sectionTexts,
  ) {
    final result = <String, int>{};
    for (final entry in sectionTexts.entries) {
      final matches = SmartListParser.findAll(entry.value);
      if (matches.isNotEmpty) {
        result[entry.key] = matches.length;
      }
    }
    return result;
  }

  /// Whether any section contains unresolved template choices.
  static bool hasUnresolved(Map<String, String> sectionTexts) {
    for (final text in sectionTexts.values) {
      if (SmartListParser.hasUnresolved(text)) return true;
    }
    return false;
  }

  /// Returns a human-friendly blocking message for the signing modal,
  /// or `null` if all placeholders have been resolved.
  static String? blockingReason(Map<String, String> sectionTexts) {
    final unresolved = unresolvedBySection(sectionTexts);
    if (unresolved.isEmpty) return null;

    if (unresolved.length == 1) {
      final entry = unresolved.entries.first;
      final count = entry.value;
      final noun = count == 1 ? 'choice' : 'choices';
      return 'The ${entry.key} section contains $count unselected template $noun ({...}). Please resolve before signing.';
    }

    final sections = unresolved.keys.join(', ');
    return 'These sections contain unselected template choices ({...}): $sections. Please resolve before signing.';
  }
}
