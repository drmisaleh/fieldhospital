// Fractures in the Pathways portal: every fracture the hospital is still
// treating, between ward and clinic. A surgeon or the orthopaedic nurse
// reads the top of this list and stops, so the order is what these tests
// defend - a pin site overdue for care first (the one thing fixable today),
// then a fracture not healing as it should, then open ones, then whoever
// has been carried longest - and that a united fracture drops off.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/data/models/fracture.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/views/pathways_portal_view.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

final _now = DateTime.now();
int _seq = 0;

Fracture _fracture(
  String patientId, {
  required int daysAgo,
  FractureBone bone = FractureBone.tibia,
  FractureStatus status = FractureStatus.healing,
  bool isOpen = false,
}) =>
    Fracture(
      id: '',
      patientId: patientId,
      bone: bone,
      side: FractureSide.left,
      isOpen: isOpen,
      status: status,
      injuredOn: _now.subtract(Duration(days: daysAgo)),
      createdAt: _now.subtract(Duration(days: daysAgo)),
    );

void main() {
  late MockDatabaseService db;

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    auth.user.value = UserProfile(
        uid: 'u1', name: 'Test Surgeon', email: 't@x.org', role: 'surgeon');
    Get.put(PatientController(PatientRepository(db)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: const Scaffold(body: PathwaysPortalTab()),
    ));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
  }

  Future<String> seedPatient(WidgetTester tester, String name) async {
    late String id;
    await tester.runAsync(() async {
      id = await db.addPatient(Patient(
        id: 'frac${_seq++}',
        name: name,
        dateOfBirth: DateTime(1990, 1, 1),
        nationalId: 'N-frac$_seq',
        gender: Gender.male,
        phoneNumbers: const [],
        createdAt: _now,
        updatedAt: _now,
      ));
    });
    return id;
  }

  Future<void> seed(WidgetTester tester, Future<void> Function() body) async {
    await tester.runAsync(body);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
  }

  Future<void> openFractures(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('pathways-list-fractures')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
  }

  setUp(Get.reset);
  tearDown(Get.reset);

  testWidgets('says so plainly when nothing is being treated', (tester) async {
    await pump(tester);
    await openFractures(tester);
    expect(find.text('Fractures (0)'), findsOneWidget);
    expect(find.text('No fracture is being treated.'), findsOneWidget);
  });

  testWidgets('a pin site overdue for care comes first, and says so',
      (tester) async {
    await pump(tester);
    final carried = await seedPatient(tester, 'Carried Longest');
    final pinned = await seedPatient(tester, 'Pins Overdue');
    await seed(tester, () async {
      await db.addFracture(_fracture(carried, daysAgo: 300));
      final id = await db.addFracture(_fracture(pinned, daysAgo: 10));
      await db.addFractureFixation(FractureFixation(
        id: 'x1',
        fractureId: id,
        patientId: pinned,
        method: FixationMethod.externalFixator,
        appliedAt: _now.subtract(const Duration(days: 3)),
        pinCount: 6,
        pinCareEveryHours: 24,
      ));
    });
    await openFractures(tester);

    expect(find.text('Fractures (2)'), findsOneWidget);
    expect(find.text('Pin care overdue'), findsWidgets);
    final overdue = tester.getTopLeft(find.text('Pins Overdue')).dy;
    final longest = tester.getTopLeft(find.text('Carried Longest')).dy;
    expect(overdue, lessThan(longest),
        reason: 'overdue pin care is the one thing on this list a nurse can '
            'fix today');
  });

  testWidgets('a fracture not healing comes before a routine one',
      (tester) async {
    await pump(tester);
    final routine = await seedPatient(tester, 'Routine Healing');
    final stuck = await seedPatient(tester, 'Non Union');
    await seed(tester, () async {
      await db.addFracture(_fracture(routine, daysAgo: 200));
      await db.addFracture(
          _fracture(stuck, daysAgo: 30, status: FractureStatus.nonUnion));
    });
    await openFractures(tester);

    expect(tester.getTopLeft(find.text('Non Union')).dy,
        lessThan(tester.getTopLeft(find.text('Routine Healing')).dy));
  });

  testWidgets('a united fracture drops off the list', (tester) async {
    await pump(tester);
    final healed = await seedPatient(tester, 'All Healed');
    await seed(tester, () async {
      await db.addFracture(
          _fracture(healed, daysAgo: 120, status: FractureStatus.united));
    });
    await openFractures(tester);

    expect(find.text('All Healed'), findsNothing);
    expect(find.text('No fracture is being treated.'), findsOneWidget);
  });

  testWidgets('filters by status', (tester) async {
    await pump(tester);
    final a = await seedPatient(tester, 'Still Acute');
    final b = await seedPatient(tester, 'Malunited');
    await seed(tester, () async {
      await db.addFracture(
          _fracture(a, daysAgo: 2, status: FractureStatus.acute));
      await db.addFracture(
          _fracture(b, daysAgo: 90, status: FractureStatus.malunion));
    });
    await openFractures(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Malunion'));
    await tester.pump();

    expect(find.text('Malunited'), findsOneWidget);
    expect(find.text('Still Acute'), findsNothing);
  });

  testWidgets('the portal opens on what needs attention, across registers',
      (tester) async {
    await pump(tester);
    final routine = await seedPatient(tester, 'Healing Quietly');
    final pinned = await seedPatient(tester, 'Pins Overdue');
    await seed(tester, () async {
      await db.addFracture(_fracture(routine, daysAgo: 300));
      final id = await db.addFracture(_fracture(pinned, daysAgo: 10));
      await db.addFractureFixation(FractureFixation(
        id: 'x1',
        fractureId: id,
        patientId: pinned,
        method: FixationMethod.externalFixator,
        appliedAt: _now.subtract(const Duration(days: 3)),
        pinCount: 6,
        pinCareEveryHours: 24,
      ));
    });

    expect(find.text('Needs attention (1)'), findsOneWidget);
    expect(find.text('Pins Overdue'), findsOneWidget);
    expect(find.text('Pin care overdue'), findsWidgets);
    expect(find.text('Healing Quietly'), findsNothing,
        reason: 'nothing to do: it is on the fracture register, not here');
  });

  testWidgets('the list and phase are kept in the URL, and come back from it',
      (tester) async {
    await pump(tester);
    final router = GoRouter(
      initialLocation: '/pathways-portal',
      routes: [
        GoRoute(
          path: '/pathways-portal',
          builder: (_, _) => const Scaffold(body: PathwaysPortalTab()),
        ),
        GoRoute(path: '/dashboard', builder: (_, _) => const Text('home')),
      ],
    );
    await tester.pumpWidget(
      MaterialApp.router(theme: AppTheme.lightTheme, routerConfig: router),
    );
    await tester.pump(const Duration(milliseconds: 300));

    await openFractures(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Malunion'));
    await tester.pump();
    expect(
      router.routerDelegate.currentConfiguration.uri.toString(),
      '/pathways-portal?list=fractures&phase=malunion',
    );

    // A tab switch rebuilds the screen from that address.
    router.go('/dashboard');
    await tester.pump();
    router.go('/pathways-portal?list=fractures&phase=malunion');
    await tester.pump(const Duration(milliseconds: 300));

    final malunion = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'Malunion'));
    expect(malunion.selected, isTrue);
  });
}
