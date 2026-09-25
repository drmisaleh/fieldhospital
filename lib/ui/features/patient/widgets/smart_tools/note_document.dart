import 'dart:math' as math;

import '../../../../../data/models/clinical_note_type.dart';

/// A heading line in a note: its level, its title, where the line starts
/// and where the text beneath it begins.
class NoteHeading {
  final int level;
  final String title;

  /// Index of the first `#`.
  final int start;

  /// Index of the first character after the heading line's newline, or the
  /// end of the document when the heading is its last line.
  final int bodyStart;

  /// The section key assigned against a template — the template's key when
  /// the title is one of its own, else a slug, numbered when repeated. Null
  /// on a heading read without a template.
  final String? sectionKey;

  const NoteHeading({
    required this.level,
    required this.title,
    required this.start,
    required this.bodyStart,
    this.sectionKey,
  });

  /// The key this heading names a section by.
  String get key => sectionKey ?? NoteDocument.slug(title);

  NoteHeading withKey(String key) => NoteHeading(
    level: level,
    title: title,
    start: start,
    bodyStart: bodyStart,
    sectionKey: key,
  );
}

/// A note as one markdown document: headings, and the text beneath them.
///
/// ```
/// ## Subjective
/// Slept well.
///
/// ## Objective
/// ...
/// ```
///
/// The headings are the layout, and they are the clinician's. The text
/// between two headings is the section the first heading names, keyed by
/// [keyedHeadings]: a template title fills the template's field, any other
/// heading gets a key of its own. The template is what a new note opens
/// with, and [missingTemplateHeadings] is what signing warns about; nothing
/// refuses a heading the clinician renames, adds or removes. ([parse] is
/// the older, template-strict reading of a document and is not enforced.)
abstract final class NoteDocument {
  static String heading(String title) => '## $title';

  /// `Reason for transfer` as `reason-for-transfer`: the key a heading a
  /// clinician wrote names its section by. Lower case, words joined by a
  /// hyphen, nothing else.
  static String slug(String title) {
    final s = title
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return s.isEmpty ? 'section' : s;
  }

  static final RegExp _headingLine = RegExp(r'^(#{1,6})[ \t]+(.+?)[ \t]*$');

  /// Every markdown heading in [doc], in order — the ones the template put
  /// there and the ones the clinician typed alike. This is what the
  /// outline shows.
  static List<NoteHeading> headings(String doc) {
    final result = <NoteHeading>[];
    var lineStart = 0;
    while (lineStart <= doc.length) {
      final nl = doc.indexOf('\n', lineStart);
      final lineEnd = nl == -1 ? doc.length : nl;
      final line = doc.substring(lineStart, lineEnd);
      final m = _headingLine.firstMatch(line);
      if (m != null) {
        result.add(
          NoteHeading(
            level: m.group(1)!.length,
            title: m.group(2)!,
            start: lineStart,
            bodyStart: nl == -1 ? doc.length : nl + 1,
          ),
        );
      }
      if (nl == -1) break;
      lineStart = nl + 1;
    }
    return result;
  }

  /// The document for [sections], with [textOf] each key.
  static String compose(
    List<NoteSectionSpec> sections,
    String Function(String key) textOf,
  ) {
    final buf = StringBuffer();
    for (var i = 0; i < sections.length; i++) {
      if (i > 0) buf.write('\n\n');
      buf.write(heading(sections[i].title));
      buf.write('\n');
      buf.write(textOf(sections[i].key));
    }
    return buf.toString();
  }

  /// The body of each section — the text between its heading line and the
  /// next, trimmed — or null when the headings are not all intact, once
  /// each, in order, with the first at the top.
  static Map<String, String>? parse(
    List<NoteSectionSpec> sections,
    String doc,
  ) {
    final ranges = regions(sections, doc);
    if (ranges == null) return null;
    return {
      for (final e in ranges.entries)
        e.key: doc.substring(e.value.start, e.value.end).trim(),
    };
  }

  /// Where each section's body sits in [doc]: from the character after its
  /// heading line to the character before the next heading line. Null on
  /// the same terms as [parse].
  static Map<String, ({int start, int end})>? regions(
    List<NoteSectionSpec> sections,
    String doc,
  ) {
    if (sections.isEmpty) return const {};
    final starts = <int>[];
    var from = 0;
    for (var i = 0; i < sections.length; i++) {
      final h = heading(sections[i].title);
      final idx = _headingLineAt(doc, h, from);
      if (idx == -1) return null;
      if (i == 0 && idx != 0) return null;
      // Once each, anywhere: the same line earlier — inside a previous
      // section's text — or later is a second heading the layout does not
      // have.
      if (_headingLineAt(doc, h, 0) != idx) return null;
      if (_headingLineAt(doc, h, idx + h.length) != -1) return null;
      starts.add(idx);
      from = idx + h.length;
    }
    final result = <String, ({int start, int end})>{};
    for (var i = 0; i < sections.length; i++) {
      final h = heading(sections[i].title);
      final bodyStart = math.min(starts[i] + h.length + 1, doc.length);
      final bodyEnd = i + 1 < sections.length
          ? math.max(bodyStart, starts[i + 1] - 1)
          : doc.length;
      result[sections[i].key] = (start: bodyStart, end: bodyEnd);
    }
    return result;
  }

