/// Turns a clinical narrative's Markdown into PDF widgets.
///
/// Same parse as the editor and the reader
/// ([parseClinicalMarkdown]) — a note must not mean one thing on screen and
/// another on the page a surgeon is holding.
///
/// The Arabic rule is the one from `prescription_print.dart`, and it is not
/// optional: the pdf package joins Arabic letters and lays a line out right to
/// left only when Arabic is that run's *own* font, not a fallback. So a run is
/// set in Noto Naskh when it contains Arabic and in Helvetica when it does
/// not, each falling back to the other for the script it does not cover.
library;

import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:markdown/markdown.dart' as md;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:fieldhospital/data/services/facility_identity.dart';

import '../../../../data/models/smart_tools/fishbone.dart';
import '../../../../data/models/smart_tools/note_snapshot.dart';
import '../../../../data/services/smart_tools/clinical_markdown_parser.dart';

/// Arabic script: a run with any in it reads right to left.
final RegExp _arabicScript = RegExp(r'[؀-ۿݐ-ݿࢠ-ࣿﭐ-﷿ﹰ-﻿]');

bool _isArabic(String text) => _arabicScript.hasMatch(text);

/// The faces a narrative needs, loaded once per document rather than per run.
class MarkdownPdfFonts {
  final pw.Font latin;
  final pw.Font latinBold;
  final pw.Font latinItalic;
  final pw.Font mono;
  final pw.Font arabic;
  final pw.Font arabicBold;

  const MarkdownPdfFonts({
    required this.latin,
    required this.latinBold,
    required this.latinItalic,
    required this.mono,
    required this.arabic,
    required this.arabicBold,
  });

  /// Loads the bundled faces. Noto Naskh ships in assets so printing works
  /// with no network, which is the only way it works in the field.
  static Future<MarkdownPdfFonts> load() async {
    return MarkdownPdfFonts(
      latin: pw.Font.helvetica(),
      latinBold: pw.Font.helveticaBold(),
      latinItalic: pw.Font.helveticaOblique(),
      mono: pw.Font.courier(),
      arabic: pw.Font.ttf(
        await rootBundle.load('assets/fonts/NotoNaskhArabic-Regular.ttf'),
      ),
      arabicBold: pw.Font.ttf(
        await rootBundle.load('assets/fonts/NotoNaskhArabic-Bold.ttf'),
      ),
    );
  }
}

/// How a run of text should be set.
class _Run {
  final bool bold;
  final bool italic;
  final bool mono;
  final bool highlight;

  /// Above the line (1), on it (0), or below it (-1).
  final int script;
  final PdfColor? color;

  const _Run({
    this.bold = false,
    this.italic = false,
    this.mono = false,
    this.highlight = false,
    this.script = 0,
    this.color,
  });

  _Run copyWith({
    bool? bold,
    bool? italic,
    bool? mono,
    bool? highlight,
    int? script,
    PdfColor? color,
  }) => _Run(
    bold: bold ?? this.bold,
    italic: italic ?? this.italic,
    mono: mono ?? this.mono,
    highlight: highlight ?? this.highlight,
    script: script ?? this.script,
    color: color ?? this.color,
  );
}

abstract final class ClinicalMarkdownPdf {
  /// [source] as a list of page widgets, ready to drop into a `pw.MultiPage`.
  static List<pw.Widget> blocks(
    String source, {
    required MarkdownPdfFonts fonts,
    double fontSize = 11,
  }) {
    final builder = _PdfBuilder(fonts: fonts, fontSize: fontSize);
    return builder.blocks(parseClinicalMarkdown(source));
  }
}

class _PdfBuilder {
  final MarkdownPdfFonts fonts;
  final double fontSize;

  _PdfBuilder({required this.fonts, required this.fontSize});

  static const PdfColor _muted = PdfColors.grey700;

  List<pw.Widget> blocks(List<md.Node> nodes) {
    final out = <pw.Widget>[];
    for (final node in nodes) {
      final widget = _block(node);
      if (widget != null) out.add(widget);
    }
    return out;
  }

