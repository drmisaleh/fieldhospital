import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:fieldhospital/data/models/blood_unit.dart';
import 'package:fieldhospital/data/models/patient.dart';
import 'package:fieldhospital/data/models/user_profile.dart';
import 'package:fieldhospital/data/repositories/auth_repository.dart';
import 'package:fieldhospital/data/repositories/patient_repository.dart';
import 'package:fieldhospital/data/services/auth_service.dart';
import 'package:fieldhospital/data/services/database_service.dart';
import 'package:fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:fieldhospital/ui/features/bloodbank/widgets/patient_blood_group_dialog.dart';
import 'package:fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:fieldhospital/ui/features/patient/widgets/blood_group_order_check.dart';

/// The patient's blood group is one record (20261230300000): a grouping
/// ordered when it is already there is asked about, and the group is changed
/// only with a reason.
void main() {
  late MockDatabaseService db;
  late String patientId;

  Patient patient() => Get.find<PatientController>().patients.firstWhere((p) => p.id == patientId);

  Future<void> seed(WidgetTester tester, {bool grouped = true}) async {
    tester.view.physicalSize = const Size(1400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final auth = MockAuthService();
    Get.put<AuthService>(auth);
    db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    await tester.runAsync(() async {
      await auth.login('admin@fieldhospital.local', 'pw');
      patientId = await db.addPatient(Patient.create(
        name: 'Huda Saleh',
        dateOfBirth: DateTime(1992, 3, 4),
        nationalId: 'BG-1',
        gender: Gender.female,
        phoneNumbers: const ['N/A'],
      ));
      if (grouped) {
        await db.recordBloodGroup(patientId: patientId, abo: AboGroup.a, rh: RhD.positive, specimenId: 's1');
        await db.recordBloodGroup(patientId: patientId, abo: AboGroup.o, rh: RhD.negative, specimenId: 's2');
      }
    });
    final authCtrl = Get.put(AuthController(AuthRepository(auth)));
    authCtrl.user.value = UserProfile(uid: 'admin1', name: 'Admin', email: 'a@x.org', role: 'admin');
    Get.put(PatientController(PatientRepository(db)));
    Get.put(DashboardController());
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump();
  }

  /// A button that asks [confirmGroupingOrders] for [tests], and what it said.
  Future<List<bool>> orderButton(WidgetTester tester, List<String> tests) async {
    final answers = <bool>[];
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async =>
              answers.add(await confirmGroupingOrders(context, patientId: patientId, tests: tests)),
          child: const Text('order'),
        ),
      ),
    ));
    await tester.tap(find.text('order'));
    await tester.pumpAndSettle();
    return answers;
  }

  setUp(Get.reset);
  tearDown(Get.reset);

  group('ordering a grouping', () {
    testWidgets('asks when the patient has a group, and goes on when told to', (tester) async {
      await seed(tester);
      final answers = await orderButton(tester, ['CBC', 'ABORH']);
      expect(answers, isEmpty, reason: 'still asking');
      expect(find.byKey(const Key('blood-group-on-record')), findsOneWidget);
      expect(find.textContaining('on record as A+'), findsOneWidget);
      expect(find.textContaining('disputed'), findsOneWidget, reason: 'the second sample disagreed');
      await tester.tap(find.byKey(const Key('confirm-grouping-order')));
      await tester.pumpAndSettle();
      expect(answers, [true]);
    });

    testWidgets('going back orders nothing', (tester) async {
      await seed(tester);
      final answers = await orderButton(tester, ['ABO & Rh(D) Blood Group']);
      await tester.tap(find.text('Go back'));
      await tester.pumpAndSettle();
      expect(answers, [false]);
    });

    testWidgets('says nothing for a patient not yet grouped', (tester) async {
      await seed(tester, grouped: false);
      final answers = await orderButton(tester, ['ABORH']);
      expect(find.byKey(const Key('blood-group-on-record')), findsNothing);
      expect(answers, [true]);
    });

    test('only groupings count, by name or catalog code', () {
      expect(groupingTests(['CBC', 'Crossmatch', 'Basic metabolic panel']), isEmpty);
      expect(groupingTests(['ABORH', 'Blood Group & Crossmatch']), hasLength(2));
    });
  });

  group('the blood group on record', () {
    testWidgets('is read-only and changed with a reason, to a group a grouping found', (tester) async {
      await seed(tester);
      AppToast.clearAll();
      addTearDown(AppToast.clearAll);
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showPatientBloodGroupDialog(context, patient()),
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();

      expect(find.text('Blood group A+'), findsOneWidget);
      expect(find.byKey(const Key('blood-group-disputed')), findsOneWidget);

      await tester.tap(find.byKey(const Key('change-blood-group')));
      await tester.pumpAndSettle();
      // Only what a grouping found: O-, not any group at all.
      expect(find.byKey(const Key('blood-group-choice-O-')), findsOneWidget);
      expect(find.byKey(const Key('blood-group-choice-B+')), findsNothing);

      await tester.tap(find.byKey(const Key('blood-group-choice-O-')));
      await tester.pump();
      final confirm = find.byKey(const Key('confirm-change-blood-group'));
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull, reason: 'no reason yet');

      await tester.enterText(find.byKey(const Key('blood-group-change-reason')), "s1 was the next bed's tube");
      await tester.pump();
      await tester.tap(confirm);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pumpAndSettle();

      final record = await tester.runAsync(() => db.getPatientBloodGroupRecord(patientId));
      expect(record!.changes.single.toGroup, 'O-');
      expect(record.changes.single.reason, "s1 was the next bed's tube");
      expect(AppToast.toasts.map((t) => t.title), ['Blood group changed']);
      // The dialog reads the record again.
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.textContaining("s1 was the next bed's tube"), findsWidgets,
          reason: 'the change and the voided grouping say why');
    });
  });
}
