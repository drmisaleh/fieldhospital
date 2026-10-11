import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:fieldhospital/data/services/facility_identity.dart';

import '../../patient/widgets/prescription_print.dart';

/// "1000 4213": eight digits read aloud in two halves.
String groupedMrn(String mrn) => mrn.length == 8 ? '${mrn.substring(0, 4)} ${mrn.substring(4)}' : mrn;

/// One pre-made MCI tag a page, 100 by 150 mm: the record number large, its
/// barcode and a QR code, and six stickers with the number for tubes and
/// forms. The number is the patient's MRN from the moment the tag is
/// scanned at intake (20261228300000), so nothing is typed in the rush.
Future<Uint8List> mciTagsPdf(List<String> mrns, {required String batchLabel}) async {
  final t = await BilingualPdf.load();
  const mm = PdfPageFormat.mm;
  final doc = pw.Document(title: 'MCI tags', creator: FacilityIdentity.currentName);
  for (final mrn in mrns) {
    doc.addPage(pw.Page(
      pageFormat: const PdfPageFormat(100 * mm, 150 * mm, marginAll: 5 * mm),
      build: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          t.line('${FacilityIdentity.currentName.toUpperCase()} · MCI TAG', 8, bold: true),
          t.line(batchLabel, 7),
          pw.SizedBox(height: 3 * mm),
          pw.Text(groupedMrn(mrn), textAlign: pw.TextAlign.center, style: t.style(30, rtl: false, bold: true)),
          pw.Text('MRN', textAlign: pw.TextAlign.center, style: t.style(8, rtl: false)),
          pw.SizedBox(height: 2 * mm),
          pw.SizedBox(
            height: 16 * mm,
            child: pw.BarcodeWidget(barcode: pw.Barcode.code128(), data: mrn, drawText: false),
          ),
          pw.SizedBox(height: 2 * mm),
          pw.Center(
            child: pw.SizedBox(
              width: 30 * mm,
              height: 30 * mm,
              child: pw.BarcodeWidget(barcode: pw.Barcode.qrCode(), data: mrn),
            ),
          ),
          pw.SizedBox(height: 2 * mm),
          t.line("Scan at arrival: this number becomes the patient's record number.", 7),
          pw.Spacer(),
          pw.GridView(
            crossAxisCount: 2,
            childAspectRatio: 0.32,
            children: [
              for (var i = 0; i < 6; i++)
                pw.Container(
                  margin: const pw.EdgeInsets.all(1 * mm),
                  padding: const pw.EdgeInsets.all(1 * mm),
                  decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.5)),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                    children: [
                      t.line('MRN ${groupedMrn(mrn)}', 7, bold: true),
                      pw.Expanded(
                        child: pw.BarcodeWidget(barcode: pw.Barcode.code128(), data: mrn, drawText: false),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    ));
  }
  return doc.save();
}

Future<void> printMciTags(List<String> mrns, {required String batchLabel}) => Printing.layoutPdf(
      name: 'MCI tags - $batchLabel',
      onLayout: (_) => mciTagsPdf(mrns, batchLabel: batchLabel),
    );
