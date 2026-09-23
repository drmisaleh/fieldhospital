/// Parsing and navigation for bracketed picklists ({Option 1|Option 2}).
///
/// Implements Epic-style SmartLists: interactive placeholders that clinicians
/// can cycle through via the F2 key and resolve by picking one of the choices.
library;

/// Represents one `{option1|option2|...}` instance in text.
class SmartListMatch {
  final int start;
  final int end;
  final String raw;
  final List<String> options;

  const SmartListMatch({
    required this.start,
    required this.end,
    required this.raw,
    required this.options,
  });

  int get length => end - start;
}

abstract final class SmartListParser {
  /// Regular expression matching `{Option A|Option B|...}`.
  /// Disallows nested braces to avoid malformed expansions.
  static final RegExp regex = RegExp(r'\{([^{}\r\n]+)\}');

  /// Finds all SmartList occurrences in [text].
  static List<SmartListMatch> findAll(String text) {
    if (!text.contains('{')) return const [];

    final matches = <SmartListMatch>[];
    for (final m in regex.allMatches(text)) {
      final inner = m.group(1);
      if (inner == null || inner.trim().isEmpty) continue;

      final options = inner.split('|').map((s) => s.trim()).toList();
      matches.add(
        SmartListMatch(
          start: m.start,
          end: m.end,
          raw: m.group(0)!,
          options: options,
        ),
      );
    }
    return matches;
  }

  /// Whether [text] contains any unresolved `{...}` placeholders.
  static bool hasUnresolved(String text) {
    if (!text.contains('{')) return false;
    return regex.hasMatch(text);
  }

  /// Finds the next SmartList match starting from [cursorOffset].
  ///
  /// If no match exists after [cursorOffset], it wraps around to the beginning
  /// of [text]. Returns `null` if there are no SmartLists in [text].
  static SmartListMatch? findNext(String text, int cursorOffset) {
    final all = findAll(text);
    if (all.isEmpty) return null;

    final safeCursor = cursorOffset < 0 ? 0 : cursorOffset;

    // First check for matches occurring strictly after or starting at cursor
    for (final match in all) {
      if (match.start >= safeCursor) {
        return match;
      }
    }

    // Wrap around to first match
    return all.first;
  }

  /// Replaces the exact character range of [match] with [selectedOption].
  static String replaceMatch(
    String text,
    SmartListMatch match,
    String selectedOption,
  ) {
    if (match.start < 0 || match.end > text.length) return text;
    return text.substring(0, match.start) +
        selectedOption +
        text.substring(match.end);
  }
}
