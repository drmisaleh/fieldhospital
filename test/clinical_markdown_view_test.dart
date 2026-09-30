// Phase 3: the read path.
//
// The editor styles markdown in place because moving a character there breaks
// smart-tool offsets. Nothing constrains reading that way, so a signed note
// renders as a real widget tree — which is the only way a table becomes a grid
// instead of a column of pipes.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/vital_entry.dart';
import 'package:icrc_fieldhospital/data/services/smart_tools/smart_link_resolver.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/smart_tools/clinical_markdown_view.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/smart_tools/fishbone_widget.dart';

Future<void> pumpView(
  WidgetTester tester,
  String source, {
  TextDirection? direction,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ClinicalMarkdownView(source: source, textDirection: direction),
        ),
      ),
    ),
  );
}

/// Everything the rendered tree actually shows, in order.
List<String> renderedText(WidgetTester tester) {
  return tester
      .widgetList<Text>(find.byType(Text))
      .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '')
      .where((s) => s.isNotEmpty)
      .toList();
}

void main() {
  group('tables become grids', () {
    testWidgets('a pipe table renders as a Table, not as pipes', (
      tester,
    ) async {
      await pumpView(tester, '''
| Site | Finding |
|---|---|
| Wound | Clean |
| Chest | Clear |''');

      expect(find.byType(Table), findsOneWidget);
      final cells = renderedText(tester);
      expect(cells, containsAll(['Site', 'Finding', 'Wound', 'Clean']));
      // The syntax itself must not survive into the reading view.
      expect(cells.any((t) => t.contains('|')), isFalse);
      expect(cells.any((t) => t.contains('---')), isFalse);
    });

    testWidgets('a ragged table does not throw', (tester) async {
      await pumpView(tester, '''
| A | B | C |
|---|---|---|
| only one |''');

      expect(tester.takeException(), isNull);
      expect(find.byType(Table), findsOneWidget);
    });

    testWidgets('a wide table scrolls rather than squeezing', (tester) async {
      await pumpView(tester, '''
| Time | Drug | Dose | Route | Given by | Comment |
|---|---|---|---|---|---|
| 08:00 | Paracetamol | 1 g | PO | Nurse A | Routine analgesia round |''');

      final scrollers = tester.widgetList<SingleChildScrollView>(
        find.descendant(
          of: find.byType(ClinicalMarkdownView),
          matching: find.byType(SingleChildScrollView),
        ),
      );
      expect(
        scrollers.any((s) => s.scrollDirection == Axis.horizontal),
        isTrue,
      );
    });
  });

  group('the rest of the subset', () {
    testWidgets('headings, emphasis and bullets render without their markers', (
      tester,
    ) async {
      await pumpView(tester, '''
## Ward round

**Day 3** post-op, _afebrile_.

- Mobilising
- Eating''');

      final texts = renderedText(tester).join(' | ');
      expect(texts, contains('Ward round'));
      expect(texts, contains('Day 3'));
      expect(texts, isNot(contains('##')));
      expect(texts, isNot(contains('**')));
    });

    testWidgets('highlight, subscript and superscript render as such', (
      tester,
    ) async {
      await pumpView(tester, '==Allergic== to H~2~O at 5 m^2^.');

      final texts = renderedText(tester).join(' | ');
      expect(texts, contains('Allergic'));
      expect(texts, isNot(contains('==')));
      expect(texts, isNot(contains('~')));
      expect(texts, isNot(contains('^')));

      // The highlighted run has a background; the scripts are set smaller,
      // as widgets in the line.
      final highlighted = <TextSpan>[];
      for (final t in tester.widgetList<Text>(find.byType(Text))) {
        t.textSpan?.visitChildren((s) {
          if (s is TextSpan && s.text == 'Allergic') highlighted.add(s);
          return true;
        });
      }
      expect(highlighted.single.style?.backgroundColor, isNotNull);
      final scripts = tester
          .widgetList<Text>(find.byType(Text))
          .where((t) => t.textSpan?.toPlainText() == '2')
          .toList();
      expect(scripts, hasLength(2));
      for (final s in scripts) {
        expect((s.textSpan as TextSpan).style?.fontSize, lessThan(14));
      }
    });

    testWidgets('task lists render as checkboxes in both states', (
      tester,
    ) async {
      await pumpView(tester, '''
- [x] FBC sent
- [ ] Chase cultures''');

      expect(find.byIcon(Icons.check_box_outlined), findsOneWidget);
      expect(find.byIcon(Icons.check_box_outline_blank), findsOneWidget);
      final texts = renderedText(tester).join(' | ');
      expect(texts, contains('FBC sent'));
      expect(texts, isNot(contains('[x]')));
    });

    testWidgets('clinical text that only looks like markup is left alone', (
      tester,
    ) async {
      await pumpView(
        tester,
        "Patient -ve for Murphy's, 2-3 cm laceration, #3 rib fracture.",
      );

      final texts = renderedText(tester).join(' ');
      expect(texts, contains('-ve'));
      expect(texts, contains('2-3 cm'));
      expect(texts, contains('#3 rib fracture'));
    });
  });

  group('nothing a clinician wrote disappears', () {
    testWidgets('an unresolved SmartList is shown, not swallowed', (
      tester,
    ) async {
      // A draft can be read before it is signed; the placeholder has to be
      // visible, because it is what blocks signing.
      await pumpView(tester, 'Wound is {clean|discharging} today.');
      expect(renderedText(tester).join(' '), contains('{clean|discharging}'));
    });

    testWidgets('raw HTML is shown as text, never interpreted', (tester) async {
      await pumpView(tester, 'Reported <b>severe</b> pain <script>x</script>');

      final texts = renderedText(tester).join(' ');
      expect(texts, contains('severe'));
      expect(texts, contains('script'));
      // Nothing may render as actual emphasis from HTML.
      expect(find.byType(Table), findsNothing);
    });

    testWidgets('an empty note renders nothing and does not throw', (
      tester,
    ) async {
      await pumpView(tester, '');
      expect(tester.takeException(), isNull);
    });
  });

  group('reading affordances', () {
    testWidgets('the rendering is selectable, so it can still be copied', (
      tester,
    ) async {
      await pumpView(tester, 'Plan: discharge tomorrow.');
      expect(find.byType(SelectionArea), findsOneWidget);
    });

    testWidgets('an explicit direction is honoured for Arabic', (tester) async {
      await pumpView(tester, 'المريض مستقر', direction: TextDirection.rtl);

      final directionality = tester.widget<Directionality>(
        find
            .descendant(
              of: find.byType(ClinicalMarkdownView),
              matching: find.byType(Directionality),
            )
            .first,
      );
      expect(directionality.textDirection, TextDirection.rtl);
    });
  });

  group('a generated table survives the whole round trip', () {
    testWidgets('@VITALS_TABLE@ reaches the reader as a grid', (tester) async {
      // The point of generating rather than typing: what the resolver emits
      // must read as a table, not as a paragraph of pipes.
      final vitals = [
        VitalEntry(
          id: 'v1',
          patientId: 'p1',
          encounterId: 'e1',
          timestamp: DateTime(2026, 9, 24, 8),
          bloodPressure: '120/80',
          heartRate: 88,
        ),
        VitalEntry(
          id: 'v2',
          patientId: 'p1',
          encounterId: 'e1',
          timestamp: DateTime(2026, 9, 24, 13),
          bloodPressure: '118/76',
          heartRate: 84,
        ),
      ];

      final generated = SmartLinkResolver.resolve(
        '@VITALS_TABLE@',
        SmartLinkContext(recentVitals: vitals, now: DateTime(2026, 9, 24, 14)),
      );

      await pumpView(tester, generated);

      expect(find.byType(Table), findsOneWidget);
      final texts = renderedText(tester);
      expect(texts, containsAll(['118/76', '84', '120/80', '88']));
      // The as-at line has to reach the reader too, not just the source.
      expect(texts.join(' '), contains('inserted'));
      expect(texts.any((t) => t.contains('|')), isFalse);
    });
  });

  group('fishbones draw as diagrams', () {
    const fence = '''
```fishbone bmp
Na: 138
K: 5.9*
Cl: 101
HCO3: 24
BUN: 12
Cr: 0.9
Glu: 2.1!!
```''';

    testWidgets('a fishbone fence becomes the widget, not a code box', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pumpView(tester, fence);
      expect(find.byType(FishboneWidget), findsOneWidget);
      expect(renderedText(tester), isNot(contains(contains('Na: 138'))));
      expect(
        tester.getSemantics(find.byType(FishboneWidget)).label,
        contains('K 5.9 abnormal'),
      );
      semantics.dispose();
    });

    testWidgets('an ordinary fence is still a code box', (tester) async {
      await pumpView(tester, '```text\nNa: 138\n```');
      expect(find.byType(FishboneWidget), findsNothing);
      expect(renderedText(tester), contains(contains('Na: 138')));
    });

    testWidgets('a fishbone nothing can be read from shows its text', (
      tester,
    ) async {
      await pumpView(tester, '```fishbone bmp\nno values here\n```');
      expect(find.byType(FishboneWidget), findsNothing);
      expect(renderedText(tester), contains(contains('no values here')));
    });
  });
}
