// Phase 4b of the clinical note composer (docs/clinical-note-composer-design.md).
//
// Copy-forward is the feature most able to do harm here. §19 is blunt about
// why: some content is only true at the moment it was written, and repeated
// into today's note it reads as a statement about today. A medication list
// copied from Tuesday documents a drug that was stopped on Wednesday as still
// running.
//
// So the exclusion lives in the model, not in the picker offering fewer
// checkboxes — a safety rule that depends on a UI remembering to leave a box
// unticked is not a safety rule. These tests ask for the dangerous sections
// explicitly and check they are refused anyway.

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/clinical_note_copy_forward.dart';

ClinicalEntry sourceNote({
  ClinicalNoteStatus status = ClinicalNoteStatus.signed,
}) =>
    ClinicalEntry(
      id: 'source-1',
      encounterId: 'e1',
      patientId: 'p1',
      type: ClinicalEntryType.initialAssessment,
      authorId: 'u1',
      authorName: 'Dr A',
      authorRole: 'doctor',
      createdAt: DateTime(2026, 9, 21, 14, 20),
      signedAt: DateTime(2026, 9, 21, 14, 45),
      status: status,
      initialAssessment: InitialAssessmentData(
        chiefComplaint: 'Abdominal pain for 1 day',
        hpi: 'Sudden onset colicky lower abdominal pain.',
        pastMedicalHistory: 'Appendicectomy 2019',
        allergies: 'Penicillin',
        currentMedications: 'Ceftriaxone 1g BD, Paracetamol 1g QDS',
        physicalExam: PhysicalExamData(
          generalAppearance: 'Alert, not in distress',
          systemExam: const {'Abdomen': 'RLQ tenderness'},
        ),
        initialImpression: 'Query appendicitis',
      ),
    );

