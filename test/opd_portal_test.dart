// The OPD board as the desk and the clinic use it: a tile taps to the
// patients in that state; a clinic running today is listed before its first
// patient, with how full it is; a search that finds nobody today says where
// it does; a patient still here from yesterday stays on today's queue; a
// patient here shows when their vitals are not taken; a clinic named in the
// link that no longer exists stops filtering; a long queue is built as it
// scrolls in; and the board lays out on a phone at 200% text.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_routes.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/outpatient_clinic.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/views/opd_portal_view.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

const _busy = 'clinic-busy';
const _quiet = 'clinic-quiet';

void main() {
  setUp(Get.reset);
  tearDown(Get.reset);

  late GoRouter router;
  late List<Patient> patients;

  Future<void> pumpBoard(
    WidgetTester tester, {
    String query = '?clinicId=$_busy,$_quiet',
    double scale = 1.0,
    Size size = const Size(1400, 2400),
    Future<void> Function(MockDatabaseService db)? seed,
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
      OutpatientClinic clinic(String id, String name, String code, {int? capacity, List<String> rooms = const []}) =>
          OutpatientClinic(
            id: id,
            name: name,
            code: code,
            availableDays: const [],
            startTime: '00:00',
            endTime: '23:59',
            dailyCapacity: capacity,
            rooms: rooms,
            createdAt: DateTime(2026, 1, 1),
          );
      await db.addOutpatientClinic(clinic(_busy, 'Dressing Clinic', 'DRS', rooms: ['R1', 'R2']));
      await db.addOutpatientClinic(clinic(_quiet, 'Antenatal Clinic', 'ANC', capacity: 20));
      patients = await db.getPatientsOnce();
      final now = DateTime.now();
      ClinicalService opd(int i, DateTime at) => ClinicalService(
            id: '',
            patientId: patients[i].id,
            type: ServiceType.opd,
            timestamp: at,
            clinicId: _busy,
            clinicName: 'Dressing Clinic',
          );
      // Waiting now.
      await db.addEncounter(opd(0, now.subtract(const Duration(minutes: 20))));
      // In consultation now, in R1.
      final inR1 = await db.addEncounter(opd(1, now.subtract(const Duration(minutes: 40))));
      await db.setOpdVisitState(inR1, OpdVisitState.ready, room: 'R1');
      await db.setOpdVisitState(inR1, OpdVisitState.inConsultation);
      // Still waiting since yesterday evening.
      await db.addEncounter(opd(2, DateTime(now.year, now.month, now.day - 1, 22, 30)));
      // Waiting, and urgent.
      final urgent = await db.addEncounter(opd(4, now.subtract(const Duration(minutes: 5))));
      await db.setOpdPriority(urgent, OpdPriority.urgent);
      // Booked for a day next week.
      await db.addEncounter(opd(3, now.add(const Duration(days: 8))).copyWith(isAdmissionScheduled: true));
      await seed?.call(db);
    });

    Get.put(PatientController(PatientRepository(db)));
    Get.put(DashboardController());

    router = GoRouter(initialLocation: '${Routes.OPD_PORTAL}$query', routes: [
      GoRoute(path: Routes.OPD_PORTAL, builder: (_, _) => const Scaffold(body: OpdPortalTab())),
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

  String location() => router.routerDelegate.currentConfiguration.uri.toString();

  testWidgets('a tile shows the patients in its state, and taps back to all', (tester) async {
    await pumpBoard(tester);
    final waiting = patients[0].name;
    final inConsultation = patients[1].name;
    expect(find.text(waiting), findsOneWidget);
    expect(find.text(inConsultation), findsOneWidget);

    await tester.tap(find.byKey(const Key('opd-tile-inConsultation')));
    await tester.pump();
    expect(find.text(waiting), findsNothing);
    expect(find.text(inConsultation), findsOneWidget);
    expect(find.byKey(const Key('opd-state-filter')), findsOneWidget);
    expect(location(), contains('state=inConsultation'));

    await tester.tap(find.byKey(const Key('opd-tile-inConsultation')));
    await tester.pump();
    expect(find.text(waiting), findsOneWidget);
    expect(location(), isNot(contains('state=')));
  });

  testWidgets('a clinic running today is listed before its first patient, with how full it is',
      (tester) async {
    await pumpBoard(tester);
    expect(find.text('Antenatal Clinic'), findsOneWidget);
    expect(find.text('Nobody booked or here yet.'), findsOneWidget);
    expect(find.text('0 / 20 booked'), findsOneWidget);
    expect(find.text('Open until 23:59'), findsNWidgets(2));
  });

  testWidgets('a patient still here from yesterday stays on today\'s queue', (tester) async {
    await pumpBoard(tester);
    expect(find.text(patients[2].name), findsOneWidget);
    expect(find.textContaining('Here since'), findsOneWidget);
  });

  testWidgets('a patient here without vitals says so', (tester) async {
    await pumpBoard(tester);
    expect(find.text('No vitals yet'), findsWidgets);
  });

  testWidgets('a search that finds nobody today says where it does', (tester) async {
    await pumpBoard(tester);
    await tester.enterText(find.byType(TextField).last, patients[3].name);
    await tester.pump();
    expect(find.text('1 match on other days.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('opd-search-elsewhere-go')));
    await tester.pump();
    // The card, beside the name still in the search box.
    expect(find.text(patients[3].name), findsNWidgets(2));
    expect(find.text('1 match on other days.'), findsNothing);
    expect(location(), contains('date='));
  });

  testWidgets('a clinic in the link that no longer exists stops filtering', (tester) async {
    await pumpBoard(tester, query: '?clinicId=$_busy,gone');
    expect(location(), contains('clinicId=$_busy'));
    expect(location(), isNot(contains('gone')));
  });

  testWidgets('Left Unseen opens with its reason chosen, ready to confirm', (tester) async {
    await pumpBoard(tester);
    await tester.tap(find.text('Left Unseen').first);
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(find.byKey(const Key('opd-cancel-visit-reason')));
    expect(field.controller!.text, 'Left without being seen');
    final confirm = tester.widget<FilledButton>(find.byKey(const Key('opd-cancel-visit-confirm')));
    expect(confirm.onPressed, isNotNull);
  });

  testWidgets('the clinic\'s rooms say who is in each, and which are free', (tester) async {
    await pumpBoard(tester);
    final strip = find.byKey(const Key('opd-rooms-$_busy'));
    expect(strip, findsOneWidget);
    expect(find.descendant(of: strip, matching: find.textContaining('R1: ${patients[1].name}')), findsOneWidget);
    expect(find.descendant(of: strip, matching: find.text('R2 free')), findsOneWidget);
  });

  testWidgets('an urgent patient is marked, and heads the waiting', (tester) async {
    await pumpBoard(tester);
    expect(find.text('Urgent'), findsOneWidget);
    final urgentY = tester.getTopLeft(find.text(patients[4].name)).dy;
    final waitingY = tester.getTopLeft(find.text(patients[0].name)).dy;
    expect(urgentY, lessThan(waitingY));
  });

  testWidgets('on a phone the counts are one line, each a filter', (tester) async {
    await pumpBoard(tester, size: const Size(390, 1600));
    expect(find.byKey(const Key('opd-counts-compact')), findsOneWidget);
    await tester.tap(find.byKey(const Key('opd-count-inConsultation')));
    await tester.pump();
    expect(location(), contains('state=inConsultation'));
  });

  testWidgets('lays out on a phone at 200% text', (tester) async {
    await pumpBoard(tester, scale: 2.0, size: const Size(390, 844));
    expect(tester.takeException(), isNull);
    for (var i = 0; i < 6; i++) {
      await tester.drag(find.byKey(const Key('opd-board-scroll')), const Offset(0, -700));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('a long queue is built as it scrolls in, not all at once', (tester) async {
    final ids = <String>[];
    await pumpBoard(
      tester,
      query: '?clinicId=$_quiet',
      size: const Size(1400, 1000),
      seed: (db) async {
        final now = DateTime.now();
        for (var i = 0; i < 60; i++) {
          ids.add(await db.addEncounter(ClinicalService(
            id: '',
            patientId: patients[i % patients.length].id,
            type: ServiceType.opd,
            timestamp: now.subtract(Duration(minutes: 60 - i)),
            clinicId: _quiet,
            clinicName: 'Antenatal Clinic',
          )));
        }
      },
    );
    expect(find.byKey(ValueKey(ids.first)), findsOneWidget);
    expect(find.byKey(ValueKey(ids.last)), findsNothing);

    await tester.scrollUntilVisible(
      find.byKey(ValueKey(ids.last)),
      600,
      scrollable: find.descendant(
        of: find.byKey(const Key('opd-board-scroll')),
        matching: find.byType(Scrollable),
      ).first,
    );
    expect(find.byKey(ValueKey(ids.last)), findsOneWidget);
    expect(find.byKey(ValueKey(ids.first)), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
