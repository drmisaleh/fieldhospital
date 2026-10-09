// A study cancelled from the chart is not the radiology department's work.
// The portal knew only "completed or not", so a CT nobody was to do sat
// among the pending, counted in "All-Time Pending".

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_routes.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/views/radiology_portal_view.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

void main() {
  setUp(Get.reset);
  tearDown(Get.reset);

  late String openId;
  late String cancelledId;
  late String oldCancelId;
  late String bookedId;

  RadiologyActionOrder study(String patientId, String encounterId, String site, String status) {
    // Earlier today, never yesterday: just after midnight, "30 minutes ago"
    // was a day the single-day lists do not show.
    final now = DateTime.now();
    final midnight = DateTime(now.year, now.month, now.day);
    final earlier = now.subtract(const Duration(minutes: 30));
    final at = earlier.isBefore(midnight) ? midnight : earlier;
    return RadiologyActionOrder(
      id: '',
      patientId: patientId,
      encounterId: encounterId,
      planId: 'plan1',
      createdAt: at,
      updatedAt: at,
      status: status,
      modality: 'CT',
      bodySite: site,
      tests: ['CT $site'],
    );
  }

  Future<void> pumpPortal(WidgetTester tester, String location) async {
    tester.view.physicalSize = const Size(1400, 2200);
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
      ));
      openId = await db.addRadiologyRequest(study(patient.id, encounterId, 'Head', 'requested'));
      cancelledId = await db.addRadiologyRequest(study(patient.id, encounterId, 'Chest', 'cancelled'));
      // Withdrawn before cancel_order existed (20261214200000).
      oldCancelId =
          await db.addRadiologyRequest(study(patient.id, encounterId, 'Abdomen', 'discontinued'));
      bookedId = await db.addRadiologyRequest(study(patient.id, encounterId, 'Spine', 'scheduled')
          .copyWith(scheduledAt: DateTime.now().add(const Duration(hours: 3))));
    });

    Get.put(PatientController(PatientRepository(db)));
    Get.put(DashboardController());

    final router = GoRouter(initialLocation: location, routes: [
      GoRoute(
        path: Routes.RADIOLOGY_PORTAL,
        builder: (_, _) => const Scaffold(body: RadiologyPortalTab()),
      ),
    ]);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('a cancelled study is not pending', (tester) async {
    await pumpPortal(tester, Routes.RADIOLOGY_PORTAL);
    expect(find.byKey(ValueKey(openId)), findsOneWidget);
    expect(find.byKey(ValueKey(cancelledId)), findsNothing);
    expect(find.byKey(ValueKey(oldCancelId)), findsNothing);
  });

  testWidgets("the day's pending list leaves it out", (tester) async {
    await pumpPortal(tester, '${Routes.RADIOLOGY_PORTAL}?scope=singleDay&status=pending');
    expect(find.byKey(ValueKey(openId)), findsOneWidget);
    expect(find.byKey(ValueKey(cancelledId)), findsNothing);
  });

  testWidgets("the day's full list shows it, marked cancelled", (tester) async {
    await pumpPortal(tester, '${Routes.RADIOLOGY_PORTAL}?scope=singleDay&status=both');
    expect(find.byKey(ValueKey(cancelledId)), findsOneWidget);
    expect(find.byKey(Key('radiology-cancelled-$cancelledId')), findsOneWidget);
    expect(find.byKey(Key('radiology-cancelled-$oldCancelId')), findsOneWidget);
    expect(find.byKey(Key('radiology-cancelled-$openId')), findsNothing);
  });

  testWidgets('a scheduled study says when it is booked for', (tester) async {
    await pumpPortal(tester, Routes.RADIOLOGY_PORTAL);
    final booked = find.byKey(Key('radiology-booked-$bookedId'));
    expect(booked, findsOneWidget);
    expect(find.descendant(of: booked, matching: find.textContaining('Booked for')), findsOneWidget);
    expect(find.descendant(of: booked, matching: find.textContaining('in 2h')), findsOneWidget);
    // A study only requested has no time yet.
    expect(find.byKey(Key('radiology-booked-$openId')), findsNothing);
  });
}
