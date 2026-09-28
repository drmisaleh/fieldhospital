/// Live Markdown styling for clinical narrative fields.
///
/// This exists because the note editor is a plain [TextField] driven by a
/// [TextEditingController], and every smart tool built on it — `.dotphrase`
/// expansion, `{SmartList}` navigation, the F2 jump — does integer arithmetic
/// on the flat string. Rendering Markdown by *replacing* text (hiding the
/// `**`, swapping `-` for a bullet glyph) would shift those offsets and land
/// an expansion in the wrong place, in a record nobody re-reads before
/// signing.
///
/// So nothing here changes the text. Markers stay in the string and are
/// dimmed rather than hidden, and every mark covers exactly the characters it
/// styles. One rule holds the whole file up:
///
///   **A mark may never change the character count.**
///
/// Ranges that must not be read as Markdown — a `{Option A|Option B}`
/// SmartList, whose `|` would otherwise split a table cell in half — are
/// blanked with a same-length filler before scanning, so masking preserves
/// offsets too.
library;

import 'package:flutter/material.dart';

/// Filler for ranges hidden from the scanner. One character in, one out.
const String _mask = '\u0000';

/// Ordering for [StyleMark]s covering the same characters. Higher wins,
/// because marks fold onto the base style in ascending priority.
abstract final class MarkPriority {
  /// Block-level size and weight (headings).
  static const int block = 10;

  /// Monospace for table rows, so columns line up while being typed.
  static const int table = 20;

  /// Bold, italic, inline code.
  static const int emphasis = 30;

  /// The syntax characters themselves, dimmed so prose reads over them.
  static const int marker = 40;

  /// SmartList placeholders. Outranks Markdown: an unresolved `{a|b}` blocks
  /// signing, so it has to stay visible even inside bold.
  static const int smartList = 50;

  /// A misspelled word's wavy underline. Below composing, whose underline
  /// replaces it while the keyboard still holds the word; it combines with
  /// any decoration below it rather than replacing it.
  static const int spelling = 55;

  /// The IME composing run. Outranks everything — transient feedback about
  /// what the keyboard is doing right now.
  static const int composing = 60;
}

/// A styling contribution over `[start, end)` of the text.
@immutable
class StyleMark {
  final int start;
  final int end;
  final int priority;
  final TextStyle Function(TextStyle) apply;

  const StyleMark({
    required this.start,
    required this.end,
    required this.priority,
    required this.apply,
  });

  bool get isEmpty => end <= start;
}

/// Colours the scanner needs. Passed in rather than read from a [BuildContext]
/// so the scanner stays pure and testable without pumping a widget.
@immutable
class MarkdownSpanTheme {
  /// Syntax characters (`**`, `#`, `-`, `|`). Dimmed, never hidden.
  final Color markerColor;

  /// Inline code.
  final Color codeBackground;
  final String monospaceFamily;

  /// Behind `==highlighted==` text.
  final Color highlightBackground;

  const MarkdownSpanTheme({
    required this.markerColor,
    required this.codeBackground,
    this.monospaceFamily = 'monospace',
    this.highlightBackground = const Color(0x99FFF176),
  });

  factory MarkdownSpanTheme.of(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MarkdownSpanTheme(
      // 45% keeps a marker legible enough to delete deliberately while
      // letting the prose read over it.
      markerColor: scheme.onSurfaceVariant.withValues(alpha: 0.45),
      codeBackground: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
      // Marker-pen yellow, muted in the dark.
      highlightBackground: Theme.of(context).brightness == Brightness.dark
          ? const Color(0x59FFD54F)
          : const Color(0x99FFF176),
    );
  }
}

abstract final class ClinicalMarkdownSpans {
  // ----------------------------------------------------------------- block

  /// A heading needs whitespace after the hashes. That is what keeps `#3 rib
  /// fracture` — which clinicians write constantly — out of the heading path.
  static final RegExp _heading = RegExp(r'^(#{1,6})(\s+)');

  /// Bullets need whitespace after the marker, so `-ve Murphy's` and `2-3 cm`
  /// stay prose.
  static final RegExp _bullet = RegExp(r'^(\s*)([-*+])(\s+)');
  static final RegExp _numbered = RegExp(r'^(\s*)(\d{1,9}[.)])(\s+)');
  static final RegExp _checkbox = RegExp(r'^(\s*)([-*+])(\s+)(\[[ xX]\])(\s)');

