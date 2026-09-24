import 'package:flutter/material.dart';

import '../../../../../data/services/smart_tools/smart_list_parser.dart';
import 'clinical_markdown_spans.dart';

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

/// Which fields should use this
/// -----------------------------
/// Narrative ones: prose a clinician composes and another reads back — a SOAP
/// section, an HPI, an impression, an operative note. Those are worth styling
/// as they are typed.
///
/// Not the short structured fields, which are most of them. Of the multi-line
/// inputs in this app, 84 are two lines and 25 are three: a reason for
/// retraction, a comment on a dose, a justification. Markdown in a two-line
/// reason is noise, and a stray asterisk styling itself there is worse than
/// noise. The test is not how long the field is but whether anyone writes
/// prose in it.
///
/// A specialized [TextEditingController] for clinical documentation.
///
/// Features:
/// 1. Real-time inline syntax highlighting for unresolved SmartLists (`{...}`).
/// 2. Active dot-trigger (`.phrase`) detection at cursor for autocompletion.
/// 3. One-step template expansion with automatic cursor positioning.
class SmartTextEditingController extends TextEditingController {
  SmartTextEditingController({super.text});

  // Scanning a long ward-round note costs a few milliseconds, and
  // EditableText rebuilds more than once per keystroke — the value changes,
  // then the selection does — so the same text would otherwise be scanned
  // twice for every character typed. Only a genuine change recomputes.
  String? _cachedText;
  TextStyle? _cachedStyle;
  Brightness? _cachedBrightness;
  TextRange? _cachedComposing;
  TextSpan? _cachedSpan;

  /// Styles the text without changing a character of it.
  ///
  /// Both producers write into one mark list rather than running in sequence,
  /// because their ranges overlap: a SmartList can sit inside `**bold**`, and
  /// both can sit inside a heading. [ClinicalMarkdownSpans.flatten] resolves
  /// the overlap; [MarkPriority] decides who wins where they collide.
  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final rawText = value.text;
    if (rawText.isEmpty) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }

    final brightness = Theme.of(context).brightness;
    final composing = withComposing ? value.composing : TextRange.empty;
    final cached = _cachedSpan;
    if (cached != null &&
        _cachedText == rawText &&
        _cachedStyle == style &&
        _cachedBrightness == brightness &&
        _cachedComposing == composing) {
      return cached;
    }

    final theme = MarkdownSpanTheme.of(context);
    final smartLists = SmartListParser.findAll(rawText);

    final marks = <StyleMark>[
      for (final match in smartLists)
        StyleMark(
          start: match.start,
          end: match.end,
          priority: MarkPriority.smartList,
          // Background and colour are the placeholder's own, but weight is
          // only supplied when nothing else set one: a `{a|b}` the clinician
          // typed inside `**...**` should still read as bold.
          apply: (s) => s.copyWith(
            backgroundColor: _placeholderBackground(context),
            color: _placeholderForeground(context),
            fontWeight: s.fontWeight ?? FontWeight.w600,
          ),
        ),
      // SmartLists are opaque to the Markdown scanner. Without this the `|`
      // in `{left|right}` would split a table cell, or close emphasis opened
      // outside the placeholder.
      ...ClinicalMarkdownSpans.scan(
        rawText,
        theme: theme,
        opaqueRanges: [for (final m in smartLists) (m.start, m.end)],
      ),
    ];

    // The IME composing run has to be drawn, or dictation and Arabic input
    // lose the underline telling the clinician what the keyboard is still
    // holding. Flutter only draws it for us on the default path, and we have
    // left that path as soon as there is a single mark.
    if (withComposing &&
        !value.composing.isCollapsed &&
        value.isComposingRangeValid) {
      marks.add(
        StyleMark(
          start: value.composing.start,
          end: value.composing.end,
          priority: MarkPriority.composing,
          apply: (s) => s.copyWith(
            decoration: TextDecoration.underline,
            decorationColor: s.color,
          ),
        ),
      );
    }

    // Plain prose produces no marks at all, and that is the common case — so
    // it is cached too, rather than rescanning on every rebuild.
    final span = marks.isEmpty
        ? super.buildTextSpan(
            context: context,
            style: style,
            withComposing: withComposing,
          )
        : ClinicalMarkdownSpans.flatten(
            text: rawText,
            base: style,
            marks: marks,
          );

    _cachedText = rawText;
    _cachedStyle = style;
    _cachedBrightness = brightness;
    _cachedComposing = composing;
    _cachedSpan = span;
    return span;
  }

  static Color _placeholderBackground(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark
        ? Colors.amber.shade900.withValues(alpha: 0.35)
        : Colors.amber.shade100;
  }

  static Color _placeholderForeground(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark
        ? Colors.amber.shade200
        : Colors.amber.shade900;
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
