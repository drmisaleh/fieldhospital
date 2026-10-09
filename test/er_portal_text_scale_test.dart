// The ER board at the largest text size the app offers (200%) on a phone:
// the header, the toolbar, the counts and the cards - an untriaged patient
// with a long complaint, an unidentified casualty, a patient seen and one
// whose visit has ended - lay out with nothing overflowing. A RenderFlex
// overflow is reported to the test as an exception.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_routes.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/er_room.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/views/er_portal_view.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

void main() {
  setUp(Get.reset);
  tearDown(Get.reset);

  Future<void> pumpBoard(
    WidgetTester tester,
    String location, {
    double scale = 2.0,
    Size size = const Size(390, 844),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final auth = MockAuthService();
    Get.put<AuthService>(auth);
    final authController = Get.put<AuthController>(AuthController(AuthRepository(auth)));
    final db = MockDatabaseService();
    Get.put<DatabaseService>(db);

    await tester.runAsync(() async {
      await auth.login('admin@icrc-hospital.org', 'pw');
      await authController.loadRolesCache();
      await db.addErRoom(ErRoom(
        id: 'resus',
        name: 'Resuscitation bay',
        code: 'RESUS',
        capacity: 2,
        defaultTriage: ErTriageLevel.immediate,
        createdAt: DateTime(2026, 10, 1),
      ));
      final patients = await db.getPatientsOnce();
      final now = DateTime.now();
      ClinicalService er(int i, {Duration ago = const Duration(hours: 1)}) => ClinicalService(
            id: '',
            patientId: patients[i % patients.length].id,
            type: ServiceType.er,
            timestamp: now.subtract(ago),
          );
      await db.addEncounter(er(0, ago: const Duration(hours: 5)).copyWith(
        erRoomId: 'resus',
        chiefComplaint: 'Fall from a third-floor balcony with a reduced level of '
            'consciousness, an open fracture of the left femur and suspected pelvic injury',
      ));
      await db.addEncounter(er(1).copyWith(
        triageLevel: ErTriageLevel.immediate,
        casualtyTag: 'MCI-0042',
        icrcId: '01.01.26.900',
        chiefComplaint: 'Blast injury',
      ));
      await db.addEncounter(er(2, ago: const Duration(minutes: 40)).copyWith(
        triageLevel: ErTriageLevel.urgent,
        seenAt: now.subtract(const Duration(minutes: 15)),
        seenByName: 'Dr Amira Haddad-Al-Rashidi',
      ));
      await db.addEncounter(er(3, ago: const Duration(hours: 3)).copyWith(
        triageLevel: ErTriageLevel.nonUrgent,
        disposition: EncounterDisposition.referToHospital,
        referredHospitalName: 'Regional Teaching Hospital of the Northern Governorate',
        dischargeDateTime: now.subtract(const Duration(hours: 1)),
      ));
    });

    Get.put(PatientController(PatientRepository(db)));
    Get.put(DashboardController());

    final router = GoRouter(initialLocation: location, routes: [
      GoRoute(path: Routes.ER_PORTAL, builder: (_, _) => const Scaffold(body: ErPortalTab())),
    ]);
    await tester.pumpWidget(MaterialApp.router(
      theme: AppTheme.lightTheme,
      routerConfig: router,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
    ));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('everyone in the ER now', (tester) async {
    await pumpBoard(tester, Routes.ER_PORTAL);
    expect(tester.takeException(), isNull);
    expect(find.text('Emergency Room (ER)'), findsOneWidget);
  });

  testWidgets('everyone in the ER now, scrolled through the cards', (tester) async {
    await pumpBoard(tester, Routes.ER_PORTAL);
    for (var i = 0; i < 6; i++) {
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -700));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets("a day's arrivals, with a visit that has ended", (tester) async {
    await pumpBoard(tester, '${Routes.ER_PORTAL}?view=day');
    for (var i = 0; i < 6; i++) {
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -700));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('the board at 100% sorts the untriaged patient first', (tester) async {
    await pumpBoard(tester, Routes.ER_PORTAL, scale: 1.0, size: const Size(1200, 3000));
    expect(tester.takeException(), isNull);
    final first = tester.getTopLeft(find.textContaining('third-floor balcony')).dy;
    final second = tester.getTopLeft(find.text('Blast injury')).dy;
    expect(first, lessThan(second), reason: 'untriaged before Red');
  });

  testWidgets('the New ER Visit button sits at the right of the header', (tester) async {
    await pumpBoard(tester, Routes.ER_PORTAL, scale: 1.0, size: const Size(1400, 1200));
    final button = tester.getRect(find.byKey(const Key('er-new-visit')));
    final header = tester.getRect(find.byType(AppPageHeader));
    expect(find.text('New ER Visit'), findsOneWidget);
    expect(button.right, header.right);
  });

  testWidgets('every filter is in one menu, and Clear all lets them go', (tester) async {
    await pumpBoard(tester, Routes.ER_PORTAL, scale: 1.0, size: const Size(1200, 3000));
    expect(find.byKey(const Key('er-triage-immediate')), findsNothing, reason: 'no chips on the board');
    expect(find.byKey(const Key('er-reset')), findsNothing);

    await tester.tap(find.byKey(const Key('er-filters')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('er-filter-triage')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('er-triage-immediate')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('er-active-triage')), findsOneWidget);
    expect(find.text('Filters · 1'), findsOneWidget);
    expect(find.text('Blast injury'), findsOneWidget);
    expect(find.textContaining('third-floor balcony'), findsNothing);

    await tester.tap(find.byKey(const Key('er-reset')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('er-active-triage')), findsNothing);
    expect(find.text('Filters'), findsOneWidget);
    expect(find.textContaining('third-floor balcony'), findsOneWidget);
  });

  testWidgets('a filter in force lets go from its own cross', (tester) async {
    await pumpBoard(tester, '${Routes.ER_PORTAL}?room=resus', scale: 1.0, size: const Size(1200, 3000));
    expect(find.byKey(const Key('er-active-room')), findsOneWidget);
    expect(find.text('Blast injury'), findsNothing);
    await tester.tap(find.descendant(
      of: find.byKey(const Key('er-active-room')),
      matching: find.byIcon(LucideIcons.x),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('er-active-room')), findsNothing);
    expect(find.text('Blast injury'), findsOneWidget);
  });

  testWidgets('the filters in force, at 200% on a phone', (tester) async {
    await pumpBoard(tester, '${Routes.ER_PORTAL}?triage=immediate&room=resus&mine=1&unseen=1');
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('er-reset')), findsOneWidget);
    await tester.tap(find.byKey(const Key('er-filters')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