  /// The `|---|:--:|` row under a table header. Requires both a dash and a
  /// pipe, so a prose line of dashes is not mistaken for one.
  static final RegExp _tableDelimiter = RegExp(
    r'^\s*\|?[\s:|-]*-[\s:|-]*\|?\s*$',
  );

  // ---------------------------------------------------------------- inline

  static final RegExp _boldStar = RegExp(r'\*\*(?=\S)(.+?)(?<=\S)\*\*');
  static final RegExp _boldScore = RegExp(
    r'(?<![\w_])__(?=\S)(.+?)(?<=\S)__(?![\w_])',
  );
  static final RegExp _italicStar = RegExp(
    r'(?<!\*)\*(?=\S)([^*\n]+?)(?<=\S)\*(?!\*)',
  );

  /// Underscore italics need word boundaries, or `spo2_max_value` italicises.
  static final RegExp _italicScore = RegExp(
    r'(?<![\w_])_(?=\S)([^_\n]+?)(?<=\S)_(?![\w_])',
  );
  static final RegExp _code = RegExp(r'`([^`\n]+)`');

  /// `==highlight==`, `H~2~O`, `m^2^`: the same flanking rule as emphasis,
  /// and the same one the parser applies, so `~5 mg` stays an approximation.
  static final RegExp _highlight = RegExp(r'==(?=\S)(.+?)(?<=\S)==');
  static final RegExp _subscript = RegExp(r'~(?=\S)(.+?)(?<=\S)~');
  static final RegExp _superscript = RegExp(r'\^(?=\S)(.+?)(?<=\S)\^');

  /// A backslash escape. Both characters are masked, so the escaped one
  /// cannot act as a delimiter.
  static final RegExp _escape = RegExp(r'\\[\\`*_{}\[\]()#+\-.!|=~^]');

  /// Every inline `code` run in [text], backticks included: literal text
  /// that the spellchecker leaves alone, as the scanner leaves it unstyled.
  static List<(int, int)> inlineCodeRanges(String text) => [
    for (final m in _code.allMatches(text)) (m.start, m.end),
  ];

  /// Scans [text] for Markdown, treating [opaqueRanges] as unreadable.
  ///
  /// [opaqueRanges] is how SmartLists stay intact: their characters are
  /// blanked before scanning, so a `|` inside `{left|right}` can neither open
  /// emphasis nor split a table cell.
  static List<StyleMark> scan(
    String text, {
    required MarkdownSpanTheme theme,
    List<(int, int)> opaqueRanges = const [],
  }) {
    if (text.isEmpty) return const [];

    final masked = _maskOut(text, opaqueRanges);
    final marks = <StyleMark>[];
    final lines = _lines(masked);
    final tableLines = <int>{};

    _scanTables(lines, tableLines, marks, theme);

    for (var i = 0; i < lines.length; i++) {
      if (tableLines.contains(i)) continue;
      _scanBlock(lines[i], marks, theme);
      _scanInline(lines[i], marks, theme);
    }

    return marks;
  }

