import 'dart:typed_data';

import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:fieldhospital/data/services/facility_identity.dart';

import '../../../../../data/models/clinical_action_models.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/patient.dart';
import '../../../../../data/models/visit_summary_sheet.dart';
import '../../../../../data/services/database_service.dart';
import '../../../../widgets/allergy_banner_chip.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../../controllers/patient_controller.dart';
import '../prescription_print.dart';

/// Orders that never went ahead, and are left off the patient's paper.
const _notGiven = {'cancelled', 'discontinued', 'withdrawn', 'rejected'};

/// The line under the patient's name: the record number first - the one
/// the wristband and the chart carry, and the one to quote at the next
/// visit - then age, sex and the visit's visit number. A patient whose
/// number has not reached this device prints without one.
String visitSummaryPatientDetails(Patient patient, {String? visitId}) => [
      if (patient.mrn != null) patient.mrnLabel,
      'Age ${patient.ageString}',
      patient.gender.displayName,
      if (visitId != null) 'Visit $visitId',
    ].join(' · ');

/// The summary of outpatient visit [encounterId] for [patient], read from
/// the database as it stands: the visit, its return visit, and its orders.
/// [diagnoses] are the visit's, by name.
Future<VisitSummarySheet> loadOpdVisitSummary({
  required Patient patient,
  required String encounterId,
  Iterable<String> diagnoses = const [],
}) async {
  final db = Get.find<DatabaseService>();
  final encounters = await db.getEncountersStream(patient.id).first;
  final visit = encounters.firstWhereOrNull((e) => e.id == encounterId);
  final actions = (await db.getActionsForEncounterStream(encounterId).first)
      .where((a) => !_notGiven.contains(a.status.toLowerCase()))
      .toList();

  final clinics = Get.isRegistered<PatientController>()
      ? Get.find<PatientController>().outpatientClinics
      : const [];
  String? locationOf(String? clinicId) =>
      clinics.firstWhereOrNull((c) => c.id == clinicId)?.location;

  final disposition = (actions.whereType<DispositionActionOrder>().toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt)))
      .firstOrNull;
  final followUp = encounters.firstWhereOrNull(
    (e) => e.id == visit?.followUpEncounterId && e.opdState != OpdVisitState.cancelled,
  );
  final VisitSummaryReturn? nextVisit = followUp != null
      ? VisitSummaryBooked(
          followUp.bookedFor ?? followUp.timestamp,
          clinicName: followUp.clinicName,
          location: locationOf(followUp.clinicId),
        )
      : switch (disposition?.disposition) {
          EncounterDisposition.scheduleOpd when disposition!.followUpDate != null =>
            VisitSummaryBooked(
              disposition.followUpDate!,
              clinicName: disposition.targetClinicName,
              location: locationOf(disposition.targetClinicId),
            ),
          EncounterDisposition.dischargeHome => const VisitSummaryAsNeeded(),
          _ => null,
        };

  // The tests ordered for the return visit, held until it is checked in.
  final nextVisitTests = followUp == null
      ? const <String>[]
      : [
          for (final a in await db.getActionsForEncounterStream(followUp.id).first)
            if (a.isHeld && a.releaseOn == 'arrival') '${a.title} (at your next visit)',
        ];

  final auth = Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;
  final attending = visit?.attendingId == null
      ? null
      : auth?.getUserName(visit!.attendingId, fallback: '');

  return VisitSummarySheet.build(
    patientName: patient.name,
    patientDetails: visitSummaryPatientDetails(patient, visitId: visit?.visitId),
    visitLine: [
      if (visit?.clinicName?.isNotEmpty == true) visit!.clinicName!,
      if (visit != null) DateFormat('EEE d MMM yyyy').format(visit.timestamp),
      if (attending?.isNotEmpty == true) attending!,
    ].join(' · '),
    allergyStatus: patient.allergyStatus,
    allergyEntries: AllergyBannerChip.entriesOf(patient.allergies),
    diagnoses: diagnoses,
    prescriptions: actions.whereType<MedicationActionOrder>().map((a) => a.toMedicationOrder()),
    tests: [
      for (final a in actions)
        if (a is LabActionOrder || a is RadiologyActionOrder) a.title,
      ...nextVisitTests,
    ],
    instructions: disposition?.execution?.instructions ?? disposition?.instructions,
    nextVisit: nextVisit,
    printedBy: auth?.user.value?.name,
    printedAt: DateTime.now(),
  );
}

