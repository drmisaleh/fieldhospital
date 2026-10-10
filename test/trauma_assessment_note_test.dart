// The trauma assessment (20261231700000): a catalogue note type with a
// structured body found by its code, whose survey and injuries go into the
// note as snapshots the reader and the PDF draw.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_authorship.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/data/models/clinical_note_type.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/mci_intake.dart';
import 'package:icrc_fieldhospital/data/models/primary_survey.dart';
import 'package:icrc_fieldhospital/data/models/smart_tools/note_snapshot.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/smart_tools/clinical_markdown_parser.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/clinical_note_composer_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_note_composer.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/embedded_clinical_note_composer.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/smart_tools/clinical_markdown_view.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/structured_note_body.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/trauma/trauma_assessment_body.dart';
import 'package:markdown/markdown.dart' as md;

final _t0 = DateTime(2026, 10, 10, 14);

final ClinicalAuthor _author = ClinicalAuthor.of(
  UserProfile(
    uid: '6f1c2d3e-0000-4000-8000-000000000001',
    name: 'Dr. Haddad',
    email: 'd@x.org',
    role: 'doctor',
  ),
)!;

ClinicalEntry _traumaDraft() => blankNoteDraft(
  type: ClinicalEntryType.genericNote,
  typeCode: traumaAssessmentCode,
  sections: noteSectionTemplateFor(traumaAssessmentCode)!,
  encounterId: 'e1',
  patientId: 'p1',
  author: _author,
)!;

PrimarySurvey _survey() => PrimarySurvey(
  id: 's1',
  patientId: 'p1',
  encounterId: 'e1',
  surveyedAt: _t0,
  surveyedByName: 'Dr. Haddad',
  haemorrhage: CatastrophicHaemorrhage.tourniquet,
  tourniquetAt: _t0.subtract(const Duration(minutes: 15)),
  airway: SurveyAirway.patent,
);

