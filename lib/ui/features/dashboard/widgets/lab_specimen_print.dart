import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:fieldhospital/data/services/facility_identity.dart';

import '../../../../data/models/lab_worklist.dart';
import '../../../../data/models/patient.dart';
import '../../patient/widgets/prescription_print.dart';

/// What goes on a specimen tube: the accession number the bench matches
/// (advance_lab_specimen numbers a specimen when it is drawn,
/// 20261221200008), the patient's identifiers - name, record number, and
/// date of birth or age and sex - the tests, and when it was drawn. One
/// label a page, 50 by 25 mm: a label printer's roll.
Future<Uint8List> labTubeLabelsPdf(List<LabWorklistItem> items, {Map<String, Patient> patients = const {}}) async {
  final t = await BilingualPdf.load();
  const mm = PdfPageFormat.mm;
  final doc = pw.Document(title: 'Specimen labels', creator: FacilityIdentity.currentName);
  for (final i in items) {
    final r = i.request;
    doc.addPage(pw.Page(
      pageFormat: const PdfPageFormat(50 * mm, 25 * mm, marginAll: 1.5 * mm),
      build: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          t.line(r.accessionNumber ?? 'Not yet numbered', 10, bold: true),
          t.line(i.patientName, 8, bold: true),
          t.line(labPatientIdentifiers(patients[r.patientId]), 7),
          t.line(r.tests.join(', '), 7),
          pw.Spacer(),
          t.line(
            [
              if (i.priorityLabel != null) i.priorityLabel!,
              if (r.collectedAt != null) 'Drawn ${DateFormat('d MMM HH:mm').format(r.collectedAt!)}',
            ].join(' · '),
            6,
            color: BilingualPdf.muted,
          ),
        ],
      ),
    ));
  }
  return doc.save();
}

/// The second identifier on a label or a sheet: date of birth, else age
/// and sex. Never the name alone.
String labPatientIdentifier(Patient? p) {
  if (p == null) return '';
  final sex = switch (p.gender) {
    Gender.male => 'M',
    Gender.female => 'F',
    _ => '',
  };
  final born = p.dobIsEstimated ? 'age ${p.age}' : 'DOB ${DateFormat('d MMM yyyy').format(p.dateOfBirth)}';
  return [born, if (sex.isNotEmpty) sex].join(' · ');
}

/// What a tube label or a bench sheet prints under the name: the record
/// number the wristband carries (20261223100000), then [labPatientIdentifier].
/// A patient whose number has not reached this device yet prints without
/// one rather than with a placeholder on the tube.
String labPatientIdentifiers(Patient? p) {
  if (p == null) return '';
  return [if (p.mrn != null) p.mrnLabel, labPatientIdentifier(p)].join(' · ');
}

/// Opens the system's print dialog for [items]' tube labels.
Future<void> printLabTubeLabels(List<LabWorklistItem> items, {Map<String, Patient> patients = const {}}) async {
  if (items.isEmpty) return;
  await Printing.layoutPdf(
    name: 'Specimen labels - ${items.first.patientName}',
    onLayout: (_) => labTubeLabelsPdf(items, patients: patients),
  );
}

/// The bench's paper copy of what is open: one row an order, with the
/// accession number, the patient's two identifiers, the tests and where the
/// specimen has got to, and a column to write the result in. "Print Sheet"
/// used to show a message about the browser's print shortcut.
Future<Uint8List> labBenchSheetPdf(
  List<LabWorklistItem> items, {
  required DateTime printedAt,
  required String section,
  Map<String, Patient> patients = const {},
}) async {
  final t = await BilingualPdf.load();
  final doc = pw.Document(title: 'Laboratory bench sheet', creator: FacilityIdentity.currentName);
  pw.Widget cell(String text, {bool bold = false}) =>
      pw.Padding(padding: const pw.EdgeInsets.all(3), child: t.line(text, 8, bold: bold));
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4.landscape,
    margin: const pw.EdgeInsets.all(24),
    header: (_) => pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        t.line('${FacilityIdentity.currentName} - Laboratory bench sheet', 13, bold: true),
        t.line(
          'Printed ${DateFormat('d MMM yyyy HH:mm').format(printedAt)} · $section · ${items.length} order(s)',
          9,
          color: BilingualPdf.muted,
        ),
        pw.SizedBox(height: 8),
      ],
    ),
    build: (_) => [
      pw.Table(
        border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.5),
        columnWidths: const {
          0: pw.FlexColumnWidth(1.4),
          1: pw.FlexColumnWidth(2.2),
          2: pw.FlexColumnWidth(2.6),
          3: pw.FlexColumnWidth(1.2),
          4: pw.FlexColumnWidth(3),
        },
        children: [
          pw.TableRow(children: [
            cell('Accession', bold: true),
            cell('Patient', bold: true),
            cell('Tests', bold: true),
            cell('Stage', bold: true),
            cell('Result', bold: true),
          ]),
          for (final i in items)
            pw.TableRow(children: [
              cell(i.request.accessionNumber ?? '-'),
              cell([i.patientName, labPatientIdentifiers(patients[i.request.patientId])]
                  .where((s) => s.isNotEmpty)
                  .join('\n')),
              cell([if (i.priorityLabel != null) i.priorityLabel!, i.request.tests.join(', ')].join(' · ')),
              cell(i.stage.label),
              cell(''),
            ]),
        ],
      ),
    ],
  ));
  return doc.save();
}

/// Opens the system's print dialog for the bench sheet.
Future<void> printLabBenchSheet(
  List<LabWorklistItem> items, {
  required DateTime printedAt,
  required String section,
  Map<String, Patient> patients = const {},
}) =>
    Printing.layoutPdf(
      name: 'Bench sheet ${DateFormat('yyyy-MM-dd HHmm').format(printedAt)}',
      onLayout: (_) => labBenchSheetPdf(items, printedAt: printedAt, section: section, patients: patients),
    );
