import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/services/smart_tools/smart_list_parser.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/smart_tools/clinical_markdown_spans.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/smart_tools/smart_text_editing_controller.dart';

const _theme = MarkdownSpanTheme(
  markerColor: Color(0x66000000),
  codeBackground: Color(0x11000000),
);

/// Builds the styled span the editor would render for [text].
Future<TextSpan> _spanFor(WidgetTester tester, String text) async {
  final controller = SmartTextEditingController(text: text);
  late TextSpan span;
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) {
          span = controller.buildTextSpan(
            context: context,
            withComposing: false,
          );
          return const SizedBox();
        },
      ),
    ),
  );
  return span;
}

List<StyleMark> _scan(String text) {
  final lists = SmartListParser.findAll(text);
  return ClinicalMarkdownSpans.scan(
    text,
    theme: _theme,
    opaqueRanges: [for (final m in lists) (m.start, m.end)],
  );
}

void main() {
  group('offset invariant', () {
    // The whole design rests on this: styling may never change the character
    // count, or `.dotphrase` expansion lands in the wrong place.
    const samples = <String>[
      'Plain prose with no markup at all.',
      'Exam: {normal|abnormal} findings.',
      '# Assessment\n\n**Stable** overnight, _afebrile_.',
      '- [ ] Repeat FBC\n- [x] Chase cultures',
      '| Site | Finding |\n|---|---|\n| LUQ | {tender|soft} |',
      'Patient is -ve for Murphy\'s, 2-3 cm laceration, #3 rib fracture.',
      'Mixed **bold with {a|b} inside** and `code` together.',
      'Escaped \\*not italic\\* stays literal.',
      '==Allergic to penicillin==, H~2~O at 5 m^2^.',
      '',
    ];

    testWidgets('spans reproduce the source text exactly', (tester) async {
      for (final sample in samples) {
        final span = await _spanFor(tester, sample);
        expect(
          span.toPlainText(),
          sample,
          reason: 'span text diverged from source for: $sample',
        );
      }
    });

    test('no mark ever falls outside the text', () {
      for (final sample in samples) {
        for (final mark in _scan(sample)) {
          expect(mark.start, greaterThanOrEqualTo(0));
          expect(mark.end, lessThanOrEqualTo(sample.length));
          expect(mark.start, lessThanOrEqualTo(mark.end));
        }
      }
    });
  });

  group('highlight, subscript and superscript are styled as typed', () {
    TextSpan piece(TextSpan span, String text) =>
        span.children!.cast<TextSpan>().firstWhere((s) => s.text == text);

    testWidgets('each mark styles its text and dims its markers', (
      tester,
    ) async {
      final span = await _spanFor(
        tester,
        '==Allergic to penicillin== H~2~O 5 m^2^',
      );
      // The span is built against the widget's own theme, so the colours
      // are compared with each other rather than with fixed values.
      expect(
        piece(span, 'Allergic to penicillin').style?.backgroundColor,
        isNotNull,
      );
      final marker = piece(span, '==').style?.color;
      expect(marker, isNotNull);
      expect(piece(span, '~').style?.color, marker);
      expect(piece(span, '^').style?.color, marker);
      expect(
        piece(span, '2').style?.fontFeatures,
        contains(const FontFeature.subscripts()),
      );
      final sup = span.children!.cast<TextSpan>().where((s) => s.text == '2');
      expect(
        sup.map((s) => s.style?.fontFeatures?.first),
        containsAll([
          const FontFeature.subscripts(),
          const FontFeature.superscripts(),
        ]),
      );
    });

    testWidgets('an approximation is not a subscript', (tester) async {
      // Two ~ in one sentence, each before a number: neither is a mark.
      final marks = _scan('Gave ~5 mg, then ~10 mg later.');
      expect(marks, isEmpty);
    });
  });

  group('clinical text is not markup', () {
    test('negatives, ranges and fracture notation stay plain', () {
      expect(_scan('-ve Murphy\'s sign'), isEmpty);
      expect(_scan('Laceration 2-3 cm'), isEmpty);
      expect(_scan('#3 rib fracture'), isEmpty);
      expect(_scan('Give 12.5 mg PO'), isEmpty);
      expect(_scan('field spo2_max_value recorded'), isEmpty);
    });

    test('a heading still needs its space', () {
      expect(_scan('#Assessment'), isEmpty);
      expect(_scan('# Assessment'), isNotEmpty);
    });
  });

  group('SmartLists survive markdown', () {
    test('a pipe inside a SmartList does not split a table cell', () {
      const text = '| Site | Finding |\n|---|---|\n| LUQ | {tender|soft} |';
      final smartList = SmartListParser.findAll(text).single;

      // Every pipe the table scanner claimed must sit outside the placeholder.
      final pipeMarks = _scan(text).where(
        (m) => m.end - m.start == 1 && text.substring(m.start, m.end) == '|',
      );
      expect(pipeMarks, isNotEmpty);
      for (final mark in pipeMarks) {
        expect(
          mark.start < smartList.start || mark.start >= smartList.end,
          isTrue,
          reason: 'table scanner consumed a pipe inside {tender|soft}',
        );
      }
    });

    testWidgets('a SmartList inside bold keeps its placeholder styling', (
      tester,
    ) async {
      final span = await _spanFor(tester, 'Pain is **{mild|severe}** today.');
      final placeholder = (span.children!.cast<TextSpan>()).firstWhere(
        (s) => s.text == '{mild|severe}',
      );
      expect(placeholder.style?.backgroundColor, isNotNull);
      expect(placeholder.style?.fontWeight, FontWeight.w700);
    });
  });

  group('smart tools still work with markdown present', () {
    test('dot trigger resolves after bold earlier in the line', () {
      final controller = SmartTextEditingController(
        text: '**Stable** overnight. .so',
      );
      controller.selection = const TextSelection.collapsed(offset: 25);

      final trigger = controller.getActiveDotTrigger();
      expect(trigger, isNotNull);
      expect(trigger!.query, 'so');
      expect(controller.text.substring(trigger.start, trigger.end), '.so');
    });

    test('replaceSmartList holds its offsets with markdown around it', () {
      final controller = SmartTextEditingController(
        text: '# Plan\n\n**Pain** is {mild|severe} today.',
      );
      final match = SmartListParser.findAll(controller.text).first;

      controller.replaceSmartList(match, 'mild');
      expect(controller.text, '# Plan\n\n**Pain** is mild today.');
      expect(controller.selection.baseOffset, match.start + 'mild'.length);
    });
  });
}
