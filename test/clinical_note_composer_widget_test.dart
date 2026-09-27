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
}) => ClinicalEntry(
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

/// The one field holds the whole note: the fixed heading, then the text.
String doc(String content) => '## Clinical Note\n$content';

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
    Future<void> Function(String)? onAddAddendum,
    Future<void> Function(String)? onRetract,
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

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ClinicalNoteComposer(
            controller: controller,
            sections: sections,
            onAddAddendum: onAddAddendum,
            onRetract: onRetract,
          ),
        ),
      ),
    );
    return controller;
  }

  group('1. a signed note cannot be typed into', () {
    testWidgets('there is no field at all, and Sign is unavailable', (
      tester,
    ) async {
      await pump(tester, note(status: ClinicalNoteStatus.signed));

      // Stronger than a disabled field: a signed note is read, not typed
      // into, so it renders its narrative instead of holding an editor. That
      // is also what lets a table read as a grid rather than as pipes.
      expect(find.byKey(const Key('composer-field-note')), findsNothing);
      expect(find.byKey(const Key('composer-rendered-note')), findsOneWidget);

      // Not merely disabled — absent. A signed note has nothing left to
      // sign, and the action in its place is the one that does apply.
      expect(
        find.byKey(const Key('composer-sign')),
        findsNothing,
        reason: 'a signed note has nothing left to sign',
      );
      expect(find.byKey(const Key('composer-save')), findsNothing);
    });

    testWidgets('and offers an addendum in its place when one is possible', (
      tester,
    ) async {
      await pump(
        tester,
        note(status: ClinicalNoteStatus.signed),
        onAddAddendum: (_) async {},
      );

      expect(
        find.byKey(const Key('composer-addendum')),
        findsOneWidget,
        reason: 'appending is how a signed note is corrected',
      );
    });

    testWidgets('a retracted note offers nothing at all', (tester) async {
      await pump(
        tester,
        note(status: ClinicalNoteStatus.enteredInError),
        onAddAddendum: (_) async {},
        onRetract: (_) async {},
      );

      // Re-signing or appending to a withdrawal says nothing useful, and
      // withdrawing it twice is meaningless.
      expect(find.byKey(const Key('composer-sign')), findsNothing);
      expect(find.byKey(const Key('composer-addendum')), findsNothing);
      expect(find.byKey(const Key('composer-retract')), findsNothing);
    });

    testWidgets('a retraction says so on the note itself', (tester) async {
      final retracted = note(
        status: ClinicalNoteStatus.enteredInError,
      ).copyWith(errorReason: 'documented on the wrong patient');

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
        ),
      );

      expect(find.textContaining('Addendum'), findsOneWidget);
      expect(find.textContaining('CT reported after signing'), findsOneWidget);
    });

    testWidgets('the footer says who documented, signed and cosigned it', (
      tester,
    ) async {
      await pump(
        tester,
        note(status: ClinicalNoteStatus.signed).copyWith(cosignedBy: 'Dr B'),
      );

      // Who wrote a note and who vouched for it are different questions.
      expect(
        find.text(
          'Documented by Dr A — Resident · Signed by Dr A · Cosigned by Dr B',
        ),
        findsOneWidget,
      );
    });
  });

  group('1b. a note can be put on paper', () {
    testWidgets(
      'print is offered, and the footer wraps rather than overflows',
      (tester) async {
        // Phone width with every action showing at once: retract, print, save
        // and sign. A footer that overflows here hides a button completely.
        await pump(
          tester,
          note(),
          size: const Size(400, 900),
          onRetract: (_) async {},
        );

        expect(find.byKey(const Key('composer-print')), findsOneWidget);
        expect(find.byKey(const Key('composer-save')), findsOneWidget);
        expect(find.byKey(const Key('composer-sign')), findsOneWidget);
        expect(find.byKey(const Key('composer-retract')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('a signed note can still be printed', (tester) async {
      await pump(tester, note(status: ClinicalNoteStatus.signed));
      expect(find.byKey(const Key('composer-print')), findsOneWidget);
    });
  });

  group('1c. formatting and preview', () {
    testWidgets('the formatting buttons are offered on an editable note', (
      tester,
    ) async {
      await pump(tester, note());
      // The bar belongs to the region being written: it appears with focus.
      await tester.tap(find.byKey(const Key('composer-field-note')));
      await tester.pump();

      for (final name in [
        'bold',
        'italic',
        'highlight',
        'bulletList',
      ]) {
        expect(
          find.byKey(Key('smart-tools-format-$name-note')),
          findsOneWidget,
          reason: '$name should be offered inline',
        );
      }

      // Check overflow menu
      expect(
        find.byKey(const Key('smart-tools-format-more-note')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('smart-tools-format-more-note')));
      await tester.pumpAndSettle();

      for (final name in [
        'numberedList',
        'heading',
        'quote',
        'table',
      ]) {
        expect(
          find.byKey(Key('smart-tools-format-$name-note')),
          findsOneWidget,
          reason: '$name should be offered in overflow menu',
        );
      }
    });

    testWidgets('bold wraps the selection and keeps the text in the field', (
      tester,
    ) async {
      final c = await pump(tester, note());

      await tester.enterText(
        find.byKey(const Key('composer-field-note')),
        doc('Patient is stable'),
      );
      await tester.pump();

      final field = tester.widget<TextField>(
        find.byKey(const Key('composer-field-note')),
      );
      final at = field.controller!.text.indexOf('stable');
      field.controller!.selection = TextSelection(
        baseOffset: at,
        extentOffset: at + 'stable'.length,
      );

      await tester.tap(find.byKey(const Key('smart-tools-format-bold-note')));
      await tester.pump();

      expect(field.controller!.text, doc('Patient is **stable**'));
      // The controller is the record of truth, so the section must have it.
      expect(c.sections['content']?.narrative, 'Patient is **stable**');
    });

    testWidgets('a signed note offers no formatting buttons', (tester) async {
      await pump(tester, note(status: ClinicalNoteStatus.signed));
      expect(
        find.byKey(const Key('smart-tools-format-bold-note')),
        findsNothing,
      );
    });

    testWidgets('preview swaps the editor for the rendering and back', (
      tester,
    ) async {
      await pump(tester, note(), size: const Size(500, 900));

      expect(find.byKey(const Key('composer-field-note')), findsOneWidget);
      expect(find.byKey(const Key('composer-rendered-note')), findsNothing);

      await tester.tap(find.byKey(const Key('composer-preview-toggle-note')));
      await tester.pump();

      // Narrow: the preview replaces the editor rather than squeezing beside it.
      expect(find.byKey(const Key('composer-rendered-note')), findsOneWidget);
      expect(find.byKey(const Key('composer-field-note')), findsNothing);

      await tester.tap(find.byKey(const Key('composer-preview-toggle-note')));
      await tester.pump();
      expect(find.byKey(const Key('composer-field-note')), findsOneWidget);
    });

    testWidgets('a wide screen shows both at once', (tester) async {
      await pump(tester, note(), size: const Size(1400, 900));

      await tester.tap(find.byKey(const Key('composer-preview-toggle-note')));
      await tester.pump();

      expect(find.byKey(const Key('composer-field-note')), findsOneWidget);
      expect(find.byKey(const Key('composer-rendered-note')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('2. typing, status and saving', () {
    testWidgets('typing shows unsaved, saving shows saved', (tester) async {
      final c = await pump(tester, note());

      await tester.enterText(
        find.byKey(const Key('composer-field-note')),
        doc('abdominal pain'),
      );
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
        find.byKey(const Key('composer-field-note')),
        doc('text'),
      );
      unawaited(c.checkpointNow());
      await tester.pump(const Duration(milliseconds: 300));

      // §38: do not interrupt clinical workflow with unnecessary dialogs.
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byKey(const Key('composer-status')), findsOneWidget);
    });
  });

  group('3. signing is refused visibly, not on press', () {
    testWidgets('an unreviewed AI draft disables Sign and says why', (
      tester,
    ) async {
      final c = await pump(tester, note());
      c.applyAiDraft('content', 'Drafted from the consultation transcript.');
      await tester.pump();

      final sign = tester.widget<FilledButton>(
        find.byKey(const Key('composer-sign')),
      );
      expect(sign.onPressed, isNull);
      expect(find.byKey(const Key('composer-sign-blocked')), findsOneWidget);
      expect(
        find.byKey(const Key('composer-ai-review-prompt')),
        findsOneWidget,
      );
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
      WidgetTester tester,
    ) async {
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

    testWidgets('both the old and the new text are on screen', (tester) async {
      await withPending(tester);

      expect(
        find.byKey(const Key('composer-regeneration-prompt')),
        findsOneWidget,
      );
      expect(
        find.textContaining('Abdomen diffuse.'),
        findsOneWidget,
        reason: 'the clinician cannot choose what they cannot see',
      );
      expect(
        find.byKey(const Key('composer-accept-regeneration')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('composer-dismiss-regeneration')),
        findsOneWidget,
      );
    });

    testWidgets('it blocks signing until answered', (tester) async {
      await withPending(tester);

      final sign = tester.widget<FilledButton>(
        find.byKey(const Key('composer-sign')),
      );
      expect(
        sign.onPressed,
        isNull,
        reason:
            'signing with two versions on offer would attest to '
            'whichever happened to be showing',
      );
    });

    testWidgets('keeping mine leaves the clinician\'s words in the field', (
      tester,
    ) async {
      final c = await withPending(tester);

      await tester.tap(find.byKey(const Key('composer-dismiss-regeneration')));
      await tester.pump();

      expect(
        c.sections['content']?.narrative,
        equals('My own careful impression.'),
      );
      expect(
        find.byKey(const Key('composer-regeneration-prompt')),
        findsNothing,
      );
    });

    testWidgets('using the new text replaces it', (tester) async {
      final c = await withPending(tester);

      await tester.tap(find.byKey(const Key('composer-accept-regeneration')));
      await tester.pump();

      expect(c.sections['content']?.narrative, equals('Abdomen diffuse.'));
    });
  });

  group('5. a real note derives its own sections', () {
    // This is the path the sheet uses: it does not know the eight payload
    // shapes, it asks the note what text fields it has. A note type added to
    // the catalogue after this build shipped is therefore still writable
    // rather than invisible.
    testWidgets('an initial assessment renders its fields, titled', (
      tester,
    ) async {
      final assessment = ClinicalEntry(
        id: 'n2',
        encounterId: 'e1',
        patientId: 'p1',
        type: ClinicalEntryType.initialAssessment,
        authorId: 'u1',
        authorName: 'Dr A',
        authorRole: 'doctor',
        createdAt: DateTime(2026, 9, 23, 9),
        initialAssessment: InitialAssessmentData(
          chiefComplaint: 'Abdominal pain for 1 day',
          hpi: 'Sudden onset colicky pain.',
          pastMedicalHistory: 'Appendicectomy 2019',
          physicalExam: PhysicalExamData(generalAppearance: 'Alert'),
        ),
      );

      final controller = ClinicalNoteComposerController(
        database: db,
        note: assessment,
        checkpointDelay: Duration.zero,
      );
      controller.onInit();
      addTearDown(controller.onClose);

      tester.view.physicalSize = const Size(600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ClinicalNoteComposer(
              controller: controller,
              sections: composerSectionsFor(assessment),
            ),
          ),
        ),
      );

      // camelCase keys become readable titles.
      expect(find.text('Chief Complaint'), findsOneWidget);
      expect(find.text('History of Present Illness'), findsOneWidget);
      expect(find.text('Past Medical History'), findsOneWidget);

      // The text is in the fields, not just the model.
      // One field holds the whole note, so the text is in it, not equal
      // to it.
      expect(find.textContaining('Abdominal pain for 1 day'), findsOneWidget);
      expect(find.textContaining('Sudden onset colicky pain.'), findsOneWidget);
    });

    testWidgets('structured objects are not offered as free text', (
      tester,
    ) async {
      // physicalExam is a PhysicalExamData, not a string. It has its own
      // editor and must not appear as a textarea holding a map's toString.
      final assessment = ClinicalEntry(
        id: 'n3',
        encounterId: 'e1',
        patientId: 'p1',
        type: ClinicalEntryType.initialAssessment,
        authorId: 'u1',
        authorName: 'Dr A',
        authorRole: 'doctor',
        createdAt: DateTime(2026, 9, 23, 9),
        initialAssessment: InitialAssessmentData(
          chiefComplaint: 'Pain',
          hpi: 'x',
          pastMedicalHistory: 'y',
          physicalExam: PhysicalExamData(generalAppearance: 'Alert'),
        ),
      );

      final keys = composerSectionsFor(assessment).map((s) => s.key);

      expect(keys, contains('chiefComplaint'));
      expect(
        keys,
        isNot(contains('physicalExam')),
        reason:
            'a structured finding is not free text and has its own '
            'editor',
      );
    });
  });

  group('6. it is laid out for the width it has', () {
    testWidgets('narrow is a single column with no side list', (tester) async {
      await pump(tester, note(), size: const Size(420, 900));
      expect(
        find.byType(VerticalDivider),
        findsNothing,
        reason: '§48: a side list at phone width eats the writing area',
      );
    });

    testWidgets('wide gives full width to note with top section navigation', (tester) async {
      await pump(tester, note(), size: const Size(1200, 900));
      expect(find.byType(VerticalDivider), findsNothing);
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

  group('7. the writing area is the whole panel', () {
    testWidgets(
      'the field reaches the bottom of the list and takes a tap there',
      (tester) async {
        await pump(tester, note());
        final field = find.byKey(const Key('composer-field-note'));
        final list = find.ancestor(of: field, matching: find.byType(ListView));
        final fieldRect = tester.getRect(field);
        final listRect = tester.getRect(list);

        // Not eight lines with panel beneath: the field ends where the list's
        // bottom padding starts.
        expect(fieldRect.bottom, closeTo(listRect.bottom - 40, 1));

        await tester.tapAt(Offset(fieldRect.center.dx, fieldRect.bottom - 20));
        await tester.pump();
        final editable = tester.widget<EditableText>(
          find.descendant(of: field, matching: find.byType(EditableText)),
        );
        expect(editable.focusNode.hasFocus, isTrue);
      },
    );

    testWidgets('focus draws no outline around the field', (tester) async {
      await pump(tester, note());
      final field = find.byKey(const Key('composer-field-note'));
      await tester.tap(field);
      await tester.pump();

      final decorator = tester.widget<InputDecorator>(
        find.descendant(of: field, matching: find.byType(InputDecorator)),
      );
      expect(decorator.decoration.enabledBorder, InputBorder.none);
      expect(decorator.decoration.focusedBorder, InputBorder.none);
    });
  });
}
