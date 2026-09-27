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
      'the F2 button opens the SmartList menu, and a tap resolves the choice',
      (tester) async {
        final text = await pumpNote(tester, 'Pain is {mild|severe} at rest.');
        await tester.tap(find.byKey(const Key('smart-tools-next-f2-btn-note')));
        await tester.pump();

        // The same menu as the triggers, headed for what it is.
        expect(find.text('SmartList'), findsOneWidget);
        final menu = find.byType(SmartAutocompleteOverlay);
        expect(
          find.descendant(of: menu, matching: find.text('mild')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: menu, matching: find.text('severe')),
          findsOneWidget,
        );

        await tester.tap(
          find.descendant(of: menu, matching: find.text('mild')),
        );
        await tester.pump();

        expect(text.text, contains('Pain is mild at rest.'));
        expect(find.text('SmartList'), findsNothing);
      },
    );

    testWidgets('the SmartList menu answers to the arrow keys and Enter', (
      tester,
    ) async {
      final text = await pumpNote(tester, 'Pain is {mild|severe} at rest.');
      await tester.tap(find.byKey(const Key('smart-tools-next-f2-btn-note')));
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      expect(text.text, contains('Pain is severe at rest.'));
      // The field kept focus throughout: typing carries straight on.
      final editable = tester.widget<EditableText>(
        find.descendant(
          of: find.byKey(const Key('composer-field-note')),
          matching: find.byType(EditableText),
        ),
      );
      expect(editable.focusNode.hasFocus, isTrue);
    });

    testWidgets('F2 walks forward through the lists, and Shift-F2 back', (
      tester,
    ) async {
      final text = await pumpNote(
        tester,
        'Pain {mild|severe}. Gait {normal|antalgic}. Skin {warm|cool}.',
      );
      final field = find.byKey(const Key('composer-field-note'));
      final menu = find.byType(SmartAutocompleteOverlay);
      // From inside the middle list, so neither way wraps round.
      Future<void> fromGait() async {
        await tester.showKeyboard(field);
        text.selection = TextSelection.collapsed(
          offset: text.text.indexOf('{normal') + 3,
        );
        await tester.pump();
      }

      await fromGait();
      await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      await tester.pump();
      expect(find.descendant(of: menu, matching: find.text('warm')), findsOne);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();

      await fromGait();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(find.descendant(of: menu, matching: find.text('mild')), findsOne);
    });

    testWidgets('a digit picks that option', (tester) async {
      final text = await pumpNote(tester, 'Pain is {mild|severe} at rest.');
      await tester.tap(find.byKey(const Key('smart-tools-next-f2-btn-note')));
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.pump();

      expect(text.text, contains('Pain is severe at rest.'));
    });

    testWidgets('a value none of the rows offer is typed in the menu\'s box', (
      tester,
    ) async {
      final text = await pumpNote(tester, 'Pain is {mild|severe} at rest.');
      await tester.tap(find.byKey(const Key('smart-tools-next-f2-btn-note')));
      await tester.pump();

      // Tapping the box moves focus into it, and the menu stays.
      final box = find.byKey(const Key('smart-menu-custom-input'));
      await tester.tap(box);
      await tester.pump();
      expect(find.text('SmartList'), findsOneWidget);

      await tester.enterText(box, 'moderate');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(text.text, contains('Pain is moderate at rest.'));
      expect(find.text('SmartList'), findsNothing);
      // And the note has the cursor again.
      final editable = tester.widget<EditableText>(
        find.descendant(
          of: find.byKey(const Key('composer-field-note')),
          matching: find.byType(EditableText),
        ),
      );
      expect(editable.focusNode.hasPrimaryFocus, isTrue);
    });

    testWidgets('a multi-choice list ticks with Space and applies with Enter', (
      tester,
    ) async {
      final text = await pumpNote(tester, 'Sites: {;chest|abdomen|limbs}.');
      await tester.tap(find.byKey(const Key('smart-tools-next-f2-btn-note')));
      await tester.pump();

      // Whatever the list ticks by default, tick the second and third too:
      // Space on the highlighted row, then a digit for the other.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
      await tester.pump();
      expect(find.byKey(const Key('smart-menu-header-action')), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      // Joined as prose, in the list's order, the placeholder gone.
      expect(text.text, contains('abdomen'));
      expect(text.text, endsWith('and limbs.'));
      expect(text.text, isNot(contains('{')));
    });
  });
}
