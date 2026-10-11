import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:fieldhospital/data/services/facility_identity.dart';

/// What goes on a printed consent form: the template's text in the
/// patient's language, who it is for, and the boxes to sign in.
class ConsentFormSheet {
  /// Printed large at the top, so the photograph of the signed form can be
  /// matched to its record.
  final String reference;
  final String language;
  final String title;
  final String body;
  final List<String> risks;
  final String patientName;
  final String? patientVisitId;
  final DateTime? dateOfBirth;
  final String procedureDescription;
  final String? interpreterName;
  final DateTime printedAt;

  const ConsentFormSheet({
    required this.reference,
    required this.language,
    required this.title,
    required this.body,
    required this.risks,
    required this.patientName,
    this.patientVisitId,
    this.dateOfBirth,
    required this.procedureDescription,
    this.interpreterName,
    required this.printedAt,
  });
}

/// Box labels in the form's language. A language not listed here prints
/// them in English only.
const _labels = <String, Map<String, String>>{
  'en': {
    'patient': 'Patient',
    'procedure': 'What is proposed',
    'risks': 'Risks explained to me (ticked by the clinician)',
    'decider': 'Patient, or the person deciding for them',
    'decider_hint': 'Name, and relationship to the patient if not the patient',
    'mark': 'Signature or thumbprint',
    'witness': 'Witness',
    'interpreter': 'Interpreter',
    'clinician': 'Clinician who explained',
    'name': 'Name',
    'date': 'Date and time',
    'refused': 'I do NOT agree (tick if refusing)',
  },
  'ar': {
    'patient': 'المريض',
    'procedure': 'الإجراء المقترح',
    'risks': 'المخاطر التي شُرحت لي (يضع الطبيب علامة عليها)',
    'decider': 'المريض، أو من يقرر نيابة عنه',
    'decider_hint': 'الاسم، وصلة القرابة بالمريض إن لم يكن المريض نفسه',
    'mark': 'التوقيع أو البصمة',
    'witness': 'الشاهد',
    'interpreter': 'المترجم',
    'clinician': 'الطبيب الذي قدّم الشرح',
    'name': 'الاسم',
    'date': 'التاريخ والوقت',
    'refused': 'أنا لا أوافق (ضع علامة في حال الرفض)',
  },
};

final _arabicScript = RegExp(r'[؀-ۿݐ-ݿࢠ-ࣿﭐ-﷿ﹰ-﻿]');

