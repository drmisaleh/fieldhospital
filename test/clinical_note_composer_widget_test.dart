// Phase 2b of the clinical note composer (docs/clinical-note-composer-design.md).
//
// The widget over the Phase 2a state machine. What is worth testing here is
// not the layout but the three places where the UI is the safety mechanism:
//
//   * A signed note cannot be typed into.
//   * The Sign button is unavailable while something blocks signing, and the
//     reason is on screen rather than discovered by pressing it.
//   * Regenerated wording appears as an offer with both answers available,
//     never as a replacement that already happened.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/clinical_note_composer_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_note_composer.dart';

ClinicalEntry note({
  ClinicalNoteStatus status = ClinicalNoteStatus.draft,
  String? addendumReason,
  String? parentNoteId,
}) =>
    ClinicalEntry(
      id: 'n1',
      encounterId: 'e1',
      patientId: 'p1',
      type: ClinicalEntryType.genericNote,
      authorId: 'u1',
      authorName: 'Dr A',
      authorRole: 'Resident',
      status: status,
      signedBy: status == ClinicalNoteStatus.signed ? 'Dr A' : null,
      signedAt: status == ClinicalNoteStatus.signed ? DateTime(2026, 9, 23) : null,
      parentNoteId: parentNoteId,
      addendumReason: addendumReason,
      createdAt: DateTime(2026, 9, 23, 9),
      genericNote: GenericNoteData(title: 'Note', content: ''),
    );

const sections = [
  ComposerSection(key: 'content', title: 'Clinical Note', minLines: 2),
];

