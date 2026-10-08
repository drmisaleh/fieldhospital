// The paper an outpatient takes home (Epic's After Visit Summary): when to
// come back, allergies, diagnoses, medicines with how to take them, tests
// and instructions, in English and Arabic.

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/patient_allergy.dart';
import 'package:icrc_fieldhospital/data/models/visit_summary_sheet.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/opd/visit_summary_print.dart';

final _at = DateTime(2026, 10, 6, 10);

MedicationOrder _rx({
  String id = 'rx1',
  String name = 'Amoxicillin',
  MedicationOrderKind kind = MedicationOrderKind.prescription,
}) =>
    MedicationOrder(
      id: id,
      patientId: 'p1',
      encounterId: 'e1',
      planId: '',
      medicationId: name,
      medicationName: name,
      dose: '500',
      unit: 'mg',
      route: 'PO',
      schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 8),
      course: const MedicationCourse(kind: CourseKind.duration, durationDays: 7),
      startAt: _at,
      createdAt: _at,
      updatedAt: _at,
      orderKind: kind,
      supplySource: kind == MedicationOrderKind.prescription ? PrescriptionSupply.pharmacy : null,
    );

void main() {
  group('the sheet', () {
    test('says what is known of the allergies, and never leaves them out', () {
      expect(
        VisitSummarySheet.allergyLines(PatientAllergyStatus.hasAllergies, ['Penicillin', 'Sulfa']),
        ('Allergic to: Penicillin, Sulfa', 'لديك حساسية من المواد المذكورة أعلاه.'),
      );
      expect(VisitSummarySheet.allergyLines(PatientAllergyStatus.nkda, const []).$1,
          'No known drug allergies');
      expect(VisitSummarySheet.allergyLines(PatientAllergyStatus.unknown, const []).$1,
          startsWith('Allergies not recorded'));
    });

    test('the return visit, in English and Arabic', () {
      final r = VisitSummaryBooked(
        DateTime(2026, 10, 7, 8, 30),
        clinicName: 'Surgical OPD',
        location: 'Block B',
      );
      expect(VisitSummarySheet.returnLine(r), 'Wednesday 7 Oct 2026 at 08:30, Surgical OPD (Block B)');
      // No Latin in the Arabic line: the PDF would set it backwards.
      expect(VisitSummarySheet.returnLineAr(r), 'الأربعاء 7 أكتوبر 2026 الساعة 08:30');
      expect(VisitSummarySheet.returnLine(VisitSummaryBooked(DateTime(2026, 10, 7, 8, 30))),
          'Wednesday 7 Oct 2026 at 08:30');
    });

    test('takes home prescriptions only, and lists each diagnosis and test once', () {
      final sheet = VisitSummarySheet.build(
        patientName: 'Amina',
        allergyStatus: PatientAllergyStatus.nkda,
        diagnoses: ['Wound infection', ' Wound infection ', ''],
        prescriptions: [_rx(), _rx(id: 'ward', name: 'Ceftriaxone', kind: MedicationOrderKind.administered)],
        tests: ['CBC', 'CBC', 'X-ray left leg'],
        instructions: '  ',
        nextVisit: const VisitSummaryAsNeeded(),
        printedAt: _at,
      );
      expect(sheet.diagnoses, ['Wound infection']);
      expect(sheet.medicines.map((m) => m.medicine), ['Amoxicillin']);
      expect(sheet.medicines.single.howToTake, '500 mg by mouth, every 8 hours');
      expect(sheet.tests, ['CBC', 'X-ray left leg']);
      expect(sheet.instructions, isNull);

      final text = sheet.text;
      expect(text, contains(VisitSummarySheet.asNeeded));
      expect(text, contains(VisitSummarySheet.asNeededAr));
      // The return comes first, before the allergies and the medicines.
      expect(text.indexOf('Next visit'), lessThan(text.indexOf('Allergies')));
      expect(text.indexOf('Allergies'), lessThan(text.indexOf('Medicines')));
      expect(text, isNot(contains('Instructions')));
    });

    test('renders to a PDF with the bundled Arabic font', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final bytes = await visitSummaryPdf(
        VisitSummarySheet.build(
          patientName: 'أمينة',
          allergyStatus: PatientAllergyStatus.hasAllergies,
          allergyEntries: const ['Penicillin'],
          diagnoses: const ['Wound infection'],
          prescriptions: [_rx()],
          tests: const ['CBC'],
          instructions: 'Keep the dressing dry.',
          nextVisit: VisitSummaryBooked(DateTime(2026, 10, 7, 8, 30), clinicName: 'Surgical OPD'),
          printedAt: _at,
        ),
      );
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    });
  });

  group('read from the visit', () {
    late MockDatabaseService db;

    setUp(() {
      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
    });
    tearDown(Get.reset);

    final patient = Patient(
      id: 'p1',
      mrn: '10000011',
      name: 'Amina',
      nationalId: '123456789',
      dateOfBirth: DateTime(1990, 1, 1),
      gender: Gender.female,
      phoneNumbers: const [],
      createdAt: _at,
      updatedAt: _at,
      allergies: 'Penicillin',
      allergyStatus: PatientAllergyStatus.hasAllergies,
    );

    test('the record number heads the line under the name', () {
      expect(
        visitSummaryPatientDetails(patient, icrcId: 'ICRC-7'),
        'MRN 10000011 · Age ${patient.ageString} · Female · ICRC ICRC-7',
      );
      // Not yet on this device: no placeholder on the patient's paper.
      expect(
        visitSummaryPatientDetails(Patient.fromMap(patient.toMap()..remove('mrn'))),
        'Age ${patient.ageString} · Female',
      );
    });

    test('the booked return, the prescriptions and tests given, not those cancelled', () async {
      final returnAt = DateTime(2026, 10, 20, 8, 30);
      final followUpId = await db.addEncounter(ClinicalService(
        id: 'ret',
        patientId: 'p1',
        type: ServiceType.opd,
        timestamp: returnAt,
        isAdmissionScheduled: true,
        clinicName: 'Surgical OPD',
      ));
      final visitId = await db.addEncounter(ClinicalService(
        id: 'visit',
        patientId: 'p1',
        type: ServiceType.opd,
        timestamp: _at,
        dischargeDateTime: _at.add(const Duration(minutes: 30)),
        clinicName: 'Surgical OPD',
        followUpEncounterId: followUpId,
      ));
      LabActionOrder lab(String id, String status, String test) => LabActionOrder(
            id: id,
            patientId: 'p1',
            encounterId: visitId,
            planId: '',
            createdAt: _at,
            updatedAt: _at,
            status: status,
            tests: [test],
          );
      await db.placeOrders(patientId: 'p1', encounterId: visitId, actions: [
        MedicationActionOrder.fromMedicationOrder(_rx().copyWith(encounterId: visitId)),
        lab('l1', 'ordered', 'CBC'),
        lab('l2', 'cancelled', 'Malaria RDT'),
      ]);

      final sheet = await loadOpdVisitSummary(
        patient: patient,
        encounterId: visitId,
        diagnoses: const ['Wound infection'],
      );
      expect(sheet.patientDetails, startsWith('MRN 10000011 · Age '));
      expect(sheet.nextVisit, isA<VisitSummaryBooked>());
      expect((sheet.nextVisit! as VisitSummaryBooked).at, returnAt);
      expect(sheet.medicines.map((m) => m.medicine), ['Amoxicillin']);
      expect(sheet.tests.join(' '), contains('CBC'));
      expect(sheet.tests.join(' '), isNot(contains('Malaria')));
      expect(sheet.allergies, 'Allergic to: Penicillin');
      expect(sheet.diagnoses, ['Wound infection']);
    });
  });
}
