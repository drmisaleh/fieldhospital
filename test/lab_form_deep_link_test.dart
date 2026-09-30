// `/lab-portal/<id>` typed into the address bar arrives with only the id:
// no patient, no request in hand. The form used to give up at once and
// show a blank ordering form for "Unknown Patient". It now waits for the
// lists the id is looked up in, and says so when the id is nobody's.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:icrc_fieldhospital/ui/features/lab/views/lab_form_view.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

void main() {
  late MockDatabaseService db;
  late String requestId;
  late String patientName;

  Future<void> pump(WidgetTester tester, {String? openId}) async {
    tester.view.physicalSize = const Size(1400, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final auth = MockAuthService();
    Get.put<AuthService>(auth);
    db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    await tester.runAsync(() async {
      await auth.login('admin@icrc-hospital.org', 'pw');
      final patient = (await db.getPatientsOnce()).first;
      patientName = patient.name;
      final encounterId = await db.addEncounter(ClinicalService(
        id: '',
        patientId: patient.id,
        type: ServiceType.opd,
        timestamp: DateTime.now(),
      ));
      requestId = await db.addLabRequest(LabActionOrder(
        id: '',
        patientId: patient.id,
        encounterId: encounterId,
        planId: 'plan1',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        tests: const ['CBC'],
      ));
    });
    // The controllers bind their streams now; nothing has arrived yet when
    // the form first builds, which is the address-bar case.
    Get.put(PatientController(PatientRepository(db)));
    Get.put(DashboardController());
    await tester.pumpWidget(MaterialApp(home: LabFormView(requestId: openId ?? requestId)));
  }

  setUp(Get.reset);
  tearDown(Get.reset);

  testWidgets('a request opened by its id alone is shown once the lists arrive', (tester) async {
    await pump(tester);
    // The mock's streams deliver before the first frame, so the form may
    // already be open here; whether it waited or not, it must never have
    // shown the ordering form meanwhile.
    expect(find.text('Request Laboratory Tests'), findsNothing);

    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(find.text('Lab Order & Results'), findsOneWidget);
    expect(find.text(patientName), findsOneWidget);
    expect(find.text('Unknown Patient'), findsNothing);
    expect(find.byKey(const Key('lab-test-entry-CBC')), findsOneWidget);
  });

  testWidgets('an id that is nobody\'s says so rather than opening a form for nobody',
      (tester) async {
    await pump(tester, openId: 'no-such-request');
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const Key('lab-request-loading')), findsOneWidget);
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('lab-request-not-found')), findsOneWidget);
    expect(find.text('Unknown Patient'), findsNothing);
    expect(find.text('Request Laboratory Tests'), findsNothing);
  });
}
