import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:fieldhospital/data/models/clinical_action_models.dart';
import 'package:fieldhospital/data/models/staged_medication_change.dart';
import 'package:fieldhospital/data/services/database_service.dart';
import 'package:fieldhospital/data/services/medication_scheduler_service.dart';
import 'package:fieldhospital/ui/features/patient/controllers/medication_controller.dart';

void main() {
  group('Medication Scheduler & Projection Tests', () {
    test('generateDailyTimeSlots generates initial slot for newly prescribed order starting today', () {
      final now = DateTime.now();
      final order = MedicationOrder(
        id: 'ord_1',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: 'Ceftriaxone',
        medicationName: 'Ceftriaxone',
        dose: '2',
        unit: 'g',
        route: 'IV',
        schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 24),
        startAt: now,
        createdAt: now,
        updatedAt: now,
      );

      final today = DateTime(now.year, now.month, now.day);
      final slots = MedicationSchedulerService.generateDailyTimeSlots(order, today);

      expect(slots, isNotEmpty);
      expect(slots.first, equals(now));
    });

    test('projectChart classifies PRN, STAT, and Continuous orders correctly', () {
      final now = DateTime.now();
      final scheduledOrder = MedicationOrder(
        id: 'ord_1',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: 'Amoxicillin',
        medicationName: 'Amoxicillin',
        dose: '500',
        unit: 'mg',
        route: 'PO',
        schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 12),
        startAt: now,
        createdAt: now,
        updatedAt: now,
      );

      final prnOrder = MedicationOrder(
        id: 'ord_2',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: 'Paracetamol',
        medicationName: 'Paracetamol',
        dose: '1',
        unit: 'g',
        route: 'IV',
        schedule: const MedicationSchedule(kind: ScheduleKind.prn, minIntervalMinutes: 240),
        startAt: now,
        createdAt: now,
        updatedAt: now,
      );

      final statOrder = MedicationOrder(
        id: 'ord_3',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: 'Adrenaline',
        medicationName: 'Adrenaline',
        dose: '1',
        unit: 'mg',
        route: 'IV',
        schedule: const MedicationSchedule(kind: ScheduleKind.oneTime),
        startAt: now,
        createdAt: now,
        updatedAt: now,
      );

      final continuousOrder = MedicationOrder(
        id: 'ord_4',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: 'Heparin',
        medicationName: 'Heparin',
        dose: '1000',
        unit: 'units/hr',
        route: 'IV',
        schedule: const MedicationSchedule(kind: ScheduleKind.continuous, infusionRate: '10 mL/hr'),
        startAt: now,
        createdAt: now,
        updatedAt: now,
      );

      final projection = MedicationSchedulerService.projectChart(
        orders: [scheduledOrder, prnOrder, statOrder, continuousOrder],
        marRecords: [],
        referenceTime: now,
      );

      expect(projection.activeOrders.length, equals(4));
      expect(projection.prnOrders.length, equals(1));
      expect(projection.prnOrders.first.id, equals('ord_2'));
      expect(projection.statOrders.length, equals(1));
      expect(projection.statOrders.first.id, equals('ord_3'));
      expect(projection.continuousOrders.length, equals(1));
      expect(projection.continuousOrders.first.id, equals('ord_4'));
    });

    test('ER Encounter enforces STAT scheduleType and priority for emergency orders', () {
      final now = DateTime.now();

      final erOrder = MedicationOrder(
        id: 'er_stat_1',
        patientId: 'p1',
        encounterId: 'e_er_1',
        planId: 'plan_er',
        medicationId: 'Morphine',
        medicationName: 'Morphine',
        dose: '5',
        unit: 'mg',
        route: 'IV',
        schedule: const MedicationSchedule(kind: ScheduleKind.oneTime),
        priority: ActionPriority.stat,
        startAt: now,
        createdAt: now,
        updatedAt: now,
      );

      expect(erOrder.scheduleType, equals(MedicationScheduleType.stat));
      expect(erOrder.frequency, equals('STAT'));
      expect(erOrder.isStat, isTrue);
      expect(erOrder.priority, equals(ActionPriority.stat));
    });

    test('MedicationActionOrder correctly infers adjust for adjusted orders with parentOrderId or version > 1', () {
      final now = DateTime.now();
      final adjustedOrder = MedicationOrder(
        id: 'ord_adj_1',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'session_plan_1',
        parentOrderId: 'ord_orig_1',
        version: 2,
        medicationId: 'Paracetamol',
        medicationName: 'Paracetamol',
        dose: '1000',
        unit: 'mg',
        route: 'Oral',
        schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 6),
        startAt: now,
        createdAt: now,
        updatedAt: now,
      );

      final action = MedicationActionOrder.fromMap(adjustedOrder.toMap(), docId: adjustedOrder.id);
      expect(action.orderType, equals('adjust'));
      expect(action.title, startsWith('ADJUST:'));
      expect(action.planId, equals('session_plan_1'));
    });

    // ER walkthrough, 2026-10-10: the order tracker said "by Clinician" under
    // every drug, the row's prescriber never read.
    test('a medication order read as an action names its prescriber', () {
      final action = MedicationActionOrder.fromMap(
        {'medicationName': 'Morphine', 'dose': '5', 'route': 'IV', 'prescribedById': 'doc-1'},
        docId: 'm1',
      );
      expect(action.requestedById, 'doc-1');
    });

    test('staging one drug in two formulary products keeps both orders', () {
      Get.reset();
      Get.testMode = true;
      Get.put<DatabaseService>(MockDatabaseService());
      final medCtrl = Get.put<MedicationController>(MedicationController());
      medCtrl.bindEncounter(patientId: 'pat_1', encounterId: 'enc_1');

      final now = DateTime.now();
      // A formulary pick is named by its generic name, which both share.
      MedicationOrder metronidazole({String? productId, required String route}) => MedicationOrder(
            id: '',
            patientId: 'pat_1',
            encounterId: 'enc_1',
            planId: '',
            medicationId: 'Metronidazole',
            medicationName: 'Metronidazole',
            drugProductId: productId,
            dose: '500',
            unit: 'mg',
            route: route,
            startAt: now,
            createdAt: now,
            updatedAt: now,
          );

      medCtrl.stageAdd(metronidazole(productId: 'dp_mtz_iv', route: 'IV'));
      medCtrl.stageAdd(metronidazole(productId: 'dp_mtz_po', route: 'PO'));
      expect(medCtrl.stagedChanges, hasLength(2));

      // The same product again replaces its staged order.
      medCtrl.stageAdd(metronidazole(productId: 'dp_mtz_iv', route: 'IV'));
      expect(medCtrl.stagedChanges, hasLength(2));

      // By name, the route tells two orders apart.
      medCtrl.stageAdd(metronidazole(route: 'PR'));
      expect(medCtrl.stagedChanges, hasLength(3));
    });

    test('Medication workspace combines START and ADJUST actions into a single session ClinicalPlan', () async {
      Get.reset();
      Get.testMode = true;
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);

      final medCtrl = Get.put<MedicationController>(MedicationController());
      medCtrl.bindEncounter(patientId: 'pat_1', encounterId: 'enc_1');

      final now = DateTime.now();

      // 1. Prescribe initial order (START)
      final order1 = MedicationOrder(
        id: '',
        patientId: 'pat_1',
        encounterId: 'enc_1',
        planId: '',
        medicationId: 'Ceftriaxone',
        medicationName: 'Ceftriaxone',
        dose: '2',
        unit: 'g',
        route: 'IV',
        schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 24),
        startAt: now,
        createdAt: now,
        updatedAt: now,
      );
      final id1 = await medCtrl.prescribeMedication(order1);

      // Session plan should now be established
      expect(medCtrl.sessionPlanId, isNotEmpty);
      final sessionPlanId = medCtrl.sessionPlanId!;

      // 2. Adjust regimen of order1 (ADJUST)
      final createdOrder1 = (await db.getMedicationOrdersForEncounterOnce('enc_1')).firstWhere((o) => o.id == id1);
      final adjustedOrder = createdOrder1.copyWith(
        dose: '1',
        version: 2,
      );
      final id2 = await medCtrl.modifyRegimen(
        originalOrderId: id1,
        newOrder: adjustedOrder,
        effectiveDate: now,
        adjustmentReason: 'Dose reduction',
      );

      // 3. Prescribe second order (START)
      final order2 = MedicationOrder(
        id: '',
        patientId: 'pat_1',
        encounterId: 'enc_1',
        planId: '',
        medicationId: 'Paracetamol',
        medicationName: 'Paracetamol',
        dose: '1000',
        unit: 'mg',
        route: 'Oral',
        schedule: const MedicationSchedule(kind: ScheduleKind.prn, minIntervalMinutes: 360),
        startAt: now,
        createdAt: now,
        updatedAt: now,
      );
      final id3 = await medCtrl.prescribeMedication(order2);

      // Verify all orders are linked to the exact same session plan ID
      final orders = await db.getMedicationOrdersForEncounterOnce('enc_1');
      final newOrdersInPlan = orders.where((o) => o.planId == sessionPlanId).toList();
      expect(newOrdersInPlan.length, equals(3)); // order1, order1-adjusted, order2

      // Verify only ONE plan was created for the encounter
      final plans = await db.getPlansForEncounterStream('enc_1').first;
      expect(plans.length, equals(1));
      expect(plans.first.id, equals(sessionPlanId));

      // Verify actions stream for that plan yields all 3 actions grouped together
      final actions = await db.getActionsForPlanStream(sessionPlanId).first;
      expect(actions.length, equals(3));
      expect(actions.any((a) => a.id == id1 && a is MedicationActionOrder && a.orderType == 'add'), isTrue);
      expect(actions.any((a) => a.id == id2 && a is MedicationActionOrder && a.orderType == 'adjust'), isTrue);
      expect(actions.any((a) => a.id == id3 && a is MedicationActionOrder && a.orderType == 'add'), isTrue);
    });

    test('Staged medication workflow allows staging multiple changes, removing items, and confirming into a unified ClinicalPlan', () async {
      Get.reset();
      Get.testMode = true;
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);

      final medCtrl = Get.put<MedicationController>(MedicationController());
      medCtrl.bindEncounter(patientId: 'pat_stage', encounterId: 'enc_stage');

      final now = DateTime.now();

      // Seed an existing active order in the DB
      final existingOrder = MedicationOrder(
        id: 'ord_exist_1',
        patientId: 'pat_stage',
        encounterId: 'enc_stage',
        planId: 'plan_seed',
        medicationId: 'Metformin',
        medicationName: 'Metformin',
        dose: '500',
        unit: 'mg',
        route: 'Oral',
        schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 12),
        status: MedicationOrderStatus.active,
        startAt: now,
        createdAt: now,
        updatedAt: now,
      );
      await db.createMedicationOrder(existingOrder);

      // 1. Stage a START action
      final newOrder = MedicationOrder(
        id: '',
        patientId: 'pat_stage',
        encounterId: 'enc_stage',
        planId: '',
        medicationId: 'Amoxicillin',
        medicationName: 'Amoxicillin',
        dose: '500',
        unit: 'mg',
        route: 'Oral',
        schedule: const MedicationSchedule(kind: ScheduleKind.daily, timesPerDay: 3, clockTimes: ['08:00', '14:00', '20:00']),
        startAt: now,
        createdAt: now,
        updatedAt: now,
      );
      medCtrl.stageStart(newOrder);

      // 2. Stage an ADJUST action on existing order
      final adjustedOrder = existingOrder.copyWith(
        dose: '1000',
        version: 2,
      );
      medCtrl.stageAdjust(
        originalOrder: existingOrder,
        newOrder: adjustedOrder,
        adjustmentReason: 'Dose titration for glycemic control',
      );

      // 3. Stage a STOP action on a second distinct medication order
      final existingOrder2 = existingOrder.copyWith(
        id: 'ord_exist_2',
        medicationId: 'Ciprofloxacin',
        medicationName: 'Ciprofloxacin',
      );
      medCtrl.stageStop(
        order: existingOrder2,
        clinicianName: 'Dr. Physician',
        reason: 'Switching therapy',
      );

      expect(medCtrl.stagedChanges.length, equals(3));

      // 4. Test removing the STOP action from staging
      final stopItem = medCtrl.stagedChanges.firstWhere((c) => c.changeType == StagedMedicationChangeType.stop);
      medCtrl.removeStagedChange(stopItem.id);
      expect(medCtrl.stagedChanges.length, equals(2));

      // 5. Confirm & commit the staged changes into a unified ClinicalPlan
      final planId = await medCtrl.commitStagedMedicationPlan(
        planTitle: 'Morning Ward Round Medication Plan',
        summary: 'Started Amoxicillin and titrated Metformin.',
      );

      // Staged changes should now be cleared
      expect(medCtrl.stagedChanges.isEmpty, isTrue);
      expect(planId, isNotEmpty);

      // Verify the plan in DB
      final plans = await db.getPlansForEncounterStream('enc_stage').first;
      expect(plans.length, equals(1));
      expect(plans.first.id, equals(planId));

      // Verify that all committed actions are linked to the unified plan
      final actions = await db.getActionsForPlanStream(planId).first;
      expect(actions.length, equals(2));
      expect(actions.any((a) => a is MedicationActionOrder && a.orderType == 'add' && a.medication == 'Amoxicillin'), isTrue);
      expect(actions.any((a) => a is MedicationActionOrder && a.orderType == 'adjust' && a.medication == 'Metformin'), isTrue);
    });

    test('stageAdjust preserves edited first dose startAt and reflects change in computeDiff', () {
      final now = DateTime(2026, 8, 24, 8, 0);
      final newFirstDoseTime = DateTime(2026, 8, 24, 14, 30);

      final original = MedicationOrder(
        id: 'ord_adj_1',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: 'Ceftriaxone',
        medicationName: 'Ceftriaxone',
        dose: '1',
        unit: 'g',
        route: 'IV',
        schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 12),
        startAt: now,
        createdAt: now,
        updatedAt: now,
      );

      final adjusted = original.copyWith(
        startAt: newFirstDoseTime,
        version: 2,
      );

      final diff = original.computeDiff(adjusted);
      expect(diff.containsKey('First Dose / Start Time'), isTrue);
      expect(diff['First Dose / Start Time']!['from'], contains('08:00'));
      expect(diff['First Dose / Start Time']!['to'], contains('14:30'));

      final medCtrl = MedicationController();
      medCtrl.orders.assignAll([original]);

      medCtrl.stageAdjust(
        originalOrder: original,
        newOrder: adjusted,
      );

      expect(medCtrl.stagedChanges.length, equals(1));
      final staged = medCtrl.stagedChanges.first;
      expect(staged.newOrder!.startAt, equals(newFirstDoseTime));
      expect(staged.effectiveDate, equals(newFirstDoseTime));
    });

    test('commitStagedMedicationPlan generates clinical narrative summary automatically similar to Action Center', () async {
      await Get.delete<DatabaseService>(force: true);
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);

      final medCtrl = MedicationController();
      medCtrl.bindEncounter(patientId: 'p_narrative', encounterId: 'e_narrative');

      final now = DateTime(2026, 8, 24, 9, 0);
      final newOrder = MedicationOrder(
        id: 'ord_start',
        patientId: 'p_narrative',
        encounterId: 'e_narrative',
        planId: '',
        medicationId: 'Ceftriaxone',
        medicationName: 'Ceftriaxone',
        dose: '2',
        unit: 'g',
        route: 'IV',
        schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 24),
        startAt: now,
        createdAt: now,
        updatedAt: now,
      );
      medCtrl.stageStart(newOrder);

      final existingOrder = MedicationOrder(
        id: 'ord_adj',
        patientId: 'p_narrative',
        encounterId: 'e_narrative',
        planId: 'seed_plan',
        medicationId: 'Metformin',
        medicationName: 'Metformin',
        dose: '500',
        unit: 'mg',
        route: 'PO',
        schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 12),
        startAt: now,
        createdAt: now,
        updatedAt: now,
      );
      medCtrl.orders.assignAll([existingOrder]);
      // The database holds the order being changed, as the chart's does:
      // the commit refuses a change to one it cannot find.
      await db.createMedicationOrder(existingOrder);

      final adjustedOrder = existingOrder.copyWith(
        dose: '1000',
        version: 2,
      );
      medCtrl.stageAdjust(
        originalOrder: existingOrder,
        newOrder: adjustedOrder,
      );

      final planId = await medCtrl.commitStagedMedicationPlan(
        planTitle: 'Morning Medication Round',
        // Omitting summary so it defaults to generated clinical narrative
      );

      expect(planId, isNotEmpty);
      final plans = await db.getPlansForEncounterStream('e_narrative').first;
      expect(plans.length, equals(1));
      final plan = plans.first;
      expect(plan.summary, contains('Plan: Medication orders:'));
      expect(plan.summary, contains('ADD Ceftriaxone 2 g IV Q24H'));
      expect(plan.summary, contains('ADJUST Metformin to 1000 mg PO BID'));
    });

    test('Staged medication workflow supports PRN medications and generates proper narrative', () async {
      Get.reset();
      Get.testMode = true;
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);

      final medCtrl = Get.put<MedicationController>(MedicationController());
      medCtrl.bindEncounter(patientId: 'p_prn_stage', encounterId: 'e_prn_stage');

      final now = DateTime.now();

      // 1. Stage a PRN START order
      final prnOrder = MedicationOrder(
        id: '',
        patientId: 'p_prn_stage',
        encounterId: 'e_prn_stage',
        planId: '',
        medicationId: 'Paracetamol',
        medicationName: 'Paracetamol',
        dose: '1000',
        unit: 'mg',
        route: 'Oral',
        schedule: const MedicationSchedule(
          kind: ScheduleKind.prn,
          minIntervalMinutes: 240,
          prnIndication: 'Severe pain / fever',
        ),
        indication: 'Severe pain / fever',
        startAt: now,
        createdAt: now,
        updatedAt: now,
      );
      medCtrl.stageStart(prnOrder);

      // Verify StagedMedicationChange summaryDescription formats PRN correctly
      final stagedItem = medCtrl.stagedChanges.first;
      expect(stagedItem.summaryDescription, contains('PRN'));
      expect(stagedItem.summaryDescription, contains('Severe pain / fever'));

      // 2. Commit the staged PRN plan
      final planId = await medCtrl.commitStagedMedicationPlan(
        planTitle: 'Pain Management Plan',
      );

      expect(planId, isNotEmpty);
      expect(medCtrl.stagedChanges.isEmpty, isTrue);

      final plans = await db.getPlansForEncounterStream('e_prn_stage').first;
      expect(plans.length, equals(1));
      final plan = plans.first;
      expect(plan.summary, contains('ADD Paracetamol 1000 mg Oral PRN for Severe pain / fever'));

      final actions = await db.getActionsForPlanStream(planId).first;
      expect(actions.length, equals(1));
      expect(actions.first, isA<MedicationActionOrder>());
      final medAction = actions.first as MedicationActionOrder;
      expect(medAction.medication, equals('Paracetamol'));
      expect(medAction.orderType, equals('add'));
    });

    test('Deduplicates and prevents conflicting actions on the same medication', () async {
      Get.reset();
      Get.testMode = true;
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);

      final medCtrl = Get.put<MedicationController>(MedicationController());
      medCtrl.bindEncounter(patientId: 'p_conflict', encounterId: 'e_conflict');

      final now = DateTime.now();

      final activeOrder = MedicationOrder(
        id: 'ord_active_1',
        patientId: 'p_conflict',
        encounterId: 'e_conflict',
        planId: '',
        medicationId: 'Ceftriaxone',
        medicationName: 'Ceftriaxone',
        dose: '1',
        unit: 'g',
        route: 'IV',
        status: MedicationOrderStatus.active,
        startAt: now,
        createdAt: now,
        updatedAt: now,
      );
      medCtrl.orders.assignAll([activeOrder]);

      // 1. Deduplicate START on same medication name
      final startOrder1 = activeOrder.copyWith(id: '', medicationName: 'Ibuprofen', dose: '400');
      final startOrder2 = activeOrder.copyWith(id: '', medicationName: 'Ibuprofen', dose: '600');
      medCtrl.stageStart(startOrder1);
      expect(medCtrl.stagedChanges.length, equals(1));
      expect(medCtrl.stagedChanges.first.newOrder?.dose, equals('400'));

      medCtrl.stageStart(startOrder2);
      expect(medCtrl.stagedChanges.length, equals(1)); // Updated in place
      expect(medCtrl.stagedChanges.first.newOrder?.dose, equals('600'));

      // 2. Deduplicate exact same action on existing order
      medCtrl.stageHold(order: activeOrder, clinicianName: 'Dr. A', reason: 'Hold reason 1');
      expect(medCtrl.stagedChanges.length, equals(2)); // Ibuprofen + Ceftriaxone HOLD

      medCtrl.stageHold(order: activeOrder, clinicianName: 'Dr. A', reason: 'Hold reason 2');
      expect(medCtrl.stagedChanges.length, equals(2)); // Ceftriaxone HOLD updated in place
      final holdItem = medCtrl.stagedChanges.firstWhere((c) => c.originalOrder?.id == activeOrder.id);
      expect(holdItem.reason, equals('Hold reason 2'));

      // 3. Staging RESUME on active order staged for HOLD cancels the HOLD
      medCtrl.stageResume(order: activeOrder, clinicianName: 'Dr. A');
      expect(medCtrl.stagedChanges.any((c) => c.originalOrder?.id == activeOrder.id), isFalse);
      expect(medCtrl.stagedChanges.length, equals(1)); // Only Ibuprofen remains

      // 4. Staging STOP supersedes any previous HOLD or ADJUST
      medCtrl.stageHold(order: activeOrder, clinicianName: 'Dr. A');
      expect(medCtrl.stagedChanges.length, equals(2));

      medCtrl.stageStop(order: activeOrder, clinicianName: 'Dr. A', reason: 'Allergy developed');
      expect(medCtrl.stagedChanges.length, equals(2));
      final stopItem = medCtrl.stagedChanges.firstWhere((c) => c.originalOrder?.id == activeOrder.id);
      expect(stopItem.changeType, equals(StagedMedicationChangeType.stop));
      expect(stopItem.reason, equals('Allergy developed'));
    });
  });
}
