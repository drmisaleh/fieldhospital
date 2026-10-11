import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:fieldhospital/data/services/facility_identity.dart';

import '../../../../data/models/patient.dart';
import '../../../../data/models/patient_allergy.dart';
import '../../../widgets/allergy_banner_chip.dart';
import '../../dashboard/widgets/lab_specimen_print.dart';
import 'prescription_print.dart';

/// What a patient's wristband says: two identifiers to check before any
/// drug, blood or procedure - the name, and the record number with its
/// barcode - then date of birth and sex, and the allergies.
///
/// The record number is the database's (20261223100000), never the UUID: a
/// band is read aloud and scanned against the chart, and a number with a
/// check digit is the one that survives both.
class WristbandContent {
  final String name;

  /// Date of birth (or age, when estimated) and sex, as the tube labels have.
  final String identifier;
  final String mrn;

  /// Every recorded allergy, never shortened; NKDA; or that nobody has asked.
  final String allergy;

  /// Printed inverted so it cannot be missed on a monochrome band.
  final bool allergyAlert;

  /// An unknown patient's band: their alias in capitals, UNIDENTIFIED, and a
  /// QR code of the record number beside the barcode, for a phone camera.
  final bool unidentified;

  const WristbandContent({
    required this.name,
    required this.identifier,
    required this.mrn,
    required this.allergy,
    required this.allergyAlert,
    this.unidentified = false,
  });

  /// "30-40 years" for an adult whose age is a guess; a child's guess is
  /// narrower, and said as one.
  static String ageRange(int age) {
    if (age < 18) return 'about $age years';
    final from = age ~/ 10 * 10;
    return '$from-${from + 10} years';
  }

  /// The band for [patient]. Null until the database has issued the record
  /// number: a band without one is a band nobody can scan.
  static WristbandContent? of(Patient patient) {
    final mrn = patient.mrn;
    if (mrn == null || mrn.isEmpty) return null;
    final entries = AllergyBannerChip.entriesOf(patient.allergies);
    final (allergy, alert) = switch (patient.allergyStatus) {
      PatientAllergyStatus.hasAllergies when entries.isNotEmpty =>
        ('ALLERGY: ${entries.join(', ')}', true),
      PatientAllergyStatus.nkda => ('NKDA', false),
      // Not recorded is not NKDA, and says so as loudly as an allergy.
      _ => ('ALLERGIES NOT RECORDED', true),
    };
    if (patient.isUnidentified) {
      final sex = switch (patient.gender) {
        Gender.male => 'MALE',
        Gender.female => 'FEMALE',
        Gender.other => 'SEX NOT KNOWN',
      };
      return WristbandContent(
        name: '${patient.name.toUpperCase()} · $sex',
        identifier: 'UNIDENTIFIED · ${ageRange(patient.age)} · '
            'arrived ${DateFormat('d MMM yyyy HH:mm').format(patient.createdAt)}',
        mrn: mrn,
        allergy: allergy,
        allergyAlert: alert,
        unidentified: true,
      );
    }
    return WristbandContent(
      name: patient.displayIdentifier,
      identifier: labPatientIdentifier(patient),
      mrn: mrn,
      allergy: allergy,
      allergyAlert: alert,
    );
  }
}

/// One band a page, 200 by 25 mm: the printable strip of an adult
/// thermal wristband.
Future<Uint8List> patientWristbandPdf(WristbandContent band) async {
  final t = await BilingualPdf.load();
  const mm = PdfPageFormat.mm;
  final doc = pw.Document(title: 'Wristband', creator: FacilityIdentity.currentName);
  doc.addPage(pw.Page(
    pageFormat: const PdfPageFormat(200 * mm, 25 * mm, marginAll: 2 * mm),
    build: (_) => pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Expanded(
          flex: 5,
          child: pw.Column(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              t.line(band.name, 11, bold: true),
              t.line(band.identifier, 8),
              t.line('MRN ${band.mrn}', 12, bold: true),
            ],
          ),
        ),
        pw.SizedBox(width: 3 * mm),
        pw.SizedBox(
          width: 42 * mm,
          child: pw.BarcodeWidget(
            barcode: pw.Barcode.code128(),
            data: band.mrn,
            drawText: false,
          ),
        ),
        if (band.unidentified) ...[
          pw.SizedBox(width: 2 * mm),
          pw.SizedBox(
            width: 21 * mm,
            child: pw.BarcodeWidget(barcode: pw.Barcode.qrCode(), data: band.mrn),
          ),
        ],
        pw.SizedBox(width: 3 * mm),
        pw.Expanded(
          flex: 4,
          child: pw.Container(
            padding: const pw.EdgeInsets.all(1.5 * mm),
            alignment: pw.Alignment.centerLeft,
            decoration: pw.BoxDecoration(
              color: band.allergyAlert ? PdfColors.black : null,
              border: pw.Border.all(),
            ),
            child: pw.Text(
              band.allergy,
              style: t.style(8, rtl: false, bold: true, color: band.allergyAlert ? PdfColors.white : null),
            ),
          ),
        ),
      ],
    ),
  ));
  return doc.save();
}

/// Opens the system's print dialog for [patient]'s wristband. Does nothing
/// until the record number is issued; the button that calls it says so.
Future<void> printPatientWristband(Patient patient) async {
  final band = WristbandContent.of(patient);
  if (band == null) return;
  await Printing.layoutPdf(
    name: 'Wristband - ${patient.name}',
    onLayout: (_) => patientWristbandPdf(band),
  );
}
