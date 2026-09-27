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

  /// Whether this SmartList allows picking multiple choices (`{;A|B|C}` or `{+A|B|C}`).
  final bool isMultiSelect;

  /// The pre-selected or standard default option, if marked with `*` or `default:`.
  final String? defaultOption;

  const SmartListMatch({
    required this.start,
    required this.end,
    required this.raw,
    required this.options,
    this.isMultiSelect = false,
    this.defaultOption,
  });

  int get length => end - start;

  /// Whether any option contains nested sub-choices.
  bool get hasNested => options.any((o) => o.contains('{'));

  /// Whether this SmartList specifies a default/normal option.
  bool get hasDefault => defaultOption != null && defaultOption!.isNotEmpty;
}

abstract final class SmartListParser {
  /// Regular expression matching simple `{Option A|Option B|...}`.
  /// Retained for backwards compatibility.
  static final RegExp regex = RegExp(r'\{([^{}\r\n]+)\}');

  /// Finds all top-level SmartList occurrences in [text], supporting nested braces,
  /// multi-select lists (`{;...}` or `{+...}`), and defaults (`*Option`).
  static List<SmartListMatch> findAll(String text) {
    if (!text.contains('{')) return const [];

    final matches = <SmartListMatch>[];
    var depth = 0;
    var startIdx = -1;

    for (var i = 0; i < text.length; i++) {
      final char = text[i];

      // Reset depth on newline to prevent unclosed braces spanning across paragraphs
      if (char == '\n') {
        depth = 0;
        startIdx = -1;
        continue;
      }

      if (char == '{') {
        if (depth == 0) {
          startIdx = i;
        }
        depth++;
      } else if (char == '}' && depth > 0) {
        depth--;
        if (depth == 0 && startIdx != -1) {
          final raw = text.substring(startIdx, i + 1);
          var inner = text.substring(startIdx + 1, i).trim();

          if (inner.isNotEmpty) {
            var isMultiSelect = false;
            if (inner.startsWith(';') || inner.startsWith('+')) {
              isMultiSelect = true;
              inner = inner.substring(1).trim();
            }

            final parsed = _splitTopLevelOptions(inner);
            if (parsed.options.isNotEmpty) {
              matches.add(
                SmartListMatch(
                  start: startIdx,
                  end: i + 1,
                  raw: raw,
                  options: parsed.options,
                  isMultiSelect: isMultiSelect,
                  defaultOption: parsed.defaultOption,
                ),
              );
            }
          }
          startIdx = -1;
        }
      }
    }
    return matches;
  }

  /// Splits inner SmartList choices by '|', respecting nested `{...}` braces
  /// and extracting any default option marked with `*` or `default:`.
  static ({List<String> options, String? defaultOption}) _splitTopLevelOptions(
    String inner,
  ) {
    final rawOptions = <String>[];
    var depth = 0;
    var start = 0;

    for (var i = 0; i < inner.length; i++) {
      final c = inner[i];
      if (c == '{') {
        depth++;
      } else if (c == '}' && depth > 0) {
        depth--;
      } else if (c == '|' && depth == 0) {
        final opt = inner.substring(start, i).trim();
        if (opt.isNotEmpty) rawOptions.add(opt);
        start = i + 1;
      }
    }

    if (start < inner.length) {
      final opt = inner.substring(start).trim();
      if (opt.isNotEmpty) rawOptions.add(opt);
    }

    final cleanOptions = <String>[];
    String? defaultOption;

    for (final opt in rawOptions) {
      if (opt.startsWith('*')) {
        final clean = opt.substring(1).trim();
        defaultOption ??= clean;
        cleanOptions.add(clean);
      } else if (opt.toLowerCase().startsWith('default:')) {
        final clean = opt.substring(8).trim();
        defaultOption ??= clean;
        cleanOptions.add(clean);
      } else {
        cleanOptions.add(opt);
      }
    }

    return (options: cleanOptions, defaultOption: defaultOption);
  }

  /// Joins multiple selected options using natural English grammar:
  /// - 1 item: "fever"
  /// - 2 items: "fever and cough"
  /// - 3+ items: "fever, cough, and chills"
  static String joinOptions(List<String> selected) {
    if (selected.isEmpty) return '';
    if (selected.length == 1) return selected.first;
    if (selected.length == 2) return '${selected[0]} and ${selected[1]}';
    final leading = selected.sublist(0, selected.length - 1).join(', ');
    return '$leading, and ${selected.last}';
  }

  /// Resolves all SmartLists in [text] that have a marked default value,
  /// replacing them in one pass from end to start.
  static String resolveAllDefaults(String text) {
    final matches = findAll(text).where((m) => m.hasDefault).toList();
    if (matches.isEmpty) return text;

    var updated = text;
    // Replace backwards so earlier indices don't shift
    for (var i = matches.length - 1; i >= 0; i--) {
      final m = matches[i];
      updated = replaceMatch(updated, m, m.defaultOption!);
    }
    return updated;
  }

  /// Finds the first SmartList match in [text], or `null` if none.
  static SmartListMatch? findFirst(String text) {
    final all = findAll(text);
    return all.isEmpty ? null : all.first;
  }

  /// Whether [text] contains any unresolved `{...}` placeholders.
  static bool hasUnresolved(String text) {
    if (!text.contains('{')) return false;
    return findAll(text).isNotEmpty;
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
