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

    testWidgets(
      'typing @ opens the SmartLinks menu, and Enter puts the value in',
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
            title: 'Consult',
            content: 'Seen today.',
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

        final field = find.byKey(const Key('composer-field-note'));
        await tester.tap(field);
        await tester.pump();
        final text = tester.widget<TextField>(field).controller!;
        await tester.enterText(field, '${text.text}\n@na');
        await tester.pump();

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
