import 'package:flutter/material.dart';

import '../../../../../data/services/smart_tools/smart_list_parser.dart';

/// Information about an active dot-phrase trigger at the user's cursor.
class DotTriggerMatch {
  /// Start index of the `.` character in the text.
  final int start;

  /// End index (usually the cursor position).
  final int end;

  /// The text typed after the dot, e.g. "so" for ".so".
  final String query;

  const DotTriggerMatch({
    required this.start,
    required this.end,
    required this.query,
  });

  int get length => end - start;
}

/// A specialized [TextEditingController] for clinical documentation.
///
/// Features:
/// 1. Real-time inline syntax highlighting for unresolved SmartLists (`{...}`).
/// 2. Active dot-trigger (`.phrase`) detection at cursor for autocompletion.
/// 3. One-step template expansion with automatic cursor positioning.
class SmartTextEditingController extends TextEditingController {
  SmartTextEditingController({super.text});

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final rawText = value.text;
    if (!rawText.contains('{')) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final placeholderBg = isDark
        ? Colors.amber.shade900.withValues(alpha: 0.35)
        : Colors.amber.shade100;
    final placeholderColor = isDark
        ? Colors.amber.shade200
        : Colors.amber.shade900;

    final spans = <InlineSpan>[];
    int lastEnd = 0;

    for (final match in SmartListParser.regex.allMatches(rawText)) {
      if (match.start > lastEnd) {
        spans.add(
          TextSpan(
            text: rawText.substring(lastEnd, match.start),
            style: style,
          ),
        );
      }

      // Styled placeholder badge for {Option 1|Option 2}
      spans.add(
        TextSpan(
          text: match.group(0),
          style: (style ?? const TextStyle()).copyWith(
            backgroundColor: placeholderBg,
            color: placeholderColor,
            fontWeight: FontWeight.w600,
          ),
        ),
      );

      lastEnd = match.end;
    }

    if (lastEnd < rawText.length) {
      spans.add(
        TextSpan(
          text: rawText.substring(lastEnd),
          style: style,
        ),
      );
    }

    return TextSpan(style: style, children: spans);
  }

  /// Detects whether the user is currently typing a `.dotphrase` at the cursor.
  ///
  /// Requires that the `.` is preceded by start-of-line or whitespace, so
  /// decimal numbers (e.g. `12.5 mg`) or email addresses are not treated as
  /// phrase triggers.
  DotTriggerMatch? getActiveDotTrigger() {
    final cursor = selection.baseOffset;
    if (cursor <= 0 || selection.baseOffset != selection.extentOffset) {
      return null;
    }

    final textBeforeCursor = text.substring(0, cursor);

    // Look for the last dot before cursor
    final lastDotIndex = textBeforeCursor.lastIndexOf('.');
    if (lastDotIndex < 0) return null;

    // Check that the character before the dot is whitespace, newline, or start of string
    if (lastDotIndex > 0) {
      final charBeforeDot = textBeforeCursor[lastDotIndex - 1];
      if (charBeforeDot != ' ' &&
          charBeforeDot != '\n' &&
          charBeforeDot != '\r' &&
          charBeforeDot != '\t') {
        return null;
      }
    }

    final query = textBeforeCursor.substring(lastDotIndex + 1);

    // If query contains spaces or line breaks, the user has moved past the trigger
    if (query.contains(' ') || query.contains('\n') || query.contains('\t')) {
      return null;
    }

    return DotTriggerMatch(
      start: lastDotIndex,
      end: cursor,
      query: query.toLowerCase(),
    );
  }

  /// Expands a `.trigger` into [expansionText].
  ///
  /// Replaces the typed trigger text and updates selection.
  void expandTrigger(DotTriggerMatch trigger, String expansionText) {
    final currentText = text;
    final prefix = currentText.substring(0, trigger.start);
    final suffix = currentText.substring(trigger.end);

    final newText = prefix + expansionText + suffix;
    text = newText;

    // Check if the expanded text contains a SmartList
    final firstMatch = SmartListParser.regex.firstMatch(expansionText);
    if (firstMatch != null) {
      // Highlight the first SmartList placeholder immediately
      final selStart = prefix.length + firstMatch.start;
      final selEnd = prefix.length + firstMatch.end;
      selection = TextSelection(baseOffset: selStart, extentOffset: selEnd);
    } else {
      // Position cursor at end of newly inserted text
      final targetOffset = prefix.length + expansionText.length;
      selection = TextSelection.collapsed(offset: targetOffset);
    }
  }

  /// Replaces the currently selected SmartList placeholder with [chosenOption].
  void replaceSmartList(SmartListMatch match, String chosenOption) {
    final newText = SmartListParser.replaceMatch(text, match, chosenOption);
    text = newText;

    // Advance cursor to end of the substituted option
    final newCursor = match.start + chosenOption.length;
    selection = TextSelection.collapsed(offset: newCursor);
  }
}
