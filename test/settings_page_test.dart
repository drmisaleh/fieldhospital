// The Settings page opens one section at a time. A wide screen lists the
// sections beside the open one and opens the first when none is named; a
// narrow one lists them on a page of their own and opens each on another,
// with a way back. The section is the address's `?section=`.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_routes.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/surgery_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/views/dashboard_view.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/surgery/controllers/surgery_controller.dart';

void main() {
  setUp(Get.reset);
  tearDown(Get.reset);

  late GoRouter router;

  Future<void> pumpSettings(
    WidgetTester tester,
    String location, {
    Size size = const Size(1280, 900),
    double scale = 1.0,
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
    });
    Get.put(PatientController(PatientRepository(db)));
    Get.put(DashboardController());
    Get.put(SurgeryController(SurgeryRepository(db)));

    router = GoRouter(initialLocation: location, routes: [
      GoRoute(
        path: Routes.SETTINGS,
        builder: (_, state) => Scaffold(
          body: DashboardView.settings(section: state.uri.queryParameters['section']),
        ),
      ),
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
  }

  String section() => router.routeInformationProvider.value.uri.queryParameters['section'] ?? '';

  testWidgets('a wide screen opens the first section beside the list', (tester) async {
    await pumpSettings(tester, Routes.SETTINGS);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('settings-nav-wards')), findsOneWidget);
    expect(find.text('Add clinic'), findsOneWidget);
    // One section at a time: the wards panel is not on the page as well.
    expect(find.text('Add ward'), findsNothing);
    expect(find.byKey(const Key('settings-back')), findsNothing);
  });

  testWidgets('choosing a section puts it in the address and opens it alone', (tester) async {
    await pumpSettings(tester, Routes.SETTINGS);
    await tester.tap(find.byKey(const Key('settings-nav-wards')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(section(), 'wards');
    expect(find.text('Add ward'), findsOneWidget);
    expect(find.text('Add clinic'), findsNothing);
  });

  testWidgets('a section named in the address opens', (tester) async {
    await pumpSettings(tester, '${Routes.SETTINGS}?section=theatres');
    expect(find.text('Add theatre'), findsOneWidget);
  });

  testWidgets('a narrow screen lists the sections, opens one, and goes back', (tester) async {
    await pumpSettings(tester, Routes.SETTINGS, size: const Size(390, 844));
    const clinics = Key('settings-nav-clinics');
    // The list alone: no section is open beside it.
    expect(find.text('Add clinic'), findsNothing);

    await tester.tap(find.byKey(clinics));
    await tester.pump(const Duration(milliseconds: 500));
    expect(section(), 'clinics');
    expect(tester.takeException(), isNull);
    expect(find.byKey(clinics), findsNothing);
    expect(find.text('Add clinic'), findsOneWidget);

    await tester.tap(find.byKey(const Key('settings-back')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(section(), '');
    expect(find.byKey(clinics), findsOneWidget);
  });

  // Every section opens on a phone at the largest text size without
  // overflowing: the places and services panels are rows with actions.
  for (final slug in const ['clinics', 'er-rooms', 'wards', 'theatres', 'service-lines']) {
    testWidgets('$slug lays out on a phone at 200% text', (tester) async {
      await pumpSettings(tester, '${Routes.SETTINGS}?section=$slug', size: const Size(360, 800), scale: 2.0);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the list lays out on a phone at 200% text', (tester) async {
    await pumpSettings(tester, Routes.SETTINGS, size: const Size(360, 800), scale: 2.0);
    expect(tester.takeException(), isNull);
    expect(find.text('Settings'), findsOneWidget);
  });

  testWidgets('the pages that were only words are gone', (tester) async {
    await pumpSettings(tester, Routes.SETTINGS);
    expect(find.text('Database Engine Mode'), findsNothing);
    expect(find.text('Departmental Formularies & Clinical Catalogs'), findsNothing);
    expect(find.text('Theme Preferences'), findsNothing);
  });
}
