import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_authorship.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/clinical_note_type.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/encounter_draft_workspace.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_note_composer.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/notes/draft_note_type_picker.dart';

final testAuthor = ClinicalAuthor.of(
  UserProfile(
    uid: '11111111-1111-1111-1111-111111111111',
    name: 'Dr Test',
    email: 'test@example.org',
    role: 'doctor',
  ),
)!;

void main() {
  setUp(() {
    Get.reset();
  });

  group('EncounterDraftWorkspace.switchNoteType', () {
    test('switches empty progress note draft to nursing note', () async {
      final db = MockDatabaseService();
      final ws = EncounterDraftWorkspace(
        encounterId: 'e1',
        db: db,
        checkpointDelay: Duration.zero,
      );
      addTearDown(ws.onClose);

      final initialDraft = blankNoteDraft(
        type: ClinicalEntryType.clinicalProgress,
        encounterId: 'e1',
        patientId: 'p1',
        author: testAuthor,
      )!;

      await ws.open(initialDraft);
      expect(ws.hasDraft, isTrue);
      expect(ws.note!.type, ClinicalEntryType.clinicalProgress);
      expect(ws.note!.typeCode, 'clinicalProgress');

      final catalogue = ClinicalNoteTypeDefinition.seeded();
      final nurseType = catalogue.firstWhere((t) => t.code == 'nurseProgress');

      await ws.switchNoteType(nurseType, author: testAuthor);

      expect(ws.note!.type, ClinicalEntryType.nurseProgress);
      expect(ws.note!.typeCode, 'nurseProgress');
      expect(ws.composer.value, isNotNull);
    });

    test('preserves written document text when switching type', () async {
      final db = MockDatabaseService();
      final ws = EncounterDraftWorkspace(
        encounterId: 'e1',
        db: db,
        checkpointDelay: Duration.zero,
      );
      addTearDown(ws.onClose);

      final initialDraft = blankNoteDraft(
        type: ClinicalEntryType.clinicalProgress,
        encounterId: 'e1',
        patientId: 'p1',
        author: testAuthor,
      )!.copyWith(
        id: 'draft-1',
        document: 'Patient is stable after morning rounds.',
      );

      await ws.open(initialDraft);

      final catalogue = ClinicalNoteTypeDefinition.seeded();
      final consultType = catalogue.firstWhere((t) => t.code == 'consultation');

      await ws.switchNoteType(consultType, author: testAuthor);

      expect(ws.note!.id, 'draft-1');
      expect(ws.note!.type, ClinicalEntryType.consultation);
      expect(ws.note!.document, contains('Patient is stable after morning rounds.'));
    });
  });

  group('DraftNoteTypePicker widget', () {
    testWidgets('renders current note type and opens dropdown options', (tester) async {
      final db = MockDatabaseService();
      final ws = EncounterDraftWorkspace(
        encounterId: 'e1',
        db: db,
        checkpointDelay: Duration.zero,
      );
      addTearDown(ws.onClose);

      final initialDraft = blankNoteDraft(
        type: ClinicalEntryType.clinicalProgress,
        encounterId: 'e1',
        patientId: 'p1',
        author: testAuthor,
      )!;

      await ws.open(initialDraft);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DraftNoteTypePicker(
              note: ws.note!,
              workspace: ws,
              isDark: false,
              author: testAuthor,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Progress Note'), findsOneWidget);

      // Tap to open popup menu
      await tester.tap(find.text('Progress Note'));
      await tester.pumpAndSettle();

      // Check header and options in popup menu
      expect(find.text('CHANGE NOTE TYPE'), findsOneWidget);
      expect(find.text('Nursing Note'), findsOneWidget);
      expect(find.text('Consultation'), findsOneWidget);
      expect(find.text('Initial Assessment'), findsOneWidget);
      expect(find.text('Interval clinical progress'), findsOneWidget);

      // Tap Nursing Note
      await tester.tap(find.text('Nursing Note'));
      await tester.pumpAndSettle();

      expect(ws.note!.type, ClinicalEntryType.nurseProgress);
    });
  });
}
