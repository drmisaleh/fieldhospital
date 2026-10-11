import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:fieldhospital/data/services/facility_identity.dart';

import '../../../../data/models/medical_record_number.dart';
import '../../../../data/models/pharmacy_discharges.dart';
import '../../../../data/models/pharmacy_stock.dart';
import '../../../../data/models/prescription_sheet.dart';
import '../../patient/widgets/prescription_print.dart';

/// What goes on the box a medicine goes home in: who it is for - name and
/// record number, the one the wristband carries - what it is,
/// how to take it in words a patient can follow (in English and Arabic, not
/// the prescriber's "PO · Q6H"), how much is in it, and when it was given.
class DispensingLabel {
  final String patientName;

  /// Null when the patient's number has not reached this device: the label
  /// prints without one rather than with a placeholder.
  final String? mrn;
  final String medicine;
  final String howToTake;
  final String howToTakeAr;
  final String course;
  final String quantity;
  final DateTime dispensedAt;

  const DispensingLabel({
    required this.patientName,
    this.mrn,
    required this.medicine,
    required this.howToTake,
    this.howToTakeAr = '',
    this.course = '',
    required this.quantity,
    required this.dispensedAt,
  });

  /// The label for [line]'s supplies, given to [patientName].
  factory DispensingLabel.of(TakeHomeLine line, {required String patientName, String? mrn}) {
    final o = line.order;
    return DispensingLabel(
      patientName: patientName,
      mrn: mrn,
      medicine: [o.medicationName, if (o.formulation != null) o.formulation!].join(' '),
      howToTake: PrescriptionSheet.howToTake(o),
      howToTakeAr: PrescriptionSheet.howToTakeAr(o),
      course: PrescriptionSheet.courseOf(o),
      quantity: '${stockQty(line.quantity)} ${line.unit}'.trim(),
      dispensedAt: line.supplies.isEmpty ? DateTime.now() : line.supplies.last.dispensedAt,
    );
  }
}

/// One label a page, 80 by 50 mm: a label printer's roll.
Future<Uint8List> dispensingLabelsPdf(List<DispensingLabel> labels) async {
  final t = await BilingualPdf.load();
  const mm = PdfPageFormat.mm;
  final doc = pw.Document(title: 'Dispensing labels', creator: FacilityIdentity.currentName);
  for (final l in labels) {
    doc.addPage(pw.Page(
      pageFormat: const PdfPageFormat(80 * mm, 50 * mm, marginAll: 3 * mm),
      build: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          t.line(l.medicine, 10, bold: true),
          t.line(l.howToTake, 9),
          if (l.howToTakeAr.isNotEmpty) t.line(l.howToTakeAr, 9),
          if (l.course.isNotEmpty) t.line(l.course, 8),
          pw.Spacer(),
          t.line(l.patientName, 8, bold: true),
          t.line([if (l.mrn != null) MedicalRecordNumber.label(l.mrn), l.quantity].join(' · '), 8, bold: true),
          t.line('${FacilityIdentity.currentName} pharmacy · ${DateFormat('d MMM yyyy').format(l.dispensedAt)}', 7,
              color: BilingualPdf.muted),
        ],
      ),
    ));
  }
  return doc.save();
}

/// Opens the system's print dialog for [labels].
Future<void> printDispensingLabels(List<DispensingLabel> labels) async {
  if (labels.isEmpty) return;
  await Printing.layoutPdf(name: 'Labels - ${labels.first.patientName}', onLayout: (_) => dispensingLabelsPdf(labels));
}
