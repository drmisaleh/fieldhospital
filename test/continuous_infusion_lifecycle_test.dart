import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/staged_medication_change.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/medication_scheduler_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/medication_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/unified_medication_form_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/infusion_action_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';

void main() {
  setUp(() {
    Get.reset();
  });

  group('Continuous Infusion Model & Prescribing Tests', () {
    test('MedicationOrder and MedicationSchedule support continuous carrier, units, and titration targets', () {
      final schedule = MedicationSchedule(
        kind: ScheduleKind.continuous,
        infusionRate: '0.05 mcg/kg/min',
        carrierFluid: '50 mL D5W',
        dosingUnit: 'mcg/kg/min',
        titrationTarget: 'Maintain MAP > 65 mmHg',
        minInfusionRate: '0.02 mcg/kg/min',
        maxInfusionRate: '0.5 mcg/kg/min',
      );

      final order = MedicationOrder(
        id: 'ord_norad',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: 'norad',
        medicationName: 'Noradrenaline Infusion',
        dose: '4',
        unit: 'mg',
        route: 'IV',
        schedule: schedule,
        startAt: DateTime.now(),
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      expect(order.formattedRegimen, contains('Noradrenaline Infusion 4 mg in 50 mL D5W IV Continuous Infusion @ 0.05 mcg/kg/min (Target: Maintain MAP > 65 mmHg)'));
      expect(order.schedule.carrierFluid, equals('50 mL D5W'));
      expect(order.schedule.titrationTarget, equals('Maintain MAP > 65 mmHg'));

      // Test toMap and fromMap
      final map = order.toMap();
      final restored = MedicationOrder.fromMap(map);
      expect(restored.carrierFluid, equals('50 mL D5W'));
      expect(restored.dosingUnit, equals('mcg/kg/min'));
      expect(restored.titrationTarget, equals('Maintain MAP > 65 mmHg'));
      expect(restored.minInfusionRate, equals('0.02 mcg/kg/min'));
      expect(restored.maxInfusionRate, equals('0.5 mcg/kg/min'));
    });

    testWidgets('UnifiedMedicationFormDialog selects Noradrenaline catalog preset with continuous parameters', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // The form reads the chart's medications through PatientScope, so the
      // registry has to exist the way it does in the app.
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      Get.put<PatientRepository>(PatientRepository(db));
      Get.put(PatientSessionRegistry());

      MedicationOrder? submittedOrder;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: UnifiedMedicationFormDialog(
              patientId: 'p1',
              encounterId: 'e1',
              planId: 'plan1',
              onSubmit: (order, {changes, adjustmentReason}) {
                submittedOrder = order;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Ensure chip is visible and tap catalog chip for Noradrenaline Infusion
      await tester.ensureVisible(find.text('Noradrenaline Infusion'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Noradrenaline Infusion'));
      await tester.pumpAndSettle();

      // Continuous Infusion parameters card should be displayed
      expect(find.text('Continuous Infusion & Titration Parameters'), findsOneWidget);
      expect(find.text('Initial Infusion Rate *'), findsOneWidget);
      expect(find.text('Dosing Unit *'), findsOneWidget);
      expect(find.text('Carrier Fluid / Diluent'), findsOneWidget);
      expect(find.text('Titration Target / Clinical Goal'), findsOneWidget);

      // Scroll down to submit button and submit form
      await tester.ensureVisible(find.text('Activate Medication Order'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Activate Medication Order'));
      await tester.pumpAndSettle();

      expect(submittedOrder, isNotNull);
      expect(submittedOrder!.scheduleType, equals(MedicationScheduleType.continuous));
      expect(submittedOrder!.medicationName, equals('Noradrenaline Infusion'));
      expect(submittedOrder!.carrierFluid, equals('50 mL D5W'));
      expect(submittedOrder!.dosingUnit, equals('mcg/kg/min'));
      expect(submittedOrder!.titrationTarget, equals('Maintain MAP > 65 mmHg'));
    });
  });

  group('InfusionActionDialog MAR Workflow Tests', () {
    testWidgets('InfusionActionDialog allows Titrate Rate with vital sign trigger and witness', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final order = MedicationOrder(
        id: 'ord_heparin',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: 'heparin',
        medicationName: 'Heparin Infusion',
        dose: '25000',
        unit: 'units',
        route: 'IV',
        schedule: MedicationSchedule(
          kind: ScheduleKind.continuous,
          carrierFluid: '250 mL Normal Saline 0.9%',
          dosingUnit: 'units/hr',
          infusionRate: '1000 units/hr',
          titrationTarget: 'Target PTT 60–80 seconds',
        ),
        startAt: DateTime.now(),
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        infusionState: const MedicationInfusionState(currentRate: '1000 units/hr'),
      );

      InfusionActionMode? completedMode;
      String? recordedRate;
      String? recordedTrigger;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: InfusionActionDialog(
              order: order,
              initialMode: InfusionActionMode.titrate,
              onActionCompleted: ({
                required mode,
                required rate,
                administeredBy,
                administeredById,
                witness,
                witnessId,
                witnessAttestationId,
                lineSite,
                pumpChannel,
                rationale,
                vitalTrigger,
                bagVolumeMl,
                fluidLot,
                actionTime,
                notes,
              }) {
                completedMode = mode;
                recordedRate = rate;
                recordedTrigger = vitalTrigger;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Continuous Infusion MAR Workflow'), findsOneWidget);
      expect(find.text('Prescribed Target Goal: Target PTT 60–80 seconds'), findsOneWidget);
      expect(find.text('Current Running Rate: 1000 units/hr'), findsOneWidget);

      // Enter new rate: 1200
      await tester.enterText(find.widgetWithText(TextFormField, '1000'), '1200');
      // Enter vital trigger
      await tester.enterText(find.widgetWithText(TextFormField, 'Vital / Lab Trigger'), 'PTT 48s');

      await tester.pumpAndSettle();

      // Why it is titrated is chosen, not written in.
      await tester.tap(find.byKey(const Key('infusion-titration-reason')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Anticoagulation / PTT target adjustment').last);
      await tester.pumpAndSettle();
      // Submit
      await tester.tap(find.text('Confirm Rate Titration'));
      await tester.pumpAndSettle();

      expect(completedMode, equals(InfusionActionMode.titrate));
      expect(recordedRate, equals('1200 units/hr'));
      expect(recordedTrigger, equals('PTT 48s'));
    });

    test('generateDailyProjection removes stopped continuous infusions from active projection', () {
      final now = DateTime.now();
      final activeContinuous = MedicationOrder(
        id: 'ord_active_infusion',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: 'norad',
        medicationName: 'Noradrenaline Infusion',
        dose: '4',
        unit: 'mg',
        route: 'IV',
        schedule: const MedicationSchedule(kind: ScheduleKind.continuous),
        startAt: now,
        createdAt: now,
        updatedAt: now,
        status: MedicationOrderStatus.active,
        infusionState: const MedicationInfusionState(status: 'running'),
      );

      final stoppedContinuous = MedicationOrder(
        id: 'ord_stopped_infusion',
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: 'propofol',
        medicationName: 'Propofol Infusion',
        dose: '1000',
        unit: 'mg',
        route: 'IV',
        schedule: const MedicationSchedule(kind: ScheduleKind.continuous),
        startAt: now.subtract(const Duration(hours: 5)),
        discontinuedAt: now,
        stopAt: now,
        discontinueReason: 'Extubated and awake',
        createdAt: now.subtract(const Duration(hours: 5)),
        updatedAt: now,
        status: MedicationOrderStatus.discontinued,
        infusionState: const MedicationInfusionState(status: 'stopped'),
      );

      final proj = MedicationSchedulerService.projectChart(
        orders: [activeContinuous, stoppedContinuous],
        marRecords: [],
      );

      expect(proj.continuousOrders.length, equals(1));
      expect(proj.continuousOrders.first.id, equals('ord_active_infusion'));
      expect(proj.activeOrders.length, equals(1));
      expect(proj.activeOrders.first.id, equals('ord_active_infusion'));
    });

    test('Continuous Infusion Prescription is ON HOLD by default, supports smart titration while paused/running, and staged plan commit', () async {
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      final medCtrl = Get.put<MedicationController>(MedicationController());
      medCtrl.bindEncounter(patientId: 'p_ci', encounterId: 'e_ci');

      final now = DateTime.now();

      // 1. Prescribe a Continuous Infusion (ADD) -> must be ON HOLD by default
      final infusionOrder = MedicationOrder(
        id: '',
        patientId: 'p_ci',
        encounterId: 'e_ci',
        planId: '',
        medicationId: 'heparin',
        medicationName: 'Heparin Infusion',
        dose: '25000',
        unit: 'units',
        route: 'IV',
        schedule: const MedicationSchedule(
          kind: ScheduleKind.continuous,
          infusionRate: '1000 units/hr',
          dosingUnit: 'units/hr',
        ),
        startAt: now,
        createdAt: now,
        updatedAt: now,
      );

      final orderId = await medCtrl.prescribeMedication(infusionOrder);
      expect(orderId, isNotEmpty);

      // Verify the order is created ON HOLD and paused by default
      final savedOrder = (await db.getMedicationOrdersForEncounterOnce('e_ci')).firstWhere((o) => o.id == orderId);
      expect(savedOrder.status, equals(MedicationOrderStatus.onHold));
      expect(savedOrder.currentInfusionStatus, equals('paused'));

      // Verify the initial prescription action is ADD
      final initialActions = await db.getMedicationOrderActionsStream(orderId).first;
      expect(initialActions.length, equals(1));
      expect(initialActions.first.actionType, equals(MedicationOrderActionType.add));
      expect(initialActions.first.actionType.displayName, equals('ADD'));

      // 2. Titrate while paused -> updates rate and REMAINS on hold
      await medCtrl.recordContinuousInfusionAction(
        medicationOrderId: orderId,
        patientId: 'p_ci',
        encounterId: 'e_ci',
        actionType: 'titrate',
        rate: '1100 units/hr',
        rationale: 'Pre-titrated target based on morning PTT',
      );

      final titratedOrderWhilePaused = (await db.getMedicationOrdersForEncounterOnce('e_ci')).firstWhere((o) => o.id == orderId);
      expect(titratedOrderWhilePaused.status, equals(MedicationOrderStatus.onHold));
      expect(titratedOrderWhilePaused.currentInfusionStatus, equals('paused'));
      expect(titratedOrderWhilePaused.pausedAtRate, equals('1100 units/hr'));

      // 3. Nurse starts the infusion at bedside (START)
      await medCtrl.recordContinuousInfusionAction(
        medicationOrderId: orderId,
        patientId: 'p_ci',
        encounterId: 'e_ci',
        actionType: 'start',
        rate: '1100 units/hr',
      );

      final startedOrder = (await db.getMedicationOrdersForEncounterOnce('e_ci')).firstWhere((o) => o.id == orderId);
      expect(startedOrder.status, equals(MedicationOrderStatus.active));
      expect(startedOrder.currentInfusionStatus, equals('running'));
      expect(startedOrder.currentInfusionRate, equals('1100 units/hr'));

      // 4. Titrate while running -> updates running rate
      await medCtrl.recordContinuousInfusionAction(
        medicationOrderId: orderId,
        patientId: 'p_ci',
        encounterId: 'e_ci',
        actionType: 'titrate',
        rate: '1250 units/hr',
        rationale: 'PTT 45s, titrate up',
      );

      final titratedRunningOrder = (await db.getMedicationOrdersForEncounterOnce('e_ci')).firstWhere((o) => o.id == orderId);
      expect(titratedRunningOrder.status, equals(MedicationOrderStatus.active));
      expect(titratedRunningOrder.currentInfusionStatus, equals('running'));
      expect(titratedRunningOrder.currentInfusionRate, equals('1250 units/hr'));

      // 5. Nurse pauses the infusion (HOLD)
      await medCtrl.recordContinuousInfusionAction(
        medicationOrderId: orderId,
        patientId: 'p_ci',
        encounterId: 'e_ci',
        actionType: 'pause',
        rate: '1250 units/hr',
        rationale: 'Holding for bedside line placement',
      );

      final pausedOrder = (await db.getMedicationOrdersForEncounterOnce('e_ci')).firstWhere((o) => o.id == orderId);
      expect(pausedOrder.status, equals(MedicationOrderStatus.onHold));
      expect(pausedOrder.currentInfusionStatus, equals('paused'));

      // 6. Nurse resumes the infusion (RESUME)
      await medCtrl.recordContinuousInfusionAction(
        medicationOrderId: orderId,
        patientId: 'p_ci',
        encounterId: 'e_ci',
        actionType: 'resume',
        rate: '1250 units/hr',
      );

      final resumedOrder = (await db.getMedicationOrdersForEncounterOnce('e_ci')).firstWhere((o) => o.id == orderId);
      expect(resumedOrder.status, equals(MedicationOrderStatus.active));
      expect(resumedOrder.currentInfusionStatus, equals('running'));
    });

    test('Staged plan supports continuous infusions with default onHold upon plan confirmation', () async {
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      final medCtrl = Get.put<MedicationController>(MedicationController());
      medCtrl.bindEncounter(patientId: 'p_stage_ci', encounterId: 'e_stage_ci');

      final now = DateTime.now();

      final noradOrder = MedicationOrder(
        id: '',
        patientId: 'p_stage_ci',
        encounterId: 'e_stage_ci',
        planId: '',
        medicationId: 'norad',
        medicationName: 'Noradrenaline Infusion',
        dose: '4',
        unit: 'mg',
        route: 'IV',
        schedule: const MedicationSchedule(
          kind: ScheduleKind.continuous,
          infusionRate: '0.05 mcg/kg/min',
          carrierFluid: '50 mL D5W',
          dosingUnit: 'mcg/kg/min',
          titrationTarget: 'Maintain MAP > 65 mmHg',
        ),
        startAt: now,
        createdAt: now,
        updatedAt: now,
      );

      // Stage the continuous infusion
      medCtrl.stageAdd(noradOrder);
      expect(medCtrl.stagedChanges.length, equals(1));
      expect(medCtrl.stagedChanges.first.changeType, equals(StagedMedicationChangeType.add));
      expect(medCtrl.stagedChanges.first.medicationName, equals('Noradrenaline Infusion'));
      expect(medCtrl.stagedChanges.first.summaryDescription, contains('Continuous @ 0.05 mcg/kg/min'));

      // Commit the staged plan
      final planId = await medCtrl.commitStagedMedicationPlan(
        planTitle: 'ICU Day 1 Plan',
      );
      expect(planId, isNotEmpty);
      expect(medCtrl.stagedChanges.isEmpty, isTrue);

      // Verify the order was created in DB with onHold status by default
      final orders = await db.getMedicationOrdersForEncounterOnce('e_stage_ci');
      expect(orders.length, equals(1));
      final savedNorad = orders.first;
      expect(savedNorad.status, equals(MedicationOrderStatus.onHold));
      expect(savedNorad.currentInfusionStatus, equals('paused'));
      expect(savedNorad.planId, equals(planId));

      // Verify plan actions stream has ADD action
      final actions = await db.getActionsForPlanStream(planId).first;
      expect(actions.length, equals(1));
      expect((actions.first as MedicationActionOrder).orderType, equals('add'));
    });
  });
}
