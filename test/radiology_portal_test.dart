// The radiology portal puts each study where it is done (20261224300000):
// the department, the portable round, the doctors' ultrasound, referrals.
// A study cancelled from the chart is not the department's work; the day's
// record shows it, marked cancelled.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_routes.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/models/workspace_portal.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/imaging_models.dart';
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
  late String deptId;
  late String portableId;
  late String usId;
  late String referralId;
  late String doneId;
  late String doneUsId;
  late String oldDoneId;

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

  RadiologyActionOrder fromCatalog(String patientId, String encounterId, String code, {bool portable = false}) {
    final study = BuiltInImagingCatalog.standard.firstWhere((s) => s.code == code);
    return RadiologyActionOrder.fromStudy(
      study,
      patientId: patientId,
      encounterId: encounterId,
      planId: 'plan1',
      createdAt: DateTime.now().subtract(const Duration(minutes: 10)),
      portable: portable,
    );
  }

  Future<void> pumpPortal(
    WidgetTester tester,
    String location, {
    bool extra = false,
    String email = 'admin@icrc-hospital.org',
  }) async {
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
      await auth.login(email, 'pw');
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
          .copyWith(scheduledAt: DateTime.now().add(const Duration(hours: 3)), portable: true));
      if (extra) {
        deptId = await db.addRadiologyRequest(fromCatalog(patient.id, encounterId, 'xr_chest'));
        portableId = await db.addRadiologyRequest(fromCatalog(patient.id, encounterId, 'xr_pelvis', portable: true));
        usId = await db.addRadiologyRequest(fromCatalog(patient.id, encounterId, 'us_abdomen'));
        referralId = await db.addRadiologyRequest(fromCatalog(patient.id, encounterId, 'ct_head'));
        final now = DateTime.now();
        doneId = await db.addRadiologyRequest(fromCatalog(patient.id, encounterId, 'xr_knee')
            .copyWith(status: 'completed', completedAt: now, reportSummary: 'No fracture.'));
        doneUsId = await db.addRadiologyRequest(fromCatalog(patient.id, encounterId, 'us_abdomen')
            .copyWith(status: 'completed', completedAt: now, reportSummary: 'Normal.'));
        final tenDaysAgo = now.subtract(const Duration(days: 10));
        oldDoneId = await db.addRadiologyRequest(fromCatalog(patient.id, encounterId, 'xr_skull')
            .copyWith(status: 'completed', completedAt: tenDaysAgo, updatedAt: tenDaysAgo, reportSummary: 'No fracture.'));
      }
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

  testWidgets('a cancelled study is not the department\'s work', (tester) async {
    await pumpPortal(tester, Routes.RADIOLOGY_PORTAL);
    expect(find.byKey(ValueKey(openId)), findsOneWidget);
    expect(find.byKey(ValueKey(cancelledId)), findsNothing);
    expect(find.byKey(ValueKey(oldCancelId)), findsNothing);
  });

  testWidgets("the day's record shows it, marked cancelled", (tester) async {
    await pumpPortal(tester, '${Routes.RADIOLOGY_PORTAL}?view=completed');
    expect(find.byKey(ValueKey(cancelledId)), findsOneWidget);
    expect(find.byKey(Key('radiology-cancelled-$cancelledId')), findsOneWidget);
    expect(find.byKey(Key('radiology-cancelled-$oldCancelId')), findsOneWidget);
    expect(find.byKey(ValueKey(openId)), findsNothing, reason: 'still to do');
  });

  testWidgets('an old completed-status link opens the completed view', (tester) async {
    await pumpPortal(tester, '${Routes.RADIOLOGY_PORTAL}?scope=singleDay&status=completed');
    expect(find.byKey(ValueKey(cancelledId)), findsOneWidget);
  });

  testWidgets('a booked bedside study says when it is booked for', (tester) async {
    await pumpPortal(tester, '${Routes.RADIOLOGY_PORTAL}?view=portable');
    final booked = find.byKey(Key('radiology-booked-$bookedId'));
    expect(booked, findsOneWidget);
    final line = tester.widget<Text>(booked).data!;
    expect(line, contains('Booked for'));
    expect(line, contains('in 2h'));
    // A study only requested has no time yet.
    expect(find.byKey(Key('radiology-booked-$openId')), findsNothing);
    // Its time may be moved.
    expect(find.byKey(Key('radiology-rebook-$bookedId')), findsOneWidget);
    expect(find.byKey(Key('radiology-book-$bookedId')), findsNothing);
  });

  testWidgets('the catalog is a view of the portal', (tester) async {
    await pumpPortal(tester, '${Routes.RADIOLOGY_PORTAL}?view=catalog');
    expect(find.text('Imaging Study Catalog'), findsOneWidget);
  });

  testWidgets('each study goes to its own view', (tester) async {
    await pumpPortal(tester, Routes.RADIOLOGY_PORTAL, extra: true);
    // Department: the plain CT from before the catalog, and the chest film.
    expect(find.byKey(ValueKey(deptId)), findsOneWidget);
    expect(find.byKey(ValueKey(portableId)), findsNothing);
    expect(find.byKey(ValueKey(usId)), findsNothing);
    expect(find.byKey(ValueKey(referralId)), findsNothing);
    expect(find.byKey(Key('radiology-write-report-$deptId')), findsOneWidget);

    await tester.tap(find.byKey(const Key('radiology-view-portable')));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey(portableId)), findsOneWidget);
    expect(find.byKey(Key('radiology-book-$portableId')), findsOneWidget);

    await tester.tap(find.byKey(const Key('radiology-view-ultrasound')));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey(usId)), findsOneWidget);
    expect(find.byKey(Key('radiology-record-us-$usId')), findsOneWidget);
    expect(find.byKey(Key('radiology-write-report-$usId')), findsNothing);

    await tester.tap(find.byKey(const Key('radiology-view-referrals')));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey(referralId)), findsOneWidget);
    expect(find.byKey(Key('radiology-refer-$referralId')), findsOneWidget);
  });

  testWidgets('a radiographer has no ultrasound view, and reports no ultrasound', (tester) async {
    await pumpPortal(tester, '${Routes.RADIOLOGY_PORTAL}?view=ultrasound', extra: true, email: 'xray@icrc-hospital.org');
    expect(find.byKey(const Key('radiology-view-ultrasound')), findsNothing);
    expect(find.byKey(ValueKey(deptId)), findsOneWidget, reason: 'an unknown view opens the department');
  });

  testWidgets('a doctor who performs ultrasound opens it on the ultrasound', (tester) async {
    await pumpPortal(tester, Routes.RADIOLOGY_PORTAL, extra: true, email: 'doctor@icrc-hospital.org');
    expect(find.byKey(const Key('radiology-view-department')), findsNothing);
    expect(find.byKey(const Key('radiology-view-portable')), findsNothing);
    expect(find.byKey(ValueKey(usId)), findsOneWidget);
    expect(find.byKey(Key('radiology-record-us-$usId')), findsOneWidget);
  });

  test('perform_ultrasound opens the portal; it opens no other', () {
    bool doctor(String p) => p == AppPermissions.performUltrasound;
    expect(AppRouter.mayOpenSection(Routes.RADIOLOGY_PORTAL, doctor), isTrue);
    expect(AppRouter.mayOpenSection(Routes.LAB_PORTAL, doctor), isFalse);
    expect(WorkspacePortal.radiology.openableBy(doctor), isTrue);
    expect(WorkspacePortal.lab.openableBy(doctor), isFalse);
    expect(AppRouter.mayOpenSection(Routes.RADIOLOGY_PORTAL, (_) => false), isFalse);
  });

  testWidgets('a written report is opened again from the day\'s record', (tester) async {
    await pumpPortal(tester, '${Routes.RADIOLOGY_PORTAL}?view=completed', extra: true);
    expect(find.byKey(Key('radiology-open-report-$doneId')), findsOneWidget);
    // A doctor's ultrasound report is not the radiographer's to reopen.
    expect(find.byKey(ValueKey(doneUsId)), findsOneWidget);
    expect(find.byKey(Key('radiology-open-report-$doneUsId')), findsNothing);
  });

  testWidgets('it says when the worklist is loading or could not be loaded', (tester) async {
    await pumpPortal(tester, Routes.RADIOLOGY_PORTAL);
    final dash = Get.find<DashboardController>();
    dash.radiologyLoaded.value = false;
    await tester.pump();
    expect(find.byKey(const Key('radiology-worklist-loading')), findsOneWidget);
    expect(find.byKey(const Key('radiology-empty')), findsNothing);
    dash.radiologyError.value = 'Network unreachable';
    await tester.pump();
    expect(find.byKey(const Key('radiology-worklist-error')), findsOneWidget);
    expect(find.byKey(ValueKey(openId)), findsNothing);
  });

  testWidgets('after a badge switch the list is the view its tab shows', (tester) async {
    await pumpPortal(tester, '${Routes.RADIOLOGY_PORTAL}?view=portable', extra: true);
    expect(find.byKey(ValueKey(portableId)), findsOneWidget);
    // A doctor badges in: the portable round is radiology's.
    final auth = Get.find<AuthController>();
    auth.user.value = auth.user.value!.copyWith(role: 'doctor');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('radiology-view-portable')), findsNothing);
    expect(find.byKey(ValueKey(portableId)), findsNothing);
    expect(find.byKey(ValueKey(usId)), findsOneWidget, reason: 'their first view, the ultrasound');
  });

  testWidgets('the record of an earlier day is read for that day', (tester) async {
    final day = DateTime.now().subtract(const Duration(days: 10));
    final date = '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
    await pumpPortal(tester, '${Routes.RADIOLOGY_PORTAL}?view=completed&date=$date', extra: true);
    expect(find.byKey(ValueKey(oldDoneId)), findsOneWidget);
    expect(find.byKey(ValueKey(doneId)), findsNothing, reason: 'completed today, not that day');
  });

  testWidgets('a day still to come in the link is today', (tester) async {
    await pumpPortal(tester, '${Routes.RADIOLOGY_PORTAL}?view=completed&date=2099-01-01', extra: true);
    expect(tester.takeException(), isNull);
    expect(find.byKey(ValueKey(doneId)), findsOneWidget);
    await tester.tap(find.byKey(const Key('radiology-day')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'the date picker opens on a day it may show');
  });
}
