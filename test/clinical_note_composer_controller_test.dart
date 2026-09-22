// Phase 2a of the clinical note composer (docs/clinical-note-composer-design.md).
//
// The composer's state machine, tested without a widget. What matters here is
// what it refuses and what it never loses:
//
//   * A signed note is not editable. The server says so too, but finding out
//     by having a save refused is a poor way to learn it.
//   * A failed save does not throw away typing. The text is on the device;
//     the status says the server has not got it.
//   * Signing checkpoints first, so nothing typed since the last one is left
//     out of what is being attested to.
//   * An unreviewed AI draft blocks signing (§21).

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/clinical_narrative.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/clinical_note_composer_controller.dart';

ClinicalEntry note({
  String id = 'n1',
  ClinicalNoteStatus status = ClinicalNoteStatus.draft,
}) =>
    ClinicalEntry(
      id: id,
      encounterId: 'e1',
      patientId: 'p1',
      type: ClinicalEntryType.genericNote,
      authorId: 'u1',
      authorName: 'Dr A',
      authorRole: 'doctor',
      status: status,
      createdAt: DateTime(2026, 9, 23, 9),
      genericNote: GenericNoteData(title: 'Note', content: 'original'),
    );

String generate(Map<String, dynamic> s) =>
    s['tenderness'] == null ? 'Abdomen soft.' : 'Abdomen ${s['tenderness']}.';

/// A service whose saves fail, to check nothing is discarded when they do.
class _FailingDatabase extends MockDatabaseService {
  @override
  Future<void> updateClinicalEntry(ClinicalEntry entry) async {
    throw StateError('network down');
  }
}

