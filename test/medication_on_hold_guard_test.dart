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

    test('Resuming marks the doses due since the hold as held, and no others', () async {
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
      // Held ten hours ago.
      await db.logMedicationOrderAction(MedicationOrderActionLog(
        id: '',
        medicationOrderId: order.id,
        medicationName: order.medicationName,
        actionType: MedicationOrderActionType.hold,
        performedAt: now.subtract(const Duration(hours: 10)),
        reason: 'Creatinine rising',
      ));

      DoseOccurrence occ(String id, Duration ago) => DoseOccurrence(
            id: id,
            medicationOrderId: order.id,
            patientId: 'pat_1',
            encounterId: 'enc_1',
            scheduledDateTime: now.subtract(ago),
            dose: '80',
            doseUnit: 'mg',
            route: 'IV',
            status: DoseOccurrenceStatus.scheduled,
            createdAt: now.subtract(const Duration(hours: 18)),
          );
      // Missed before the hold, and due during it.
      final before = occ('occ_before', const Duration(hours: 12));
      final during = occ('occ_during', const Duration(hours: 4));
      medCtrl.occurrences.assignAll([before, during]);
      await db.saveDoseOccurrences([before, during]);

      medCtrl.stageResume(
        order: order,
        clinicianName: 'Dr. Watson',
        clinicianId: 'dr_watson',
        notes: 'Patient lab results cleared, resuming schedule',
      );
      final planId = await medCtrl.commitStagedMedicationPlan(planTitle: 'Resume Antibiotics Plan');
      expect(planId, isNotEmpty);

      final orders = await db.getMedicationOrdersForEncounterOnce('enc_1');
      expect(orders.firstWhere((o) => o.id == order.id).status, MedicationOrderStatus.active);

      final byId = {
        for (final o in await db.getDoseOccurrencesForEncounterStream('enc_1').first) o.id: o.status,
      };
      expect(byId['occ_during'], DoseOccurrenceStatus.held);
      expect(byId['occ_before'], DoseOccurrenceStatus.scheduled,
          reason: 'missed before the hold: still missed, not "held by clinician"');

      // No dose record is invented for a dose nobody charted.
      final marRecords = (await db.getMedicationAdministrationsForEncounterStream('enc_1').first)
          .where((m) => m.medicationOrderId == order.id);
      expect(marRecords, isEmpty);
    });
  });
}
