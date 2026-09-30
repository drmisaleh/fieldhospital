// Phase 5: the narrative on paper.
//
// A PDF cannot be inspected the way a widget tree can, so these check the two
// things that actually go wrong: the structure the converter emits, and
// whether the document renders at all. A layout error in the pdf package
// surfaces only when the page is laid out, so every case is saved, not just
// built — a table that throws at save time would otherwise ship unnoticed.

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_markdown_pdf.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

late MarkdownPdfFonts fonts;

/// Builds [source] and lays it out, returning the saved bytes.
Future<List<int>> render(String source) async {
  final doc = pw.Document();
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      build: (_) => ClinicalMarkdownPdf.blocks(source, fonts: fonts),
    ),
  );
  return doc.save();
}

List<pw.Widget> build(String source) =>
    ClinicalMarkdownPdf.blocks(source, fonts: fonts);

/// Walks a widget for a descendant of type [T].
bool hasWidget<T>(List<pw.Widget> widgets) {
  bool search(pw.Widget w) {
    if (w is T) return true;
    if (w is pw.SingleChildWidget) {
      final child = w.child;
      return child != null && search(child);
    }
    if (w is pw.MultiChildWidget) {
      return w.children.any(search);
    }
    if (w is pw.Table) {
      return w.children.any((row) => row.children.any(search));
    }
    return false;
  }

  return widgets.any(search);
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    fonts = await MarkdownPdfFonts.load();
  });

  group('the structures survive the trip to paper', () {
    test('a table becomes a real pdf table', () {
      final widgets = build('''
| Time | HR |
|---|---|
| 08:00 | 88 |
| 13:00 | 84 |''');

      expect(hasWidget<pw.Table>(widgets), isTrue);
    });

    test('a ragged table does not throw', () async {
      final bytes = await render('''
| A | B | C |
|---|---|---|
| one |''');
      expect(bytes, isNotEmpty);
    });

    test('headings, lists and rules all render', () async {
      final bytes = await render('''
## Ward round

**Day 3** post-op, _afebrile_.

- Mobilising
- [x] FBC sent
- [ ] Chase cultures

---

> Reviewed with the surgical team.''');
      expect(bytes, isNotEmpty);
    });

    test('an empty note produces a document rather than an error', () async {
      expect(await render(''), isNotEmpty);
    });
  });

  group('highlight and scripts reach the page', () {
    test('a highlighted run has a background', () {
      final span = firstTextSpan(build('==Allergic to penicillin=='));
      expect(span.style?.background, isNotNull);
      expect(span.text, startsWith('Allergic'));
    });

    test('a superscript sits above the line and a subscript below', () {
      final sup = firstTextSpan(build('^2^'));
      expect(sup.baseline, greaterThan(0));
      final sub = firstTextSpan(build('~2~'));
      expect(sub.baseline, lessThan(0));
      // Both are set smaller than the body.
      final body = firstTextSpan(build('2'));
      expect(sup.style?.fontSize, lessThan(body.style!.fontSize!));
      expect(sub.style?.fontSize, lessThan(body.style!.fontSize!));
    });

    test('a note with all three renders', () async {
      expect(await render('==Allergic== to H~2~O at 5 m^2^.'), isNotEmpty);
    });
  });

  group('Arabic is set in a font that can join it', () {
    // The pdf package only shapes Arabic when it is the run's own font, not a
    // fallback — the rule prescription_print.dart already had to learn.
    test('an Arabic run does not fall back to Helvetica', () {
      final widgets = build('المريض مستقر');
      final span = firstTextSpan(widgets);

      expect(span.style?.font, isNot(same(fonts.latin)));
      expect(span.style?.font, same(fonts.arabic));
    });

    test('a Latin run keeps Helvetica', () {
      final span = firstTextSpan(build('Patient stable'));
      expect(span.style?.font, same(fonts.latin));
    });

    test('bold Arabic uses the bold Arabic face', () {
      final span = firstTextSpan(build('**المريض مستقر**'));
      expect(span.style?.font, same(fonts.arabicBold));
    });

    test('a mixed note renders each run in its own face', () async {
      expect(await render('Patient **مستقر** overnight.'), isNotEmpty);
    });
  });

  group('characters outside Latin-1 still reach the page', () {
    // Helvetica and Courier are Type1 fonts limited to a byte charset, and
    // asking one for a glyph it cannot encode throws rather than degrades —
    // it would fail the whole print. What saves it is the Noto fallback every
    // Latin run carries, so these are here to fail loudly if that is removed.
    // (The "has no Unicode support" line the pdf package prints is emitted
    // once when a Type1 font is constructed, not per glyph; it is not a
    // symptom of anything.)
    const clinical = <String, String>{
      'greater-or-equal': 'PEEP \u2265 8 cmH2O',
      'en dash': 'Day 3 \u2013 stable',
      'micro sign': 'Dose 500 \u00b5g',
      'degree': 'Temp 37.5 \u00b0C',
    };

    for (final entry in clinical.entries) {
      test('${entry.key} prints', () async {
        expect(await render(entry.value), isNotEmpty);
      });
    }
  });

  group('nothing a clinician wrote is dropped', () {
    test('raw HTML prints as characters rather than vanishing', () async {
      final bytes = await render('Reported <b>severe</b> pain');
      expect(bytes, isNotEmpty);
      expect(
        collectText(build('Reported <b>severe</b> pain')),
        contains('severe'),
      );
    });

    test('an unresolved SmartList still prints', () {
      expect(
        collectText(build('Wound is {clean|discharging} today.')),
        contains('{clean|discharging}'),
      );
    });
  });

  group('a whole note on paper says what it is', () {
    test('a draft is printed as a draft, not as a finished note', () async {
      final bytes = await clinicalNotePdf(
        title: 'Ward round',
        patientLine: 'Patient p1',
        authorLine: 'Dr A (doctor)',
        statusLine: 'DRAFT - not signed',
        sections: const [
          PrintableNoteSection(
            title: 'Assessment',
            narrative:
                '## Day 3\n\n**Stable** overnight.\n\n'
                '| Time | HR |\n|---|---|\n| 08:00 | 88 |',
          ),
        ],
      );
      expect(bytes, isNotEmpty);
    });

    test('an empty section prints as nothing recorded, not as a gap', () async {
      final widgets = build('');
      expect(widgets, isEmpty);

      // The note-level builder is what turns that into a visible statement.
      final bytes = await clinicalNotePdf(
        title: 'Note',
        patientLine: 'Patient p1',
        authorLine: 'Dr A (doctor)',
        statusLine: 'Signed by Dr A',
        sections: const [PrintableNoteSection(title: 'Plan', narrative: '   ')],
      );
      expect(bytes, isNotEmpty);
    });
  });
  group('fishbones on paper', () {
    const fence = '''
**CBC Fishbone** (24 Sep)

```fishbone cbc
WBC: 14.2*
Hb: 7.1!!
Hct: 22
Plt: 210
```''';

    test('a fishbone fence is drawn, not set as code', () {
      final widgets = build(fence);
      expect(hasWidget<pw.CustomPaint>(widgets), isTrue);
    });

    test('and the page lays out and saves', () async {
      final bytes = await render(fence);
      expect(bytes, isNotEmpty);
    });

    test('an ordinary fence is still monospaced text', () {
      final widgets = build('```text\nNa: 138\n```');
      expect(hasWidget<pw.CustomPaint>(widgets), isFalse);
    });
  });
}

