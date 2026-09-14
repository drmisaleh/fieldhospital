import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../../data/models/prescription_sheet.dart';

/// [sheet] as an A4 PDF: the patient, then each medicine, numbered.
Future<Uint8List> prescriptionPdf(PrescriptionSheet sheet) {
  final doc = pw.Document(title: 'Prescription', creator: 'ICRC Field Hospital');
  final muted = pw.TextStyle(fontSize: 10, color: PdfColors.grey700);
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(36),
      build: (_) => [
        pw.Text('Prescription', style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 6),
        pw.Text(sheet.patientName, style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
        if (sheet.patientDetails.isNotEmpty) pw.Text(sheet.patientDetails, style: muted),
        if (sheet.visit.isNotEmpty) pw.Text(sheet.visit, style: muted),
        pw.Text(sheet.printedLine, style: muted),
        pw.Divider(),
        if (sheet.items.isEmpty) pw.Text('No medicines are prescribed.'),
        for (var i = 0; i < sheet.items.length; i++) _item(i + 1, sheet.items[i], muted),
      ],
    ),
  );
  return doc.save();
}

pw.Widget _item(int n, PrescriptionSheetItem item, pw.TextStyle muted) => pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 6),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text('$n. ${item.medicine}', style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
          pw.Text(item.howToTake, style: pw.TextStyle(fontSize: 12)),
          if (item.course.isNotEmpty) pw.Text(item.course, style: pw.TextStyle(fontSize: 12)),
          pw.Text(item.supply, style: muted),
          if (item.instructions != null)
            pw.Text(item.instructions!, style: pw.TextStyle(fontSize: 11, fontStyle: pw.FontStyle.italic)),
        ],
      ),
    );

/// Opens the system's print dialog for [sheet].
Future<void> printPrescriptionSheet(PrescriptionSheet sheet) async {
  await Printing.layoutPdf(name: 'Prescription - ${sheet.patientName}', onLayout: (_) => prescriptionPdf(sheet));
}
