import '../../../../../data/models/clinical_entry.dart';

/// Which note the ER writes as the visit's assessment
/// (docs/trauma-assessment-design.md, phase 4).
enum ErAssessmentKind {
  initial('Initial assessment'),
  trauma('Trauma assessment');

  const ErAssessmentKind(this.label);

  final String label;

  /// The note's shape: the trauma assessment is a catalogue type, written
  /// in the generic shape and named by its code.
  ClinicalEntryType get type => this == trauma
      ? ClinicalEntryType.genericNote
      : ClinicalEntryType.initialAssessment;

  String? get typeCode => this == trauma ? traumaAssessmentCode : null;

  static ErAssessmentKind of(ClinicalEntry note) =>
      note.typeCode == traumaAssessmentCode ? trauma : initial;
}

/// The visit's assessment already written - saved as a draft or signed,
/// and not entered in error - the first one when there are both. Null
/// while nothing has been written.
ClinicalEntry? erAssessmentWritten(
  Iterable<ClinicalEntry> entries,
  String encounterId,
) {
  ClinicalEntry? first;
  for (final e in entries) {
    if (e.encounterId != encounterId ||
        e.id.isEmpty ||
        !e.isVisitAssessment ||
        e.isAddendum ||
        e.status == ClinicalNoteStatus.enteredInError) {
      continue;
    }
    if (first == null || e.createdAt.isBefore(first.createdAt)) first = e;
  }
  return first;
}

/// The assessment the ER opens: one already written decides (one per
/// visit); before that, the clinician's pick; failing that, the trauma
/// assessment when the Trauma module is on the chart.
ErAssessmentKind erAssessmentFor({
  required Iterable<ClinicalEntry> entries,
  required String encounterId,
  required bool traumaOnChart,
  ErAssessmentKind? chosen,
}) {
  final written = erAssessmentWritten(entries, encounterId);
  if (written != null) return ErAssessmentKind.of(written);
  if (chosen != null) return chosen;
  return traumaOnChart ? ErAssessmentKind.trauma : ErAssessmentKind.initial;
}
