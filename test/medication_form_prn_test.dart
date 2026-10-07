import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/unified_medication_form_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';

void main() {
  setUp(() {
    Get.reset();
    // The chart's medications are resolved through PatientScope, so the
    // registry has to exist the way it does in the app.
    final db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    Get.put<PatientRepository>(PatientRepository(db));
    Get.put(PatientSessionRegistry());
  });

  testWidgets(
    'UnifiedMedicationFormDialog hides scheduled inputs when PRN is selected',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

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

      // Scheduled to start, with no frequency chosen
      expect(find.text('Frequency *'), findsOneWidget);
      expect(find.text('QD — Once daily (morning)'), findsNothing);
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
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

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

      // A drug with its dose and route, then the frequency: CUSTOM
      await tester.tap(find.text('Ceftriaxone'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('med-frequency')));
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

  testWidgets(
    'UnifiedMedicationFormDialog opens empty and will not stage what was not chosen',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      AppToast.toasts.clear();

      final submitted = <MedicationOrder>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: UnifiedMedicationFormDialog(
              patientId: 'p1',
              encounterId: 'e1',
              planId: '',
              mode: UnifiedMedicationFormMode.plan,
              onSubmit: (order, {changes, adjustmentReason}) => submitted.add(order),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // No drug, dose, unit, route, frequency or course; no catalogue pick.
      String text(String key) =>
          tester.widget<TextFormField>(find.byKey(Key(key))).controller!.text;
      expect(text('med-name'), isEmpty);
      expect(text('med-dose'), isEmpty);
      expect(find.text('Ceftriaxone'), findsOneWidget, reason: 'offered in the catalogue only');
      for (final chip in tester.widgetList<ChoiceChip>(find.byType(ChoiceChip))) {
        expect(chip.selected, isFalse);
      }
      String? dropdown(String key) =>
          tester.widget<DropdownButton<String>>(
            find.descendant(of: find.byKey(Key(key)), matching: find.byType(DropdownButton<String>)),
          ).value;
      expect(dropdown('med-unit'), isNull);
      expect(dropdown('med-route'), isNull);
      expect(dropdown('med-frequency'), isNull);
      expect(find.text('7 days'), findsNothing);

      await tester.tap(find.text('Stage Medication Order'));
      await tester.pumpAndSettle();
      expect(submitted, isEmpty);
      // Each missing field says so under itself.
      expect(find.text('Medication name required'), findsOneWidget);
      expect(find.text('Dose required'), findsOneWidget);
      expect(find.text('Dose unit required'), findsOneWidget);
      expect(find.text('Route required'), findsOneWidget);
      expect(find.text('Frequency required'), findsOneWidget);
      // And all of them are named together.
      expect(
        AppToast.toasts.map((t) => t.message),
        contains('Choose the drug, dose, dose unit, route and frequency before the order can be staged.'),
      );

      // A drug and its dose are not enough: the route and frequency are
      // still the prescriber's to choose.
      await tester.enterText(find.byKey(const Key('med-name')), 'Artesunate');
      await tester.enterText(find.byKey(const Key('med-dose')), '120');
      await tester.tap(find.byKey(const Key('med-unit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('mg').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stage Medication Order'));
      await tester.pumpAndSettle();
      expect(submitted, isEmpty);
      expect(find.text('Route required'), findsOneWidget);
      expect(find.text('Frequency required'), findsOneWidget);

      await tester.tap(find.byKey(const Key('med-route')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('IV').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('med-frequency')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Q8H — Every 8 hours (strict)').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stage Medication Order'));
      await tester.pumpAndSettle();
      expect(submitted, hasLength(1));
      expect(submitted.single.medicationName, 'Artesunate');
      expect(submitted.single.dose, '120');
      expect(submitted.single.unit, 'mg');
      expect(submitted.single.route, 'IV');
      expect(submitted.single.frequency, 'Q8H');
      expect(submitted.single.duration, 'Until Discontinued', reason: 'no course was given, so none was invented');
      AppToast.toasts.clear();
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
