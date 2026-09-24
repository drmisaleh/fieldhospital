import 'dart:math' as math;

import '../../../../../data/models/clinical_note_type.dart';

/// A note as one markdown document: each section is a fixed heading line
/// followed by its text, in template order.
///
/// ```
/// ## Subjective
/// Slept well.
///
/// ## Objective
/// ...
/// ```
///
/// The headings are the layout. A clinician writes in one field; the text
/// between two headings is the section the first heading names, and is
/// stored, versioned and provenance-tracked under that section's key. The
/// headings themselves are not the clinician's to edit: [parse] returns
/// null for a document where a heading is missing, altered, repeated, out
/// of order, or preceded by text, and the editor refuses such an edit.
abstract final class NoteDocument {
  static String heading(String title) => '## $title';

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
