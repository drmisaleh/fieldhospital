import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/smart_tools/smart_phrase.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/smart_tools/smart_phrase_autocomplete_overlay.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/smart_tools/smart_text_editing_controller.dart';

void main() {
  const samplePhrases = [
    SmartPhrase(
      id: 'p1',
      code: 'soap',
      title: 'SOAP Progress Note',
      category: 'Documentation',
      content: 'Subjective: ...\nObjective: ...',
      description: 'Standard SOAP format',
    ),
    SmartPhrase(
      id: 'p2',
      code: 'vitals',
      title: 'Vital Signs Set',
      category: 'Nursing',
      content: 'BP: @BP@ | HR: @HR@',
      description: 'Quick vitals entry',
    ),
  ];

  testWidgets('SmartPhraseAutocompleteOverlay displays matches and highlights', (tester) async {
    SmartPhrase? selected;
    var dismissed = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SmartPhraseAutocompleteOverlay(
            trigger: const DotTriggerMatch(start: 0, end: 3, query: 'soa'),
            phrases: samplePhrases,
            selectedIndex: 0,
            showUp: false,
            onSelect: (p) => selected = p,
            onDismiss: () => dismissed = true,
          ),
        ),
      ),
    );

    // Header displays query and match count
    expect(find.text('SmartPhrases'), findsOneWidget);
    expect(find.text('.soa'), findsOneWidget);
    expect(find.text('1 found'), findsOneWidget);

    // Selected item displays code, title (as highlighted RichText), and enter badge
    expect(find.text('.soap'), findsOneWidget);
    final titleFinder = find.byWidgetPredicate(
      (w) => w is RichText && w.text.toPlainText().contains('SOAP Progress Note'),
    );
    expect(titleFinder, findsOneWidget);
    expect(find.text('↵ Enter'), findsOneWidget);

    // Tap selects phrase
    await tester.tap(titleFinder);
    expect(selected?.code, 'soap');

    // Dismiss button works
    await tester.tap(find.byTooltip('Dismiss (ESC)'));
    expect(dismissed, isTrue);
  });

  testWidgets('SmartPhraseAutocompleteOverlay adjusts shadow and selection index', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SmartPhraseAutocompleteOverlay(
            trigger: const DotTriggerMatch(start: 0, end: 1, query: ''),
            phrases: samplePhrases,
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
    // Index 1 is selected
    expect(find.text('↵ Enter'), findsOneWidget);
  });
}
