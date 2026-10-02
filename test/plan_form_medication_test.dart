import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_plan_form.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widgets/patient_scope.dart';

/// The plan's medication section: Add, the one thing done most, and the
/// changes to what is on the chart, each saying how many it may apply to and
/// offered only when there is one - where it was five fixed-width tiles in
/// small print, every one offered whatever the chart held.
void main() {
  setUp(() {
    Get.put<PatientRepository>(PatientRepository(MockDatabaseService()));
    Get.put(PatientSessionRegistry());
  });
  tearDown(Get.reset);

  MedicationOrder med(String id, MedicationOrderStatus status) {
    final now = DateTime.now();
    return MedicationOrder(
      id: id,
      patientId: 'p1',
      encounterId: 'e1',
      planId: 'plan1',
      medicationId: id,
      medicationName: id,
      dose: '1',
      unit: 'g',
      route: 'IV',
      schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 24),
      startAt: now,
      createdAt: now,
      updatedAt: now,
      status: status,
    );
  }

  Future<void> pumpForm(
    WidgetTester tester, {
    List<MedicationOrder> orders = const [],
    bool er = false,
  }) async {
    Get.put<DatabaseService>(MockDatabaseService());
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    auth.user.value = UserProfile(uid: 'u1', name: 'Dr. Haddad', email: 'd@x.org', role: 'doctor');
    await tester.pump(const Duration(milliseconds: 500));
    PatientScope.medicationsFor('p1').orders.assignAll(orders);
    tester.view.physicalSize = const Size(1400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(GetMaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: ClinicalPlanForm(
          patientId: 'p1',
          encounterId: 'e1',
          initialCategory: ActionCategory.medication,
          isErEncounter: er,
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  ButtonStyleButton change(WidgetTester tester, String key) =>
      tester.widget<ButtonStyleButton>(find.byKey(Key('med-action-$key')));

  String label(WidgetTester tester, String key) => tester
      .widget<Text>(find.descendant(of: find.byKey(Key('med-action-$key')), matching: find.byType(Text)))
      .data!;

  testWidgets('with nothing on the chart, Add - and no change that has nothing to change',
      (tester) async {
    await pumpForm(tester);
    expect(find.text('none active or held'), findsOneWidget);
    expect(find.byKey(const Key('med-action-add')), findsOneWidget);
    for (final key in ['adjust', 'hold', 'resume', 'stop']) {
      expect(change(tester, key).onPressed, isNull, reason: key);
    }
    await unmount(tester);
  });

  testWidgets('each change says how many it may apply to', (tester) async {
    await pumpForm(tester, orders: [
      med('Ceftriaxone', MedicationOrderStatus.active),
      med('Metronidazole', MedicationOrderStatus.active),
      med('Enoxaparin', MedicationOrderStatus.onHold),
    ]);
    expect(find.text('2 active · 1 held'), findsOneWidget);
    expect(label(tester, 'adjust'), 'Adjust (2)');
    expect(label(tester, 'hold'), 'Hold (2)');
    expect(label(tester, 'resume'), 'Resume (1)');
    expect(label(tester, 'stop'), 'Stop (3)');
    for (final key in ['adjust', 'hold', 'resume', 'stop']) {
      expect(change(tester, key).onPressed, isNotNull, reason: key);
    }
    await unmount(tester);
  });

  testWidgets('with only a held medicine, only Resume and Stop are offered', (tester) async {
    await pumpForm(tester, orders: [med('Enoxaparin', MedicationOrderStatus.onHold)]);
    expect(change(tester, 'adjust').onPressed, isNull);
    expect(change(tester, 'hold').onPressed, isNull);
    expect(change(tester, 'resume').onPressed, isNotNull);
    expect(change(tester, 'stop').onPressed, isNotNull);
    await unmount(tester);
  });

  testWidgets('in the ER, the STAT-only rule is said in one line', (tester) async {
    await pumpForm(tester, er: true);
    expect(find.text('ER: STAT (immediate) medication orders only.'), findsOneWidget);
    await unmount(tester);
  });
}
