import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';
import 'package:icrc_fieldhospital/data/services/medication_scheduler_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/unified_medication_form_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/infusion_action_dialog.dart';
import 'package:get/get.dart';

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
        frequency: 'Continuous',
        scheduleType: MedicationScheduleType.continuous,
        schedule: schedule,
        startAt: DateTime.now(),
        prescribingClinician: 'Dr. ICU',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        carrierFluid: '50 mL D5W',
        dosingUnit: 'mcg/kg/min',
        titrationTarget: 'Maintain MAP > 65 mmHg',
        minInfusionRate: '0.02 mcg/kg/min',
        maxInfusionRate: '0.5 mcg/kg/min',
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
      tester.binding.window.physicalSizeTestValue = const Size(1200, 1000);
      tester.binding.window.devicePixelRatioTestValue = 1.0;
      addTearDown(tester.binding.window.clearPhysicalSizeTestValue);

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
      tester.binding.window.physicalSizeTestValue = const Size(1200, 1000);
      tester.binding.window.devicePixelRatioTestValue = 1.0;
      addTearDown(tester.binding.window.clearPhysicalSizeTestValue);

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
        frequency: 'Continuous',
        scheduleType: MedicationScheduleType.continuous,
        startAt: DateTime.now(),
        prescribingClinician: 'Dr. Hematologist',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        carrierFluid: '250 mL Normal Saline 0.9%',
        dosingUnit: 'units/hr',
        infusionRate: '1000 units/hr',
        currentInfusionRate: '1000 units/hr',
        titrationTarget: 'Target PTT 60–80 seconds',
      );

      InfusionActionMode? completedMode;
      String? recordedRate;
      String? recordedWitness;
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
                required administeredBy,
                witness,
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
                recordedWitness = witness;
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
      // Enter witness
      await tester.enterText(find.widgetWithText(TextFormField, 'Dual-Nurse Witness / Co-Signer'), 'RN Emily');

      await tester.pumpAndSettle();

      // Submit
      await tester.tap(find.text('Confirm Rate Titration'));
      await tester.pumpAndSettle();

      expect(completedMode, equals(InfusionActionMode.titrate));
      expect(recordedRate, equals('1200 units/hr'));
      expect(recordedWitness, equals('RN Emily'));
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
        frequency: 'Continuous',
        scheduleType: MedicationScheduleType.continuous,
        startAt: now,
        prescribingClinician: 'Dr. ICU',
        createdAt: now,
        updatedAt: now,
        status: MedicationOrderStatus.active,
        currentInfusionStatus: 'running',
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
        frequency: 'Continuous',
        scheduleType: MedicationScheduleType.continuous,
        startAt: now.subtract(const Duration(hours: 5)),
        discontinuedAt: now,
        stopAt: now,
        discontinueReason: 'Extubated and awake',
        prescribingClinician: 'Dr. ICU',
        createdAt: now.subtract(const Duration(hours: 5)),
        updatedAt: now,
        status: MedicationOrderStatus.discontinued,
        currentInfusionStatus: 'stopped',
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
  });
}
