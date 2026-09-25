import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/clinical_note_type.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/clinical_note_composer_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_note_composer.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/smart_tools/note_document.dart';

const specs = [
  NoteSectionSpec('subjective', 'Subjective'),
  NoteSectionSpec('objective', 'Objective'),
  NoteSectionSpec('plan', 'Plan'),
];

ClinicalEntry progress({String? document, String subjective = 'Slept well.'}) =>
    ClinicalEntry(
      id: 'n1',
      encounterId: 'e1',
      patientId: 'p1',
      type: ClinicalEntryType.clinicalProgress,
      authorId: 'u1',
      authorName: 'Dr A',
      authorRole: 'Resident',
      createdAt: DateTime(2026, 9, 25, 9),
      document: document,
      clinicalProgress: ClinicalProgressNoteData(
        subjective: subjective,
        objective: '',
        assessment: '',
        plan: '',
      ),
    );

const withWoundCare =
    '## Subjective\nSlept well.\n\n## Objective\n\n\n## Assessment\n\n\n'
    '## Plan\nMobilise.\n\n### Wound care\nDaily dressing.\n\n## Patient Condition\n';

void main() {
  group('1. the document is stored with the note', () {
    test('inside the payload, and not as a field', () {
      final map = progress(document: withWoundCare).toMap();
      final payloadObject = map['clinicalProgress'] as Map;
      expect(payloadObject['document'], withWoundCare);
      expect(payloadObject['subjective'], 'Slept well.');

      final restored = ClinicalEntry.fromMap(map);
      expect(restored.document, withWoundCare);
      expect(restored.clinicalProgress?.subjective, 'Slept well.');
      expect(
        restored.payload.containsKey('document'),
        isFalse,
        reason: 'the fields are the fields; the document is the text',
      );
      expect(progress().document, isNull, reason: 'a note written before');
    });

    test('through the row shape, and on a catalogue-only type', () {
      final restored = ClinicalEntry.fromMap({
        'id': 't1',
        'encounterId': 'e1',
        'patientId': 'p1',
        'type': 'transferNote',
        'authorId': 'u1',
        'authorName': 'Dr A',
        'authorRole': 'doctor',
        'createdAt': '2026-09-25T09:00:00Z',
        'transferNote': {
          'reasonForTransfer': 'CT.',
          'document': '## Reason for Transfer\nCT.',
        },
      });
      expect(restored.document, '## Reason for Transfer\nCT.');
      expect(restored.payload, {'reasonForTransfer': 'CT.'});
      expect(restored.toMap()['transferNote'], {
        'reasonForTransfer': 'CT.',
        'document': '## Reason for Transfer\nCT.',
      });
    });

    test('a rebuild from the fields keeps it', () {
      final base = progress(document: withWoundCare);
      final rebuilt = ClinicalEntry.fromTypedPayload(
        type: base.type,
        payload: {...base.payload, 'document': base.document},
        identity: base,
        version: 2,
        occurredAt: base.createdAt,
      );
      expect(rebuilt.document, withWoundCare);
    });
  });

  group('2. sections come from the headings', () {
    test('template titles fill their fields; other headings get a slug', () {
      final sections = NoteDocument.sectionsByHeading(withWoundCare, specs);
      expect(sections['subjective'], 'Slept well.');
      expect(sections['plan'], 'Mobilise.');
      expect(sections['wound-care'], 'Daily dressing.');
      expect(
        sections['assessment'],
        '',
        reason: 'not in this template: a slug',
      );
      expect(sections['patient-condition'], '');
    });

    test(
      'a repeated title is numbered; text above the first heading is the preamble',
      () {
        final sections = NoteDocument.sectionsByHeading(
          'Seen at 08:00.\n## Plan\nA\n## Plan\nB\n## Notes\nC',
          specs,
        );
        expect(sections[NoteDocument.preambleKey], 'Seen at 08:00.');
        expect(sections['plan'], 'A');
        expect(sections['plan-2'], 'B');
        expect(sections['notes'], 'C');
        expect(NoteDocument.sectionsByHeading('just prose', specs), {
          NoteDocument.preambleKey: 'just prose',
        });
        expect(NoteDocument.sectionsByHeading('', specs), isEmpty);
      },
    );

    test('a key reads back as a title', () {
      expect(NoteDocument.titleForKey('plan', specs), 'Plan');
      expect(NoteDocument.titleForKey('wound-care', specs), 'Wound Care');
    });
  });

  group('3. the composer keeps the document as the truth', () {
    late MockDatabaseService db;
    setUp(() {
      Get.reset();
      db = MockDatabaseService();
    });
    tearDown(Get.reset);

    Future<ClinicalNoteComposerController> pump(
      WidgetTester tester,
      ClinicalEntry note,
    ) async {
      tester.view.physicalSize = const Size(700, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final c = ClinicalNoteComposerController(
        database: db,
        note: note,
        checkpointDelay: Duration.zero,
      )..onInit();
      addTearDown(c.onClose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ClinicalNoteComposer(
              controller: c,
              sections: composerSectionsFor(note),
            ),
          ),
        ),
      );
      await tester.pump();
      return c;
    }

    TextField field(WidgetTester tester) =>
        tester.widget<TextField>(find.byKey(const Key('composer-field-note')));

    testWidgets('a stored document opens verbatim, extra heading and all', (
      tester,
    ) async {
      final c = await pump(tester, progress(document: withWoundCare));
      expect(field(tester).controller!.text, withWoundCare);
      expect(
        c.sections['wound-care']?.narrative,
        isNull,
        reason: 'nothing typed yet, so nothing claimed',
      );
    });

    testWidgets('a note without one is composed from its fields', (
      tester,
    ) async {
      await pump(tester, progress());
      expect(
        field(tester).controller!.text,
        startsWith('## Subjective\nSlept well.\n\n## Objective\n'),
      );
    });

    testWidgets(
      'typing under an invented heading writes a slug-keyed section',
      (tester) async {
        final c = await pump(tester, progress(document: withWoundCare));
        final at = withWoundCare.indexOf('Daily dressing.');
        final edited = withWoundCare.replaceRange(
          at,
          at + 'Daily dressing.'.length,
          'Dressing twice daily.',
        );
        await tester.enterText(
          find.byKey(const Key('composer-field-note')),
          edited,
        );
        await tester.pump();

        expect(c.sections['wound-care']?.narrative, 'Dressing twice daily.');
        expect(c.note.document, edited);
      },
    );

    testWidgets(
      'a checkpoint stores the document, and it survives the typed fields',
      (tester) async {
        // Real async for the mock's delays: the widget test's clock is fake.
        await tester.runAsync(() => db.addClinicalEntry(progress()));
        final c = await pump(tester, progress());
        final before = field(tester).controller!.text;
        final at = before.indexOf('## Plan\n') + '## Plan\n'.length;
        final edited =
            '${before.substring(0, at)}Mobilise.\n\n### Wound care\nDaily dressing.${before.substring(at)}';
        await tester.enterText(
          find.byKey(const Key('composer-field-note')),
          edited,
        );
        await tester.pump();
        await tester.runAsync(c.checkpointNow);

        final stored = await tester.runAsync(
          () async => (await db.getClinicalEntriesStream('e1').first)
              .firstWhere((e) => e.id == 'n1'),
        );
        if (stored == null) fail('the note was not stored');
        expect(stored.document, edited);
        expect(
          stored.clinicalProgress?.plan,
          'Mobilise.',
          reason: 'a region ends where the next heading begins',
        );
        expect(
          stored.payload.containsKey('wound-care'),
          isFalse,
          reason: 'a built-in shape has no field for an invented heading',
        );
        expect(
          stored.narrativeProvenance.containsKey('wound-care'),
          isTrue,
          reason: 'but its provenance is kept',
        );

        // Reopened, the document — not the fields — is what the page shows.
        await pump(tester, stored);
        expect(field(tester).controller!.text, edited);
      },
    );

    testWidgets(
      'a field with text but no heading in the stored document is appended',
      (tester) async {
        final note = progress(
          document: '## Objective\nAfebrile.',
          subjective: 'Written under an old template.',
        );
        await pump(tester, note);
        final text = field(tester).controller!.text;
        expect(text, startsWith('## Objective\nAfebrile.'));
        expect(
          text,
          contains('\n## Subjective\nWritten under an old template.'),
        );
      },
    );
  });
}
