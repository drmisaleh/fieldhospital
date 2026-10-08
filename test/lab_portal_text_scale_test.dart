// The laboratory portal at the largest text size the app offers (200%) on a
// phone: the header, the toolbar and the cards - a STAT order, a rejected
// specimen, a critical value waiting for its call-back and a completed
// order - lay out with nothing overflowing. A RenderFlex overflow is
// reported to the test as an exception.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_routes.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/views/lab_portal_view.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

void main() {
  setUp(Get.reset);
  tearDown(Get.reset);

  LabActionOrder order(String patientId, String encounterId, List<String> tests,
          {String status = 'received', ActionPriority priority = ActionPriority.routine, Map<String, dynamic> extra = const {}}) =>
      LabActionOrder.fromMap({
        ...LabActionOrder(
          id: '',
          patientId: patientId,
          encounterId: encounterId,
          planId: 'plan1',
          createdAt: DateTime.now().subtract(const Duration(hours: 2)),
          updatedAt: DateTime.now(),
          status: status,
          priority: priority,
          tests: tests,
        ).toMap(),
        ...extra,
      });

  Future<void> pumpPortal(WidgetTester tester, String location) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final auth = MockAuthService();
    Get.put<AuthService>(auth);
    final authRepo = AuthRepository(auth);
    Get.put<AuthRepository>(authRepo);
    final authController = Get.put<AuthController>(AuthController(authRepo));
    final db = MockDatabaseService();
    Get.put<DatabaseService>(db);

    await tester.runAsync(() async {
      await auth.login('admin@icrc-hospital.org', 'pw');
      await authController.loadRolesCache();
      final patient = (await db.getPatientsOnce()).first;
      final encounterId = await db.addEncounter(ClinicalService(
        id: '',
        patientId: patient.id,
        type: ServiceType.admission,
        timestamp: DateTime.now(),
        wardNumber: '3',
        bedNumber: '9',
      ));
      final now = DateTime.now().toUtc().toIso8601String();
      await db.addLabRequest(order(patient.id, encounterId, ['Crossmatch 2 units', 'Full blood count with differential'],
          priority: ActionPriority.stat, extra: {'accessionNumber': 'L261008-0042'}));
      await db.addLabRequest(order(patient.id, encounterId, ['Potassium'], status: 'rejected', extra: {
        'rejectedAt': now,
        'rejectionReason': 'hemolyzed',
        'rejectionNotes': 'Visibly haemolysed after a difficult draw; please redraw from the other arm',
      }));
      await db.addLabRequest(order(patient.id, encounterId, ['Electrolytes'], status: 'completed', extra: {
        'completedAt': now,
        'criticalResult': true,
        'secondCheckDue': true,
        'correctionReason': 'Transcription error on the first entry',
        'testResults': {'Electrolytes': 'K+ 6.9 mmol/L, Na+ 131 mmol/L'},
      }));
    });

    Get.put(PatientController(PatientRepository(db)));
    Get.put(DashboardController());

    final router = GoRouter(initialLocation: location, routes: [
      GoRoute(path: Routes.LAB_PORTAL, builder: (_, _) => const Scaffold(body: LabPortalTab())),
    ]);
    await tester.pumpWidget(MaterialApp.router(
      theme: AppTheme.lightTheme,
      routerConfig: router,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2.0)),
        child: child!,
      ),
    ));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('the open worklist', (tester) async {
    await pumpPortal(tester, Routes.LAB_PORTAL);
    expect(tester.takeException(), isNull);
    expect(find.text('Laboratory Portal'), findsOneWidget);
  });

  testWidgets('the open worklist, scrolled through its cards', (tester) async {
    await pumpPortal(tester, Routes.LAB_PORTAL);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -1500));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('the completed log', (tester) async {
    await pumpPortal(tester, '${Routes.LAB_PORTAL}?view=completed');
    expect(tester.takeException(), isNull);
  });
}
