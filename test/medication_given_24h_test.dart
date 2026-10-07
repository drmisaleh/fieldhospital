// What was given of a drug in the last 24 hours, not what is planned: the
// ER's paracetamol counts on the ward's MAR, against the drug's ceiling
// across every form (DrugGivenIn24h).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/drug.dart';
import 'package:icrc_fieldhospital/data/models/drug_daily_total.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/encounter_medications_tab.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widgets/patient_scope.dart';

void main() {
  final now = DateTime.now();
  const paracetamol = Drug(id: 'd1', name: 'Paracetamol', maxDailyDose: 4, maxDailyDoseUnit: 'g');

  MedicationOrder order(
    String id, {
    String encounterId = 'e2',
    String name = 'Paracetamol',
    String dose = '1',
    String unit = 'g',
    String route = 'PO',
    MedicationSchedule schedule = const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 6),
  }) =>
      MedicationOrder(
        id: id,
        patientId: 'p1',
        encounterId: encounterId,
        planId: 'plan-$encounterId',
        medicationId: name,
        medicationName: name,
        dose: dose,
        unit: unit,
        route: route,
        schedule: schedule,
        startAt: now.subtract(const Duration(hours: 30)),
        createdAt: now,
        updatedAt: now,
      );

  MedicationAdministrationRecord dose(
    String orderId,
    Duration ago, {
    String encounterId = 'e2',
    String given = '1',
    String unit = 'g',
    AdministrationStatus status = AdministrationStatus.given,
  }) =>
      MedicationAdministrationRecord(
        id: '$orderId-${ago.inMinutes}',
        medicationOrderId: orderId,
        medicationName: 'Paracetamol',
        patientId: 'p1',
        encounterId: encounterId,
        administeredTime: now.subtract(ago),
        doseGiven: given,
        administeredDoseUnit: unit,
        status: status,
        createdAt: now.subtract(ago),
      );

  final ward = order('ward-po');
  final er = order('er-iv', encounterId: 'e1', dose: '1000', unit: 'mg', route: 'IV',
      schedule: const MedicationSchedule(kind: ScheduleKind.oneTime));

  group('the total given', () {
    test('counts every order and encounter of the drug, in its ceiling unit', () {
      final given = DrugGivenIn24h.of(
        ward,
        records: [
          dose('ward-po', const Duration(hours: 2)),
          dose('ward-po', const Duration(hours: 8)),
          dose('er-iv', const Duration(hours: 14), encounterId: 'e1', given: '1000', unit: 'mg'),
        ],
        orders: [ward, er],
        drugs: const [paracetamol],
        now: now,
      )!;
      expect(given.amount, 3);
      expect(given.byOtherOrders, 1);
      expect(given.isOver, isFalse);
      expect(given.label, 'Given in 24 h: 3 g of 4 g max, 1 g by other orders');
    });

    test('leaves out what is older than 24 hours, not given, or charted in error', () {
      final given = DrugGivenIn24h.of(
        ward,
        records: [
          dose('ward-po', const Duration(hours: 2)),
          dose('ward-po', const Duration(hours: 25)),
          dose('ward-po', const Duration(hours: 6), status: AdministrationStatus.held),
          dose('ward-po', const Duration(hours: 7), status: AdministrationStatus.enteredInError),
        ],
        orders: [ward],
        drugs: const [paracetamol],
        now: now,
      )!;
      expect(given.amount, 1);
      expect(given.doses, 1);
    });

    test('is over the ceiling past it', () {
      final given = DrugGivenIn24h.of(
        ward,
        records: [for (var h = 1; h <= 5; h++) dose('ward-po', Duration(hours: h * 4))],
        orders: [ward],
        drugs: const [paracetamol],
        now: now,
      )!;
      expect(given.amount, 5);
      expect(given.isOver, isTrue);
    });

    test('is nothing when nothing was given, and leaves other drugs out', () {
      final other = order('ibu', name: 'Ibuprofen', dose: '400', unit: 'mg');
      expect(
        DrugGivenIn24h.of(ward,
            records: [dose('ibu', const Duration(hours: 1), given: '400', unit: 'mg')],
            orders: [ward, other],
            drugs: const [paracetamol],
            now: now),
        isNull,
      );
    });

    test('a drug outside the formulary is matched by name, with no ceiling', () {
      final given = DrugGivenIn24h.of(
        ward,
        records: [dose('ward-po', const Duration(hours: 1)), dose('gone', const Duration(hours: 3))],
        orders: [ward],
        now: now,
      )!;
      expect(given.amount, 2, reason: "an order not loaded is read by its dose's name");
      expect(given.ceiling, isNull);
      expect(given.label, 'Given in 24 h: 2 g, 1 g by other orders');
    });

    test('a dose that does not convert is said, not added', () {
      final given = DrugGivenIn24h.of(
        ward,
        records: [dose('ward-po', const Duration(hours: 1)), dose('ward-po', const Duration(hours: 3), unit: 'tab')],
        orders: [ward],
        drugs: const [paracetamol],
        now: now,
      )!;
      expect(given.amount, 1);
      expect(given.label, endsWith('1 dose not counted'));
    });
  });

  testWidgets("the MAR row shows the ER's dose", (tester) async {
    Get.put<PatientRepository>(PatientRepository(MockDatabaseService()));
    Get.put(PatientSessionRegistry());
    addTearDown(Get.reset);
    Get.put<DatabaseService>(MockDatabaseService());
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    auth.user.value = UserProfile(uid: 'u1', name: 'Staff', email: 's@x.org', role: 'nurse');
    await tester.pump(const Duration(milliseconds: 500));
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final meds = PatientScope.medicationsFor('p1')..bindEncounter(patientId: 'p1', encounterId: 'e2');
    await tester.pumpWidget(GetMaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: PatientScope(
          patientId: 'p1',
          child: EncounterMedicationsTab(
            patient: Patient(
              id: 'p1',
              name: 'Amina',
              dateOfBirth: DateTime(1990),
              nationalId: 'N1',
              gender: Gender.female,
              phoneNumbers: const [],
              createdAt: now,
              updatedAt: now,
            ),
            encounter: ClinicalService(id: 'e2', patientId: 'p1', type: ServiceType.admission, timestamp: now),
            canEdit: true,
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    meds.orders.assignAll([ward]);
    meds.patientOrders.assignAll([ward, er]);
    meds.patientAdministrations.assignAll([
      dose('er-iv', const Duration(hours: 3), encounterId: 'e1', given: '1000', unit: 'mg'),
    ]);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('mar-given-24h-ward-po')), findsOneWidget);
    expect(find.textContaining('Given in 24 h: 1 g'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
