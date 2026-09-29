import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../../data/services/lexicon/clinical_spell_checker.dart';
import '../../../../../data/services/smart_tools/smart_list_parser.dart';
import 'clinical_markdown_spans.dart';

/// Information about an active trigger at the user's cursor: a `.phrase`,
/// an `@token`, or a `## heading` line being typed.
class DotTriggerMatch {
  /// Start index of the sigil character in the text.
  final int start;

  /// End index (usually the cursor position).
  final int end;

  /// The text typed after the sigil, e.g. "so" for ".so".
  final String query;

  /// The character that opened the trigger: `.` for a phrase, `@` for a
  /// token, `#` for a heading.
  final String sigil;

  /// For a heading, how many `#` were typed; otherwise 0.
  final int level;

  const DotTriggerMatch({
    required this.start,
    required this.end,
    required this.query,
    this.sigil = '.',
    this.level = 0,
  });

  bool get isPhrase => sigil == '.';
  bool get isToken => sigil == '@';
  bool get isHeading => sigil == '#';

  /// A `{choice|choice}` placeholder the cursor is in. Not typed to find
  /// anything, so [query] is empty; the menu offers its options.
  bool get isSmartList => sigil == '{';

  /// A misspelled word the menu offers corrections for. Not typed to find
  /// anything either; [query] is the word as written.
  bool get isSpelling => sigil == '~';

  /// A plain word being typed, which the menu offers clinical words to
  /// finish. No sigil in the text; [query] is the word so far, as typed.
  bool get isWord => sigil == '+';

  /// What was typed, as a menu shows it back: `.so`, `@na`, `## ass`.
  String get typed => isSmartList
      ? '{…}'
      : isSpelling || isWord
      ? query
      : isHeading
      ? '${'#' * level}${query.isEmpty ? '' : ' $query'}'
      : '$sigil$query';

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
  (int, int)? _cachedSpelling;
  TextSpan? _cachedSpan;

  // Spellcheck. Off until [setSpelling] gives a checker, so a field without
  // one — every test that does not ask for it — styles exactly as before.
  ClinicalSpellChecker? _speller;
  Set<String> _ignored = const {};
  int _spellingVersion = 0;

  /// Whether the last change was typing: the text changed and the caret is
  /// a caret. The word just typed is not underlined until the clinician has
  /// moved past it — a word is not misspelled for being half written.
  bool _typing = false;

  @override
  set value(TextEditingValue newValue) {
    // EditableText sets the same value again after a keystroke; only a
    // real change says anything about typing.
    if (newValue != super.value) {
      _typing =
          newValue.text != super.value.text && newValue.selection.isCollapsed;
    }
    super.value = newValue;
  }

  /// Turns spellcheck on with [checker], or off with null, and sets the
  /// words this note ignores (lower case). Redraws only when something
  /// changed.
  void setSpelling(
    ClinicalSpellChecker? checker, {
    Set<String> ignored = const {},
  }) {
    if (identical(checker, _speller) && setEquals(ignored, _ignored)) return;
    _speller = checker;
    _ignored = Set.unmodifiable(ignored);
    _spellingVersion++;
    notifyListeners();
  }

  bool get spellCheckEnabled => _speller != null;

  /// Whether the last change was typing rather than moving the cursor.
  bool get isTyping => _typing;