  pw.Widget? _block(md.Node node) {
    if (node is md.Text) {
      final text = node.textContent.trim();
      return text.isEmpty ? null : _paragraph([_span(text, const _Run())]);
    }
    if (node is! md.Element) return null;

    switch (node.tag) {
      case 'p':
        return _paragraph(_inline(node.children, const _Run()));

      case 'h1':
      case 'h2':
      case 'h3':
      case 'h4':
      case 'h5':
      case 'h6':
        final level = int.parse(node.tag.substring(1));
        return pw.Padding(
          padding: pw.EdgeInsets.only(top: level <= 2 ? 12 : 8, bottom: 4),
          child: _rich(
            _inline(node.children, const _Run(bold: true)),
            size: fontSize * _headingScale(level),
          ),
        );

      case 'ul':
        return _list(node, ordered: false);
      case 'ol':
        return _list(node, ordered: true);

      case 'table':
        return _table(node);

      case 'blockquote':
        return pw.Container(
          margin: const pw.EdgeInsets.symmetric(vertical: 4),
          padding: const pw.EdgeInsets.only(left: 10),
          decoration: const pw.BoxDecoration(
            border: pw.Border(
              left: pw.BorderSide(color: PdfColors.grey400, width: 2),
            ),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: blocks(node.children ?? const []),
          ),
        );

      case 'pre':
        final fishbone = Fishbone.fromCodeBlock(node);
        if (fishbone != null) return _fishbone(fishbone);
        final snapshot = NoteSnapshot.fromCodeBlock(node);
        if (snapshot != null) return _snapshot(snapshot);
        return pw.Container(
          width: double.infinity,
          margin: const pw.EdgeInsets.symmetric(vertical: 4),
          padding: const pw.EdgeInsets.all(6),
          color: PdfColors.grey200,
          child: pw.Text(
            node.textContent,
            style: pw.TextStyle(font: fonts.mono, fontSize: fontSize - 1),
          ),
        );

      case 'hr':
        return pw.Divider(height: 12);

      default:
        // Same rule the reader follows: draw it rather than drop it.
        final text = node.textContent.trim();
        return text.isEmpty ? null : _paragraph([_span(text, const _Run())]);
    }
  }

