import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/clinical_note_composer_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_note_composer.dart';

ClinicalEntry progress() => ClinicalEntry(
  id: 'n1',
  encounterId: 'e1',
  patientId: 'p1',
  type: ClinicalEntryType.clinicalProgress,
  authorId: 'u1',
  authorName: 'Dr A',
  authorRole: 'Resident',
  createdAt: DateTime(2026, 9, 25, 9),
  clinicalProgress: ClinicalProgressNoteData(
    subjective: 'Slept well.',
    objective: '',
    assessment: '',
    plan: '',
  ),
);

void main() {
  late MockDatabaseService db;

  setUp(() {
    Get.reset();
    db = MockDatabaseService();
  });
  tearDown(Get.reset);

  Future<ClinicalNoteComposerController> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(700, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = ClinicalNoteComposerController(
      database: db,
      note: progress(),
      checkpointDelay: Duration.zero,
    )..onInit();
    addTearDown(c.onClose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ClinicalNoteComposer(
            controller: c,
            sections: composerSectionsFor(progress()),
          ),
        ),
      ),
    );
    await tester.pump();
    return c;
  }

  TextField field(WidgetTester tester, String key) =>
      tester.widget<TextField>(find.byKey(Key('composer-field-$key')));

  group('1. the sections read as one page', () {
    testWidgets('no region is boxed', (tester) async {
      await pump(tester);
      for (final key in ['subjective', 'objective', 'assessment', 'plan']) {
        final f = field(tester, key);
        expect(
          f.decoration?.border,
          isNot(isA<OutlineInputBorder>()),
          reason: '$key is a region of a page, not a form field',
        );
        expect(f.maxLines, isNull, reason: '$key grows with its text');
      }
    });

    testWidgets('every heading is a fixed line, once', (tester) async {
      await pump(tester);
      for (final title in ['Subjective', 'Objective', 'Assessment', 'Plan']) {
        expect(find.text(title), findsOneWidget);
        expect(
          find.widgetWithText(TextField, title),
          findsNothing,
          reason: 'a heading is never inside a field where it could be retyped',
        );
      }
    });

    testWidgets('the smart-tools bar belongs to the region being written', (
      tester,
    ) async {
      await pump(tester);
      expect(
        find.byKey(const Key('smart-tools-format-bold-subjective')),
        findsNothing,
      );

      await tester.tap(find.byKey(const Key('composer-field-subjective')));
      await tester.pump();

      expect(
        find.byKey(const Key('smart-tools-format-bold-subjective')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('smart-tools-format-bold-plan')),
        findsNothing,
      );
    });
  });

  group('2. the cursor crosses regions with the arrow keys', () {
    testWidgets('down at the end of a region lands at the start of the next', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.byKey(const Key('composer-field-subjective')));
      await tester.pump();
      final first = field(tester, 'subjective');
      first.controller!.selection = TextSelection.collapsed(
        offset: first.controller!.text.length,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();

      final second = field(tester, 'objective');
      expect(second.focusNode!.hasFocus, isTrue);
      expect(second.controller!.selection.baseOffset, 0);
      expect(first.focusNode!.hasFocus, isFalse);
    });

    testWidgets(
      'up at the start of a region lands at the end of the previous',
      (tester) async {
        await pump(tester);
        await tester.tap(find.byKey(const Key('composer-field-objective')));
        await tester.pump();
        field(tester, 'objective').controller!.selection =
            const TextSelection.collapsed(offset: 0);

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();

        final first = field(tester, 'subjective');
        expect(first.focusNode!.hasFocus, isTrue);
        expect(first.controller!.selection.baseOffset, 'Slept well.'.length);
      },
    );

    testWidgets('mid-text, the arrows stay inside the region', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const Key('composer-field-subjective')));
      await tester.pump();
      final first = field(tester, 'subjective');
      first.controller!.selection = const TextSelection.collapsed(offset: 3);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();

      expect(first.focusNode!.hasFocus, isTrue);
      expect(field(tester, 'objective').focusNode!.hasFocus, isFalse);
    });

    testWidgets('the last region has nowhere further to go', (tester) async {
      await pump(tester);
      await tester.tap(
        find.byKey(const Key('composer-field-patientCondition')),
      );
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();

      expect(field(tester, 'patientCondition').focusNode!.hasFocus, isTrue);
    });
  });
}
