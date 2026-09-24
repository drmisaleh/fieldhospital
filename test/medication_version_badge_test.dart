import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/medication_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/medication_version_badge.dart';
import 'medkeep_test.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MedicationVersionBadge Tests', () {
    late MockDatabaseService db;
    late MedicationController medCtrl;

    setUp(() {
      Get.reset();
      // The chart's medications are resolved through PatientScope, so the
      // registry has to exist the way it does in the app.
      final _db = MockDatabaseService();
      Get.put<DatabaseService>(_db);
      Get.put<PatientRepository>(PatientRepository(_db));
      Get.put(PatientSessionRegistry());
      Get.testMode = true;
      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      // The badge resolves the chart's medications through PatientScope, so
      // the test has to seed that one rather than a controller of its own.
      medCtrl = Get.find<PatientSessionRegistry>().current.medications;
      medCtrl.bindEncounter(patientId: 'p_vbadge', encounterId: 'e_vbadge');
    });

    testWidgets(
      'renders SizedBox.shrink when order is single v1 with no updates',
      (tester) async {
        final now = DateTime(2026, 8, 25, 10, 0);
        final singleOrder = MedicationOrder(
          id: 'ord_single',
          patientId: 'p_vbadge',
          encounterId: 'e_vbadge',
          planId: 'plan_1',
          medicationId: 'Paracetamol',
          medicationName: 'Paracetamol',
          dose: '1000',
          unit: 'mg',
          route: 'Oral',
          schedule: const MedicationSchedule(
            kind: ScheduleKind.daily,
            timesPerDay: 4,
          ),
          status: MedicationOrderStatus.active,
          version: 1,
          startAt: now,
          createdAt: now,
          updatedAt: now,
        );
        medCtrl.orders.assignAll([singleOrder]);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: MedicationVersionBadge(order: singleOrder)),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(Tooltip), findsNothing);
        expect(find.text('v1'), findsNothing);
      },
    );

    testWidgets(
      'renders amber v1->v2 badge when newer active version exists for medication',
      (tester) async {
        final now = DateTime(2026, 8, 25, 10, 0);
        final v1Order = MedicationOrder(
          id: 'ord_v1',
          patientId: 'p_vbadge',
          encounterId: 'e_vbadge',
          planId: 'plan_1',
          medicationId: 'Ceftriaxone',
          medicationName: 'Ceftriaxone',
          dose: '1',
          unit: 'g',
          route: 'IV',
          schedule: const MedicationSchedule(
            kind: ScheduleKind.fixedInterval,
            intervalHours: 24,
          ),
          status: MedicationOrderStatus.completed,
          version: 1,
          startAt: now,
          createdAt: now,
          updatedAt: now,
        );

        final v2Order = MedicationOrder(
          id: 'ord_v2',
          patientId: 'p_vbadge',
          encounterId: 'e_vbadge',
          planId: 'plan_2',
          parentOrderId: 'ord_v1',
          medicationId: 'Ceftriaxone',
          medicationName: 'Ceftriaxone',
          dose: '2',
          unit: 'g',
          route: 'IV',
          schedule: const MedicationSchedule(
            kind: ScheduleKind.fixedInterval,
            intervalHours: 12,
          ),
          status: MedicationOrderStatus.active,
          version: 2,
          adjustments: 'Dose escalated for severe infection',
          startAt: now.add(const Duration(hours: 4)),
          createdAt: now.add(const Duration(hours: 4)),
          updatedAt: now.add(const Duration(hours: 4)),
        );

        final mar1 = MedicationAdministrationRecord(
          id: 'mar_1',
          medicationOrderId: 'ord_v1',
          doseOccurrenceId: 'occ_1',
          patientId: 'p_vbadge',
          encounterId: 'e_vbadge',
          scheduledTime: now,
          administeredTime: now,
          doseGiven: '1',
          administeredDoseUnit: 'g',
          routeUsed: 'IV',
          status: AdministrationStatus.given,
          createdAt: now,
        );

        final mar2 = MedicationAdministrationRecord(
          id: 'mar_2',
          medicationOrderId: 'ord_v1',
          doseOccurrenceId: 'occ_2',
          patientId: 'p_vbadge',
          encounterId: 'e_vbadge',
          scheduledTime: now.add(const Duration(hours: 2)),
          administeredTime: now.add(const Duration(hours: 2)),
          doseGiven: '1',
          administeredDoseUnit: 'g',
          routeUsed: 'IV',
          status: AdministrationStatus.given,
          createdAt: now.add(const Duration(hours: 2)),
        );

        final mar3 = MedicationAdministrationRecord(
          id: 'mar_3',
          medicationOrderId: 'ord_v2',
          doseOccurrenceId: 'occ_3',
          patientId: 'p_vbadge',
          encounterId: 'e_vbadge',
          scheduledTime: now.add(const Duration(hours: 5)),
          administeredTime: now.add(const Duration(hours: 5)),
          doseGiven: '2',
          administeredDoseUnit: 'g',
          routeUsed: 'IV',
          status: AdministrationStatus.given,
          createdAt: now.add(const Duration(hours: 5)),
        );

        medCtrl.orders.assignAll([v1Order, v2Order]);
        medCtrl.administrations.assignAll([mar1, mar2, mar3]);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: MedicationVersionBadge(order: v1Order)),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('v1→v2'), findsOneWidget);
        expect(find.byType(Tooltip), findsOneWidget);

        // Tap badge to open version comparison dialog
        await tester.tap(find.text('v1→v2'));
        await tester.pumpAndSettle();

        expect(find.text('Version History: Ceftriaxone'), findsOneWidget);
        expect(find.text('ACTIVE CURRENT'), findsOneWidget);
        expect(find.text('Doses Administered (v1):'), findsOneWidget);
        expect(find.text('2 Given'), findsOneWidget);
        expect(find.text('Doses Administered (v2):'), findsOneWidget);
        expect(find.text('1 Given'), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is RichText &&
                w.text.toPlainText().contains('Dose: 1 g → 2 g'),
          ),
          findsOneWidget,
        );
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is RichText &&
                w.text.toPlainText().contains('Frequency: Q24H → BID'),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('renders v2 active lineage badge for evolved active order', (
      tester,
    ) async {
      final now = DateTime(2026, 8, 25, 10, 0);
      final v1Order = MedicationOrder(
        id: 'ord_v1',
        patientId: 'p_vbadge',
        encounterId: 'e_vbadge',
        planId: 'plan_1',
        medicationId: 'Metoprolol',
        medicationName: 'Metoprolol',
        dose: '25',
        unit: 'mg',
        route: 'Oral',
        schedule: const MedicationSchedule(
          kind: ScheduleKind.fixedInterval,
          intervalHours: 12,
        ),
        status: MedicationOrderStatus.completed,
        version: 1,
        startAt: now,
        createdAt: now,
        updatedAt: now,
      );

      final v2Order = MedicationOrder(
        id: 'ord_v2',
        patientId: 'p_vbadge',
        encounterId: 'e_vbadge',
        planId: 'plan_2',
        parentOrderId: 'ord_v1',
        medicationId: 'Metoprolol',
        medicationName: 'Metoprolol',
        dose: '50',
        unit: 'mg',
        route: 'Oral',
        schedule: const MedicationSchedule(
          kind: ScheduleKind.fixedInterval,
          intervalHours: 12,
        ),
        status: MedicationOrderStatus.active,
        version: 2,
        adjustments: 'Titrated to target heart rate < 80',
        startAt: now.add(const Duration(hours: 6)),
        createdAt: now.add(const Duration(hours: 6)),
        updatedAt: now.add(const Duration(hours: 6)),
      );

      medCtrl.orders.assignAll([v1Order, v2Order]);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: MedicationVersionBadge(order: v2Order)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('v2'), findsOneWidget);

      // Open dialog
      await tester.tap(find.text('v2'));
      await tester.pumpAndSettle();

      expect(find.text('Version History: Metoprolol'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is RichText &&
              w.text.toPlainText().contains('Dose: 25 mg → 50 mg'),
        ),
        findsOneWidget,
      );
    });

    testWidgets(
      'multiple independent prescriptions of same drug throughout encounter do not group as versions',
      (tester) async {
        final day1 = DateTime(2026, 8, 20, 8, 0);
        final day3 = DateTime(2026, 8, 22, 14, 0);

        // Prescription A: Day 1 Paracetamol (completed)
        final paracetamolA = MedicationOrder(
          id: 'para_order_A',
          patientId: 'p_vbadge',
          encounterId: 'e_vbadge',
          planId: 'plan_1',
          medicationId: 'Paracetamol',
          medicationName: 'Paracetamol',
          dose: '1000',
          unit: 'mg',
          route: 'Oral',
          schedule: const MedicationSchedule(
            kind: ScheduleKind.daily,
            timesPerDay: 4,
          ),
          status: MedicationOrderStatus.completed,
          version: 1,
          startAt: day1,
          createdAt: day1,
          updatedAt: day1,
        );

        // Prescription B: Day 3 independent Paracetamol (active, not an adjustment of A)
        final paracetamolB = MedicationOrder(
          id: 'para_order_B',
          patientId: 'p_vbadge',
          encounterId: 'e_vbadge',
          planId: 'plan_2',
          medicationId: 'Paracetamol',
          medicationName: 'Paracetamol',
          dose: '500',
          unit: 'mg',
          route: 'Oral',
          schedule: const MedicationSchedule(kind: ScheduleKind.prn),
          status: MedicationOrderStatus.active,
          version: 1,
          startAt: day3,
          createdAt: day3,
          updatedAt: day3,
        );

        medCtrl.orders.assignAll([paracetamolA, paracetamolB]);

        // Render Badge for Prescription A
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: MedicationVersionBadge(order: paracetamolA)),
          ),
        );
        await tester.pumpAndSettle();
        // Should NOT show any version badge (not v1->v2, not superseded)
        expect(find.byType(Tooltip), findsNothing);
        expect(find.text('v1→v2'), findsNothing);

        // Render Badge for Prescription B
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: MedicationVersionBadge(order: paracetamolB)),
          ),
        );
        await tester.pumpAndSettle();
        // Should NOT show any version badge (it is a fresh independent v1 order)
        expect(find.byType(Tooltip), findsNothing);
        expect(find.text('v1'), findsNothing);
        expect(find.text('v2'), findsNothing);
      },
    );
  });
}
