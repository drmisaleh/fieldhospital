/// A record shown inside a note as it stood when it was inserted: a primary
/// survey, or the visit's injuries.
///
/// It travels the way the fishbone does: a fenced code block whose first
/// word names it, the rest of the info string a caption, and a body of
/// `Label: value` lines a person can read as it is. A line ending ` !!` is
/// critical:
///
/// ```markdown
/// ```primary-survey 10 Oct 14:05 · Dr. Haddad
/// <C>: Tourniquet, on since 13:50 !!
/// A: Patent · C-spine immobilised
/// ```
/// ```
///
/// The reader and the PDF draw it as a small table; the editor, the note's
/// history and anything without the widget show the text. It is a snapshot:
/// it is never read back from the survey or the injury list, because a
/// signed note must not change. The record it was taken from keeps its own
/// history (primary_surveys, injuries).
library;

import 'package:intl/intl.dart';
import 'package:markdown/markdown.dart' as md;

import '../mci_intake.dart';
import '../primary_survey.dart';

/// What the block shows.
enum NoteSnapshotKind {
  primarySurvey('primary-survey', 'Primary survey'),
  injuries('injuries', 'Injuries');

  /// The first word of the fence's info string.
  final String language;
  final String title;

  const NoteSnapshotKind(this.language, this.title);

  static NoteSnapshotKind? fromLanguage(String? language) {
    final l = language?.trim().toLowerCase();
    for (final k in values) {
      if (k.language == l) return k;
    }
    return null;
  }
}

/// One line of the block.
class NoteSnapshotLine {
  final String label;
  final String value;
  final bool critical;

  const NoteSnapshotLine(this.label, this.value, {this.critical = false});

  static const String criticalMark = '!!';

  String get encoded => '$label: $value${critical ? ' $criticalMark' : ''}';

  @override
  bool operator ==(Object other) =>
      other is NoteSnapshotLine &&
      other.label == label &&
      other.value == value &&
      other.critical == critical;

  @override
  int get hashCode => Object.hash(label, value, critical);
}

class NoteSnapshot {
  final NoteSnapshotKind kind;

  /// When it was taken and by whom, as the fence's info string carries it.
  final String caption;
  final List<NoteSnapshotLine> lines;

  const NoteSnapshot(this.kind, {this.caption = '', this.lines = const []});

  static final RegExp _line = RegExp(r'^\s*([^:]+?)\s*:\s*(.*?)\s*$');

  /// The fenced block a note stores. A value is kept to one line, and a
  /// label never holds the colon that ends it.
  String toFence() {
    final head = caption.trim().isEmpty
        ? kind.language
        : '${kind.language} ${caption.trim()}';
    final buffer = StringBuffer()..writeln('```$head');
    for (final l in lines) {
      buffer.writeln(
        NoteSnapshotLine(
          l.label.replaceAll(RegExp(r'[\r\n:]+'), ' ').trim(),
          l.value.replaceAll(RegExp(r'[\r\n]+'), ' ').trim(),
          critical: l.critical,
        ).encoded,
      );
    }
    buffer.write('```');
    return buffer.toString();
  }

  /// Reads a fence back, or null when it is not a snapshot (or holds no
  /// line), so the caller shows the text instead.
  static NoteSnapshot? parse({
    required String? language,
    required String? metadata,
    required String body,
  }) {
    final kind = NoteSnapshotKind.fromLanguage(language);
    if (kind == null) return null;
    final lines = <NoteSnapshotLine>[];
    for (final raw in body.split(RegExp(r'\r\n|\r|\n'))) {
      final m = _line.firstMatch(raw);
      if (m == null) continue;
      var value = m.group(2)!;
      final critical = value.endsWith(NoteSnapshotLine.criticalMark);
      if (critical) {
        value = value
            .substring(0, value.length - NoteSnapshotLine.criticalMark.length)
            .trimRight();
      }
      lines.add(NoteSnapshotLine(m.group(1)!, value, critical: critical));
    }
    if (lines.isEmpty) return null;
    return NoteSnapshot(kind, caption: metadata?.trim() ?? '', lines: lines);
  }

  /// Reads a parsed `pre` element, as both renderers meet it.
  static NoteSnapshot? fromCodeBlock(md.Element pre) {
    if (pre.tag != 'pre') return null;
    final children = pre.children;
    if (children == null || children.length != 1) return null;
    final code = children.first;
    if (code is! md.Element || code.tag != 'code') return null;
    final cls = code.attributes['class'];
    if (cls == null || !cls.startsWith('language-')) return null;
    return parse(
      language: cls.substring('language-'.length),
      metadata: pre.attributes['data-metadata'],
      body: code.textContent,
    );
  }

  static String _caption(DateTime at, String? by) {
    final when = DateFormat('d MMM HH:mm').format(at);
    return by == null || by.trim().isEmpty ? when : '$when · ${by.trim()}';
  }

  /// A survey as it stands: a line per letter assessed, the critical ones
  /// marked, then the notes.
  factory NoteSnapshot.ofSurvey(PrimarySurvey survey) {
    final critical = survey.criticalByLetter;
    final time = DateFormat('HH:mm');
    return NoteSnapshot(
      NoteSnapshotKind.primarySurvey,
      caption: _caption(survey.surveyedAt, survey.surveyedByName),
      lines: [
        for (final e in survey.letterSummaries.entries)
          NoteSnapshotLine(
            e.key.letter,
            e.key == SurveyLetter.haemorrhage && survey.tourniquetAt != null
                ? '${e.value}, on since ${time.format(survey.tourniquetAt!)}'
                : e.value,
            critical: critical.containsKey(e.key),
          ),
        if (survey.notes != null && survey.notes!.trim().isNotEmpty)
          NoteSnapshotLine('Notes', survey.notes!.trim()),
      ],
    );
  }

  /// The visit's injuries as they stand, one line each, or a line saying
  /// none were found.
  factory NoteSnapshot.ofInjuries(
    List<AnatomicalInjury> injuries, {
    required DateTime at,
    String? by,
  }) => NoteSnapshot(
    NoteSnapshotKind.injuries,
    caption: _caption(at, by),
    lines: injuries.isEmpty
        ? const [NoteSnapshotLine('Injuries', 'None found')]
        : [
            for (final i in injuries)
              NoteSnapshotLine(
                '${i.regionLabel}${i.isPosterior ? ' (back)' : ''}',
                i.finding,
              ),
          ],
  );
}