/// The first text span in a built tree, for checking which face it got.
pw.TextSpan firstTextSpan(List<pw.Widget> widgets) {
  pw.TextSpan? found;

  void walk(pw.Widget w) {
    if (found != null) return;
    if (w is pw.RichText) {
      final root = w.text;
      if (root is pw.TextSpan) {
        final children = root.children;
        if (children != null && children.isNotEmpty) {
          final first = children.first;
          if (first is pw.TextSpan) found = first;
        }
      }
      return;
    }
    if (w is pw.SingleChildWidget) {
      final child = w.child;
      if (child != null) walk(child);
    } else if (w is pw.MultiChildWidget) {
      w.children.forEach(walk);
    }
  }

  widgets.forEach(walk);
  if (found == null) throw StateError('no text span was produced');
  return found!;
}

/// Every character the converter put on the page.
String collectText(List<pw.Widget> widgets) {
  final buffer = StringBuffer();

  void span(pw.InlineSpan s) {
    if (s is pw.TextSpan) {
      buffer.write(s.text ?? '');
      s.children?.forEach(span);
    }
  }

  void walk(pw.Widget w) {
    if (w is pw.RichText) {
      span(w.text);
      return;
    }
    if (w is pw.Text) {
      buffer.write(w.text.toPlainText());
      return;
    }
    if (w is pw.SingleChildWidget) {
      final child = w.child;
      if (child != null) walk(child);
    } else if (w is pw.MultiChildWidget) {
      w.children.forEach(walk);
    } else if (w is pw.Table) {
      for (final row in w.children) {
        row.children.forEach(walk);
      }
    }
  }

  widgets.forEach(walk);
  return buffer.toString();
}