  /// The plain word of at least [minLength] letters that ends at the
  /// cursor, as word completion sees it: null in the middle of a word, in a
  /// number or an identifier (`spo2`, `max_dose`), after a trigger's sigil
  /// (`.hpi`, `@na`, `##`), and inside a SmartList or inline code — each of
  /// which has its own menu or none.
  DotTriggerMatch? activeWordPrefix({int minLength = 3}) {
    final sel = selection;
    if (!sel.isValid || !sel.isCollapsed) return null;
    final raw = text;
    final cursor = sel.baseOffset;
    if (cursor < minLength || cursor > raw.length) return null;
    if (cursor < raw.length && _isWordChar(raw.codeUnitAt(cursor))) {
      return null;
    }
    var start = cursor;
    while (start > 0 && _isAsciiLetter(raw.codeUnitAt(start - 1))) {
      start--;
    }
    if (cursor - start < minLength) return null;
    if (start > 0) {
      final before = raw.codeUnitAt(start - 1);
      if (_isWordChar(before) || _notProseBefore.contains(before)) return null;
    }
    for (final r in _spellingSkips(raw)) {
      if (cursor > r.start && cursor <= r.end) return null;
    }
    return DotTriggerMatch(
      start: start,
      end: cursor,
      query: raw.substring(start, cursor),
      sigil: '+',
    );
  }

  /// Characters that, right before a run of letters, make it something
  /// other than a word being written: a trigger, a token, a SmartList
  /// option, an identifier, code, an escape.
  static final Set<int> _notProseBefore = '.@#{|_`\\\''.codeUnits.toSet();

  static bool _isAsciiLetter(int c) =>
      (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A);

  /// Letters of any script and digits: whatever joins onto a word.
  static bool _isWordChar(int c) =>
      _isAsciiLetter(c) || (c >= 0x30 && c <= 0x39) || c >= 0x80;

  /// Every misspelling in the note, SmartLists and inline code excepted.
  List<Misspelling> get misspellings {
    final speller = _speller;
    if (speller == null) return const [];
    final raw = text;
    return speller.check(raw, skip: _spellingSkips(raw), ignored: _ignored);
  }

  /// The misspellings drawn: all of them but the word still being typed,
  /// which is not underlined yet and so is not counted either.
  List<Misspelling> get shownMisspellings {
    final all = misspellings;
    if (!_typing) return all;
    final caret = selection.baseOffset;
    return [
      for (final m in all)
        if (m.end != caret) m,
    ];
  }

  /// The misspelling [offset] is in or at either end of, if any.
  Misspelling? misspellingAt(int offset) {
    for (final m in misspellings) {
      if (offset >= m.start && offset <= m.end) return m;
      if (m.start > offset) break;
    }
    return null;
  }

  /// The first misspelling starting after [offset], wrapping round to the
  /// first in the note; null when there are none.
  Misspelling? nextMisspelling(int offset) {
    final all = misspellings;
    if (all.isEmpty) return null;
    return all.firstWhere((m) => m.start > offset, orElse: () => all.first);
  }

  /// Puts [replacement] where [word] was found at [range], and the caret
  /// after it. False when the text moved underneath and [word] is no longer
  /// there: better to do nothing than splice into the wrong place.
  bool replaceWord(TextRange range, String word, String replacement) {
    if (range.start < 0 ||
        range.end > text.length ||
        text.substring(range.start, range.end) != word) {
      return false;
    }
    _apply(
      text.replaceRange(range.start, range.end, replacement),
      TextSelection.collapsed(offset: range.start + replacement.length),
    );
    return true;
  }

  static List<TextRange> _spellingSkips(String raw) => [
    for (final m in SmartListParser.findAll(raw))
      TextRange(start: m.start, end: m.end),
    for (final (start, end) in ClinicalMarkdownSpans.inlineCodeRanges(raw))
      TextRange(start: start, end: end),
  ];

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
    // The word being typed is spared its underline; where that is, and
    // which lexicon and ignore list apply, are part of what was drawn.
    final typedTo = _typing ? selection.baseOffset : -1;
    final spelling = (_spellingVersion, typedTo);
    final cached = _cachedSpan;
    if (cached != null &&
        _cachedText == rawText &&
        _cachedStyle == style &&
        _cachedBrightness == brightness &&
        _cachedComposing == composing &&
        _cachedSpelling == spelling) {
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

    final speller = _speller;
    if (speller != null) {
      final errorColor = Theme.of(context).colorScheme.error;
      final misspelt = speller.check(
        rawText,
        skip: [
          for (final m in smartLists) TextRange(start: m.start, end: m.end),
          for (final (start, end)
              in ClinicalMarkdownSpans.inlineCodeRanges(rawText))
            TextRange(start: start, end: end),
        ],
        ignored: _ignored,
      );
      for (final m in misspelt) {
        if (m.end == typedTo) continue;
        marks.add(
          StyleMark(
            start: m.start,
            end: m.end,
            priority: MarkPriority.spelling,
            apply: (s) => s.copyWith(
              decoration: TextDecoration.combine([
                if (s.decoration != null) s.decoration!,
                TextDecoration.underline,
              ]),
              decorationStyle: TextDecorationStyle.wavy,
              decorationColor: errorColor,
            ),
          ),
        );
      }
    }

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
    _cachedSpelling = spelling;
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
    final trigger = getActiveTrigger();
    return trigger != null && trigger.isPhrase ? trigger : null;
  }