  /// Folds [marks] into a flat run of non-overlapping spans.
  ///
  /// Overlap is why this is a sweep rather than a sequential pass: bold can
  /// contain a SmartList, and a SmartList can sit inside a heading. Cut points
  /// are collected from every mark, and each interval resolves its own style
  /// from the marks that cover it.
  static TextSpan flatten({
    required String text,
    required TextStyle? base,
    required List<StyleMark> marks,
  }) {
    final live = marks.where((m) => !m.isEmpty).toList();
    if (live.isEmpty) {
      return TextSpan(style: base, text: text);
    }
    live.sort((a, b) => a.priority.compareTo(b.priority));

    // A sweep that carries the open marks with it, rather than asking every
    // mark about every interval. The obvious nested loop is O(intervals x
    // marks), which is quadratic in the length of the note and showed up as
    // four times the text costing eleven times the work — paid on every
    // keystroke, on exactly the long ward rounds where typing has to stay
    // smooth.
    final starts = <int, List<StyleMark>>{};
    final ends = <int, List<StyleMark>>{};
    final cuts = <int>{0, text.length};

    for (final m in live) {
      final from = m.start.clamp(0, text.length);
      final to = m.end.clamp(0, text.length);
      if (to <= from) continue;
      (starts[from] ??= <StyleMark>[]).add(m);
      (ends[to] ??= <StyleMark>[]).add(m);
      cuts.add(from);
      cuts.add(to);
    }

    final bounds = cuts.toList()..sort();
    final baseStyle = base ?? const TextStyle();
    final children = <InlineSpan>[];
    final open = <StyleMark>[];
    String? pendingText;
    TextStyle? pendingStyle;

    for (var i = 0; i < bounds.length - 1; i++) {
      final start = bounds[i];
      final end = bounds[i + 1];

      // Marks ending here close before the next interval opens.
      final closing = ends[start];
      if (closing != null) open.removeWhere(closing.contains);
      final opening = starts[start];
      if (opening != null) open.addAll(opening);

      if (end <= start) continue;

      var style = baseStyle;
      if (open.isNotEmpty) {
        // Only the handful covering this interval, folded in priority order.
        final covering = open.toList()
          ..sort((a, b) => a.priority.compareTo(b.priority));
        for (final m in covering) {
          style = m.apply(style);
        }
      }

      // Coalesce equal neighbours, so unstyled prose stays one span.
      if (pendingText != null && pendingStyle == style) {
        pendingText += text.substring(start, end);
        continue;
      }
      if (pendingText != null) {
        children.add(TextSpan(text: pendingText, style: pendingStyle));
      }
      pendingText = text.substring(start, end);
      pendingStyle = style;
    }
    if (pendingText != null) {
      children.add(TextSpan(text: pendingText, style: pendingStyle));
    }

    return TextSpan(style: base, children: children);
  }

  // ------------------------------------------------------------- internals

  /// Blanks [ranges] with a same-length filler. Offsets are unchanged, which
  /// is the only reason scanning the masked copy is safe.
  static String _maskOut(String text, List<(int, int)> ranges) {
    final blanked = List<bool>.filled(text.length, false);

    for (final (start, end) in ranges) {
      final from = start.clamp(0, text.length);
      final to = end.clamp(0, text.length);
      for (var i = from; i < to; i++) {
        blanked[i] = true;
      }
    }
    for (final m in _escape.allMatches(text)) {
      for (var i = m.start; i < m.end; i++) {
        blanked[i] = true;
      }
    }

    final buffer = StringBuffer();
    for (var i = 0; i < text.length; i++) {
      buffer.write(blanked[i] ? _mask : text[i]);
    }
    return buffer.toString();
  }

  static List<_Line> _lines(String masked) {
    final out = <_Line>[];
    var start = 0;
    for (var i = 0; i <= masked.length; i++) {
      if (i == masked.length || masked[i] == '\n') {
        out.add(_Line(masked.substring(start, i), start));
        start = i + 1;
      }
    }
    return out;
  }

  static void _scanTables(
    List<_Line> lines,
    Set<int> claimed,
    List<StyleMark> marks,
    MarkdownSpanTheme theme,
  ) {
    for (var i = 0; i < lines.length - 1; i++) {
      if (claimed.contains(i)) continue;
      if (!lines[i].text.contains('|')) continue;

      final delimiter = lines[i + 1].text;
      if (!delimiter.contains('|') || !_tableDelimiter.hasMatch(delimiter)) {
        continue;
      }

      var last = i + 1;
      while (last + 1 < lines.length && lines[last + 1].text.contains('|')) {
        last++;
      }

      for (var row = i; row <= last; row++) {
        claimed.add(row);
        final line = lines[row];
        marks.add(
          StyleMark(
            start: line.offset,
            end: line.offset + line.text.length,
            priority: MarkPriority.table,
            apply: (s) => s.copyWith(
              fontFamily: theme.monospaceFamily,
              fontFamilyFallback: const ['Courier'],
            ),
          ),
        );
        for (var c = 0; c < line.text.length; c++) {
          if (line.text[c] != '|') continue;
          marks.add(_markerMark(line.offset + c, line.offset + c + 1, theme));
        }
      }
      i = last;
    }
  }