void main() {
  late MockDatabaseService db;

  setUp(() async {
    Get.reset();
    db = MockDatabaseService();
    await db.addClinicalEntry(note());
  });

  tearDown(Get.reset);

  Future<ClinicalNoteComposerController> pump(
    WidgetTester tester,
    ClinicalEntry n, {
    Size size = const Size(500, 900),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final controller = ClinicalNoteComposerController(
      database: db,
      note: n,
      // No automatic checkpoint: a timer outliving the test trips the
      // binding's pending-timer invariant, and these tests drive saving
      // explicitly anyway.
      checkpointDelay: Duration.zero,
    );
    controller.onInit();
    addTearDown(controller.onClose);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ClinicalNoteComposer(
          controller: controller,
          sections: sections,
        ),
      ),
    ));
    return controller;
  }

  group('1. a signed note cannot be typed into', () {
    testWidgets('the field is disabled and Sign is unavailable',
        (tester) async {
      await pump(tester, note(status: ClinicalNoteStatus.signed));

      final field = tester.widget<TextField>(
        find.byKey(const Key('composer-field-content')),
      );
      expect(field.enabled, isFalse);

      final sign = tester.widget<FilledButton>(
        find.byKey(const Key('composer-sign')),
      );
      expect(sign.onPressed, isNull,
          reason: 'a signed note has nothing left to sign');
    });

    testWidgets('a retraction says so on the note itself', (tester) async {
      final retracted = note(status: ClinicalNoteStatus.enteredInError)
          .copyWith(errorReason: 'documented on the wrong patient');

      await pump(tester, retracted);

      expect(find.textContaining('Entered in error'), findsOneWidget);
      expect(find.textContaining('wrong patient'), findsOneWidget);
    });

    testWidgets('an addendum says what it is and why', (tester) async {
      await pump(
          tester,
          note(
            parentNoteId: 'parent-1',
            addendumReason: 'CT reported after signing',
          ));

      expect(find.textContaining('Addendum'), findsOneWidget);
      expect(find.textContaining('CT reported after signing'), findsOneWidget);
    });
  });

  group('2. typing, status and saving', () {
    testWidgets('typing shows unsaved, saving shows saved', (tester) async {
      final c = await pump(tester, note());

      await tester.enterText(
          find.byKey(const Key('composer-field-content')), 'abdominal pain');
      await tester.pump();

      expect(find.text('Unsaved changes'), findsOneWidget);

      // Not awaited: testWidgets runs in a fake-async zone, so the service's
      // Future.delayed only completes while the tester is pumping. Awaiting
      // here would wait for a clock that is not running.
      unawaited(c.checkpointNow());
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Saved just now'), findsOneWidget);
    });

    testWidgets('the status is never a dialog', (tester) async {
      final c = await pump(tester, note());
      await tester.enterText(
          find.byKey(const Key('composer-field-content')), 'text');
      unawaited(c.checkpointNow());
      await tester.pump(const Duration(milliseconds: 300));

      // §38: do not interrupt clinical workflow with unnecessary dialogs.
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byKey(const Key('composer-status')), findsOneWidget);
    });
  });

  group('3. signing is refused visibly, not on press', () {
    testWidgets('an unreviewed AI draft disables Sign and says why',
        (tester) async {
      final c = await pump(tester, note());
      c.applyAiDraft('content', 'Drafted from the consultation transcript.');
      await tester.pump();

      final sign = tester.widget<FilledButton>(
        find.byKey(const Key('composer-sign')),
      );
      expect(sign.onPressed, isNull);
      expect(find.byKey(const Key('composer-sign-blocked')), findsOneWidget);
      expect(find.byKey(const Key('composer-ai-review-prompt')), findsOneWidget);
    });

    testWidgets('reviewing it re-enables Sign', (tester) async {
      final c = await pump(tester, note());
      c.applyAiDraft('content', 'Drafted by a model.');
      await tester.pump();

      await tester.tap(find.byKey(const Key('composer-mark-reviewed')));
      await tester.pump();

      final sign = tester.widget<FilledButton>(
        find.byKey(const Key('composer-sign')),
      );
      expect(sign.onPressed, isNotNull);
    });

    testWidgets('signing asks first, and says what it costs', (tester) async {
      await pump(tester, note());

      await tester.tap(find.byKey(const Key('composer-sign')));
      await tester.pumpAndSettle();

      expect(find.text('Sign clinical note?'), findsOneWidget);
      expect(find.textContaining('cannot be edited'), findsOneWidget);
      expect(find.textContaining('addendum'), findsOneWidget);
    });

    testWidgets('cancelling leaves the note a draft', (tester) async {
      final c = await pump(tester, note());

      await tester.tap(find.byKey(const Key('composer-sign')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(c.note.status, equals(ClinicalNoteStatus.draft));
    });

    testWidgets('confirming signs it', (tester) async {
      final c = await pump(tester, note());

      await tester.tap(find.byKey(const Key('composer-sign')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('composer-confirm-sign')));
      await tester.pumpAndSettle();

      expect(c.note.status, equals(ClinicalNoteStatus.signed));
    });
  });

  group('4. regenerated wording is an offer with both answers', () {
    Future<ClinicalNoteComposerController> withPending(
        WidgetTester tester) async {
      final c = await pump(tester, note());
      c.onNarrativeTyped('content', 'My own careful impression.');
      c.applyStructuredChange(
        sectionKey: 'content',
        structured: const {'tenderness': 'diffuse'},
        generate: (s) => 'Abdomen ${s['tenderness']}.',
      );
      await tester.pump();
      return c;
    }

    testWidgets('both the old and the new text are on screen',
        (tester) async {
      await withPending(tester);

      expect(find.byKey(const Key('composer-regeneration-prompt')),
          findsOneWidget);
      expect(find.textContaining('Abdomen diffuse.'), findsOneWidget,
          reason: 'the clinician cannot choose what they cannot see');
      expect(find.byKey(const Key('composer-accept-regeneration')),
          findsOneWidget);
      expect(find.byKey(const Key('composer-dismiss-regeneration')),
          findsOneWidget);
    });

    testWidgets('it blocks signing until answered', (tester) async {
      await withPending(tester);

      final sign = tester.widget<FilledButton>(
        find.byKey(const Key('composer-sign')),
      );
      expect(sign.onPressed, isNull,
          reason: 'signing with two versions on offer would attest to '
              'whichever happened to be showing');
    });

    testWidgets('keeping mine leaves the clinician\'s words in the field',
        (tester) async {
      final c = await withPending(tester);

      await tester.tap(find.byKey(const Key('composer-dismiss-regeneration')));
      await tester.pump();

      expect(c.sections['content']?.narrative,
          equals('My own careful impression.'));
      expect(find.byKey(const Key('composer-regeneration-prompt')),
          findsNothing);
    });

    testWidgets('using the new text replaces it', (tester) async {
      final c = await withPending(tester);

      await tester.tap(find.byKey(const Key('composer-accept-regeneration')));
      await tester.pump();

      expect(c.sections['content']?.narrative, equals('Abdomen diffuse.'));
    });
  });

  group('5. it is laid out for the width it has', () {
    testWidgets('narrow is a single column with no side list', (tester) async {
      await pump(tester, note(), size: const Size(420, 900));
      expect(find.byType(VerticalDivider), findsNothing,
          reason: '§48: a side list at phone width eats the writing area');
    });

    testWidgets('wide puts a section list beside the note', (tester) async {
      await pump(tester, note(), size: const Size(1200, 900));
      expect(find.byType(VerticalDivider), findsOneWidget);
    });

    testWidgets('provenance is named, not only coloured', (tester) async {
      // §50: clinical information must be understandable without relying on
      // colour or shape alone.
      final c = await pump(tester, note());
      c.applyDictation('content', 'Dictated text.');
      await tester.pump();

      expect(find.text('Dictated'), findsOneWidget);
    });
  });
}
