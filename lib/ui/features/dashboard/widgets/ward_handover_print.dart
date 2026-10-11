import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:fieldhospital/data/services/facility_identity.dart';

import '../../../../data/models/ward_board.dart';
import '../../patient/widgets/prescription_print.dart';

/// One patient's lines on a ward's handover sheet.
typedef WardHandoverEntry = ({String patient, WardSbar sbar});

/// A ward's handover as a printed sheet: the latest note handed over, then
/// each patient's Situation, Background, Assessment and Recommendation. The
/// "Print Handover Sheet" button used to say it was generating one and
/// print nothing.
Future<Uint8List> wardHandoverPdf({
  required String ward,
  required List<WardHandoverEntry> entries,
  required DateTime printedAt,
  WardHandover? latestNote,
}) async {
  final t = await BilingualPdf.load();
  final doc = pw.Document(title: 'Ward handover', creator: FacilityIdentity.currentName);
  pw.Widget cell(String text, {bool bold = false}) =>
      pw.Padding(padding: const pw.EdgeInsets.all(3), child: t.line(text, 8, bold: bold));
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4.landscape,
    margin: const pw.EdgeInsets.all(24),
    header: (_) => pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        t.line('${FacilityIdentity.currentName} - Ward handover - $ward', 13, bold: true),
        t.line(
          'Printed ${DateFormat('d MMM yyyy HH:mm').format(printedAt)} · ${entries.length} patient(s)',
          9,
          color: BilingualPdf.muted,
        ),
        pw.SizedBox(height: 8),
      ],
    ),
    build: (_) => [
      if (latestNote != null) ...[
        t.line(
          'Handed over ${DateFormat('d MMM HH:mm').format(latestNote.writtenAt)} by ${latestNote.writtenByName}',
          9,
          bold: true,
        ),
        t.line(latestNote.note, 9),
        pw.SizedBox(height: 10),
      ],
      pw.Table(
        border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.5),
        columnWidths: const {
          0: pw.FlexColumnWidth(2.2),
          1: pw.FlexColumnWidth(2.4),
          2: pw.FlexColumnWidth(2.4),
          3: pw.FlexColumnWidth(2.4),
        },
        children: [
          pw.TableRow(children: [
            cell('Situation', bold: true),
            cell('Background', bold: true),
            cell('Assessment', bold: true),
            cell('Recommendation', bold: true),
          ]),
          for (final e in entries)
            pw.TableRow(children: [
              cell(e.sbar.situation),
              cell(e.sbar.background),
              cell(e.sbar.assessment),
              cell(e.sbar.recommendation),
            ]),
        ],
      ),
    ],
  ));
  return doc.save();
}

/// Opens the system's print dialog for a ward's handover sheet.
Future<void> printWardHandover({
  required String ward,
  required List<WardHandoverEntry> entries,
  required DateTime printedAt,
  WardHandover? latestNote,
}) =>
    Printing.layoutPdf(
      name: 'Handover $ward ${DateFormat('yyyy-MM-dd HHmm').format(printedAt)}',
      onLayout: (_) => wardHandoverPdf(ward: ward, entries: entries, printedAt: printedAt, latestNote: latestNote),
    );