  /// The `.phrase`, `@token` or `## heading` being typed at the cursor, if
  /// any.
  ///
  /// Whichever sigil is nearer the cursor is the one being typed. A dot or
  /// an at must be preceded by start-of-line or whitespace, so `12.5 mg` and
  /// `name@example.org` are not triggers, and a token typed in full,
  /// `@NAME@`, is finished rather than still being searched for. A heading
  /// is the whole line: one to six `#` at its start and a space, so `#3 rib`
  /// is a rib and not a heading.
  DotTriggerMatch? getActiveTrigger() {
    final cursor = selection.baseOffset;
    if (cursor <= 0 || selection.baseOffset != selection.extentOffset) {
      return null;
    }

    final textBeforeCursor = text.substring(0, cursor);
    return _dotOrAtTrigger(textBeforeCursor, cursor) ??
        _headingTrigger(textBeforeCursor, cursor);
  }

  /// `## Ass` on the current line, up to the cursor. Exactly two `#`: that
  /// is the level a note's sections are, so it is the one that offers them.
  static final RegExp _headingLine = RegExp(r'^ {0,3}(##)(?:[ \t]+(.*))?$');

  DotTriggerMatch? _headingTrigger(String textBeforeCursor, int cursor) {
    final lineStart = textBeforeCursor.lastIndexOf('\n') + 1;
    final line = textBeforeCursor.substring(lineStart);
    final m = _headingLine.firstMatch(line);
    if (m == null) return null;
    return DotTriggerMatch(
      start: lineStart + line.indexOf('#'),
      end: cursor,
      query: (m.group(2) ?? '').trim().toLowerCase(),
      sigil: '#',
      level: m.group(1)!.length,
    );
  }

