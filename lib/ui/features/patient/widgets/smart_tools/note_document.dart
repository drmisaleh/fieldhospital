import 'dart:math' as math;

import '../../../../../data/models/clinical_note_type.dart';
import 'section_heading_catalog.dart';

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

  /// Cleans a heading title by removing markdown hashes, asterisks/underscores,
  /// and trailing punctuation (colons, dashes, closing hashes).
  static String cleanHeadingTitle(String raw) {
    var s = raw.trim();
    // Strip trailing markdown hashes: e.g. "## SUBJECTIVE ##" -> "SUBJECTIVE"
    s = s.replaceAll(RegExp(r'[ \t#]+$'), '');
    // Strip bold/italic markdown wrapping: e.g. "**SUBJECTIVE**" -> "SUBJECTIVE"
    s = s.replaceAll(RegExp(r'^\*+|\*+$'), '').trim();
    s = s.replaceAll(RegExp(r'^_+|_+$'), '').trim();
    // Strip trailing colon or dash: e.g. "SUBJECTIVE:" -> "SUBJECTIVE"
    s = s.replaceAll(RegExp(r'[:\-]+$'), '').trim();
    return s;
  }

  /// Normalizes a heading title for loose comparison:
  /// - Strips markdown symbols (#, *, _, `).
  /// - Strips trailing colons, dashes, closing hashes, and whitespace.
  /// - Strips leading numbering (e.g. "1. ", "A. ").
  /// - Converts to lower-case.
  /// - Normalizes "&" to "and".
  /// - Collapses whitespace and non-alphanumeric characters into single spaces.
  static String normalizeTitle(String raw) {
    var s = raw.trim().toLowerCase();
    s = s.replaceAll(RegExp(r'^[#*_\-\s]+'), '');
    s = s.replaceAll(RegExp(r'^[0-9a-zA-Z][\.\)][ \t]+'), '');
    s = s.replaceAll(RegExp(r'[ \t#*_\-:]+$'), '');
    s = s.replaceAll('&', 'and');
    s = s.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
    return s;
  }

  static const Map<String, String> _knownAliases = {
    'hpi': 'history of present illness',
    'history of present illness': 'history of present illness',
    'pmh': 'past medical history',
    'past medical history': 'past medical history',
    'ros': 'review of systems',
    'review of systems': 'review of systems',
    'pe': 'physical examination',
    'physical exam': 'physical examination',
    'physical examination': 'physical examination',
    'cc': 'chief complaint',
    'chief complaint': 'chief complaint',
    'ap': 'assessment and plan',
    'a and p': 'assessment and plan',
    'assessment and plan': 'assessment and plan',
    'assessment plan': 'assessment and plan',
    'ddx': 'differential diagnosis',
    'differential diagnosis': 'differential diagnosis',
    'meds': 'current medications',
    'medications': 'current medications',
    'current medications': 'current medications',
    'vitals': 'vital signs',
    'vital signs': 'vital signs',
    'exam': 'physical examination',
    'impression': 'clinical impression',
    'initial impression': 'clinical impression',
    'clinical impression': 'clinical impression',
    'allergies': 'allergies',
    'allergy': 'allergies',
    'known allergies': 'allergies',
  };

  /// Compares two titles for semantic equality across case, punctuation, '&' vs 'and',
  /// and common clinical acronyms (e.g. HPI == History of Present Illness).
  static bool titlesMatch(String a, String b) {
    final normA = normalizeTitle(a);
    final normB = normalizeTitle(b);
    if (normA.isEmpty || normB.isEmpty) return false;
    if (normA == normB) return true;
    final aliasA = _knownAliases[normA];
    final aliasB = _knownAliases[normB];
    if (aliasA != null && aliasA == normB) return true;
    if (aliasB != null && aliasB == normA) return true;
    if (aliasA != null && aliasA == aliasB) return true;
    return false;
  }

  /// Checks if a heading title matches a section specification by title, key,
  /// or alias.
  static bool headingMatchesSpec(String headingTitle, NoteSectionSpec spec) {
    final normH = normalizeTitle(headingTitle);
    final normTitle = normalizeTitle(spec.title);
    final normKey = normalizeTitle(spec.key);
    if (normH == normTitle || normH == normKey) return true;
    if (titlesMatch(normH, normTitle)) return true;
    if (slug(normH) == slug(spec.title) || slug(normH) == slug(spec.key)) {
      return true;
    }
    return false;
  }

  static final RegExp _hashHeadingLine = RegExp(
    r'^[ \t]*(#{1,6})[ \t]+(.+?)[ \t]*$',
  );
  static final RegExp _boldHeadingLine = RegExp(
    r'^[ \t]*(\*{2}|_{2})([^\n*]+?)\1:?[ \t]*$',
  );

  static bool _isStandaloneHeadingLine(
    String line,
    List<NoteSectionSpec>? template,
  ) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.length > 60) return false;
    if (trimmed.startsWith('- ') ||
        trimmed.startsWith('* ') ||
        trimmed.startsWith('+ ') ||
        trimmed.startsWith('> ') ||
        trimmed.startsWith('|')) {
      return false;
    }
    if (trimmed.endsWith('.') || trimmed.endsWith('?') || trimmed.endsWith('!')) {
      return false;
    }

    final hasColon = trimmed.endsWith(':');
    final clean = cleanHeadingTitle(trimmed);
    if (clean.isEmpty) return false;

    if (template != null) {
      for (final s in template) {
        if (headingMatchesSpec(clean, s)) return true;
      }
    }
    for (final c in SectionHeadingCatalog.common) {
      if (titlesMatch(clean, c)) return true;
    }
    if (_knownAliases.containsKey(normalizeTitle(clean))) {
      return true;
    }

    if (hasColon) {
      final norm = normalizeTitle(clean);
      if (norm.isNotEmpty && RegExp(r'^[A-Z0-9 &/\-]+$').hasMatch(clean)) {
        return true;
      }
    }

    return false;
  }

  /// Every heading in [doc], in order: markdown `#` headings, bold markdown headings,
  /// and standalone lines recognized as template or clinical catalog sections.
  static List<NoteHeading> headings(
    String doc, [
    List<NoteSectionSpec>? template,
  ]) {
    final result = <NoteHeading>[];
    var lineStart = 0;
    while (lineStart <= doc.length) {
      final nl = doc.indexOf('\n', lineStart);
      final lineEnd = nl == -1 ? doc.length : nl;
      var line = doc.substring(lineStart, lineEnd);
      if (line.endsWith('\r')) {
        line = line.substring(0, line.length - 1);
      }

      final hashMatch = _hashHeadingLine.firstMatch(line);
      if (hashMatch != null) {
        final cleanTitle = cleanHeadingTitle(hashMatch.group(2)!);
        if (cleanTitle.isNotEmpty) {
          result.add(
            NoteHeading(
              level: hashMatch.group(1)!.length,
              title: cleanTitle,
              start: lineStart,
              bodyStart: nl == -1 ? doc.length : nl + 1,
            ),
          );
        }
      } else {
        final boldMatch = _boldHeadingLine.firstMatch(line);
        if (boldMatch != null) {
          final cleanTitle = cleanHeadingTitle(boldMatch.group(2)!);
          if (cleanTitle.isNotEmpty) {
            result.add(
              NoteHeading(
                level: 2,
                title: cleanTitle,
                start: lineStart,
                bodyStart: nl == -1 ? doc.length : nl + 1,
              ),
            );
          }
        } else if (_isStandaloneHeadingLine(line, template)) {
          final cleanTitle = cleanHeadingTitle(line);
          if (cleanTitle.isNotEmpty) {
            result.add(
              NoteHeading(
                level: 2,
                title: cleanTitle,
                start: lineStart,
                bodyStart: nl == -1 ? doc.length : nl + 1,
              ),
            );
          }
        }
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
    final taken = <String>{};
    final result = <NoteHeading>[];
    for (final h in headings(doc, template)) {
      String? matchedKey;
      for (final s in template) {
        if (headingMatchesSpec(h.title, s)) {
          matchedKey = s.key;
          break;
        }
      }
      var key = matchedKey ?? h.key;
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
    final hs = keyedHeadings(doc, template);
    final presentKeys = {for (final h in hs) h.sectionKey ?? h.key};
    final presentNormTitles = {for (final h in hs) normalizeTitle(h.title)};

    return [
      for (final s in template)
        if (!presentKeys.contains(s.key) &&
            !presentNormTitles.contains(normalizeTitle(s.title)) &&
            !hs.any((h) => headingMatchesSpec(h.title, s)))
          s.title,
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
    final keyLower = key.trim().toLowerCase();
    for (final s in template) {
      if (s.key.trim().toLowerCase() == keyLower) return s.title;
    }
    final words = key.split('-').where((w) => w.isNotEmpty);
    return words.map((w) => w[0].toUpperCase() + w.substring(1)).join(' ');
  }

  /// Index of [h] as a whole line — at the top or after a newline, and
  /// followed by a newline or the end — at or after [from]; -1 if none.
  static int _headingLineAt(String doc, String h, int from) {
    final docLower = doc.toLowerCase();
    final hLower = h.toLowerCase();
    var idx = docLower.indexOf(hLower, from);
    while (idx != -1) {
      final atLineStart = idx == 0 || doc[idx - 1] == '\n';
      final end = idx + h.length;
      final atLineEnd = end == doc.length || doc[end] == '\n';
      if (atLineStart && atLineEnd) return idx;
      idx = docLower.indexOf(hLower, idx + 1);
    }
    return -1;
  }

  /// Appends or inserts a new heading line `## $title` into [doc].
  ///
  /// If [atOffset] is provided and valid, inserts at that position.
  /// Otherwise appends to the end of the document.
  /// Returns the updated document and the new caret offset (positioned right in the new section).
  static ({String doc, int caretOffset}) insertSection(
    String doc,
    String title, {
    int? atOffset,
  }) {
    final cleanTitle = title.trim();
    final headingText = heading(cleanTitle);

    if (atOffset != null && atOffset >= 0 && atOffset <= doc.length) {
      final prefix = doc.substring(0, atOffset);
      final suffix = doc.substring(atOffset);
      final sepBefore = prefix.isEmpty || prefix.endsWith('\n\n')
          ? ''
          : prefix.endsWith('\n')
          ? '\n'
          : '\n\n';
      final sepAfter = suffix.isEmpty || suffix.startsWith('\n\n')
          ? '\n\n'
          : suffix.startsWith('\n')
          ? '\n'
          : '\n\n';
      final inserted = '$sepBefore$headingText$sepAfter';
      final newDoc = '$prefix$inserted$suffix';
      final newCaret =
          prefix.length +
          sepBefore.length +
          headingText.length +
          (sepAfter.startsWith('\n') ? 1 : sepAfter.length);
      return (doc: newDoc, caretOffset: newCaret);
    }

    final trimmed = doc.trimRight();
    final sep = trimmed.isEmpty ? '' : '\n\n';
    final newDoc = '$trimmed$sep$headingText\n\n';
    final newCaret = newDoc.length;
    return (doc: newDoc, caretOffset: newCaret);
  }

  /// Reorders headings in [doc], moving the heading block at [oldIndex] to [newIndex].
  ///
  /// Preserves preamble text and narrative text beneath each heading.
  static String reorderHeadings(
    String doc,
    List<NoteSectionSpec> template,
    int oldIndex,
    int newIndex,
  ) {
    final hs = keyedHeadings(doc, template);
    if (hs.isEmpty ||
        oldIndex < 0 ||
        oldIndex >= hs.length ||
        newIndex < 0 ||
        newIndex > hs.length) {
      return doc;
    }

    final preamble = doc.substring(0, hs.first.start);

    final sectionChunks = <String>[];
    for (var i = 0; i < hs.length; i++) {
      final start = hs[i].start;
      final end = i + 1 < hs.length ? hs[i + 1].start : doc.length;
      sectionChunks.add(doc.substring(start, end));
    }

    var targetIndex = newIndex;
    if (oldIndex < targetIndex) {
      targetIndex -= 1;
    }
    if (oldIndex == targetIndex) return doc;

    final item = sectionChunks.removeAt(oldIndex);
    sectionChunks.insert(targetIndex, item);

    final buf = StringBuffer(preamble.trimRight());
    for (final chunk in sectionChunks) {
      final t = chunk.trim();
      if (t.isEmpty) continue;
      if (buf.isNotEmpty) buf.write('\n\n');
      buf.write(t);
    }
    buf.write('\n');
    return buf.toString();
  }

  /// Updates the body text of a section identified by [title] (case-insensitive / semantic match).
  ///
  /// If the section exists, its body is replaced with [newBody].
  /// If it does not exist, a new section `## Title\n$newBody` is appended to the document.
  static String replaceOrInsertSection(
    String doc,
    String title,
    String newBody, {
    List<NoteSectionSpec>? template,
  }) {
    final hs = keyedHeadings(doc, template ?? const []);
    final normTitle = normalizeTitle(title);
    NoteHeading? targetHeading;
    for (final h in hs) {
      if (normalizeTitle(h.title) == normTitle ||
          (h.sectionKey != null && h.sectionKey == slug(title)) ||
          titlesMatch(h.title, title)) {
        targetHeading = h;
        break;
      }
    }

    if (targetHeading != null) {
      final regions = regionsByHeading(doc, template ?? const []);
      final region = regions[targetHeading.key];
      if (region != null) {
        var before = doc.substring(0, region.start);
        if (!before.endsWith('\n')) {
          before = '$before\n';
        }
        var after = doc.substring(region.end);
        while (after.startsWith('\n')) {
          after = after.substring(1);
        }
        final cleanBody = newBody.trim();
        if (cleanBody.isEmpty) {
          return after.isEmpty ? before : '$before\n$after';
        }
        final sep = after.isEmpty ? '\n' : '\n\n';
        return '$before$cleanBody$sep$after';
      }
    }

    // Not found: insert section at end
    final cleanBody = newBody.trim();
    final headingLine = heading(title);
    final sep = doc.trim().isEmpty ? '' : '\n\n';
    return '$doc$sep$headingLine\n$cleanBody\n';
  }
}
