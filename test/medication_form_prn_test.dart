import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/unified_medication_form_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:get/get.dart';

void main() {
  setUp(() {
    Get.reset();
    // The chart's medications are resolved through PatientScope, so the
    // registry has to exist the way it does in the app.
    final _db = MockDatabaseService();
    Get.put<DatabaseService>(_db);
    Get.put<PatientRepository>(PatientRepository(_db));
    Get.put(PatientSessionRegistry());
  });

  testWidgets(
    'UnifiedMedicationFormDialog hides scheduled inputs when PRN is selected',
    (WidgetTester tester) async {
      tester.binding.window.physicalSizeTestValue = const Size(1200, 1000);
      tester.binding.window.devicePixelRatioTestValue = 1.0;
      addTearDown(tester.binding.window.clearPhysicalSizeTestValue);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: UnifiedMedicationFormDialog(
              patientId: 'p1',
              encounterId: 'e1',
              planId: 'plan1',
              onSubmit: (order, {changes, adjustmentReason}) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Default is Scheduled
      expect(find.text('Frequency *'), findsOneWidget);
      expect(find.text('Duration / Course'), findsOneWidget);
      expect(find.text('Set First Dose Time'), findsOneWidget);
      expect(find.text('PRN (As Needed) Controls'), findsNothing);

      // Tap Paracetamol catalog chip which is PRN
      await tester.tap(find.text('Paracetamol'));
      await tester.pumpAndSettle();

      // Now PRN is selected: scheduled inputs must be removed
      expect(find.text('Frequency *'), findsNothing);
      expect(find.text('Duration / Course'), findsNothing);
      expect(find.text('Set First Dose Time'), findsNothing);

      // PRN controls must be visible
      expect(find.text('PRN (As Needed) Controls'), findsOneWidget);
      expect(find.text('Min Interval (Minutes)'), findsOneWidget);
      expect(find.textContaining('Max Cumulative Amount'), findsOneWidget);
      expect(find.text('Max Doses / 24h (optional)'), findsOneWidget);

      // Select Ceftriaxone which is scheduled (Q24H)
      await tester.tap(find.text('Ceftriaxone'));
      await tester.pumpAndSettle();

      // Scheduled inputs should reappear
      expect(find.text('Frequency *'), findsOneWidget);
      expect(find.text('Duration / Course'), findsOneWidget);
      expect(find.text('Set First Dose Time'), findsOneWidget);
      expect(find.text('PRN (As Needed) Controls'), findsNothing);

      // Verify frequency display label format
      expect(find.text('QD — Once daily (morning)'), findsOneWidget);
    },
  );

  testWidgets(
    'UnifiedMedicationFormDialog shows Custom Schedule Parameters card when CUSTOM frequency is chosen',
    (WidgetTester tester) async {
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

      // Open Frequency dropdown and select CUSTOM
      await tester.tap(find.text('QD — Once daily (morning)'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Custom Schedule / Specific Days...').last);
      await tester.pumpAndSettle();

      // Custom Schedule Parameters card should appear
      expect(find.text('Custom Schedule Parameters'), findsOneWidget);
      expect(find.text('Days of Week'), findsOneWidget);
      expect(find.text('Custom Interval'), findsOneWidget);

      // Default weekdays mode should have Mon, Wed, Fri
      expect(find.text('Mon'), findsOneWidget);
      expect(find.text('Wed'), findsOneWidget);
      expect(find.text('Fri'), findsOneWidget);

      // Switch to Custom Interval
      await tester.tap(find.text('Custom Interval'));
      await tester.pumpAndSettle();

      expect(find.text('Every *'), findsOneWidget);
      expect(find.text('Hours'), findsOneWidget);

      // Submit form
      await tester.tap(find.text('Activate Medication Order'));
      await tester.pumpAndSettle();

      expect(submittedOrder, isNotNull);
      expect(submittedOrder!.schedule.kind, equals(ScheduleKind.fixedInterval));
      expect(submittedOrder!.schedule.intervalHours, equals(36));
      expect(submittedOrder!.frequency, equals('Q36H'));
    },
  );

  test('MedicationSchedule.fromPreset parses extended presets correctly', () {
    final qhs = MedicationSchedule.fromPreset('QHS');
    expect(qhs.kind, equals(ScheduleKind.daily));
    expect(qhs.clockTimes, contains('21:00'));

    final qod = MedicationSchedule.fromPreset('QOD');
    expect(qod.kind, equals(ScheduleKind.fixedInterval));
    expect(qod.intervalHours, equals(48));

    final q72h = MedicationSchedule.fromPreset('Q72H');
    expect(q72h.kind, equals(ScheduleKind.fixedInterval));
    expect(q72h.intervalHours, equals(72));

    final qweekly = MedicationSchedule.fromPreset('QWEEKLY');
    expect(qweekly.kind, equals(ScheduleKind.weekly));
    expect(qweekly.daysOfWeek, equals([1]));

    final biw = MedicationSchedule.fromPreset('BIW');
    expect(biw.kind, equals(ScheduleKind.weekly));
    expect(biw.daysOfWeek, equals([1, 4]));

    final tiw = MedicationSchedule.fromPreset('TIW');
    expect(tiw.kind, equals(ScheduleKind.weekly));
    expect(tiw.daysOfWeek, equals([1, 3, 5]));
  });
}
