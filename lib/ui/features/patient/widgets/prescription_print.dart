import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:fieldhospital/data/services/facility_identity.dart';

import '../../../../data/models/prescription_sheet.dart';

/// Arabic script: a line with any in it reads right to left.
final _arabicScript = RegExp(r'[؀-ۿݐ-ݿࢠ-ࣿﭐ-﷿ﹰ-﻿]');

bool _isArabic(String text) => _arabicScript.hasMatch(text);

String _mirrorBrackets(String text) => text.replaceAllMapped(
      RegExp(r'[()]'),
      (m) => m[0] == '(' ? ')' : '(',
    );

/// Type for the papers a patient takes away, in English and Arabic.
///
/// The pdf package joins Arabic letters and orders a line right to left
/// only when Arabic is the line's own font, not a fallback. So a line with
/// Arabic in it is set in Noto Naskh Arabic (bundled in assets/fonts, SIL
/// OFL 1.1, so printing works offline), falling back to Helvetica for any
/// Latin, right to left against the right margin; any other line is set in
/// Helvetica, falling back to Noto Naskh.
class BilingualPdf {
  final pw.Font _arabic;
  final pw.Font _arabicBold;
  final pw.Font _latin = pw.Font.helvetica();
  final pw.Font _latinBold = pw.Font.helveticaBold();
  final pw.Font _latinItalic = pw.Font.helveticaOblique();

  BilingualPdf._(this._arabic, this._arabicBold);

  static Future<BilingualPdf> load() async => BilingualPdf._(
        pw.Font.ttf(await rootBundle.load('assets/fonts/NotoNaskhArabic-Regular.ttf')),
        pw.Font.ttf(await rootBundle.load('assets/fonts/NotoNaskhArabic-Bold.ttf')),
      );

  static const muted = PdfColors.grey700;

  pw.TextStyle style(double size, {required bool rtl, bool bold = false, bool italic = false, PdfColor? color}) {
    final latinFont = bold ? _latinBold : (italic ? _latinItalic : _latin);
    final arabicFont = bold ? _arabicBold : _arabic;
    return pw.TextStyle(
      font: rtl ? arabicFont : latinFont,
      fontFallback: [if (rtl) latinFont else arabicFont],
      fontSize: size,
      color: color,
    );
  }

  /// [text] on a line of its own, against the margin its script reads from.
  ///
  /// The pdf package lays a right-to-left line out without mirroring its
  /// brackets, so "(حتى 13 أكتوبر)" printed with them facing outwards; they
  /// are swapped first. It also sets any Latin in such a line backwards,
  /// which is why the Arabic lines carry none.
  pw.Widget line(String text, double size, {bool bold = false, bool italic = false, PdfColor? color}) {
    final rtl = _isArabic(text);
    return pw.Container(
      alignment: rtl ? pw.Alignment.centerRight : pw.Alignment.centerLeft,
      child: pw.Text(
        rtl ? _mirrorBrackets(text) : text,
        style: style(size, rtl: rtl, bold: bold, italic: italic, color: color),
        textDirection: rtl ? pw.TextDirection.rtl : pw.TextDirection.ltr,
      ),
    );
  }

  /// A title in English at the left and in Arabic at the right.
  pw.Widget heading(String english, String arabic, double size) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(english, style: style(size, rtl: false, bold: true)),
          pw.Text(arabic, style: style(size, rtl: true, bold: true), textDirection: pw.TextDirection.rtl),
        ],
      );

  /// Medicine [n] of a sheet: what, how to take it, for how long, from where.
  pw.Widget medicine(int n, PrescriptionSheetItem item) => pw.Padding(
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
}

/// [sheet] as an A4 PDF, in English and Arabic: the patient, then each
/// medicine, numbered.
Future<Uint8List> prescriptionPdf(PrescriptionSheet sheet) async {
  final t = await BilingualPdf.load();
  const muted = BilingualPdf.muted;

  final doc = pw.Document(title: 'Prescription', creator: FacilityIdentity.currentName);
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(36),
      build: (_) => [
        t.heading('Prescription', PrescriptionSheet.titleAr, 22),
        pw.SizedBox(height: 6),
        t.line(sheet.patientName, 14, bold: true),
        if (sheet.patientDetails.isNotEmpty) t.line(sheet.patientDetails, 10, color: muted),
        if (sheet.visit.isNotEmpty) t.line(sheet.visit, 10, color: muted),
        t.line(sheet.printedLine, 10, color: muted),
        pw.Divider(),
        if (sheet.items.isEmpty) ...[
          t.line('No medicines are prescribed.', 12),
          t.line(PrescriptionSheet.noneAr, 12),
        ],
        for (var i = 0; i < sheet.items.length; i++) t.medicine(i + 1, sheet.items[i]),
      ],
    ),
  );
  return doc.save();
}

/// Opens the system's print dialog for [sheet].
Future<void> printPrescriptionSheet(PrescriptionSheet sheet) async {
  await Printing.layoutPdf(name: 'Prescription - ${sheet.patientName}', onLayout: (_) => prescriptionPdf(sheet));
}
