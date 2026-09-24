import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/clinical_narrative.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/clinical_note_composer_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_note_composer.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/structured_note_body.dart';

ClinicalEntry assessment({
  String id = 'a1',
  ClinicalNoteStatus status = ClinicalNoteStatus.draft,
  String? parentNoteId,
}) => ClinicalEntry(
  id: id,
  encounterId: 'e1',
  patientId: 'p1',
  type: ClinicalEntryType.initialAssessment,
  authorId: 'u1',
  authorName: 'Dr A',
  authorRole: 'Resident',
  status: status,
  signedBy: status == ClinicalNoteStatus.signed ? 'Dr A' : null,
  signedAt: status == ClinicalNoteStatus.signed ? DateTime(2026, 9, 23) : null,
  parentNoteId: parentNoteId,
  createdAt: DateTime(2026, 9, 23, 9),
  initialAssessment: InitialAssessmentData(
    chiefComplaint: 'Pain',
    hpi: '',
    pastMedicalHistory: '',
    physicalExam: PhysicalExamData(generalAppearance: 'Alert'),
  ),
);

ClinicalEntry fullHxEx() => ClinicalEntry(
  id: 'f1',
  encounterId: 'e1',
  patientId: 'p1',
  type: ClinicalEntryType.fullHxEx,
  authorId: 'u1',
  authorName: 'Dr A',
  authorRole: 'Resident',
  createdAt: DateTime(2026, 9, 23, 9),
  fullHxEx: FullHxExData(
    chiefComplaint: 'Chest pain',
    hpi: '',
    pastMedicalHistory: '',
    physicalExam: PhysicalExamData(generalAppearance: ''),
  ),
);

void main() {
  late MockDatabaseService db;

  setUp(() {
    Get.reset();
    db = MockDatabaseService();
  });

  tearDown(Get.reset);

  ClinicalNoteComposerController controller(ClinicalEntry n) {
    final c = ClinicalNoteComposerController(
      database: db,
      note: n,
      checkpointDelay: Duration.zero,
    );
    c.onInit();
    addTearDown(c.onClose);
    return c;
  }

  Future<ClinicalEntry> stored(String id) async {
    final all = await db.getClinicalEntriesStream('e1').first;
    return all.firstWhere((e) => e.id == id);
  }

  group('1. a structured editor writes through the controller', () {
    test('the field is written and survives a checkpoint', () async {
      await db.addClinicalEntry(assessment());
      final c = controller(assessment());

      c.setStructured('physicalExam', {
        'generalAppearance': 'Drowsy',
        'systemExam': {'Cardiovascular': 'S1 S2, no murmur'},
      });
      expect(c.status.value, ComposerStatus.unsaved);

      await c.checkpointNow();
      expect(c.status.value, ComposerStatus.saved);

      final saved = (await stored('a1')).initialAssessment!;
      expect(saved.physicalExam.generalAppearance, 'Drowsy');
      expect(
        saved.physicalExam.systemExam['Cardiovascular'],
        'S1 S2, no murmur',
      );
      // The narrative beside it is untouched.
      expect(saved.chiefComplaint, 'Pain');
    });

    test('a signed note refuses it', () {
      final c = controller(assessment(status: ClinicalNoteStatus.signed));

      c.setStructured('physicalExam', {'generalAppearance': 'Drowsy'});

      expect(c.status.value, ComposerStatus.idle);
      final exam = c.structuredValue('physicalExam') as Map;
      expect(exam['generalAppearance'], 'Alert');
    });

    test('an addendum keeps its parent through a checkpoint', () async {
      // The payload is rebuilt on every save from identity and payload
      // alone; the lineage has to be carried across by hand, and was not.
      final child = assessment(id: 'a2', parentNoteId: 'a1');
      await db.addClinicalEntry(child);
      final c = controller(child);

      c.setStructured('physicalExam', {'generalAppearance': 'Drowsy'});
      await c.checkpointNow();

      expect((await stored('a2')).parentNoteId, 'a1');
    });
  });

  group('2. sections follow the note type, not the stored payload', () {
    test('a Full Hx & Ex with no ROS recorded still gets the section', () {
      // A stored payload drops its null fields. An assessment written before
      // a review of systems was recorded must still open with somewhere to
      // write one.
      final keys = composerSectionsFor(fullHxEx()).map((s) => s.key).toList();

      expect(keys, contains('rosNarrative'));
      expect(keys, contains('physicalExamNarrative'));
      expect(keys, isNot(contains('rosStructuredData')));
      expect(keys, isNot(contains('linkedDiagnosisIds')));
      expect(keys.toSet().length, keys.length, reason: 'no section twice');
    });

    test('a consultation does not offer its status as prose', () {
      final consult = ClinicalEntry(
        id: 'c1',
        encounterId: 'e1',
        patientId: 'p1',
        type: ClinicalEntryType.consultation,
        authorId: 'u1',
        authorName: 'Dr A',
        authorRole: 'Resident',
        createdAt: DateTime(2026, 9, 23, 9),
        consultation: ConsultationData(
          specialty: 'Surgery',
          consultantName: 'Dr B',
          reasonForConsultation: 'Query appendicitis',
          status: ConsultationStatus.requested,
        ),
      );

      final keys = composerSectionsFor(consult).map((s) => s.key);

      expect(keys, contains('specialty'));
      expect(keys, isNot(contains('status')));
    });
  });

  group('3. the initial assessment exam body', () {
    testWidgets('a finding typed by system is written to the exam', (
      tester,
    ) async {
      final c = controller(assessment());
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: InitialAssessmentExamBody(controller: c),
            ),
          ),
        ),
      );

      await tester.enterText(
        find.widgetWithText(TextField, 'Cardiovascular'),
        'Normal S1 S2',
      );

      final exam = c.structuredValue('physicalExam') as Map;
      expect(exam['systemExam']['Cardiovascular'], 'Normal S1 S2');
      expect(exam['generalAppearance'], 'Alert');
      expect(c.status.value, ComposerStatus.unsaved);
    });
  });

  group('4. the Full Hx & Ex body', () {
    Future<ClinicalNoteComposerController> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1000, 3000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final c = controller(fullHxEx());
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: FullHxExStructuredBody(controller: c),
            ),
          ),
        ),
      );
      await tester.pump();
      return c;
    }

    testWidgets('opening it does not count as editing', (tester) async {
      // The ROS and exam widgets report their state on mount. That is the
      // note as stored, not a change, and must not mark it unsaved.
      final c = await pump(tester);

      expect(c.status.value, ComposerStatus.idle);
    });

    testWidgets('an HPI chip writes the findings and the sentence', (
      tester,
    ) async {
      final c = await pump(tester);

      await tester.tap(find.text('Sudden').first);
      await tester.pump();

      final hpi = c.structuredValue('hpiStructuredData') as Map;
      expect(hpi['onset'], 'sudden');
      final section = c.sections['hpi']!;
      expect(section.narrative, contains('sudden onset chest pain'));
      expect(section.origin, NarrativeOrigin.generated);
      expect(c.status.value, ComposerStatus.unsaved);
    });

    testWidgets(
      'a clinician\'s own HPI is offered the sentence, not replaced',
      (tester) async {
        final c = await pump(tester);
        c.onNarrativeTyped('hpi', 'Woke at 3am with crushing pain.');

        await tester.tap(find.text('Sudden').first);
        await tester.pump();

        expect(c.sections['hpi']!.narrative, 'Woke at 3am with crushing pain.');
        expect(c.pendingNarrative['hpi'], contains('sudden onset chest pain'));
      },
    );
  });
}