  /// The section whose body holds [offset], or null outside every body —
  /// on a heading line, say.
  static String? sectionAt(
    List<NoteSectionSpec> sections,
    String doc,
    int offset,
  ) {
    final ranges = regions(sections, doc);
    if (ranges == null) return null;
    for (final e in ranges.entries) {
      if (offset >= e.value.start && offset <= e.value.end) return e.key;
    }
    return null;
  }

  /// The text a note holds before its first heading, keyed as a section.
  static const String preambleKey = 'preamble';

  /// The section each heading in [doc] names, in order: the template's key
  /// when the title is one of the template's, else a slug of the title; a
  /// repeated title gets a numbered key. Text before the first heading,
  /// when there is any, is [preambleKey].
  ///
  /// This is how the document becomes fields. A heading the template put
  /// there fills the field the template names; a heading the clinician
  /// invented gets a key of its own.
  /// [headings] with each one's section key assigned against [template].
  static List<NoteHeading> keyedHeadings(
    String doc,
    List<NoteSectionSpec> template,
  ) {
    final byTitle = {for (final s in template) s.title: s.key};
    final taken = <String>{};
    final result = <NoteHeading>[];
    for (final h in headings(doc)) {
      var key = byTitle[h.title] ?? h.key;
      if (taken.contains(key)) {
        var n = 2;
        while (taken.contains('$key-$n')) {
          n++;
        }
        key = '$key-$n';
      }
      taken.add(key);
      result.add(h.withKey(key));
    }
    return result;
  }

  static Map<String, ({int start, int end})> regionsByHeading(
    String doc,
    List<NoteSectionSpec> template,
  ) {
    final hs = keyedHeadings(doc, template);
    final result = <String, ({int start, int end})>{};
    if (hs.isEmpty) {
      if (doc.trim().isNotEmpty) {
        result[preambleKey] = (start: 0, end: doc.length);
      }
      return result;
    }
    if (doc.substring(0, hs.first.start).trim().isNotEmpty) {
      result[preambleKey] = (start: 0, end: hs.first.start);
    }
    for (var i = 0; i < hs.length; i++) {
      final h = hs[i];
      final end = i + 1 < hs.length ? hs[i + 1].start : doc.length;
      result[h.key] = (start: h.bodyStart, end: math.max(h.bodyStart, end));
    }
    return result;
  }

  /// The template's titles that [doc] has no heading for. What signing
  /// points out — and only points out: a note without a Plan heading may
  /// be exactly the note the clinician meant to write.
  static List<String> missingTemplateHeadings(
    String doc,
    List<NoteSectionSpec> template,
  ) {
    final present = {for (final h in headings(doc)) h.title};
    return [
      for (final s in template)
        if (!present.contains(s.title)) s.title,
    ];
  }

  /// [regionsByHeading] as text, trimmed.
  static Map<String, String> sectionsByHeading(
    String doc,
    List<NoteSectionSpec> template,
  ) => {
    for (final e in regionsByHeading(doc, template).entries)
      e.key: doc.substring(e.value.start, e.value.end).trim(),
  };

  /// A heading line for [key]: the template's title when it has one, else
  /// the slug read back as words.
  static String titleForKey(String key, List<NoteSectionSpec> template) {
    for (final s in template) {
      if (s.key == key) return s.title;
    }
    final words = key.split('-').where((w) => w.isNotEmpty);
    return words.map((w) => w[0].toUpperCase() + w.substring(1)).join(' ');
  }

  /// Index of [h] as a whole line — at the top or after a newline, and
  /// followed by a newline or the end — at or after [from]; -1 if none.
  static int _headingLineAt(String doc, String h, int from) {
    var idx = doc.indexOf(h, from);
    while (idx != -1) {
      final atLineStart = idx == 0 || doc[idx - 1] == '\n';
      final end = idx + h.length;
      final atLineEnd = end == doc.length || doc[end] == '\n';
      if (atLineStart && atLineEnd) return idx;
      idx = doc.indexOf(h, idx + 1);
    }
    return -1;
  }
}
