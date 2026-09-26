import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/vital_entry.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/smart_tools/smart_link_resolver.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/clinical_note_composer_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_note_composer.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/smart_tools/smart_list_picker_sheet.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/smart_tools/smart_phrase_autocomplete_overlay.dart';

void main() {
  group('SmartTools Pre-Signature Guard in Controller', () {
    late MockDatabaseService db;

    setUp(() {
      Get.reset();
      db = MockDatabaseService();
    });

    tearDown(() => Get.reset());

    test('blocks signing when unresolved SmartLists exist', () {
      final entry = ClinicalEntry(
        id: 'n1',
        encounterId: 'e1',
        patientId: 'p1',
        type: ClinicalEntryType.genericNote,
        authorId: 'u1',
        authorName: 'Dr A',
        authorRole: 'doctor',
        status: ClinicalNoteStatus.draft,
        createdAt: DateTime(2026, 9, 23),
        genericNote: GenericNoteData(
          title: 'Note',
          content: 'Patient presents with {mild|severe} wound pain.',
        ),
      );

      final controller = ClinicalNoteComposerController(
        database: db,
        note: entry,
        checkpointDelay: Duration.zero,
      );
      controller.onInit();

      expect(controller.canSign, isFalse);
      expect(controller.signingBlockedReason, isNotNull);
      expect(
        controller.signingBlockedReason,
        contains('content section contains 1 unselected template choice'),
      );

      // Clinician completes the choice
      controller.onNarrativeTyped(
        'content',
        'Patient presents with mild wound pain.',
      );
      expect(controller.canSign, isTrue);
      expect(controller.signingBlockedReason, isNull);
    });
  });

  group('ClinicalNoteComposer with SmartTools UI', () {
    late MockDatabaseService db;
    final patient = Patient(
      id: 'pt-1',
      name: 'Tariq Omar',
      dateOfBirth: DateTime(1995, 6, 10),
      nationalId: 'ID-999',
      gender: Gender.male,
      phoneNumbers: const [],
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      allergies: 'Ciprofloxacin',
    );

    final vitals = VitalEntry(
      id: 'v1',
      patientId: 'pt-1',
      encounterId: 'e1',
      timestamp: DateTime.now(),
      bloodPressure: '118/76',
      heartRate: 72,
    );

    final context = SmartLinkContext(
      patient: patient,
      latestVitals: vitals,
      triageCategory: 'Green (Minor)',
    );

    setUp(() {
      Get.reset();
      db = MockDatabaseService();
    });

    tearDown(() => Get.reset());

    testWidgets(
      'renders SmartTools action bar with unresolved placeholder badge',
      (tester) async {
        final entry = ClinicalEntry(
          id: 'n2',
          encounterId: 'e1',
          patientId: 'pt-1',
          type: ClinicalEntryType.genericNote,
          authorId: 'u1',
          authorName: 'Dr A',
          authorRole: 'doctor',
          status: ClinicalNoteStatus.draft,
          createdAt: DateTime.now(),
          genericNote: GenericNoteData(
            title: 'Consult',
            content: 'Abdomen {soft|tender}. Extremities {warm|cool}.',
          ),
        );

        final controller = ClinicalNoteComposerController(
          database: db,
          note: entry,
          checkpointDelay: Duration.zero,
        );
        controller.onInit();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ClinicalNoteComposer(
                controller: controller,
                sections: composerSectionsFor(entry),
                smartLinkContext: context,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // The bar belongs to the region being written: it appears with focus.
        await tester.tap(find.byKey(const Key('composer-field-note')));
        await tester.pump();

        expect(
          find.byKey(const Key('smart-tools-next-f2-btn-note')),
          findsOneWidget,
        );
        // Badge displays "2" for the two placeholders
        expect(find.text('2'), findsOneWidget);
      },
    );

    // A draft with [content], opened for writing, with the cursor at its end.
    Future<TextEditingController> pumpNote(
      WidgetTester tester,
      String content, {
      Size size = const Size(800, 600),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final entry = ClinicalEntry(
        id: 'n3',
        encounterId: 'e1',
        patientId: 'pt-1',
        type: ClinicalEntryType.genericNote,
        authorId: 'u1',
        authorName: 'Dr A',
        authorRole: 'doctor',
        status: ClinicalNoteStatus.draft,
        createdAt: DateTime.now(),
        genericNote: GenericNoteData(title: 'Consult', content: content),
      );
      final controller = ClinicalNoteComposerController(
        database: db,
        note: entry,
        checkpointDelay: Duration.zero,
      );
      controller.onInit();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ClinicalNoteComposer(
              controller: controller,
              sections: composerSectionsFor(entry),
              smartLinkContext: context,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('composer-field-note')));
      await tester.pump();
      return tester
          .widget<TextField>(find.byKey(const Key('composer-field-note')))
          .controller!;
    }

    // Types [suffix] after what is there. The menu is placed in the same
    // frame that lays the new text out, so one frame is enough.
    Future<void> typeAtEnd(WidgetTester tester, String suffix) async {
      final field = find.byKey(const Key('composer-field-note'));
      final text = tester.widget<TextField>(field).controller!;
      await tester.enterText(field, '${text.text}$suffix');
      await tester.pump();
    }

    testWidgets(
      'typing @ opens the SmartLinks menu, and Enter puts the value in',
      (tester) async {
        final text = await pumpNote(tester, 'Seen today.');
        await typeAtEnd(tester, '\n@na');

        // The menu is the token one, narrowed to what was typed.
        expect(find.text('SmartLinks'), findsOneWidget);
        expect(find.text('@NAME@'), findsOneWidget);
        expect(find.text('@AGE@'), findsNothing);

        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();

        // The trigger is gone and the patient's name stands where it was.
        expect(text.text, endsWith('\nTariq Omar'));
        expect(text.text, isNot(contains('@na')));
        expect(find.text('SmartLinks'), findsNothing);
      },
    );

    // Where the caret is on screen.
    Rect caretRect(WidgetTester tester) {
      final state = tester.state<EditableTextState>(
        find.descendant(
          of: find.byKey(const Key('composer-field-note')),
          matching: find.byType(EditableText),
        ),
      );
      final editable = state.renderEditable;
      final local = editable.getLocalRectForCaret(
        TextPosition(offset: state.textEditingValue.selection.baseOffset),
      );
      return Rect.fromPoints(
        editable.localToGlobal(local.topLeft),
        editable.localToGlobal(local.bottomRight),
      );
    }

    testWidgets('the menu opens directly under the line being typed', (
      tester,
    ) async {
      // Tall enough that there is room beneath the fifth line.
      await pumpNote(tester, 'One.', size: const Size(800, 1200));
      await typeAtEnd(tester, '\nTwo.\nThree.\nFour.\n.so');

      final menu = tester.getRect(find.byType(SmartAutocompleteOverlay));
      final caret = caretRect(tester);
      expect(menu.top, closeTo(caret.bottom + 4, 1));
      expect(menu.left, greaterThanOrEqualTo(16));
    });

    testWidgets('with no room beneath, the menu opens directly over the line', (
      tester,
    ) async {
      // A short window: the fifth line is near the bottom.
      await pumpNote(tester, 'One.', size: const Size(800, 600));
      await typeAtEnd(tester, '\nTwo.\nThree.\nFour.\n.so');

      final menu = tester.getRect(find.byType(SmartAutocompleteOverlay));
      final caret = caretRect(tester);
      expect(menu.bottom, closeTo(caret.top - 6, 1));
      // On screen, not above it.
      expect(menu.top, greaterThan(0));
    });

    testWidgets('typing ## offers section headings, and Enter opens one', (
      tester,
    ) async {
      final text = await pumpNote(tester, 'Seen today.');
      await typeAtEnd(tester, '\n## ass');

      expect(find.text('Sections'), findsOneWidget);
      final menu = find.byType(SmartAutocompleteOverlay);
      // The title is a rich text with the typed part marked.
      expect(
        find.descendant(
          of: menu,
          matching: find.byWidgetPredicate(
            (w) => w is RichText && w.text.toPlainText() == 'Assessment',
          ),
        ),
        findsOneWidget,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      // The heading is its own block, and the cursor is on the line
      // beneath it, ready to write the section.
      expect(text.text, endsWith('Seen today.\n\n## Assessment\n\n'));
      expect(text.selection.baseOffset, text.text.length - 1);
      expect(find.text('Sections'), findsNothing);
    });

    testWidgets('a heading the note already has is not offered again', (
      tester,
    ) async {
      final text = await pumpNote(tester, 'Seen today.');
      // The note has a "Note" section already.
      expect(text.text, contains('## Note'));
      await typeAtEnd(tester, '\n## not');

      expect(find.text('Sections'), findsNothing);
    });

    testWidgets('the menu\'s own tooltip can open without a layout assertion', (
      tester,
    ) async {
      // A Tooltip places itself during layout and refuses a follower layer
      // between itself and the overlay; the menu must not be anchored by one.
      await pumpNote(tester, 'Seen today.');
      await typeAtEnd(tester, ' @na');

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      await gesture.moveTo(tester.getCenter(find.byTooltip('Dismiss (ESC)')));
      await tester.pump(const Duration(seconds: 1));

      expect(tester.takeException(), isNull);
      expect(find.text('Dismiss (ESC)'), findsOneWidget);
    });

    testWidgets('a mouse click on a row inserts instead of closing the menu', (
      tester,
    ) async {
      final text = await pumpNote(tester, 'Seen today.');
      await typeAtEnd(tester, ' @na');

      await tester.tap(find.text('@NAME@'), kind: PointerDeviceKind.mouse);
      await tester.pump();

      expect(text.text, endsWith('Seen today. Tariq Omar'));
      expect(find.text('SmartLinks'), findsNothing);
    });

    testWidgets(
      'tapping Next F2 button opens SmartListPickerSheet and replaces selection',
      (tester) async {
        final entry = ClinicalEntry(
          id: 'n3',
          encounterId: 'e1',
          patientId: 'pt-1',
          type: ClinicalEntryType.genericNote,
          authorId: 'u1',
          authorName: 'Dr A',
          authorRole: 'doctor',
          status: ClinicalNoteStatus.draft,
          createdAt: DateTime.now(),
          genericNote: GenericNoteData(
            title: 'Note',
            content: 'Pain is {mild|severe} at rest.',
          ),
        );

        final controller = ClinicalNoteComposerController(
          database: db,
          note: entry,
          checkpointDelay: Duration.zero,
        );
        controller.onInit();

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ClinicalNoteComposer(
                controller: controller,
                sections: composerSectionsFor(entry),
                smartLinkContext: context,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('composer-field-note')));
        await tester.pump();

        // Tap Next { } (F2)
        await tester.tap(find.byKey(const Key('smart-tools-next-f2-btn-note')));
        await tester.pumpAndSettle();

        // SmartListPickerSheet appears with options "mild" and "severe"
        expect(find.byType(SmartListPickerSheet), findsOneWidget);
        expect(find.text('mild'), findsOneWidget);
        expect(find.text('severe'), findsOneWidget);

        // Select "mild"
        await tester.tap(find.text('mild'));
        await tester.pumpAndSettle();

        // Text field has updated
        expect(find.textContaining('Pain is mild at rest.'), findsOneWidget);
        // No more unresolved placeholders
        expect(controller.canSign, isTrue);
      },
    );
  });
}
