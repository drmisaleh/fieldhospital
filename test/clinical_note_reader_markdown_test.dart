// The pane notes are actually read in.
//
// The composer renders markdown when a note is no longer editable, but that is
// the sheet you open to review or sign. The notes tab draws its body through
// buildClinicalEntryCardBodyContent, which hand-draws each note type — and it
// was still drawing narratives as plain text, so a table typed as pipes stayed
// pipes exactly where somebody reads the note to act on it.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/timeline/encounter_clinical_entry_card.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/smart_tools/clinical_markdown_view.dart';

final _patient = Patient(
  id: 'p1',
  name: 'Test Patient',
  dateOfBirth: DateTime(1990, 1, 1),
  nationalId: '',
  gender: Gender.male,
  phoneNumbers: const [],
  createdAt: DateTime(2026, 9, 24),
  updatedAt: DateTime(2026, 9, 24),
);

ClinicalEntry genericNote(String content) => ClinicalEntry(
  id: 'n1',
  encounterId: 'e1',
  patientId: 'p1',
  type: ClinicalEntryType.genericNote,
  authorId: 'u1',
  authorName: 'Dr A',
  authorRole: 'doctor',
  status: ClinicalNoteStatus.signed,
  createdAt: DateTime(2026, 9, 24, 9),
  genericNote: GenericNoteData(title: 'Note', content: content),
);

Future<void> pumpBody(WidgetTester tester, ClinicalEntry entry) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Builder(
            builder: (context) => buildClinicalEntryCardBodyContent(
              context,
              _patient,
              entry,
              false,
            ),
          ),
        ),
      ),
    ),
  );
}

List<String> renderedText(WidgetTester tester) => tester
    .widgetList<Text>(find.byType(Text))
    .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '')
    .where((s) => s.isNotEmpty)
    .toList();

void main() {
  testWidgets('a note body renders its markdown, not its source', (
    tester,
  ) async {
    await pumpBody(
      tester,
      genericNote('## Ward round\n\n**Day 3** post-op, _afebrile_.'),
    );

    expect(find.byType(ClinicalMarkdownView), findsOneWidget);
    final texts = renderedText(tester).join(' | ');
    expect(texts, contains('Ward round'));
    expect(texts, isNot(contains('##')));
    expect(texts, isNot(contains('**')));
  });

  testWidgets('a table in a note reads as a grid here too', (tester) async {
    await pumpBody(
      tester,
      genericNote('| Time | HR |\n|---|---|\n| 08:00 | 88 |'),
    );

    expect(find.byType(Table), findsOneWidget);
    expect(renderedText(tester), containsAll(['Time', 'HR', '08:00', '88']));
  });

  testWidgets('an empty note body draws nothing rather than a blank box', (
    tester,
  ) async {
    await pumpBody(tester, genericNote('   '));
    expect(find.byType(ClinicalMarkdownView), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'clinicalProgress note renders dynamic and custom headings from document',
    (tester) async {
      final entry = ClinicalEntry(
        id: 'cp1',
        encounterId: 'e1',
        patientId: 'p1',
        type: ClinicalEntryType.clinicalProgress,
        authorId: 'u1',
        authorName: 'Dr A',
        authorRole: 'doctor',
        status: ClinicalNoteStatus.signed,
        createdAt: DateTime(2026, 9, 24, 9),
        document:
            '## Interval History\nPatient was stable overnight.\n\n'
            '## Physical Exam\nChest clear, abdomen soft.\n\n'
            '## Wound Care\nClean dry dressing applied to surgical site.\n\n'
            '## Neurological Status\nGCS 15, alert and oriented x3.\n\n'
            '## Plan\nContinue current management.',
        clinicalProgress: ClinicalProgressNoteData(
          subjective: 'Patient was stable overnight.',
          objective: 'Chest clear, abdomen soft.',
          assessment: '',
          plan: 'Continue current management.',
        ),
      );

      await pumpBody(tester, entry);

      expect(find.byType(ClinicalMarkdownView), findsOneWidget);
      final texts = renderedText(tester);
      expect(texts, contains('Interval History'));
      expect(texts, contains('Physical Exam'));
      expect(texts, contains('Wound Care'));
      expect(texts, contains('Neurological Status'));
      expect(texts, contains('Plan'));
      expect(texts, contains('Clean dry dressing applied to surgical site.'));
      expect(texts, contains('GCS 15, alert and oriented x3.'));
    },
  );

  testWidgets(
    'nurseProgress note renders custom and dynamic headings from document',
    (tester) async {
      final entry = ClinicalEntry(
        id: 'np1',
        encounterId: 'e1',
        patientId: 'p1',
        type: ClinicalEntryType.nurseProgress,
        authorId: 'u2',
        authorName: 'Nurse B',
        authorRole: 'nurse',
        status: ClinicalNoteStatus.signed,
        createdAt: DateTime(2026, 9, 24, 14),
        document:
            '## Nursing Assessment\nAlert and oriented.\n\n'
            '## Care & Interventions\nIV cannulated in left forearm.\n\n'
            '## Pain Management\nPain score 2/10 after analgesia.\n\n'
            '## Shift Handover & Plan\nHanded over to night shift.',
        nurseProgress: NurseProgressNoteData(
          shift: 'Morning',
          nursingAssessment: 'Alert and oriented.',
          interventions: 'IV cannulated in left forearm.',
          nursingPlanHandover: 'Handover complete.',
        ),
      );

      await pumpBody(tester, entry);

      expect(find.byType(ClinicalMarkdownView), findsOneWidget);
      final texts = renderedText(tester);
      expect(texts, contains('Nursing Assessment'));
      expect(texts, contains('Care & Interventions'));
      expect(texts, contains('Pain Management'));
      expect(texts, contains('Shift Handover & Plan'));
      expect(texts, contains('Pain score 2/10 after analgesia.'));
    },
  );

  testWidgets(
    'legacy clinicalProgress note without document synthesizes standard headings',
    (tester) async {
      final entry = ClinicalEntry(
        id: 'cp_leg',
        encounterId: 'e1',
        patientId: 'p1',
        type: ClinicalEntryType.clinicalProgress,
        authorId: 'u1',
        authorName: 'Dr A',
        authorRole: 'doctor',
        status: ClinicalNoteStatus.signed,
        createdAt: DateTime(2026, 9, 24, 9),
        clinicalProgress: ClinicalProgressNoteData(
          subjective: 'Improving cough.',
          objective: 'Afebrile, chest clear.',
          assessment: 'Resolving bronchitis.',
          plan: 'Discharge tomorrow.',
        ),
      );

      await pumpBody(tester, entry);

      expect(find.byType(ClinicalMarkdownView), findsOneWidget);
      final texts = renderedText(tester);
      expect(texts, contains('Subjective'));
      expect(texts, contains('Objective'));
      expect(texts, contains('Assessment'));
      expect(texts, contains('Plan'));
      expect(texts, contains('Improving cough.'));
      expect(texts, contains('Resolving bronchitis.'));
    },
  );
}