  static void _scanBlock(
    _Line line,
    List<StyleMark> marks,
    MarkdownSpanTheme theme,
  ) {
    final text = line.text;
    final base = line.offset;

    final heading = _heading.firstMatch(text);
    if (heading != null) {
      final level = heading.group(1)!.length;
      marks
        ..add(_markerMark(base, base + heading.end, theme))
        ..add(
          StyleMark(
            start: base,
            end: base + text.length,
            priority: MarkPriority.block,
            apply: (s) => s.copyWith(
              fontWeight: FontWeight.w700,
              fontSize: (s.fontSize ?? 14) * _headingScale(level),
            ),
          ),
        );
      return;
    }

    // Dart exposes no per-group offsets, so group lengths are added up from
    // the start of the line instead.
    final checkbox = _checkbox.firstMatch(text);
    if (checkbox != null) {
      final indent = checkbox.group(1)!.length;
      final markerEnd =
          indent + checkbox.group(2)!.length + checkbox.group(3)!.length;
      final boxEnd = markerEnd + checkbox.group(4)!.length;
      marks
        ..add(_markerMark(base + indent, base + markerEnd, theme))
        ..add(
          StyleMark(
            start: base + markerEnd,
            end: base + boxEnd,
            priority: MarkPriority.emphasis,
            apply: (s) => s.copyWith(
              fontFamily: theme.monospaceFamily,
              fontWeight: FontWeight.w700,
            ),
          ),
        );
      return;
    }

    final bullet = _bullet.firstMatch(text) ?? _numbered.firstMatch(text);
    if (bullet != null) {
      final indent = bullet.group(1)!.length;
      final markerEnd = indent + bullet.group(2)!.length;
      marks.add(_markerMark(base + indent, base + markerEnd, theme));
    }
  }

  static double _headingScale(int level) => switch (level) {
    1 => 1.45,
    2 => 1.28,
    3 => 1.15,
    _ => 1.06,
  };

  static void _scanInline(
    _Line line,
    List<StyleMark> marks,
    MarkdownSpanTheme theme,
  ) {
    final text = line.text;
    if (text.isEmpty) return;

    // Characters already consumed by an emphasis run, so `**bold**` does not
    // also italicise on its own inner asterisks.
    final taken = List<bool>.filled(text.length, false);

    void run(
      RegExp pattern,
      int markerLength,
      TextStyle Function(TextStyle) apply,
    ) {
      for (final m in pattern.allMatches(text)) {
        var clash = false;
        for (var i = m.start; i < m.end && !clash; i++) {
          clash = taken[i];
        }
        if (clash) continue;
        for (var i = m.start; i < m.end; i++) {
          taken[i] = true;
        }

        final from = line.offset + m.start;
        final to = line.offset + m.end;
        marks
          ..add(
            StyleMark(
              start: from,
              end: to,
              priority: MarkPriority.emphasis,
              apply: apply,
            ),
          )
          ..add(_markerMark(from, from + markerLength, theme))
          ..add(_markerMark(to - markerLength, to, theme));
      }
    }

    run(_boldStar, 2, (s) => s.copyWith(fontWeight: FontWeight.w700));
    run(_boldScore, 2, (s) => s.copyWith(fontWeight: FontWeight.w700));
    run(_italicStar, 1, (s) => s.copyWith(fontStyle: FontStyle.italic));
    run(_italicScore, 1, (s) => s.copyWith(fontStyle: FontStyle.italic));
    run(
      _code,
      1,
      (s) => s.copyWith(
        fontFamily: theme.monospaceFamily,
        backgroundColor: theme.codeBackground,
      ),
    );
    run(
      _highlight,
      2,
      (s) => s.copyWith(backgroundColor: theme.highlightBackground),
    );
    // A span in a field cannot leave the baseline, so a script is shown by
    // its size and the font's own script forms where the face has them.
    run(
      _subscript,
      1,
      (s) =>
          _smaller(s).copyWith(fontFeatures: const [FontFeature.subscripts()]),
    );
    run(
      _superscript,
      1,
      (s) => _smaller(
        s,
      ).copyWith(fontFeatures: const [FontFeature.superscripts()]),
    );
  }

  static TextStyle _smaller(TextStyle s) =>
      s.fontSize == null ? s : s.copyWith(fontSize: s.fontSize! * 0.8);

  static StyleMark _markerMark(int start, int end, MarkdownSpanTheme theme) {
    return StyleMark(
      start: start,
      end: end,
      priority: MarkPriority.marker,
      apply: (s) => s.copyWith(color: theme.markerColor),
    );
  }
}

/// One line of the masked text, with its offset in the original string.
@immutable
class _Line {
  final String text;
  final int offset;

  const _Line(this.text, this.offset);
}
