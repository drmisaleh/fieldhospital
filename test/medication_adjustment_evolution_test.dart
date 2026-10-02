import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/medication_scheduler_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/medication_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Medication Adjustment Evolution Tests', () {
    test('calculateRecommendedNextDoseTime determines accurate transition intervals', () {
      final refNow = DateTime(2026, 8, 25, 15, 30);
      final lastGivenAt = DateTime(2026, 8, 25, 12, 0); // 12:00

      // 1. Order with TID schedule (8-hour interval)
      final tidOrder = MedicationOrder(
        id: 'ord_tid',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: 'Amoxicillin',
        medicationName: 'Amoxicillin',
        dose: '500',
        unit: 'mg',
        route: 'Oral',
        schedule: const MedicationSchedule(kind: ScheduleKind.daily, timesPerDay: 3, clockTimes: ['08:00', '14:00', '20:00']),
        startAt: DateTime(2026, 8, 25, 8, 0),
        createdAt: DateTime(2026, 8, 25, 8, 0),
        updatedAt: DateTime(2026, 8, 25, 8, 0),
      );

      final recTid = MedicationSchedulerService.calculateRecommendedNextDoseTime(
        order: tidOrder,
        lastAdministeredTime: lastGivenAt,
        now: refNow,
      );

      expect(recTid.recommendedTime, equals(DateTime(2026, 8, 25, 20, 0))); // 12:00 + 8h = 20:00
      expect(recTid.explanation, contains('8h interval'));
      expect(recTid.explanation, contains('12:00'));
      expect(recTid.explanation, contains('20:00'));

      // 2. Order with BID / Q12H schedule
      final bidOrder = tidOrder.copyWith(
        schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 12),
      );
      final recBid = MedicationSchedulerService.calculateRecommendedNextDoseTime(
        order: bidOrder,
        lastAdministeredTime: lastGivenAt,
        now: refNow,
      );
      expect(recBid.recommendedTime, equals(DateTime(2026, 8, 26, 0, 0))); // 12:00 + 12h = 00:00 next day
      expect(recBid.explanation, contains('12h interval'));

      // 3. No prior dose: suggests start from upcoming hour
      final recNoPrior = MedicationSchedulerService.calculateRecommendedNextDoseTime(
        order: tidOrder,
        lastAdministeredTime: null,
        now: refNow,
      );
      expect(recNoPrior.recommendedTime.hour, equals(16));
    });

    test('Staging adjustments with fast-pick structured reasons and diffs works cleanly in MedicationController', () async {
      Get.reset();
      Get.testMode = true;
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);

      final medCtrl = Get.put<MedicationController>(MedicationController());
      medCtrl.bindEncounter(patientId: 'p_evolve', encounterId: 'e_evolve');

      final now = DateTime(2026, 8, 25, 14, 0);

      final originalOrder = MedicationOrder(
        id: 'ord_evolve_1',
        patientId: 'p_evolve',
        encounterId: 'e_evolve',
        planId: 'seed_plan',
        medicationId: 'Ceftriaxone',
        medicationName: 'Ceftriaxone',
        dose: '1',
        unit: 'g',
        route: 'IV',
        schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 24),
        status: MedicationOrderStatus.active,
        startAt: now,
        createdAt: now,
        updatedAt: now,
      );
      medCtrl.orders.assignAll([originalOrder]);
      // The database holds the order being changed, as the chart's does:
      // the commit refuses a change to one it cannot find.
      await db.createMedicationOrder(originalOrder);

      // Stage an adjustment with structured reason: Renal adjustment
      final adjustedOrder = originalOrder.copyWith(
        dose: '500',
        unit: 'mg',
        version: 2,
      );

      medCtrl.stageAdjust(
        originalOrder: originalOrder,
        newOrder: adjustedOrder,
        adjustmentReason: 'Dose adjusted for renal function (eGFR/CrCl)',
      );

      expect(medCtrl.stagedChanges.length, equals(1));
      final staged = medCtrl.stagedChanges.first;
      expect(staged.reason, equals('Dose adjusted for renal function (eGFR/CrCl)'));
      expect(staged.changes?['Dose']?['from'], equals('1 g'));
      expect(staged.changes?['Dose']?['to'], equals('500 mg'));

      // Commit into a unified ClinicalPlan
      final planId = await medCtrl.commitStagedMedicationPlan(
        planTitle: 'Renal Dose Titration Round',
      );

      expect(planId, isNotEmpty);
      expect(medCtrl.stagedChanges.isEmpty, isTrue);

      final plans = await db.getPlansForEncounterStream('e_evolve').first;
      expect(plans.length, equals(1));
      expect(plans.first.title, equals('Renal Dose Titration Round'));

      final actions = await db.getActionsForPlanStream(planId).first;
      expect(actions.length, equals(1));
      final medAction = actions.first as MedicationActionOrder;
      expect(medAction.orderType, equals('adjust'));
      expect(medAction.medication, equals('Ceftriaxone'));
    });
  });
}