  /// A survey or injury snapshot on paper: its title and caption, then a
  /// line each, the critical ones in red, as the screen draws it.
  pw.Widget _snapshot(NoteSnapshot snapshot) => pw.Container(
    width: double.infinity,
    margin: const pw.EdgeInsets.symmetric(vertical: 4),
    padding: const pw.EdgeInsets.all(6),
    decoration: pw.BoxDecoration(
      border: pw.Border.all(color: PdfColors.grey400, width: 0.5),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        _paragraph([
          _span(snapshot.kind.title, const _Run(bold: true)),
          if (snapshot.caption.isNotEmpty)
            _span('   ${snapshot.caption}', const _Run(italic: true)),
        ]),
        for (final line in snapshot.lines)
          _paragraph([
            _span(
              '${line.critical ? '!! ' : ''}${line.label}  ',
              _Run(
                bold: true,
                color: line.critical ? PdfColors.red800 : null,
              ),
            ),
            _span(
              line.value,
              _Run(color: line.critical ? PdfColors.red800 : null),
            ),
          ]),
      ],
    ),
  );

  /// The diagram on paper, from the same layout the screen uses. The lines
  /// are painted on a canvas whose origin is the bottom left, so y is
  /// flipped; the text sits on a stack over it, laid out from the top.
  pw.Widget _fishbone(Fishbone fishbone) {
    final layout = fishbone.kind.layout;
    final w = layout.width;
    final h = layout.height;
    final labels = <pw.Widget>[];
    for (final slot in layout.slots) {
      labels.add(
        _fishboneText(
          slot.key,
          slot.x,
          slot.labelY,
          w,
          const _Run(color: _muted),
          fontSize * 0.7,
        ),
      );
      final v = fishbone[slot.key];
      final run = switch (v?.flag) {
        null || FishboneFlag.normal => const _Run(bold: true),
        FishboneFlag.abnormal => const _Run(
          bold: true,
          color: PdfColors.orange800,
        ),
        FishboneFlag.critical => const _Run(
          bold: true,
          color: PdfColors.red800,
        ),
      };
      labels.add(
        _fishboneText(v?.encoded ?? '-', slot.x, slot.y, w, run, fontSize),
      );
    }

    // Built from single- and multi-child widgets only, so a test can walk
    // the tree to the painter the way it walks to a table.
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 4),
      child: pw.Align(
        alignment: pw.Alignment.centerLeft,
        child: pw.DecoratedBox(
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: PdfColors.grey500, width: 0.5),
          ),
          child: pw.Padding(
            padding: const pw.EdgeInsets.all(4),
            child: pw.ConstrainedBox(
              constraints: pw.BoxConstraints.tightFor(width: w, height: h),
              child: pw.CustomPaint(
                painter: (canvas, size) {
                  canvas
                    ..setStrokeColor(PdfColors.grey700)
                    ..setLineWidth(0.8);
                  for (final s in layout.segments) {
                    canvas
                      ..moveTo(s.x1, h - s.y1)
                      ..lineTo(s.x2, h - s.y2);
                  }
                  canvas.strokePath();
                },
                child: pw.Stack(children: labels),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// [text] centred on ([x], [y]) inside a stack [width] wide: a full-width
  /// row at that height, with the text centred in a box around [x].
  pw.Widget _fishboneText(
    String text,
    double x,
    double y,
    double width,
    _Run run,
    double size,
  ) {
    const half = 36.0;
    return pw.Positioned(
      left: (x - half).clamp(0, width - 2 * half),
      top: y - size * 0.6,
      child: pw.ConstrainedBox(
        constraints: const pw.BoxConstraints.tightFor(width: 2 * half),
        child: pw.Text(
          text,
          textAlign: pw.TextAlign.center,
          style: _style(text, run).copyWith(fontSize: size),
        ),
      ),
    );
  }

  double _headingScale(int level) => switch (level) {
    1 => 1.45,
    2 => 1.28,
    3 => 1.15,
    _ => 1.06,
  };

  pw.Widget _paragraph(List<pw.InlineSpan> spans) => pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 6),
    child: _rich(spans),
  );

  /// A paragraph reads right to left when its own text is Arabic, matching
  /// how each run inside it was set.
  pw.Widget _rich(List<pw.InlineSpan> spans, {double? size}) {
    final text = spans.map(_plain).join();
    return pw.RichText(
      textDirection: _isArabic(text)
          ? pw.TextDirection.rtl
          : pw.TextDirection.ltr,
      textAlign: _isArabic(text) ? pw.TextAlign.right : pw.TextAlign.left,
      text: pw.TextSpan(
        style: pw.TextStyle(fontSize: size ?? fontSize),
        children: spans,
      ),
    );
  }

  static String _plain(pw.InlineSpan span) =>
      span is pw.TextSpan ? (span.text ?? '') : '';

  pw.Widget _list(md.Element list, {required bool ordered}) {
    final items = (list.children ?? const <md.Node>[])
        .whereType<md.Element>()
        .where((e) => e.tag == 'li')
        .toList();

    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 6),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < items.length; i++)
            _listItem(items[i], i, ordered),
        ],
      ),
    );
  }

  pw.Widget _listItem(md.Element item, int index, bool ordered) {
    final children = item.children ?? const <md.Node>[];
    md.Element? checkbox;
    final rest = <md.Node>[];
    for (final child in children) {
      if (checkbox == null && child is md.Element && child.tag == 'input') {
        checkbox = child;
        continue;
      }
      rest.add(child);
    }

    // A printed checkbox has to be a character, not a painted control: this
    // page may be filled in by hand on a ward with no tablet on it.
    final String marker;
    if (checkbox != null) {
      marker = checkbox.attributes['checked'] == 'true' ? '[x]' : '[ ]';
    } else {
      marker = ordered ? '${index + 1}.' : '*';
    }

    final hasBlocks = rest.any((n) => n is md.Element && _isBlockTag(n.tag));

    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 3),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
            width: 22,
            child: pw.Text(
              marker,
              style: pw.TextStyle(
                font: checkbox != null ? fonts.mono : fonts.latin,
                fontSize: fontSize,
                color: _muted,
              ),
            ),
          ),
          pw.Expanded(
            child: hasBlocks
                ? pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: blocks(rest),
                  )
                : _rich(_inline(rest, const _Run())),
          ),
        ],
      ),
    );
  }

  static bool _isBlockTag(String tag) => const {
    'p',
    'ul',
    'ol',
    'table',
    'blockquote',
    'pre',
    'hr',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
  }.contains(tag);

  pw.Widget _table(md.Element table) {
    final rows = <List<md.Element>>[];
    final headerRows = <int>{};

    for (final section
        in (table.children ?? const <md.Node>[]).whereType<md.Element>()) {
      final isHead = section.tag == 'thead';
      for (final tr
          in (section.children ?? const <md.Node>[]).whereType<md.Element>()) {
        if (tr.tag != 'tr') continue;
        if (isHead) headerRows.add(rows.length);
        rows.add(
          (tr.children ?? const <md.Node>[])
              .whereType<md.Element>()
              .where((c) => c.tag == 'th' || c.tag == 'td')
              .toList(),
        );
      }
    }
    if (rows.isEmpty) return pw.SizedBox();

    // Built by hand rather than with TableHelper.fromTextArray: that takes
    // plain strings, and a cell can carry emphasis or Arabic, both of which
    // need their own run.
    final columns = rows.map((r) => r.length).reduce((a, b) => a > b ? a : b);

    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 6),
      child: pw.Table(
        border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.5),
        children: [
          for (var r = 0; r < rows.length; r++)
            pw.TableRow(
              decoration: headerRows.contains(r)
                  ? const pw.BoxDecoration(color: PdfColors.grey200)
                  : null,
              children: [
                for (var c = 0; c < columns; c++)
                  _cell(
                    c < rows[r].length ? rows[r][c] : null,
                    header: headerRows.contains(r),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  pw.Widget _cell(md.Element? cell, {required bool header}) {
    final spans = cell == null
        ? <pw.InlineSpan>[]
        : _inline(cell.children, _Run(bold: header));
    final align = cell?.attributes['align'];

    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: pw.RichText(
        textAlign: switch (align) {
          'center' => pw.TextAlign.center,
          'right' => pw.TextAlign.right,
          _ => pw.TextAlign.left,
        },
        text: pw.TextSpan(
          style: pw.TextStyle(fontSize: fontSize - 1),
          children: spans,
        ),
      ),
    );
  }

  List<pw.InlineSpan> _inline(List<md.Node>? nodes, _Run run) {
    final spans = <pw.InlineSpan>[];
    for (final node in nodes ?? const <md.Node>[]) {
      if (node is md.Text) {
        spans.add(_span(node.textContent, run));
        continue;
      }
      if (node is! md.Element) continue;

      switch (node.tag) {
        case 'strong':
          spans.addAll(_inline(node.children, run.copyWith(bold: true)));
        case 'em':
          spans.addAll(_inline(node.children, run.copyWith(italic: true)));
        case 'code':
          spans.add(_span(node.textContent, run.copyWith(mono: true)));
        case 'mark':
          spans.addAll(_inline(node.children, run.copyWith(highlight: true)));
        case 'sup':
          spans.addAll(_inline(node.children, run.copyWith(script: 1)));
        case 'sub':
          spans.addAll(_inline(node.children, run.copyWith(script: -1)));
        case 'br':
          spans.add(_span('\n', run));
        default:
          spans.add(_span(node.textContent, run));
      }
    }
    return spans;
  }

  /// One run, set in the face its own script needs.
  pw.TextSpan _span(String text, _Run run) {
    // A script sits a third of the size above the line, or a little below
    // it; PDF space has y upward.
    final shift = switch (run.script) {
      > 0 => _scriptSize(run) * 0.5,
      < 0 => -_scriptSize(run) * 0.2,
      _ => 0.0,
    };
    return pw.TextSpan(text: text, style: _style(text, run), baseline: shift);
  }

  double _scriptSize(_Run run) => run.script == 0 ? fontSize : fontSize * 0.7;

  /// Marker-pen yellow behind a highlighted run.
  static final pw.BoxDecoration _highlight = pw.BoxDecoration(
    color: PdfColor.fromHex('#FFF59D'),
  );

  pw.TextStyle _style(String text, _Run run) {
    final size = _scriptSize(run);
    final background = run.highlight ? _highlight : null;
    if (run.mono) {
      return pw.TextStyle(
        font: fonts.mono,
        fontSize: size,
        color: run.color,
        background: background,
      );
    }

    final latin = run.bold
        ? fonts.latinBold
        : (run.italic ? fonts.latinItalic : fonts.latin);
    final arabic = run.bold ? fonts.arabicBold : fonts.arabic;
    final rtl = _isArabic(text);

    return pw.TextStyle(
      font: rtl ? arabic : latin,
      fontFallback: [if (rtl) latin else arabic],
      fontSize: size,
      fontWeight: run.bold ? pw.FontWeight.bold : null,
      fontStyle: run.italic ? pw.FontStyle.italic : null,
      color: run.color,
      background: background,
    );
  }
}

/// One section of a note, as it goes to paper.
class PrintableNoteSection {
  final String title;
  final String narrative;

  const PrintableNoteSection({required this.title, required this.narrative});
}

/// A whole note as an A4 PDF: who it is about and who wrote it, then each
/// section's narrative rendered from the same Markdown the screen shows.
///
/// The header is not decoration. A page that leaves the building without the
/// patient on it, or without saying whether it was signed, is a page that can
/// be filed against the wrong person or acted on as final when it is a draft.
Future<Uint8List> clinicalNotePdf({
  required String title,
  required String patientLine,
  required String authorLine,
  required String statusLine,
  required List<PrintableNoteSection> sections,
}) async {
  final fonts = await MarkdownPdfFonts.load();

  pw.Widget heading(String text, double size, {PdfColor? color}) {
    final rtl = _isArabic(text);
    return pw.Container(
      alignment: rtl ? pw.Alignment.centerRight : pw.Alignment.centerLeft,
      child: pw.Text(
        text,
        textDirection: rtl ? pw.TextDirection.rtl : pw.TextDirection.ltr,
        style: pw.TextStyle(
          font: rtl ? fonts.arabic : fonts.latin,
          fontFallback: [if (rtl) fonts.latin else fonts.arabic],
          fontSize: size,
          color: color,
        ),
      ),
    );
  }

  final doc = pw.Document(title: title, creator: FacilityIdentity.currentName);
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(36),
      build: (_) => [
        pw.Text(
          title,
          style: pw.TextStyle(font: fonts.latinBold, fontSize: 18),
        ),
        pw.SizedBox(height: 4),
        heading(patientLine, 12),
        heading(authorLine, 10, color: PdfColors.grey700),
        heading(statusLine, 10, color: PdfColors.grey700),
        pw.Divider(),
        for (final section in sections) ...[
          pw.SizedBox(height: 6),
          pw.Text(
            section.title,
            style: pw.TextStyle(font: fonts.latinBold, fontSize: 12),
          ),
          pw.SizedBox(height: 4),
          if (section.narrative.trim().isEmpty)
            pw.Text(
              'Nothing recorded.',
              style: pw.TextStyle(
                font: fonts.latinItalic,
                fontSize: 10,
                color: PdfColors.grey700,
              ),
            )
          else
            ...ClinicalMarkdownPdf.blocks(section.narrative, fonts: fonts),
        ],
      ],
    ),
  );
  return doc.save();
}

/// Opens the system print dialog for a note.
Future<void> printClinicalNote({
  required String title,
  required String patientLine,
  required String authorLine,
  required String statusLine,
  required List<PrintableNoteSection> sections,
}) async {
  await Printing.layoutPdf(
    name: title,
    onLayout: (_) => clinicalNotePdf(
      title: title,
      patientLine: patientLine,
      authorLine: authorLine,
      statusLine: statusLine,
      sections: sections,
    ),
  );
}