/// [sheet] as an A4 PDF. A line with Arabic in it is set right to left in
/// Noto Naskh Arabic (bundled, so printing works offline), as the
/// prescription sheet does; every label is in English and, where known,
/// the form's language.
Future<Uint8List> consentFormPdf(ConsentFormSheet sheet) async {
  final arabic = pw.Font.ttf(
    await rootBundle.load('assets/fonts/NotoNaskhArabic-Regular.ttf'),
  );
  final arabicBold = pw.Font.ttf(
    await rootBundle.load('assets/fonts/NotoNaskhArabic-Bold.ttf'),
  );
  final latin = pw.Font.helvetica();
  final latinBold = pw.Font.helveticaBold();
  const muted = PdfColors.grey700;
  final rtlForm = _arabicScript.hasMatch(sheet.title + sheet.body);

  pw.TextStyle style(
    double size, {
    required bool rtl,
    bool bold = false,
    PdfColor? color,
  }) {
    final latinFont = bold ? latinBold : latin;
    final arabicFont = bold ? arabicBold : arabic;
    return pw.TextStyle(
      font: rtl ? arabicFont : latinFont,
      fontFallback: [if (rtl) latinFont else arabicFont],
      fontSize: size,
      color: color,
      lineSpacing: 2,
    );
  }

  pw.Widget line(
    String text,
    double size, {
    bool bold = false,
    PdfColor? color,
  }) {
    final rtl = _arabicScript.hasMatch(text);
    return pw.Container(
      alignment: rtl ? pw.Alignment.centerRight : pw.Alignment.centerLeft,
      child: pw.Text(
        text,
        style: style(size, rtl: rtl, bold: bold, color: color),
        textDirection: rtl ? pw.TextDirection.rtl : pw.TextDirection.ltr,
        textAlign: rtl ? pw.TextAlign.right : pw.TextAlign.left,
      ),
    );
  }

  /// A label in English and, under it, in the form's language.
  List<pw.Widget> label(String key, {double size = 9}) {
    final en = _labels['en']![key]!;
    final local = sheet.language == 'en'
        ? null
        : _labels[sheet.language]?[key];
    return [
      line(en, size, color: muted),
      if (local != null) line(local, size, color: muted),
    ];
  }

  pw.Widget box({required List<pw.Widget> children, double height = 64}) =>
      pw.Container(
        height: height,
        padding: const pw.EdgeInsets.all(6),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: PdfColors.grey600, width: 0.8),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: children,
        ),
      );

  /// A signer: their name, the space to sign (taller where a thumbprint may
  /// go), and the date.
  pw.Widget signer(String who, {String? name, bool thumbprint = false}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.only(top: 8),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            ...label(who, size: 10),
            pw.SizedBox(height: 3),
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  flex: 3,
                  child: box(
                    children: [
                      ...label('name'),
                      if (name != null) line(name, 11, bold: true),
                    ],
                  ),
                ),
                pw.SizedBox(width: 6),
                pw.Expanded(
                  flex: 3,
                  child: box(height: thumbprint ? 84 : 64, children: label('mark')),
                ),
                pw.SizedBox(width: 6),
                pw.Expanded(flex: 2, child: box(children: label('date'))),
              ],
            ),
          ],
        ),
      );

  // The box leads the line: on the left in English, on the right in Arabic.
  pw.Widget tick(String text) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 2),
    child: pw.Directionality(
      textDirection: rtlForm ? pw.TextDirection.rtl : pw.TextDirection.ltr,
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Container(
            width: 10,
            height: 10,
            margin: const pw.EdgeInsets.only(top: 2, left: 4, right: 4),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey800, width: 0.8),
            ),
          ),
          pw.Expanded(child: line(text, 11)),
        ],
      ),
    ),
  );

  final dob = sheet.dateOfBirth;
  final doc = pw.Document(title: sheet.title, creator: FacilityIdentity.currentName);
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      header: (context) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            FacilityIdentity.currentName,
            style: style(9, rtl: false, color: muted),
          ),
          pw.Text(
            '${sheet.reference}   ${context.pageNumber}/${context.pagesCount}',
            style: style(10, rtl: false, bold: true),
          ),
        ],
      ),
      build: (_) => [
        pw.SizedBox(height: 6),
        line(sheet.title, 18, bold: true),
        pw.SizedBox(height: 2),
        pw.Text(sheet.reference, style: style(20, rtl: false, bold: true)),
        pw.SizedBox(height: 8),
        box(
          height: 58,
          children: [
            ...label('patient'),
            line(sheet.patientName, 12, bold: true),
            line(
              [
                ?sheet.patientVisitId,
                if (dob != null) DateFormat('dd MMM yyyy').format(dob),
              ].join('   '),
              10,
            ),
          ],
        ),
        pw.SizedBox(height: 8),
        ...label('procedure', size: 10),
        line(sheet.procedureDescription, 13, bold: true),
        pw.Divider(color: PdfColors.grey500),
        for (final para in sheet.body.split(RegExp(r'\n\s*\n')))
          if (para.trim().isNotEmpty)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 6),
              child: line(para.trim(), 11.5),
            ),
        if (sheet.risks.isNotEmpty) ...[
          pw.SizedBox(height: 4),
          ...label('risks', size: 10),
          for (final r in sheet.risks) tick(r),
        ],
        pw.SizedBox(height: 6),
        tick(
          [
            _labels['en']!['refused']!,
            if (sheet.language != 'en') ?_labels[sheet.language]?['refused'],
          ].join(' / '),
        ),
        pw.Divider(color: PdfColors.grey500),
        signer('decider', thumbprint: true),
        ...label('decider_hint', size: 8),
        signer('witness'),
        signer('interpreter', name: sheet.interpreterName),
        signer('clinician'),
        pw.SizedBox(height: 8),
        pw.Text(
          'Printed ${DateFormat('dd MMM yyyy HH:mm').format(sheet.printedAt)}. '
          'Photograph every page into the record under ${sheet.reference}.',
          style: style(8, rtl: false, color: muted),
        ),
      ],
    ),
  );
  return doc.save();
}

/// Opens the system's print dialog for [sheet].
Future<void> printConsentForm(ConsentFormSheet sheet) => Printing.layoutPdf(
  name: '${sheet.reference} - ${sheet.patientName}',
  onLayout: (_) => consentFormPdf(sheet),
);
