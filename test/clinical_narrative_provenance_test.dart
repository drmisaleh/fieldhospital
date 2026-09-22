// Phase 3a of the clinical note composer (docs/clinical-note-composer-design.md).
//
// The design says structured findings are authoritative and the narrative is a
// rendering of them (§13). It does not say what happens when the findings
// change after a clinician has rewritten that rendering in their own words —
// and silently regenerating over them is the failure worth designing against.
// A clinician who adds a finding and finds their impression replaced by a
// template sentence has lost work they may not notice is gone, on a document
// they are about to attest to.
//
// These pin the rule: untouched text regenerates, touched text never does, and
// text of unknown authorship counts as touched.

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_narrative.dart';

/// Stands in for ExamNarrativeGenerator: deterministic, findings in, sentence
/// out (§41).
String generate(Map<String, dynamic> structured) {
  final tenderness = structured['tenderness'];
  if (tenderness == null) return 'Abdomen soft and non-tender.';
  return 'Abdomen soft with $tenderness tenderness, without guarding or '
      'rebound.';
}

void main() {
  group('1. untouched generated text regenerates', () {
    test('new findings produce new prose', () {
      const section = SectionNarrative(
        structured: {'tenderness': 'right lower quadrant'},
        narrative: 'Abdomen soft with right lower quadrant tenderness, '
            'without guarding or rebound.',
        origin: NarrativeOrigin.generated,
      );

      final result = ClinicalNarrativeReconciler.regenerate(
        section: section,
        structured: const {'tenderness': 'left lower quadrant'},
        generate: generate,
      );

      expect(result.needsReview, isFalse);
      expect(result.section.narrative, contains('left lower quadrant'));
      expect(result.section.origin, equals(NarrativeOrigin.generated));
      expect(result.section.structured['tenderness'],
          equals('left lower quadrant'));
    });
  });

  group('2. a clinician\'s words are never overwritten', () {
    test('the edit stands and the new text is only offered', () {
      final section = const SectionNarrative(
        structured: {'tenderness': 'right lower quadrant'},
        origin: NarrativeOrigin.generated,
      ).withClinicianEdit(
        'Abdomen soft, tender at McBurney\'s point with voluntary guarding. '
        'Appendicitis remains the leading differential.',
      );

      final result = ClinicalNarrativeReconciler.regenerate(
        section: section,
        structured: const {'tenderness': 'left lower quadrant'},
        generate: generate,
      );

      expect(result.needsReview, isTrue,
          reason: 'the clinician has a decision to make');
      expect(result.section.narrative, contains('McBurney'),
          reason: 'their words survived');
      expect(result.proposed, contains('left lower quadrant'),
          reason: 'the regenerated text is offered, not applied');
    });

    test('the findings still move, because they are authoritative', () {
      // §13: the structured object is the record of what was found. Holding
      // it back to match stale prose would be the wrong half to preserve.
      final section = const SectionNarrative(
        structured: {'tenderness': 'right lower quadrant'},
      ).withClinicianEdit('My own wording.');

      final result = ClinicalNarrativeReconciler.regenerate(
        section: section,
        structured: const {'tenderness': 'diffuse'},
        generate: generate,
      );

      expect(result.section.structured['tenderness'], equals('diffuse'));
      expect(result.section.narrative, equals('My own wording.'));
    });

    test('editing makes the text theirs', () {
      const generated = SectionNarrative(
        narrative: 'Abdomen soft and non-tender.',
        origin: NarrativeOrigin.generated,
      );

      final edited = generated.withClinicianEdit('Abdomen soft, mildly tender.');

      expect(edited.origin, equals(NarrativeOrigin.human));
      expect(edited.edited, isTrue);
      expect(edited.isProtected, isTrue);
    });

    test('nothing is offered when the generator agrees with them anyway', () {
      final section = const SectionNarrative()
          .withClinicianEdit('Abdomen soft and non-tender.');

      final result = ClinicalNarrativeReconciler.regenerate(
        section: section,
        structured: const {},
        generate: generate,
      );

      expect(result.needsReview, isFalse,
          reason: 'asking a clinician to choose between two identical '
              'sentences is noise');
    });

    test('accepting the proposal hands the text back to the generator', () {
      final section = const SectionNarrative().withClinicianEdit('Mine.');
      final result = ClinicalNarrativeReconciler.regenerate(
        section: section,
        structured: const {'tenderness': 'diffuse'},
        generate: generate,
      );

      final accepted = ClinicalNarrativeReconciler.acceptProposed(
          result.section, result.proposed!);

      expect(accepted.narrative, contains('diffuse'));
      expect(accepted.edited, isFalse,
          reason: 'it is generated text again, so it may regenerate again');
      expect(accepted.origin, equals(NarrativeOrigin.generated));
    });
  });

  group('3. text of unknown authorship is untouchable', () {
    test('a bare string from an older note is protected', () {
      // Notes written before provenance existed hold a plain string. Nobody
      // knows whether a person or a generator wrote it, and overwriting words
      // of unknown authorship is the one outcome worth preventing outright.
      final section = SectionNarrative.fromMap('Abdomen soft, non-tender.');

      expect(section.origin, equals(NarrativeOrigin.unknown));
      expect(section.isProtected, isTrue);

      final result = ClinicalNarrativeReconciler.regenerate(
        section: section,
        structured: const {'tenderness': 'diffuse'},
        generate: generate,
      );

      expect(result.section.narrative, equals('Abdomen soft, non-tender.'));
      expect(result.needsReview, isTrue);
    });

    test('a legacy structured map keeps its content rather than losing it', () {
      final section = SectionNarrative.fromMap(
          {'tenderness': 'rlq', 'guarding': false});

      expect(section.structured['tenderness'], equals('rlq'));
      expect(section.origin, equals(NarrativeOrigin.unknown));
    });

    test('the current shape round-trips', () {
      final section = const SectionNarrative(
        structured: {'tenderness': 'rlq'},
        narrative: 'text',
        origin: NarrativeOrigin.dictated,
        edited: true,
        reviewed: true,
      );

      final back = SectionNarrative.fromMap(section.toMap());

      expect(back.structured, equals(section.structured));
      expect(back.narrative, equals(section.narrative));
      expect(back.origin, equals(NarrativeOrigin.dictated));
      expect(back.edited, isTrue);
      expect(back.reviewed, isTrue);
    });

    test('an unrecognised origin reads as unknown, so it is protected', () {
      expect(NarrativeOrigin.fromString('some_future_source'),
          equals(NarrativeOrigin.unknown));
    });
  });

  group('4. an AI draft is not signed until somebody has read it', () {
    test('it blocks signing, and says which section', () {
      final sections = {
        'History of Present Illness': const SectionNarrative(
          narrative: 'Drafted from the consultation transcript.',
          origin: NarrativeOrigin.ai,
        ),
        'Examination': const SectionNarrative(
          narrative: 'Abdomen soft.',
          origin: NarrativeOrigin.generated,
        ),
      };

      expect(ClinicalNarrativeGuard.canSign(sections), isFalse);
      expect(ClinicalNarrativeGuard.blockingReason(sections),
          contains('History of Present Illness'));
    });

    test('reviewing it unblocks signing', () {
      var sections = {
        'HPI': const SectionNarrative(origin: NarrativeOrigin.ai),
      };
      expect(ClinicalNarrativeGuard.canSign(sections), isFalse);

      sections = {'HPI': sections['HPI']!.withReview()};
      expect(ClinicalNarrativeGuard.canSign(sections), isTrue);
    });

    test('editing it counts as reviewing it', () {
      // A clinician who rewrote the sentence has evidently read it.
      final edited = const SectionNarrative(origin: NarrativeOrigin.ai)
          .withClinicianEdit('My own account of the history.');

      expect(edited.isUnreviewedAiDraft, isFalse);
      expect(ClinicalNarrativeGuard.canSign({'HPI': edited}), isTrue);
    });

    test('generated and dictated text does not block', () {
      // Dictation is a transcript of something the clinician said, so it does
      // not carry the risk of unreviewed invention that an AI draft does.
      for (final origin in [
        NarrativeOrigin.generated,
        NarrativeOrigin.dictated,
        NarrativeOrigin.human,
        NarrativeOrigin.unknown,
      ]) {
        expect(
          ClinicalNarrativeGuard.canSign({'s': SectionNarrative(origin: origin)}),
          isTrue,
          reason: '$origin should not block signing',
        );
      }
    });

    test('several unreviewed sections are all named', () {
      final sections = {
        'HPI': const SectionNarrative(origin: NarrativeOrigin.ai),
        'Assessment': const SectionNarrative(origin: NarrativeOrigin.ai),
      };

      final reason = ClinicalNarrativeGuard.blockingReason(sections)!;
      expect(reason, contains('HPI'));
      expect(reason, contains('Assessment'));
    });

    test('nothing to review means nothing to say', () {
      expect(ClinicalNarrativeGuard.blockingReason(const {}), isNull);
    });
  });
}
