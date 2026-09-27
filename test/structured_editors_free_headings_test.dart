import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/clinical_narrative.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/clinical_note_composer_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_note_composer.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/structured_note_body.dart';

ClinicalEntry fullHxEx() => ClinicalEntry(
  id: 'f1',
  encounterId: 'e1',
  patientId: 'p1',
  type: ClinicalEntryType.fullHxEx,
  authorId: 'u1',
  authorName: 'Dr A',
  authorRole: 'Resident',
  createdAt: DateTime(2026, 9, 25, 9),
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

  Future<ClinicalNoteComposerController> pump(
    WidgetTester tester, {
    bool withBody = false,
  }) async {
    tester.view.physicalSize = const Size(1000, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = ClinicalNoteComposerController(
      database: db,
      note: fullHxEx(),
      checkpointDelay: Duration.zero,
    )..onInit();
    addTearDown(c.onClose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ClinicalNoteComposer(
            controller: c,
            sections: composerSectionsFor(fullHxEx()),
            structuredBody: withBody ? structuredNoteBodyFor(c) : null,
          ),
        ),
      ),
    );
    await tester.pump();
    return c;
  }

  /// The structured body sits under the whole document, past what the
  /// list builds for the viewport; scroll until the chip exists.
  Future<void> reveal(WidgetTester tester, String label) async {
    expect(find.byType(FullHxExStructuredBody), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text(label).first,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
  }

  String text(WidgetTester tester) => tester
      .widget<TextField>(find.byKey(const Key('composer-field-note')))
      .controller!
      .text;

  Future<void> type(WidgetTester tester, String doc) async {
    await tester.enterText(find.byKey(const Key('composer-field-note')), doc);
    await tester.pump();
  }

  void generateRos(ClinicalNoteComposerController c) => c.applyStructuredChange(
    sectionKey: 'rosNarrative',
    structured: const {'cardiovascular': 'negative'},
    generate: (_) => 'Cardiovascular: negative.',
  );

  group(
    '1. a generated sentence lands under the heading that carries its title',
    () {
      testWidgets('when the heading is where the template put it', (
        tester,
      ) async {
        final c = await pump(tester);
        generateRos(c);
        await tester.pump();

        expect(
          text(tester),
          contains(
            '## Review of Systems\nCardiovascular: negative.\n\n## Physical Examination',
          ),
        );
        expect(c.sections['rosNarrative']?.origin, NarrativeOrigin.generated);
      });

      testWidgets(
        'when the clinician renamed the heading, it is appended, not guessed',
        (tester) async {
          final c = await pump(tester);
          // A title the catalog cannot read as Review of Systems. "ROS" was
          // used here until d32090b taught the headings their acronyms:
          // since then "## ROS" is the same section, not a renamed one.
          final renamed = text(tester).replaceFirst(
            '## Review of Systems\n',
            '## Systems Enquiry\nMy own ROS.\n',
          );
          await type(tester, renamed);
          expect(c.sections['systems-enquiry']?.narrative, 'My own ROS.');

          generateRos(c);
          await tester.pump();

          final doc = text(tester);
          expect(
            doc,
            contains('## Systems Enquiry\nMy own ROS.'),
            reason: 'their section is untouched',
          );
          expect(
            doc,
            endsWith('## Review of Systems\nCardiovascular: negative.'),
          );
          expect(
            c.sections['rosNarrative']?.narrative,
            'Cardiovascular: negative.',
          );
        },
      );

      testWidgets('when the clinician removed the heading, likewise', (
        tester,
      ) async {
        final c = await pump(tester);
        await type(
          tester,
          text(tester).replaceFirst('## Review of Systems\n', ''),
        );
        expect(text(tester), isNot(contains('Review of Systems')));

        generateRos(c);
        await tester.pump();

        expect(
          text(tester),
          endsWith('## Review of Systems\nCardiovascular: negative.'),
        );
      });

      testWidgets('an empty sentence appends nothing', (tester) async {
        final c = await pump(tester);
        await type(
          tester,
          text(tester).replaceFirst('## Review of Systems\n', ''),
        );
        c.applyStructuredChange(
          sectionKey: 'rosNarrative',
          structured: const {},
          generate: (_) => '',
        );
        await tester.pump();

        expect(text(tester), isNot(contains('Review of Systems')));
      });
    },
  );

  group('2. the chips write through the document', () {
    testWidgets(
      'an HPI chip puts its sentence under History of Present Illness',
      (tester) async {
        final c = await pump(tester, withBody: true);
        await reveal(tester, 'Sudden');
        await tester.tap(find.text('Sudden').first);
        await tester.pump();

        expect(
          c.sections['hpi']?.narrative,
          contains('sudden onset chest pain'),
        );
        expect(
          // The field has scrolled out of the built list; the controller
          // holds the document either way.
          c.note.document,
          contains(
            '## History of Present Illness\nThe patient presented with sudden onset chest pain',
          ),
        );
      },
    );

    testWidgets(
      'and a clinician\'s own HPI is offered the sentence above the page',
      (tester) async {
        final c = await pump(tester, withBody: true);
        final own = text(tester).replaceFirst(
          '## History of Present Illness\n',
          '## History of Present Illness\nWoke at 3am with crushing pain.\n',
        );
        await type(tester, own);

        await reveal(tester, 'Sudden');
        await tester.tap(find.text('Sudden').first);
        await tester.pump();

        expect(c.note.document, contains('Woke at 3am with crushing pain.'));
        expect(c.pendingNarrative['hpi'], contains('sudden onset chest pain'));
        // The offer itself is rendered above the page — covered by the
        // composer widget tests; here the page has scrolled to the chips.
        expect(c.sections['hpi']?.narrative, 'Woke at 3am with crushing pain.');
      },
    );
  });
}
