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
}
