import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/smart_tools/smart_link_token.dart';
import 'package:icrc_fieldhospital/data/models/smart_tools/smart_phrase.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/smart_tools/smart_phrase_autocomplete_overlay.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/smart_tools/smart_text_editing_controller.dart';

void main() {
  const soap = SmartPhrase(
    id: 'p1',
    code: 'soap',
    title: 'SOAP Progress Note',
    category: 'Documentation',
    content: 'Subjective: ...\nObjective: ...',
    description: 'Standard SOAP format',
  );
  const vitals = SmartPhrase(
    id: 'p2',
    code: 'vitals',
    title: 'Vital Signs Set',
    category: 'Nursing',
    content: 'BP: @BP@ | HR: @HR@',
    description: 'Quick vitals entry',
  );

  SmartAutocompleteEntry phraseEntry(SmartPhrase p) => SmartAutocompleteEntry(
    chip: p.trigger,
    title: p.title,
    category: p.category,
    detail: p.description ?? p.content,
    value: p,
  );

  testWidgets('a phrase menu shows the matches and highlights the query', (
    tester,
  ) async {
    SmartAutocompleteEntry? selected;
    var dismissed = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SmartAutocompleteOverlay(
            trigger: const DotTriggerMatch(start: 0, end: 4, query: 'soa'),
            entries: [phraseEntry(soap)],
            selectedIndex: 0,
            showUp: false,
            onSelect: (e) => selected = e,
            onDismiss: () => dismissed = true,
          ),
        ),
      ),
    );

    // Header names the kind of menu, the query, and the count.
    expect(find.text('SmartPhrases'), findsOneWidget);
    expect(find.text('.soa'), findsOneWidget);
    expect(find.text('1 found'), findsOneWidget);

    // The row shows the chip, the title with the match marked, and Enter.
    expect(find.text('.soap'), findsOneWidget);
    final titleFinder = find.byWidgetPredicate(
      (w) =>
          w is RichText && w.text.toPlainText().contains('SOAP Progress Note'),
    );
    expect(titleFinder, findsOneWidget);
    expect(find.text('↵ Enter'), findsOneWidget);

    await tester.tap(titleFinder);
    expect(selected?.value, soap);

    await tester.tap(find.byTooltip('Dismiss (ESC)'));
    expect(dismissed, isTrue);
  });

  testWidgets('the selected row can be the second one', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SmartAutocompleteOverlay(
            trigger: const DotTriggerMatch(start: 0, end: 1, query: ''),
            entries: [phraseEntry(soap), phraseEntry(vitals)],
            selectedIndex: 1,
            showUp: true,
            onSelect: (_) {},
            onDismiss: () {},
          ),
        ),
      ),
    );

    expect(find.text('2 found'), findsOneWidget);
    expect(find.text('.vitals'), findsOneWidget);
    expect(find.text('Vital Signs Set'), findsOneWidget);
    expect(find.text('Quick vitals entry'), findsOneWidget);
    expect(find.text('↵ Enter'), findsOneWidget);
  });

  testWidgets('a heading menu is headed Sections and shows the ## typed', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SmartAutocompleteOverlay(
            trigger: const DotTriggerMatch(
              start: 0,
              end: 6,
              query: 'ass',
              sigil: '#',
              level: 2,
            ),
            entries: const [
              SmartAutocompleteEntry(
                chip: '##',
                title: 'Assessment',
                category: 'Common',
                detail: 'A new section',
                value: 'Assessment',
              ),
            ],
            onSelect: (_) {},
            onDismiss: () {},
          ),
        ),
      ),
    );

    expect(find.text('Sections'), findsOneWidget);
    expect(find.text('## ass'), findsOneWidget);
    expect(find.text('##'), findsOneWidget);
  });

  testWidgets('a token menu is headed SmartLinks and shows the @ query', (
    tester,
  ) async {
    SmartAutocompleteEntry? selected;
    final name = SmartLinkCatalog.all.firstWhere((t) => t.code == 'NAME');

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SmartAutocompleteOverlay(
            trigger: const DotTriggerMatch(
              start: 0,
              end: 3,
              query: 'na',
              sigil: '@',
            ),
            entries: [
              SmartAutocompleteEntry(
                chip: name.token,
                title: name.title,
                category: name.category,
                detail: name.description,
                value: name,
              ),
            ],
            onSelect: (e) => selected = e,
            onDismiss: () {},
          ),
        ),
      ),
    );

    expect(find.text('SmartLinks'), findsOneWidget);
    expect(find.text('SmartPhrases'), findsNothing);
    expect(find.text('@na'), findsOneWidget);
    expect(find.text('@NAME@'), findsOneWidget);

    await tester.tap(find.text('@NAME@'));
    expect(selected?.value, name);
  });
}
