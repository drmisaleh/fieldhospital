// The Medication tab asks before it acts, and offers only what the viewer
// may do: each control by its own permission, not "may edit the encounter";
// a dose dialog that waits for the answer and stays open when it is no; and
// staged changes that are not thrown away with one tap.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/staged_medication_change.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/administer_medication_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/encounter_medications_tab.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widgets/patient_scope.dart';

void main() {
  setUp(() {
    Get.put<PatientRepository>(PatientRepository(MockDatabaseService()));
    Get.put(PatientSessionRegistry());
  });
  tearDown(Get.reset);

  final now = DateTime.now();
  MedicationOrder order(String id, {MedicationOrderStatus status = MedicationOrderStatus.active}) =>
      MedicationOrder(
        id: id,
        patientId: 'p1',
        encounterId: 'e1',
        planId: 'plan1',
        medicationId: id,
        medicationName: id,
        dose: '1',
        unit: 'g',
        route: 'IV',
        schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 8),
        course: const MedicationCourse(kind: CourseKind.duration, durationDays: 7),
        startAt: now.subtract(const Duration(hours: 1)),
        createdAt: now,
        updatedAt: now,
        status: status,
      );

  final patient = Patient(
    id: 'p1',
    name: 'Amina',
    dateOfBirth: DateTime(1990),
    nationalId: 'N1',
    gender: Gender.female,
    phoneNumbers: const [],
    createdAt: now,
    updatedAt: now,
  );

  Future<void> pumpTab(WidgetTester tester, {required String role}) async {
    Get.put<DatabaseService>(MockDatabaseService());
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    auth.user.value = UserProfile(uid: 'u1', name: 'Staff', email: 's@x.org', role: role);
    await tester.pump(const Duration(milliseconds: 500));
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    PatientScope.medicationsFor('p1').bindEncounter(patientId: 'p1', encounterId: 'e1');
    await tester.pumpWidget(GetMaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: PatientScope(
          patientId: 'p1',
          child: EncounterMedicationsTab(
            patient: patient,
            encounter: ClinicalService(id: 'e1', patientId: 'p1', type: ServiceType.admission, timestamp: now),
            canEdit: true,
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    PatientScope.medicationsFor('p1').orders.assignAll([order('Ceftriaxone')]);
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  group('each control by its own permission', () {
    testWidgets('a doctor may start and change medications', (tester) async {
      await pumpTab(tester, role: 'doctor');
      expect(find.byKey(const Key('mar-add')), findsOneWidget);
      expect(find.byKey(const ValueKey('mar-row-menu-Ceftriaxone')), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('a nurse gives doses, but is not offered Add, Hold or Stop', (tester) async {
      await pumpTab(tester, role: 'nurse');
      expect(find.byKey(const Key('mar-add')), findsNothing);
      expect(find.byKey(const ValueKey('mar-row-menu-Ceftriaxone')), findsNothing);
      await unmount(tester);
    });

    testWidgets('anyone may open the shift handover', (tester) async {
      await pumpTab(tester, role: 'nurse');
      await tester.tap(find.byKey(const Key('mar-handover-open')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('mar-handover')), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      await unmount(tester);
    });
  });

  group('staged changes are not lost to one tap', () {
    testWidgets('Discard asks first', (tester) async {
      await pumpTab(tester, role: 'doctor');
      final ctrl = PatientScope.medicationsFor('p1');
      ctrl.stageHold(order: order('Ceftriaxone'), clinicianName: 'Dr', reason: 'Procedure');
      await tester.pump(const Duration(milliseconds: 300));

      final discard = find.byKey(const Key('mar-discard-staged'));
      await tester.ensureVisible(discard);
      await tester.tap(discard);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('discard-staged-keep')));
      await tester.pumpAndSettle();
      expect(ctrl.stagedChanges, hasLength(1), reason: 'kept');

      await tester.tap(discard);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('discard-staged-confirm')));
      await tester.pumpAndSettle();
      expect(ctrl.stagedChanges, isEmpty);
      await unmount(tester);
    });

    testWidgets('they wait with their encounter when the chart binds another', (tester) async {
      await pumpTab(tester, role: 'doctor');
      final ctrl = PatientScope.medicationsFor('p1');
      ctrl.stageStop(order: order('Ceftriaxone'), clinicianName: 'Dr', reason: 'Course done');
      ctrl.bindEncounter(patientId: 'p1', encounterId: 'e2');
      expect(ctrl.stagedChanges, isEmpty);
      ctrl.bindEncounter(patientId: 'p1', encounterId: 'e1');
      expect(ctrl.stagedChanges.single.changeType, StagedMedicationChangeType.stop);
      await unmount(tester);
    });
  });

  group('the dose dialog waits for the answer', () {
    Future<void> pumpDialog(WidgetTester tester, bool answer, List<int> calls) async {
      Get.put<DatabaseService>(MockDatabaseService());
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => AdministerMedicationDialog(
                  order: order('Ceftriaxone'),
                  onDocumented: ({
                    required AdministrationStatus status,
                    required String doseGiven,
                    required String routeUsed,
                    String? administeredBy,
                    String? administeredById,
                    String? witnessId,
                    String? witnessAttestationId,
                    String? injectionSite,
                    String? prnReason,
                    String? preDoseAssessment,
                    String? holdParameterReason,
                    String? earlyReason,
                    DateTime? actualTime,
                    String? reasonNotGiven,
                    String? notes,
                    bool overrideHold = false,
                    String? overrideReason,
                  }) async {
                    calls.add(1);
                    return answer;
                  },
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final finalize = find.text('Finalize Administration');
      await tester.ensureVisible(finalize);
      await tester.tap(finalize);
      await tester.pumpAndSettle();
    }

    testWidgets('not charted: it stays open with what was typed', (tester) async {
      final calls = <int>[];
      await pumpDialog(tester, false, calls);
      expect(calls, hasLength(1));
      expect(find.byType(AdministerMedicationDialog), findsOneWidget);
    });

    testWidgets('charted: it closes', (tester) async {
      final calls = <int>[];
      await pumpDialog(tester, true, calls);
      expect(calls, hasLength(1));
      expect(find.byType(AdministerMedicationDialog), findsNothing);
    });
  });
}