/// [sheet] as an A4 PDF, in English and Arabic: the return visit first,
/// then the allergies, what was found, the medicines, the tests and the
/// instructions.
Future<Uint8List> visitSummaryPdf(VisitSummarySheet sheet) async {
  final t = await BilingualPdf.load();
  const muted = BilingualPdf.muted;

  pw.Widget section(String english, String arabic, List<pw.Widget> body) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 12),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [t.heading(english, arabic, 14), pw.SizedBox(height: 4), ...body],
        ),
      );

  final next = sheet.nextVisit;
  final doc = pw.Document(title: 'Visit Summary', creator: FacilityIdentity.currentName);
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(36),
      build: (_) => [
        t.heading('Visit Summary', VisitSummarySheet.titleAr, 22),
        pw.SizedBox(height: 6),
        t.line(sheet.patientName, 14, bold: true),
        if (sheet.patientDetails.isNotEmpty) t.line(sheet.patientDetails, 10, color: muted),
        if (sheet.visitLine.isNotEmpty) t.line(sheet.visitLine, 10, color: muted),
        t.line(sheet.printedLine, 10, color: muted),
        pw.Divider(),
        if (next != null)
          pw.Container(
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(border: pw.Border.all(width: 1.5)),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                t.heading('Next visit', VisitSummarySheet.nextVisitAr, 14),
                pw.SizedBox(height: 4),
                ...switch (next) {
                  VisitSummaryBooked() => [
                      t.line(VisitSummarySheet.returnLine(next), 13, bold: true),
                      t.line(VisitSummarySheet.returnLineAr(next), 13, bold: true),
                    ],
                  VisitSummaryAsNeeded() => [
                      t.line(VisitSummarySheet.asNeeded, 12),
                      t.line(VisitSummarySheet.asNeededAr, 12),
                    ],
                },
              ],
            ),
          ),
        section('Allergies', VisitSummarySheet.allergiesTitleAr, [
          t.line(sheet.allergies, 12, bold: true),
          if (sheet.allergiesAr.isNotEmpty) t.line(sheet.allergiesAr, 12, bold: true),
        ]),
        if (sheet.diagnoses.isNotEmpty)
          section('Diagnosis', VisitSummarySheet.diagnosesAr, [
            for (final d in sheet.diagnoses) t.line(d, 12),
          ]),
        if (sheet.medicines.isNotEmpty)
          section('Medicines', VisitSummarySheet.medicinesAr, [
            for (var i = 0; i < sheet.medicines.length; i++) t.medicine(i + 1, sheet.medicines[i]),
          ]),
        if (sheet.tests.isNotEmpty)
          section('Tests ordered', VisitSummarySheet.testsAr, [
            for (final test in sheet.tests) t.line(test, 12),
          ]),
        if (sheet.instructions != null)
          section('Instructions', VisitSummarySheet.instructionsAr, [
            t.line(sheet.instructions!, 12),
          ]),
        pw.SizedBox(height: 16),
        pw.Divider(),
        t.line(VisitSummarySheet.bringThis, 10, color: muted),
        t.line(VisitSummarySheet.bringThisAr, 10, color: muted),
      ],
    ),
  );
  return doc.save();
}

/// Builds the summary of outpatient visit [encounterId] and opens the
/// system's print dialog for it.
Future<void> printOpdVisitSummary({
  required Patient patient,
  required String encounterId,
  Iterable<String> diagnoses = const [],
}) async {
  final sheet = await loadOpdVisitSummary(
    patient: patient,
    encounterId: encounterId,
    diagnoses: diagnoses,
  );
  await Printing.layoutPdf(
    name: 'Visit Summary - ${sheet.patientName}',
    onLayout: (_) => visitSummaryPdf(sheet),
  );
}