void main() {
  group('1. time-sensitive content is refused even when asked for', () {
    test('the medication list does not travel', () {
      final result = ClinicalNoteCopyForward.from(
        source: sourceNote(),
        // Ticked deliberately. §19 says no anyway.
        sections: {'hpi', 'currentMedications'},
        newId: 'new-1',
      );

      expect(result.copied, contains('hpi'));
      expect(result.copied, isNot(contains('currentMedications')));
      expect(result.withheld, contains('currentMedications'));
      expect(result.draft.payload.containsKey('currentMedications'), isFalse,
          reason: 'a copied list is how a discontinued drug stays documented '
              'as active');
    });

    test('and the caller is told, rather than the section vanishing', () {
      // Silently dropping something the clinician ticked is its own problem:
      // they would assume it copied.
      final result = ClinicalNoteCopyForward.from(
        source: sourceNote(),
        sections: {'currentMedications'},
        newId: 'new-1',
      );

      expect(result.withheld, equals({'currentMedications'}));
      expect(result.copiedNothing, isTrue);
    });

    test('every §19 category is covered', () {
      for (final key in [
        'vitals',
        'labs',
        'labResults',
        'fluidBalance',
        'oxygenRequirement',
        'objective',
        'patientCondition',
      ]) {
        expect(ClinicalNoteCopyForward.neverCopied, contains(key),
            reason: '§19 names $key as never carried forward');
      }
    });

    test('they are not even offered as checkboxes', () {
      final offerable =
          ClinicalNoteCopyForward.offerableSections(sourceNote());

      expect(offerable, contains('hpi'));
      expect(offerable, isNot(contains('currentMedications')),
          reason: 'a checkbox that does nothing is worse than no checkbox');
    });
  });

  group('2. the source note is never touched', () {
    test('copying produces a new draft and leaves the original alone', () {
      final source = sourceNote();
      final result = ClinicalNoteCopyForward.from(
        source: source,
        sections: {'hpi', 'pastMedicalHistory'},
        newId: 'new-1',
      );

      expect(source.status, equals(ClinicalNoteStatus.signed),
          reason: 'the source is still the signed record it was');
      expect(source.payload['hpi'], isNotNull);

      expect(result.draft.id, equals('new-1'));
      expect(result.draft.status, equals(ClinicalNoteStatus.draft));
      expect(result.draft.version, equals(1));
    });

    test('the copy does not inherit the signature', () {
      // §18: the clinician reviews copied content before signing it as their
      // own. Arriving pre-signed would skip exactly that.
      final result = ClinicalNoteCopyForward.from(
        source: sourceNote(),
        sections: {'hpi'},
        newId: 'new-1',
      );

      expect(result.draft.status, equals(ClinicalNoteStatus.draft));
      expect(result.draft.signedAt, isNull);
    });

    test('it records where it came from', () {
      final result = ClinicalNoteCopyForward.from(
        source: sourceNote(),
        sections: {'hpi'},
        newId: 'new-1',
      );

      expect(result.draft.createdFromId, equals('source-1'));
      expect(result.sourceNoteId, equals('source-1'));
      expect(result.sourceWrittenAt, equals(DateTime(2026, 9, 21, 14, 45)),
          reason: 'the banner §19 asks for needs the date the source was '
              'signed, not the date it was started');
    });
  });

  group('3. a retracted note cannot be copied forward', () {
    test('it would reinstate content somebody withdrew', () {
      expect(
        () => ClinicalNoteCopyForward.from(
          source: sourceNote(status: ClinicalNoteStatus.enteredInError),
          sections: {'hpi'},
          newId: 'new-1',
        ),
        throwsStateError,
      );
    });

    test('a draft source is allowed', () {
      // Unusual but harmless: the content was never attested to, and nothing
      // is being reinstated.
      final result = ClinicalNoteCopyForward.from(
        source: sourceNote(status: ClinicalNoteStatus.draft),
        sections: {'hpi'},
        newId: 'new-1',
      );
      expect(result.copied, contains('hpi'));
    });
  });

  group('4. what came across is flagged for checking', () {
    test('a copied examination is held for review', () {
      // Nobody re-examined the abdomen, but the note would say somebody did.
      // §18 permits copying it, so this permits it and flags it hard.
      final result = ClinicalNoteCopyForward.from(
        source: sourceNote(),
        sections: {'hpi', 'physicalExam'},
        newId: 'new-1',
      );

      expect(result.copied, contains('physicalExam'));
      expect(ClinicalNoteCopyForward.outstandingReview(result),
          contains('physicalExam'));
    });

    test('plain history is copied without a review flag', () {
      final result = ClinicalNoteCopyForward.from(
        source: sourceNote(),
        sections: {'pastMedicalHistory'},
        newId: 'new-1',
      );

      expect(ClinicalNoteCopyForward.outstandingReview(result), isEmpty);
    });
  });

  group('5. nothing empty or absent is copied', () {
    test('a blank section is skipped rather than copied as blank', () {
      final result = ClinicalNoteCopyForward.from(
        source: sourceNote(),
        sections: {'hpi', 'differentialDiagnosis'},
        newId: 'new-1',
      );

      expect(result.copied, contains('hpi'));
      expect(result.copied, isNot(contains('differentialDiagnosis')));
    });

    test('an unknown section name is simply not copied', () {
      final result = ClinicalNoteCopyForward.from(
        source: sourceNote(),
        sections: {'notASection'},
        newId: 'new-1',
      );

      expect(result.copiedNothing, isTrue);
      expect(result.withheld, isEmpty,
          reason: 'withheld means refused on safety grounds, not absent');
    });

    test('the copied content is actually there', () {
      final result = ClinicalNoteCopyForward.from(
        source: sourceNote(),
        sections: {'hpi', 'chiefComplaint'},
        newId: 'new-1',
      );

      expect(result.draft.initialAssessment?.hpi,
          equals('Sudden onset colicky lower abdominal pain.'));
      expect(result.draft.initialAssessment?.chiefComplaint,
          equals('Abdominal pain for 1 day'));
      expect(result.draft.initialAssessment?.currentMedications, isNull,
          reason: 'the rebuilt payload must not resurrect what was withheld');
    });
  });
}
