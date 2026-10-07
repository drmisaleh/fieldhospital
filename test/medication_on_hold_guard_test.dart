import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/medication_controller.dart';

void main() {
  group('Medication On-Hold Guard & Resume Backfill Tests', () {
    late MockDatabaseService db;
    late MedicationController medCtrl;

    setUp(() {
      Get.reset();
      Get.testMode = true;
      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      medCtrl = Get.put<MedicationController>(MedicationController());
      medCtrl.bindEncounter(patientId: 'pat_1', encounterId: 'enc_1');
    });

    test('recordAdministration throws MedicationOnHoldException when order is on hold without override', () async {
      final now = DateTime.now();
      final heldOrder = MedicationOrder(
        id: 'ord_held_1',
        patientId: 'pat_1',
        encounterId: 'enc_1',
        planId: 'plan_1',
        medicationId: 'Ceftriaxone',
        medicationName: 'Ceftriaxone',
        dose: '2',
        unit: 'g',
        route: 'IV',
        status: MedicationOrderStatus.onHold,
        instructions: 'Hold due to impending surgery',
        startAt: now.subtract(const Duration(hours: 12)),
        createdAt: now.subtract(const Duration(hours: 12)),
        updatedAt: now,
      );
      medCtrl.orders.assignAll([heldOrder]);

      expect(
        () => medCtrl.recordAdministration(
          medicationOrderId: heldOrder.id,
          patientId: 'pat_1',
          encounterId: 'enc_1',
          doseGiven: '2',
          routeUsed: 'IV',
          status: AdministrationStatus.given,
        ),
        throwsA(isA<MedicationOnHoldException>()),
      );
    });

    test('recordAdministration succeeds with overrideHold and logs holdOverride action', () async {
      final now = DateTime.now();
      final heldOrder = MedicationOrder(
        id: 'ord_held_2',
        patientId: 'pat_1',
        encounterId: 'enc_1',
        planId: 'plan_1',
        medicationId: 'Morphine',
        medicationName: 'Morphine',
        dose: '5',
        unit: 'mg',
        route: 'IV',
        status: MedicationOrderStatus.onHold,
        startAt: now.subtract(const Duration(hours: 6)),
        createdAt: now.subtract(const Duration(hours: 6)),
        updatedAt: now,
      );
      // In the database too: it is the database that checks the hold and
      // writes the override record (record_medication_administration).
      await db.createMedicationOrder(heldOrder);
      medCtrl.orders.assignAll([heldOrder]);

      final marId = await medCtrl.recordAdministration(
        medicationOrderId: heldOrder.id,
        patientId: 'pat_1',
        encounterId: 'enc_1',
        doseGiven: '5',
        routeUsed: 'IV',
        status: AdministrationStatus.given,
        overrideHold: true,
        overrideReason: 'Verbal order by Dr. House for severe breakthrough pain',
      );

      expect(marId, isNotEmpty);
      final logs = await db.getMedicationOrderActionsStream(heldOrder.id).first;
      expect(logs.any((l) => l.actionType == MedicationOrderActionType.holdOverride), isTrue);
      final overrideLog = logs.firstWhere((l) => l.actionType == MedicationOrderActionType.holdOverride);
      expect(overrideLog.reason, contains('Dr. House'));
    });

    test('Resuming medication autofills past scheduled occurrences during hold duration to HELD', () async {
      final now = DateTime.now();
      final order = MedicationOrder(
        id: 'ord_resume_1',
        patientId: 'pat_1',
        encounterId: 'enc_1',
        planId: 'plan_1',
        medicationId: 'Gentamicin',
        medicationName: 'Gentamicin',
        dose: '80',
        unit: 'mg',
        route: 'IV',
        status: MedicationOrderStatus.onHold,
        startAt: now.subtract(const Duration(hours: 18)),
        createdAt: now.subtract(const Duration(hours: 18)),
        updatedAt: now,
      );
      await db.createMedicationOrder(order);
      medCtrl.orders.assignAll([order]);

      // Seed 2 past scheduled occurrences during the hold window
      final occ1 = DoseOccurrence(
        id: 'occ_1',
        medicationOrderId: order.id,
        patientId: 'pat_1',
        encounterId: 'enc_1',
        scheduledDateTime: now.subtract(const Duration(hours: 12)),
        dose: '80',
        doseUnit: 'mg',
        route: 'IV',
        status: DoseOccurrenceStatus.scheduled,
        createdAt: now.subtract(const Duration(hours: 18)),
      );
      final occ2 = DoseOccurrence(
        id: 'occ_2',
        medicationOrderId: order.id,
        patientId: 'pat_1',
        encounterId: 'enc_1',
        scheduledDateTime: now.subtract(const Duration(hours: 4)),
        dose: '80',
        doseUnit: 'mg',
        route: 'IV',
        status: DoseOccurrenceStatus.scheduled,
        createdAt: now.subtract(const Duration(hours: 18)),
      );
      medCtrl.occurrences.assignAll([occ1, occ2]);
      await db.saveDoseOccurrences([occ1, occ2]);

      // Stage and commit RESUME
      medCtrl.stageResume(
        order: order,
        clinicianName: 'Dr. Watson',
        clinicianId: 'dr_watson',
        notes: 'Patient lab results cleared, resuming schedule',
      );

      final planId = await medCtrl.commitStagedMedicationPlan(
        planTitle: 'Resume Antibiotics Plan',
      );
      expect(planId, isNotEmpty);

      // Verify order is now active
      final orders = await db.getMedicationOrdersForEncounterOnce('enc_1');
      final resumedOrder = orders.firstWhere((o) => o.id == order.id);
      expect(resumedOrder.status, equals(MedicationOrderStatus.active));

      // Verify occurrences during hold window are updated to held
      final allOccs = (await db.getDoseOccurrencesForEncounterStream('enc_1').first)
          .where((o) => o.medicationOrderId == order.id)
          .toList();
      final heldOccs = allOccs.where((o) => o.status == DoseOccurrenceStatus.held).toList();
      expect(heldOccs.length, equals(2));
      expect(heldOccs.map((o) => o.id), containsAll(['occ_1', 'occ_2']));

      // Verify automated MAR records were created
      final marRecords = (await db.getMedicationAdministrationsForEncounterStream('enc_1').first)
          .where((m) => m.medicationOrderId == order.id)
          .toList();
      expect(marRecords.length, equals(2));
      expect(marRecords.every((m) => m.status == AdministrationStatus.held), isTrue);
      expect(marRecords.first.reasonNotGiven, contains('Medication was on hold'));
      expect(marRecords.first.notes, contains('Automatically documented as held'));
    });
  });
}