void main() {
  late MockDatabaseService db;
  late ClinicalNoteComposerController c;

  setUp(() async {
    Get.reset();
    db = MockDatabaseService();
    await db.addClinicalEntry(note());
  });

  tearDown(() => Get.reset());

  ClinicalNoteComposerController controllerFor(
    ClinicalEntry n, {
    DatabaseService? database,
  }) {
    final ctrl = ClinicalNoteComposerController(
      database: database ?? db,
      note: n,
      checkpointDelay: const Duration(milliseconds: 20),
    );
    ctrl.onInit();
    return ctrl;
  }

  group('1. what may still be done to this note', () {
    test('a draft is editable', () {
      c = controllerFor(note());
      expect(c.isEditable, isTrue);
      expect(c.canSign, isTrue);
    });

    test('a signed note is not, and typing into it does nothing', () {
      c = controllerFor(note(status: ClinicalNoteStatus.signed));

      expect(c.isEditable, isFalse);
      c.onNarrativeTyped('content', 'trying to change it');
      expect(c.sections['content']?.narrative, isNot('trying to change it'));
      expect(c.signingBlockedReason, contains('already signed'));
    });

    test('a retracted note cannot be signed', () {
      c = controllerFor(note(status: ClinicalNoteStatus.enteredInError));
      expect(c.canSign, isFalse);
      expect(c.signingBlockedReason, contains('retracted'));
    });
  });

  group('2. the server hears about it on a checkpoint, not a keystroke', () {
    test('typing marks unsaved without saving', () {
      c = controllerFor(note());
      c.onNarrativeTyped('content', 'new text');

      expect(c.status.value, equals(ComposerStatus.unsaved));
      expect(c.statusLabel, equals('Unsaved changes'));
      expect(c.hasUnsavedWork, isTrue);
    });

    test('a checkpoint saves and says so', () async {
      c = controllerFor(note());
      c.onNarrativeTyped('content', 'new text');

      await c.checkpointNow();

      expect(c.status.value, equals(ComposerStatus.saved));
      expect(c.statusLabel, equals('Saved just now'));
      expect(c.hasUnsavedWork, isFalse);
    });

    test('checkpointing with nothing to say does nothing', () async {
      c = controllerFor(note());
      await c.checkpointNow();
      expect(c.status.value, equals(ComposerStatus.idle));
    });

    test('the delay is long, not a round trip per word', () {
      final ctrl = ClinicalNoteComposerController(database: db, note: note());
      // §29 suggests 500ms straight to Supabase. On a field link that is a
      // queue of failed requests; the local mirror already covers the ways
      // typing is actually lost.
      expect(ctrl.checkpointDelay.inSeconds, greaterThanOrEqualTo(5));
    });
  });

  group('3. a failed save keeps the typing', () {
    test('the status reports it and the text survives', () async {
      c = controllerFor(note(), database: _FailingDatabase());
      c.onNarrativeTyped('content', 'words worth keeping');

      await c.checkpointNow();

      expect(c.status.value, equals(ComposerStatus.error));
      expect(c.statusLabel, equals('Not saved'));
      expect(c.errorMessage.value, contains('kept on this device'));
      expect(c.sections['content']?.narrative, equals('words worth keeping'),
          reason: 'a failed round trip must not discard what was typed');
      expect(c.hasUnsavedWork, isTrue,
          reason: 'the work is still outstanding, so it is retried');
    });

    test('signing does not proceed on an unsaved note', () async {
      c = controllerFor(note(), database: _FailingDatabase());
      c.onNarrativeTyped('content', 'words');

      final signed = await c.sign();

      expect(signed, isFalse,
          reason: 'signing what the server has not got would attest to the '
              'wrong text');
      expect(c.status.value, equals(ComposerStatus.error));
    });
  });

  group('4. signing', () {
    test('checkpoints first, then signs', () async {
      c = controllerFor(note());
      c.onNarrativeTyped('content', 'final wording');

      final signed = await c.sign();

      expect(signed, isTrue);
      expect(c.status.value, equals(ComposerStatus.signed));
      expect(c.note.status, equals(ClinicalNoteStatus.signed));
      expect(c.note.signedAt, isNotNull);
    });

    test('signing twice is refused', () async {
      c = controllerFor(note());
      await c.sign();
      expect(await c.sign(), isFalse);
    });
  });

  group('5. an AI draft blocks the signature until somebody reads it', () {
    test('and the reason names the section', () {
      c = controllerFor(note());
      c.applyAiDraft('content', 'Drafted by a model.');

      expect(c.canSign, isFalse);
      expect(c.signingBlockedReason, contains('content'));
    });

    test('reviewing it unblocks', () {
      c = controllerFor(note());
      c.applyAiDraft('content', 'Drafted by a model.');

      c.markSectionReviewed('content');

      expect(c.canSign, isTrue);
    });
  });

  group('6. provenance survives a save and a reload', () {
    // The first version of this stored provenance inside the payload. It did
    // not survive: the payload is serialised by whichever of the eight typed
    // classes matches the note's type, and each emits its own known keys and
    // drops the rest. An AI-drafted section came back as plain text with no
    // sign it had ever been AI-drafted — which is precisely the claim §21
    // depends on. It lives in a column of its own now.
    test('an AI draft is still an AI draft after a round trip', () async {
      c = controllerFor(note());
      c.applyAiDraft('content', 'Drafted from the consultation transcript.');
      await c.checkpointNow();
      expect(c.status.value, equals(ComposerStatus.saved));

      final saved = (await db.getClinicalEntriesStream('e1').first)
          .firstWhere((e) => e.id == 'n1');

      // Text in the payload, provenance beside it.
      expect(saved.payload['content'],
          equals('Drafted from the consultation transcript.'));
      expect(saved.narrativeProvenance['content'], isNotNull);

      final reopened = controllerFor(saved);
      expect(reopened.sections['content']?.origin,
          equals(NarrativeOrigin.ai),
          reason: 'an AI draft that forgets it was one cannot be blocked '
              'from being signed unreviewed');
      expect(reopened.canSign, isFalse);
    });

    test('a clinician edit is still protected after a reload', () async {
      c = controllerFor(note());
      c.onNarrativeTyped('content', 'My own careful impression.');
      await c.checkpointNow();

      final saved = (await db.getClinicalEntriesStream('e1').first)
          .firstWhere((e) => e.id == 'n1');
      final reopened = controllerFor(saved);

      expect(reopened.sections['content']?.edited, isTrue);
      reopened.applyStructuredChange(
        sectionKey: 'content',
        structured: const {'tenderness': 'diffuse'},
        generate: generate,
      );
      expect(reopened.sections['content']?.narrative,
          equals('My own careful impression.'),
          reason: 'reopening a note must not make its prose overwritable');
    });

    test('text with no provenance recorded reads as untouchable', () async {
      // A note written before any of this existed.
      c = controllerFor(note());

      expect(c.sections['content']?.origin, equals(NarrativeOrigin.unknown));
      expect(c.sections['content']?.isProtected, isTrue);
    });
  });

  group('7. regenerated wording is offered, never imposed', () {
    test('untouched text is rewritten outright', () {
      c = controllerFor(note());
      c.setSection('content',
          const SectionNarrative(origin: NarrativeOrigin.generated));

      c.applyStructuredChange(
        sectionKey: 'content',
        structured: const {'tenderness': 'diffuse'},
        generate: generate,
      );

      expect(c.sections['content']?.narrative, equals('Abdomen diffuse.'));
      expect(c.pendingNarrative, isEmpty);
    });

    test('a clinician\'s wording is kept and the new text held aside', () {
      c = controllerFor(note());
      c.onNarrativeTyped('content', 'My own careful impression.');

      c.applyStructuredChange(
        sectionKey: 'content',
        structured: const {'tenderness': 'diffuse'},
        generate: generate,
      );

      expect(c.sections['content']?.narrative,
          equals('My own careful impression.'));
      expect(c.pendingNarrative['content'], equals('Abdomen diffuse.'));
    });

    test('an undecided proposal blocks signing', () {
      // Signing while a regenerated sentence is still on offer would attest
      // to whichever one happened to be showing.
      c = controllerFor(note());
      c.onNarrativeTyped('content', 'Mine.');
      c.applyStructuredChange(
        sectionKey: 'content',
        structured: const {'tenderness': 'diffuse'},
        generate: generate,
      );

      expect(c.canSign, isFalse);
      expect(c.signingBlockedReason, contains('regenerated text'));
    });

    test('accepting it takes the new wording', () {
      c = controllerFor(note());
      c.onNarrativeTyped('content', 'Mine.');
      c.applyStructuredChange(
        sectionKey: 'content',
        structured: const {'tenderness': 'diffuse'},
        generate: generate,
      );

      c.acceptPendingNarrative('content');

      expect(c.sections['content']?.narrative, equals('Abdomen diffuse.'));
      expect(c.pendingNarrative, isEmpty);
      expect(c.canSign, isTrue);
    });

    test('dismissing it keeps theirs', () {
      c = controllerFor(note());
      c.onNarrativeTyped('content', 'Mine.');
      c.applyStructuredChange(
        sectionKey: 'content',
        structured: const {'tenderness': 'diffuse'},
        generate: generate,
      );

      c.dismissPendingNarrative('content');

      expect(c.sections['content']?.narrative, equals('Mine.'));
      expect(c.canSign, isTrue);
    });

    test('typing again supersedes an outstanding proposal', () {
      c = controllerFor(note());
      c.onNarrativeTyped('content', 'Mine.');
      c.applyStructuredChange(
        sectionKey: 'content',
        structured: const {'tenderness': 'diffuse'},
        generate: generate,
      );
      c.onNarrativeTyped('content', 'Mine, revised.');

      expect(c.pendingNarrative, isEmpty,
          reason: 'they have answered the question by rewriting it');
    });
  });
}