  DotTriggerMatch? _dotOrAtTrigger(String textBeforeCursor, int cursor) {
    final lastDot = textBeforeCursor.lastIndexOf('.');
    final lastAt = textBeforeCursor.lastIndexOf('@');
    final sigilIndex = lastDot > lastAt ? lastDot : lastAt;
    if (sigilIndex < 0) return null;
    final sigil = textBeforeCursor[sigilIndex];

    // Check that the character before the sigil is whitespace, newline, or start of string
    if (sigilIndex > 0) {
      final before = textBeforeCursor[sigilIndex - 1];
      if (before != ' ' && before != '\n' && before != '\r' && before != '\t') {
        return null;
      }
    }

    final query = textBeforeCursor.substring(sigilIndex + 1);

    // If query contains spaces or line breaks, the user has moved past the trigger
    if (query.contains(' ') || query.contains('\n') || query.contains('\t')) {
      return null;
    }

    return DotTriggerMatch(
      start: sigilIndex,
      end: cursor,
      query: query.toLowerCase(),
      sigil: sigil,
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
    final firstMatch = SmartListParser.findFirst(expansionText);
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

  // ------------------------------------------------------- formatting

  /// Bold the selection, or unbold it if it already is.
  ///
  /// A real toggle, not a wrapper: pressing the button twice must give back
  /// what you started with, not `****text****`.
  void toggleBold() => _toggleWrap('**');
  void toggleItalic() => _toggleWrap('*');
  void toggleCode() => _toggleWrap('`');
  void toggleHighlight() => _toggleWrap('==');
  void toggleSubscript() => _toggleWrap('~');
  void toggleSuperscript() => _toggleWrap('^');

  /// Bullet the touched lines, or unbullet them if every one is already a
  /// bullet.
  void toggleBulletList() => _togglePrefix(_anyListMarker, (_) => '- ');

  /// Number the touched lines from 1, or unnumber them.
  void toggleNumberedList() =>
      _togglePrefix(_anyListMarker, (index) => '${index + 1}. ');

  /// Make the touched lines a heading of [level], replacing any heading marker
  /// already there — `insertPrefix` alone would turn `# Foo` into `## # Foo`.
  void toggleHeading(int level) {
    final marker = '${'#' * level.clamp(1, 6)} ';
    _togglePrefix(_anyHeading, (_) => marker);
  }

  void toggleQuote() => _togglePrefix(_anyQuote, (_) => '> ');

  /// Drops a two-column table skeleton in as its own block.
  ///
  /// Markdown reads a table as a grid only when it starts its own line, so
  /// this cannot simply be spliced at the cursor.
  void insertTable() =>
      insertBlock('| Column | Column |\n|---|---|\n|  |  |\n|  |  |');

  /// Inserts [block] on its own lines, surrounded by blank lines.
  void insertBlock(String block) {
    final cursor = selection.baseOffset < 0 ? text.length : selection.start;
    var prefix = text.substring(0, cursor);
    var suffix = text.substring(selection.isValid ? selection.end : cursor);

    if (prefix.isNotEmpty && !prefix.endsWith('\n\n')) {
      prefix += prefix.endsWith('\n') ? '\n' : '\n\n';
    }
    if (suffix.isNotEmpty && !suffix.startsWith('\n')) {
      suffix = '\n\n$suffix';
    }

    _apply(
      prefix + block + suffix,
      TextSelection.collapsed(offset: prefix.length + block.length),
    );
  }

  /// Any list marker, bulleted or numbered. One pattern for both, so asking
  /// for numbers on a bulleted line replaces the dash instead of giving
  /// `1. - item`.
  static final RegExp _anyListMarker = RegExp(
    r'^(\s*)(?:[-*+]|\d{1,9}[.)])[ \t]+',
  );
  static final RegExp _anyHeading = RegExp(r'^(\s*)#{1,6}[ \t]+');
  static final RegExp _anyQuote = RegExp(r'^(\s*)>[ \t]*');

  /// Whether [selected] is itself wrapped in [marker].
  ///
  /// A single `*` must not match `**bold**`, or italicising a bold run would
  /// quietly demote it to italic.
  bool _wrappedIn(String selected, String marker) {
    if (selected.length < marker.length * 2) return false;
    if (!selected.startsWith(marker) || !selected.endsWith(marker)) {
      return false;
    }
    if (marker == '*' && selected.startsWith('**')) return false;
    return true;
  }

  void _toggleWrap(String marker) {
    final sel = selection;
    if (!sel.isValid || sel.isCollapsed) return;

    final start = sel.start;
    final end = sel.end;
    final selected = text.substring(start, end);

    // Markers inside the selection: strip them.
    if (_wrappedIn(selected, marker)) {
      final inner = selected.substring(
        marker.length,
        selected.length - marker.length,
      );
      _apply(
        text.replaceRange(start, end, inner),
        TextSelection(baseOffset: start, extentOffset: start + inner.length),
      );
      return;
    }

    // Markers just outside it — what you get by double-clicking a bold word,
    // which selects the word and not the asterisks around it.
    final before = start - marker.length;
    final after = end + marker.length;
    if (before >= 0 &&
        after <= text.length &&
        text.substring(before, start) == marker &&
        text.substring(end, after) == marker &&
        !(marker == '*' &&
            before - 1 >= 0 &&
            text.substring(before - 1, start) == '**')) {
      _apply(
        text.replaceRange(before, after, selected),
        TextSelection(
          baseOffset: before,
          extentOffset: before + selected.length,
        ),
      );
      return;
    }

    final wrapped = '$marker$selected$marker';
    _apply(
      text.replaceRange(start, end, wrapped),
      TextSelection(
        baseOffset: start + marker.length,
        extentOffset: end + marker.length,
      ),
    );
  }

  /// Adds [prefixFor] to every line the selection touches, or removes the
  /// existing one when all of them already have it.
  void _togglePrefix(RegExp existing, String Function(int index) prefixFor) {
    final sel = selection;
    final caret = sel.isValid ? sel : const TextSelection.collapsed(offset: 0);

    final from = _lineStart(caret.start);
    final to = _lineEnd(caret.end);
    final block = text.substring(from, to);
    final lines = block.split('\n');

    // Blank lines are ignored when deciding, or one trailing newline would
    // make a fully bulleted block look partly bulleted and never toggle off.
    // Applied means the line already carries the exact prefix asked for, not
    // merely one from the same family: asking for a level-2 heading on a
    // level-1 line should change the level, not strip the heading.
    var probe = 0;
    var allPrefixed = meaningfulCount(lines) > 0;
    for (final line in lines) {
      if (line.trim().isEmpty) continue;
      if (!line.startsWith(prefixFor(probe))) {
        allPrefixed = false;
        break;
      }
      probe++;
    }

    final rebuilt = <String>[];
    var index = 0;
    for (final line in lines) {
      if (line.trim().isEmpty) {
        rebuilt.add(line);
        continue;
      }
      final bare = line.replaceFirst(existing, '');
      rebuilt.add(allPrefixed ? bare : '${prefixFor(index)}$bare');
      index++;
    }

    final replacement = rebuilt.join('\n');
    _apply(
      text.replaceRange(from, to, replacement),
      TextSelection(baseOffset: from, extentOffset: from + replacement.length),
    );
  }

  static int meaningfulCount(List<String> lines) =>
      lines.where((l) => l.trim().isNotEmpty).length;

  int _lineStart(int offset) {
    final safe = offset.clamp(0, text.length);
    final newline = text.lastIndexOf('\n', safe > 0 ? safe - 1 : 0);
    return newline < 0 ? 0 : newline + 1;
  }

  int _lineEnd(int offset) {
    final safe = offset.clamp(0, text.length);
    final newline = text.indexOf('\n', safe);
    return newline < 0 ? text.length : newline;
  }

  /// Writes [next] and puts the selection where [after] says.
  ///
  /// Assigning `text` resets the selection, so the two always move together;
  /// doing them separately is how a caret ends up at the start of the note
  /// after every button press.
  void _apply(String next, TextSelection after) {
    value = value.copyWith(
      text: next,
      selection: after,
      composing: TextRange.empty,
    );
  }

  /// Replaces the currently selected SmartList placeholder with [chosenOption].
  /// Replaces the placeholder [match] was found at. False when the text
  /// changed underneath the picker and the placeholder can no longer be
  /// found: a dictation or a regeneration landing while the sheet was open
  /// used to have the choice spliced into whatever now sat at the old
  /// offsets.
  bool replaceSmartList(SmartListMatch match, String chosenOption) {
    var target = match;
    final inPlace =
        match.start >= 0 &&
        match.end <= text.length &&
        text.substring(match.start, match.end) == match.raw;
    if (!inPlace) {
      final at = text.indexOf(match.raw);
      if (at < 0) return false;
      target = SmartListMatch(
        start: at,
        end: at + match.raw.length,
        raw: match.raw,
        options: match.options,
      );
    }
    text = SmartListParser.replaceMatch(text, target, chosenOption);

    // Advance cursor to end of the substituted option
    selection = TextSelection.collapsed(
      offset: target.start + chosenOption.length,
    );
    return true;
  }
}
