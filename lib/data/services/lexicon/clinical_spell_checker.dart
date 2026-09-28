import 'dart:ui' show TextRange;

import 'clinical_lexicon.dart';

/// A word the lexicon does not know, by its offsets in the checked text.
class Misspelling {
  const Misspelling(this.start, this.end, this.word);

  final int start;
  final int end;
  final String word;

  TextRange get range => TextRange(start: start, end: end);

  @override
  bool operator ==(Object other) =>
      other is Misspelling &&
      other.start == start &&
      other.end == end &&
      other.word == word;

  @override
  int get hashCode => Object.hash(start, end, word);

  @override
  String toString() => 'Misspelling($start, $end, $word)';
}

/// Finds the words in a note that [lexicon] does not know.
///
/// Clinical text is full of things that are not words and must not be
/// underlined, so a token is only checked when it is plainly an English
/// word. Skipped:
///
/// - anything touching a digit: 5mg, T2, x3, SpO2;
/// - capitals of six letters or fewer, taken as abbreviations: BP, GCS, NKDA;
/// - inner capitals, taken as abbreviations too: eGFR, pH, McBurney;
/// - single letters;
/// - letters outside plain A–Z: Arabic, names with accents;
/// - URLs, emails, `@TOKEN@` links and `.phrase` triggers, whole;
/// - whatever the caller passes as [check]'s `skip`: code, SmartLists.
///
/// Results are memoised per line against this checker's lexicon, so a
/// keystroke re-checks one line, not the note. A new lexicon means a new
/// checker, which is how the memo is never stale.
class ClinicalSpellChecker {
  ClinicalSpellChecker(this.lexicon);

  final ClinicalLexicon lexicon;

  final Map<String, List<Misspelling>> _memo = {};

  /// Lines actually tokenised since this checker was made. For tests.
  int linesChecked = 0;

  static const int _memoLimit = 4000;

  /// Every misspelling in [text], in order. One that overlaps any of
  /// [skip] is dropped, and so is one whose lower-case form is in
  /// [ignored].
  List<Misspelling> check(
    String text, {
    List<TextRange> skip = const [],
    Set<String> ignored = const {},
  }) {
    if (lexicon.isEmpty || text.isEmpty) return const [];
    final found = <Misspelling>[];
    var lineStart = 0;
    while (lineStart <= text.length) {
      var lineEnd = text.indexOf('\n', lineStart);
      if (lineEnd < 0) lineEnd = text.length;
      if (lineEnd > lineStart) {
        for (final m in _checkLine(text.substring(lineStart, lineEnd))) {
          final start = m.start + lineStart;
          final end = m.end + lineStart;
          if (ignored.contains(m.word.toLowerCase())) continue;
          if (skip.any((r) => r.start < end && start < r.end)) continue;
          found.add(Misspelling(start, end, m.word));
        }
      }
      lineStart = lineEnd + 1;
    }
    return found;
  }

  /// Whether [word], on its own, would be flagged.
  bool isMisspelled(String word) => _checkLine(word).isNotEmpty;

  List<Misspelling> _checkLine(String line) {
    final cached = _memo[line];
    if (cached != null) return cached;
    linesChecked++;
    final found = <Misspelling>[];
    for (final chunk in _chunk.allMatches(line)) {
      final text = chunk.group(0)!;
      if (_isNotProse(text)) continue;
      for (final match in _word.allMatches(text)) {
        final word = _checkable(text, match);
        if (word == null || lexicon.contains(word)) continue;
        found.add(Misspelling(
          chunk.start + match.start,
          chunk.start + match.start + word.length,
          word,
        ));
      }
    }
    if (_memo.length >= _memoLimit) _memo.clear();
    return _memo[line] = found;
  }

  /// The word to look up for [match] inside [chunk], or null when it is not
  /// a word this checker judges. A possessive is looked up without its 's.
  static String? _checkable(String chunk, Match match) {
    var word = match.group(0)!.replaceAll('\u2019', "'");
    final before = match.start > 0 ? chunk.codeUnitAt(match.start - 1) : null;
    final after = match.end < chunk.length ? chunk.codeUnitAt(match.end) : null;
    if (_isDigit(before) || _isDigit(after)) return null;
    // A letter we cannot judge right beside this run (é, Arabic) means the
    // run is part of a word we cannot judge either.
    if (_isOtherLetter(before) || _isOtherLetter(after)) return null;
    if (word.endsWith("'s")) word = word.substring(0, word.length - 2);
    if (word.length < 2) return null;
    final upper = word.toUpperCase();
    if (word == upper) {
      if (word.length <= 6) return null;
    } else if (word.substring(1) != word.substring(1).toLowerCase()) {
      return null;
    }
    return word;
  }

  /// URLs, emails, `@TOKEN@` links and `.phrase` triggers.
  static bool _isNotProse(String chunk) =>
      chunk.contains('://') ||
      chunk.contains('@') ||
      chunk.startsWith('www.') ||
      _trigger.hasMatch(chunk);

  static bool _isDigit(int? c) => c != null && c >= 0x30 && c <= 0x39;

  static bool _isOtherLetter(int? c) {
    if (c == null || c < 0x80) return false;
    return _anyLetter.hasMatch(String.fromCharCode(c));
  }

  static final RegExp _chunk = RegExp(r'\S+');
  static final RegExp _word = RegExp(r"[A-Za-z]+(?:['\u2019][A-Za-z]+)*");
  static final RegExp _trigger = RegExp(r'^\.[A-Za-z]');
  static final RegExp _anyLetter = RegExp(r'\p{L}', unicode: true);
}
