import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../../data/models/prescription_sheet.dart';

/// Arabic script: a line with any in it reads right to left.
final _arabicScript = RegExp(r'[؀-ۿݐ-ݿࢠ-ࣿﭐ-﷿ﹰ-﻿]');

bool _isArabic(String text) => _arabicScript.hasMatch(text);

/// [sheet] as an A4 PDF, in English and Arabic: the patient, then each
/// medicine, numbered.
///
/// The pdf package joins Arabic letters and orders a line right to left
/// only when Arabic is the line's own font, not a fallback. So a line with
/// Arabic in it is set in Noto Naskh Arabic (bundled in assets/fonts, SIL
/// OFL 1.1, so printing works offline), falling back to Helvetica for any
/// Latin, right to left against the right margin; any other line is set in
/// Helvetica, falling back to Noto Naskh.
Future<Uint8List> prescriptionPdf(PrescriptionSheet sheet) async {
  final arabic = pw.Font.ttf(await rootBundle.load('assets/fonts/NotoNaskhArabic-Regular.ttf'));
  final arabicBold = pw.Font.ttf(await rootBundle.load('assets/fonts/NotoNaskhArabic-Bold.ttf'));
  final latin = pw.Font.helvetica();
  final latinBold = pw.Font.helveticaBold();
  final latinItalic = pw.Font.helveticaOblique();

  pw.TextStyle style(double size, {required bool rtl, bool bold = false, bool italic = false, PdfColor? color}) {
    final latinFont = bold ? latinBold : (italic ? latinItalic : latin);
    final arabicFont = bold ? arabicBold : arabic;
    return pw.TextStyle(
      font: rtl ? arabicFont : latinFont,
      fontFallback: [if (rtl) latinFont else arabicFont],
      fontSize: size,
      color: color,
    );
  }

  pw.Widget line(String text, double size, {bool bold = false, bool italic = false, PdfColor? color}) {
    final rtl = _isArabic(text);
    return pw.Container(
      alignment: rtl ? pw.Alignment.centerRight : pw.Alignment.centerLeft,
      child: pw.Text(
        text,
        style: style(size, rtl: rtl, bold: bold, italic: italic, color: color),
        textDirection: rtl ? pw.TextDirection.rtl : pw.TextDirection.ltr,
      ),
    );
  }

  const muted = PdfColors.grey700;

  pw.Widget item(int n, PrescriptionSheetItem item) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 6),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            line('$n. ${item.medicine}', 13, bold: true),
            line(item.howToTake, 12),
            if (item.howToTakeAr.isNotEmpty) line(item.howToTakeAr, 12),
            if (item.course.isNotEmpty) line(item.course, 12),
            if (item.courseAr.isNotEmpty) line(item.courseAr, 12),
            line(item.supply, 10, color: muted),
            if (item.supplyAr.isNotEmpty) line(item.supplyAr, 10, color: muted),
            if (item.instructions != null) line(item.instructions!, 11, italic: true),
          ],
        ),
      );

  final doc = pw.Document(title: 'Prescription', creator: 'ICRC Field Hospital');
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(36),
      build: (_) => [
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text('Prescription', style: style(22, rtl: false, bold: true)),
            pw.Text(
              PrescriptionSheet.titleAr,
              style: style(22, rtl: true, bold: true),
              textDirection: pw.TextDirection.rtl,
            ),
          ],
        ),
        pw.SizedBox(height: 6),
        line(sheet.patientName, 14, bold: true),
        if (sheet.patientDetails.isNotEmpty) line(sheet.patientDetails, 10, color: muted),
        if (sheet.visit.isNotEmpty) line(sheet.visit, 10, color: muted),
        line(sheet.printedLine, 10, color: muted),
        pw.Divider(),
        if (sheet.items.isEmpty) ...[
          line('No medicines are prescribed.', 12),
          line(PrescriptionSheet.noneAr, 12),
        ],
        for (var i = 0; i < sheet.items.length; i++) item(i + 1, sheet.items[i]),
      ],
    ),
  );
  return doc.save();
}

/// Opens the system's print dialog for [sheet].
Future<void> printPrescriptionSheet(PrescriptionSheet sheet) async {
  await Printing.layoutPdf(name: 'Prescription - ${sheet.patientName}', onLayout: (_) => prescriptionPdf(sheet));
}
