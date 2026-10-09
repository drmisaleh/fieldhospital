// The OPD booking dialog, drawn from the design system: it lays out on a
// phone at 200% text with its fields stacked; a patient found is selected
// and the visit form opens; a new patient with no date of birth is filed
// by an age, the date marked estimated; and a walk-in for a patient the
// clinic already has booked asks before making a second visit.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/schedule_visit_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

void main() {
  setUp(Get.reset);
  tearDown(Get.reset);

  late MockDatabaseService db;
  late List<Patient> patients;

  Future<void> pumpDialog(
    WidgetTester tester, {
    double scale = 1.0,
    Size size = const Size(1200, 1800),
    Future<void> Function()? seed,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final auth = MockAuthService();
    Get.put<AuthService>(auth);
    final authController = Get.put<AuthController>(AuthController(AuthRepository(auth)));
    db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    await tester.runAsync(() async {
      await auth.login('admin@icrc-hospital.org', 'pw');
      await authController.loadRolesCache();
      patients = await db.getPatientsOnce();
      await seed?.call();
    });
    Get.put(PatientController(PatientRepository(db)));
    Get.put(DashboardController());
    // The controllers' lists arrive from the mock's streams.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: const Scaffold(body: Center(child: ScheduleOpdVisitDialog())),
    ));
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('lays out on a phone at 200% text, before and after a patient is chosen', (tester) async {
    await pumpDialog(tester, scale: 2.0, size: const Size(360, 800));
    expect(tester.takeException(), isNull);

    final select = find.byKey(Key('opd-select-patient-${patients.first.id}'));
    await tester.ensureVisible(select);
    await tester.pump();
    await tester.tap(select);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('2. OPD Visit Parameters'), findsOneWidget);

    for (var i = 0; i < 6; i++) {
      await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -500));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('a new patient with no date of birth is filed by an age, the date estimated', (tester) async {
    await pumpDialog(tester);
    await tester.tap(find.text('New Patient File'));
    await tester.pump();

    await tester.enterText(find.widgetWithText(TextFormField, 'Full Name *'), 'Amal Test Patient');
    await tester.enterText(find.widgetWithText(TextFormField, 'National ID / Passport *'), 'NID-TEST-77');
    await tester.enterText(find.byKey(const Key('opd-new-patient-age')), '40');
    // Sex is asked, never assumed: the file is not opened without it.
    await tester.tap(find.byKey(const Key('opd-register-patient')));
    await tester.pump();
    expect((await tester.runAsync(() => db.getPatientsOnce()))!.where((p) => p.nationalId == 'NID-TEST-77'), isEmpty);
    await tester.tap(find.byKey(const Key('new-patient-sex')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Female').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('opd-register-patient')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 600)));
    await tester.pump(const Duration(milliseconds: 300));

    final saved = (await tester.runAsync(() => db.getPatientsOnce()))!
        .firstWhere((p) => p.nationalId == 'NID-TEST-77');
    expect(saved.dobIsEstimated, isTrue);
    expect(saved.gender, Gender.female);
    expect(saved.dateOfBirth.year, DateTime.now().year - 40);
    expect(find.text('2. OPD Visit Parameters'), findsOneWidget);
  });

  testWidgets('a walk-in for a patient booked today asks to check the booking in', (tester) async {
    await pumpDialog(tester, seed: () async {
      await db.addEncounter(ClinicalService(
        id: '',
        // The mock's first patient is still checked in from an earlier
        // visit; the second has none.
        patientId: patients[1].id,
        type: ServiceType.opd,
        timestamp: DateTime.now().add(const Duration(minutes: 20)),
        isAdmissionScheduled: true,
        clinicName: 'Dressing Clinic',
      ));
    });
    await tester.tap(find.byKey(Key('opd-select-patient-${patients[1].id}')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('opd-schedule-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Required'), findsNothing, reason: 'the form validated');
    expect(find.text('Already booked'), findsOneWidget);
    expect(find.byKey(const Key('opd-check-in-booking')), findsOneWidget);
  });
}