void main() {
  group('A snapshot', () {
    test('goes into a note as a fence and comes back the same', () {
      const snap = NoteSnapshot(
        NoteSnapshotKind.primarySurvey,
        caption: '10 Oct 14:00 · Dr. Haddad',
        lines: [
          NoteSnapshotLine('<C>', 'Tourniquet', critical: true),
          NoteSnapshotLine('A', 'Patent'),
        ],
      );
      final fence = snap.toFence();
      expect(
        fence,
        startsWith('```primary-survey 10 Oct 14:00 · Dr. Haddad\n'),
      );
      expect(fence, contains('<C>: Tourniquet !!'));
      final pre = parseClinicalMarkdown(
        fence,
      ).whereType<md.Element>().firstWhere((e) => e.tag == 'pre');
      final back = NoteSnapshot.fromCodeBlock(pre)!;
      expect(back.kind, NoteSnapshotKind.primarySurvey);
      expect(back.caption, '10 Oct 14:00 · Dr. Haddad');
      expect(back.lines, snap.lines);
    });

    test('a fence that is not a snapshot stays text', () {
      expect(
        NoteSnapshot.parse(
          language: 'fishbone',
          metadata: 'bmp',
          body: 'Na: 1',
        ),
        isNull,
      );
      expect(
        NoteSnapshot.parse(
          language: 'injuries',
          metadata: null,
          body: 'no lines',
        ),
        isNull,
      );
    });

    test(
      'of a survey marks the critical letters and says the tourniquet time',
      () {
        final snap = NoteSnapshot.ofSurvey(_survey());
        final first = snap.lines.first;
        expect(first.label, '<C>');
        expect(first.value, 'Tourniquet, on since 13:45');
        expect(first.critical, isTrue);
        expect(snap.lines[1].critical, isFalse, reason: 'a patent airway');
      },
    );

    test('of no injuries says none were found', () {
      final snap = NoteSnapshot.ofInjuries(const [], at: _t0);
      expect(snap.lines.single.value, 'None found');
      final some = NoteSnapshot.ofInjuries(const [
        AnatomicalInjury(
          id: 'i1',
          bodyRegion: 'Chest',
          isPosterior: true,
          finding: 'Shrapnel',
        ),
      ], at: _t0);
      expect(some.lines.single.label, 'Chest (back)');
    });
  });

  group('The note type', () {
    test('is seeded with its sections, on the trauma module', () {
      final def = ClinicalNoteTypeDefinition.seeded().firstWhere(
        (t) => t.code == traumaAssessmentCode,
      );
      expect(def.active, isTrue);
      expect(def.clinicalModule, same(ClinicalModule.trauma));
      expect(def.sections.map((s) => s.key), [
        'handover',
        'primarySurvey',
        'adjuncts',
        'ample',
        'secondarySurvey',
        'impression',
        'plan',
      ]);
    });

    test('a draft is a catalogue note with a blank section each', () {
      final draft = _traumaDraft();
      expect(draft.typeCode, traumaAssessmentCode);
      expect(draft.hasCatalogueOnlyType, isTrue);
      expect(draft.isVisitAssessment, isTrue);
      expect(draft.payload.keys, contains('primarySurvey'));
    });

    test('its open draft is found by its code, not by its generic shape', () {
      final generic = blankNoteDraft(
        type: ClinicalEntryType.genericNote,
        encounterId: 'e1',
        patientId: 'p1',
        author: _author,
      )!.copyWith(id: 'g1');
      final trauma = _traumaDraft().copyWith(id: 't1');
      expect(
        openDraftOf(
          [generic, trauma],
          ClinicalEntryType.genericNote,
          'e1',
          typeCode: traumaAssessmentCode,
        )?.id,
        't1',
      );
    });
  });

  group('The structured body', () {
    late MockDatabaseService db;

    setUp(() {
      Get.reset();
      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
    });
    tearDown(Get.reset);

    test('is the trauma body for a trauma assessment', () {
      final c = ClinicalNoteComposerController(
        database: db,
        note: _traumaDraft(),
      );
      expect(structuredNoteBodyFor(c), isA<TraumaAssessmentBody>());
      final generic = ClinicalNoteComposerController(
        database: db,
        note: blankNoteDraft(
          type: ClinicalEntryType.genericNote,
          encounterId: 'e1',
          patientId: 'p1',
          author: _author,
        )!,
      );
      expect(structuredNoteBodyFor(generic), isNull);
    });

    testWidgets('inserts the latest survey under Primary survey, with its id', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await db.addEncounter(
          ClinicalService(
            id: 'e1',
            patientId: 'p1',
            type: ServiceType.er,
            timestamp: _t0,
          ),
        );
        await db.recordPrimarySurvey(_survey());
      });
      final c = ClinicalNoteComposerController(
        database: db,
        note: _traumaDraft(),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: SingleChildScrollView(
              child: TraumaAssessmentBody(controller: c),
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      expect(find.text('Primary survey'), findsOneWidget);
      await tester.tap(find.byKey(const Key('trauma-body-insert-survey')));
      await tester.pump();
      expect(
        c.sections['primarySurvey']?.narrative,
        startsWith('```primary-survey'),
      );
      expect(c.structuredValue('primarySurveyIds'), ['s1']);
      // Inserted twice, the id is kept once.
      await tester.tap(find.byKey(const Key('trauma-body-insert-survey')));
      await tester.pump();
      expect(c.structuredValue('primarySurveyIds'), ['s1']);
      // The composer's checkpoint timer goes with it.
      c.onClose();
    });
  });

  testWidgets('the reader draws a snapshot as a table', (tester) async {
    final fence = NoteSnapshot.ofSurvey(_survey()).toFence();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: SingleChildScrollView(
            child: ClinicalMarkdownView(source: '## Primary survey\n\n$fence'),
          ),
        ),
      ),
    );
    expect(
      find.byKey(const ValueKey('note-snapshot-primary-survey')),
      findsOneWidget,
    );
    expect(
      find.textContaining('Tourniquet, on since', findRichText: true),
      findsOneWidget,
    );
  });
}
