
/// Building a new note from a previous one, without carrying anything forward
/// that would be a lie by the time it is read.
///
/// §18 of the design: copy-forward never modifies the source, always produces
/// a fresh draft, and records where it came from. §19 is the harder half —
/// some content is only true at the moment it was written, and a stale value
/// presented as a current one is the specific way this feature harms patients.
///
/// The exclusion is enforced here rather than by the picker offering fewer
/// checkboxes. A safety rule that depends on a UI remembering to leave a box
/// unticked is not a safety rule.
library;

import 'clinical_entry.dart';

/// The result of copying a note forward: a new draft, and an account of what
/// was deliberately left behind.
class CopyForwardDraft {
  /// The new note. A draft, version 1, with `createdFromId` set.
  final ClinicalEntry draft;

  /// Sections the clinician asked for that were withheld because they are
  /// only true at the moment they were written (§19). Read these back to the
  /// clinician: silently dropping a section they ticked is its own problem.
  final Set<String> withheld;

  /// Sections that were copied and now need checking against today.
  final Set<String> copied;

  /// When the source note was written, for the "copied from …" banner §19
  /// asks for.
  final DateTime sourceWrittenAt;

  /// The note this came from.
  final String sourceNoteId;

  const CopyForwardDraft({
    required this.draft,
    required this.withheld,
    required this.copied,
    required this.sourceWrittenAt,
    required this.sourceNoteId,
  });

  bool get copiedNothing => copied.isEmpty;
}

/// Copies a clinical note forward into a new draft.
abstract final class ClinicalNoteCopyForward {
  /// Payload keys that are never carried forward, whatever the clinician
  /// ticks.
  ///
  /// Each of these is a statement about a moment. Repeated into today's note
  /// it reads as a statement about today:
  ///
  ///   * `currentMedications` — what the patient is on changes daily, and a
  ///     copied list is how a discontinued drug stays documented as active.
  ///   * `objective` — the SOAP section holding vitals, labs and fluid
  ///     balance. §19 names all three.
  ///   * `patientCondition` — "improving" was an assessment of a day that has
  ///     ended.
  ///   * the rest are the same content under names other note types use.
  ///
  /// §15 is the answer to all of them: the composer inserts today's values
  /// from the source systems, which is both current and attributable.
  static const Set<String> neverCopied = {
    'currentMedications',
    'currentMedicationStatus',
    'medications',
    'objective',
    'patientCondition',
    'vitals',
    'vitalSigns',
    'labs',
    'labResults',
    'investigations',
    'fluidBalance',
    'oxygenRequirement',
    'oxygenSupport',
  };

  /// Sections that may be copied but should be reviewed before signing.
  ///
  /// An examination copied forward is the classic way a note becomes fiction:
  /// nobody re-examined the abdomen, but the note says somebody did. §18
  /// allows copying it, so this does — and flags it hard.
  static const Set<String> reviewBeforeSigning = {
    'physicalExam',
    'examination',
    'assessment',
    'initialImpression',
  };

  /// Builds a new draft from [source], copying only [sections].
  ///
  /// Throws if [source] was retracted: its content was withdrawn, and copying
  /// it forward would quietly reinstate the thing somebody took back.
  static CopyForwardDraft from({
    required ClinicalEntry source,
    required Set<String> sections,
    required String newId,
    String? authorId,
    String? authorName,
    String? authorRole,
    DateTime? now,
  }) {
    if (source.status == ClinicalNoteStatus.enteredInError) {
      throw StateError(
        'Clinical note ${source.id} was retracted; copying it forward would '
        'reinstate content that was withdrawn',
      );
    }

    final sourcePayload = source.payload;
    final withheld = <String>{};
    final copied = <String>{};
    final payload = <String, dynamic>{};

    for (final key in sections) {
      if (neverCopied.contains(key)) {
        // Asked for and refused. The caller tells the clinician why, rather
        // than the section quietly not appearing.
        withheld.add(key);
        continue;
      }
      if (!sourcePayload.containsKey(key)) continue;
      final value = sourcePayload[key];
      if (value == null) continue;
      if (value is String && value.trim().isEmpty) continue;

      payload[key] = value;
      copied.add(key);
    }

    final at = now ?? DateTime.now();

    final draft = ClinicalEntry.fromTypedPayload(
      type: source.type,
      typeCode: source.typeCode,
      payload: payload,
      identity: source,
      version: 1,
      occurredAt: at,
      authorName: authorName,
    ).copyWith(
      id: newId,
      authorId: authorId,
      authorRole: authorRole,
      // A copy is always a new draft. It is not signed, and it does not
      // inherit the source's signature — §18: the clinician must review
      // copied content before signing it as their own.
      status: ClinicalNoteStatus.draft,
      createdFromId: source.id,
    );

    return CopyForwardDraft(
      draft: draft,
      withheld: withheld,
      copied: copied,
      sourceWrittenAt: source.signedAt ?? source.updatedAt ?? source.createdAt,
      sourceNoteId: source.id,
    );
  }

  /// The sections of [source] a clinician could be offered.
  ///
  /// Excludes what would be refused anyway: offering a checkbox that does
  /// nothing is worse than not offering it.
  static Set<String> offerableSections(ClinicalEntry source) {
    return {
      for (final entry in source.payload.entries)
        if (!neverCopied.contains(entry.key) &&
            entry.value != null &&
            !(entry.value is String && (entry.value as String).trim().isEmpty))
          entry.key,
    };
  }

  /// Sections of [draft] that were copied and still need checking.
  static Set<String> outstandingReview(CopyForwardDraft draft) =>
      draft.copied.intersection(reviewBeforeSigning);
}
