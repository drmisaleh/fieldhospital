// The counsellor's screen, and the two places a portal could leak.
//
// A caseload is read from the top and abandoned, so on this one the ordering
// is a safety property rather than a convenience: imminent risk has to be
// first.
//
// And a count is a disclosure. A badge reading "3" beside a list showing two
// rows tells the reader there is a third patient they are not allowed to see,
// which is exactly what hiding an episode exists to prevent. Nothing here
// filters client-side: a confidential episode never reaches the app unless
// the reader is MHPSS or the named safety contact, so every count derives
// from what the reader may already know about.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/routes/app_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_routes.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/mhpss_episode.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/views/mhpss_portal_view.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/views/workspace_shell.dart';

final _now = DateTime(2026, 9, 22);

Patient _patient(String id, String name) => Patient(
      id: id,
      name: name,
      dateOfBirth: DateTime(1990, 1, 1),
      nationalId: 'N-$id',
      gender: Gender.female,
      phoneNumbers: const [],
      createdAt: _now,
      updatedAt: _now,
    );

MhpssEpisode _episode(
  String id,
  String patientId, {
  MhpssRiskLevel risk = MhpssRiskLevel.none,
  DateTime? nextContactDue,
  bool confidential = false,
  String? safetyContactId,
  int openedDaysAgo = 1,
}) =>
    MhpssEpisode(
      id: id,
      patientId: patientId,
      status: MhpssStatus.active,
      riskLevel: risk,
      nextContactDue: nextContactDue,
      isConfidential: confidential,
      safetyContactId: safetyContactId,
      createdAt: DateTime.now().subtract(Duration(days: openedDaysAgo)),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the portal is reachable and gated', () {
    test('it has a route of its own', () {
      expect(Routes.MHPSS_PORTAL, '/mhpss-portal');
    });

    test('it carries the workspace chrome', () {
      expect(WorkspaceShell.sectionIndexForLocation(Routes.MHPSS_PORTAL),
          isNotNull);
    });

    test('it is gated on its own permission', () {
      expect(AppRouter.sectionPermissionFor(Routes.MHPSS_PORTAL),
          AppPermissions.accessMhpssPortal);
    });

    test('it is a route of its own, not a tab on the physio portal', () {
      // One screen whose contents swap between two permission domains is
      // exactly where a seal leaks.
      expect(Routes.MHPSS_PORTAL, isNot(Routes.PHYSIO_PORTAL));
      expect(
        AppRouter.sectionPermissionFor(Routes.MHPSS_PORTAL),
        isNot(AppRouter.sectionPermissionFor(Routes.PHYSIO_PORTAL)),
      );
    });
  });

  group('the caseload leads with danger', () {
    late MockDatabaseService db;

    Future<String> seedPatient(
        WidgetTester tester, String id, String name) async {
      late String newId;
      await tester.runAsync(() async {
        newId = await db.addPatient(_patient(id, name));
      });
      return newId;
    }

    Future<void> seed(WidgetTester tester, Future<void> Function() body) async {
      await tester.runAsync(body);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
    }

    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      auth.user.value = UserProfile(
        uid: 'u1',
        name: 'Test Counsellor',
        email: 'c@x.org',
        role: 'mhpssCounsellor',
      );
      Get.put(PatientController(PatientRepository(db)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: MhpssPortalTab())),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
    }

    setUp(Get.reset);
    tearDown(Get.reset);

    testWidgets('mounts with no GoRouter above it', (tester) async {
      await pump(tester);
      expect(find.textContaining('psychosocial'), findsWidgets);
    });

    testWidgets('imminent risk outranks an overdue contact', (tester) async {
      await pump(tester);
      final p1 = await seedPatient(tester, 'p1', 'Overdue Patient');
      final p2 = await seedPatient(tester, 'p2', 'Imminent Patient');
      await seed(tester, () async {
        await db.addMhpssEpisode(_episode('e1', p1,
            risk: MhpssRiskLevel.none,
            nextContactDue:
                DateTime.now().subtract(const Duration(days: 10))));
        await db.addMhpssEpisode(_episode('e2', p2,
            risk: MhpssRiskLevel.imminent,
            nextContactDue: DateTime.now().add(const Duration(days: 5))));
      });

      expect(
        tester.getTopLeft(find.text('Imminent Patient')).dy,
        lessThan(tester.getTopLeft(find.text('Overdue Patient')).dy),
        reason: 'a caseload is read from the top and abandoned',
      );
    });

    testWidgets('concern outranks no risk', (tester) async {
      await pump(tester);
      final p1 = await seedPatient(tester, 'p1', 'Settled Patient');
      final p2 = await seedPatient(tester, 'p2', 'Concerning Patient');
      await seed(tester, () async {
        await db.addMhpssEpisode(
            _episode('e1', p1, risk: MhpssRiskLevel.none, openedDaysAgo: 30));
        await db.addMhpssEpisode(_episode('e2', p2,
            risk: MhpssRiskLevel.concern, openedDaysAgo: 1));
      });

      expect(
        tester.getTopLeft(find.text('Concerning Patient')).dy,
        lessThan(tester.getTopLeft(find.text('Settled Patient')).dy),
      );
    });

    testWidgets('a confidential episode is marked, not hidden from its own team',
        (tester) async {
      // The counsellor may see it, so it renders — and says what it is, so
      // nobody discusses it on a ward round by accident.
      await pump(tester);
      final p1 = await seedPatient(tester, 'p1', 'Hidden Patient');
      await seed(
          tester,
          () async => db.addMhpssEpisode(_episode('e1', p1,
              confidential: true, safetyContactId: 'u9')));

      expect(find.text('Hidden Patient'), findsOneWidget);
      expect(find.text('Confidential'), findsOneWidget);
    });
  });

  group('the portal discloses nothing a list would not', () {
    test('no count is computed from anything but the visible episodes', () {
      // A badge derived from a wider source than the list beneath it would
      // announce the existence of rows the reader cannot open.
      final src = File(
        'lib/ui/features/dashboard/views/mhpss_portal_view.dart',
      ).readAsStringSync();
      expect(src, contains('patientCtrl.openMhpssEpisodes'));
      expect(src, isNot(contains('getMhpssEpisodesForPatientStream')));
      expect(src, isNot(contains('readMhpssNote')));
    });

    test('the pathways registry shows a risk band and no concern', () {
      final src = File(
        'lib/ui/features/dashboard/views/pathways_portal_view.dart',
      ).readAsStringSync();
      final row = RegExp(r'Widget _mhpssRow\(.*?\n  \}', dotAll: true)
          .firstMatch(src);
      expect(row, isNotNull);
      // The whole hospital reads that portal. "Who are we carrying" is fair
      // there; "what is wrong with them" is not.
      expect(row!.group(0), isNot(contains('presentingConcerns')));
      expect(row.group(0), contains('riskLevel'));
    });

    test('the risk banner renders nothing when there is nothing to show', () {
      final src = File(
        'lib/ui/features/patient/widgets/profile/patient_profile_header.dart',
      ).readAsStringSync();
      final banner =
          RegExp(r'class _MhpssRiskBanner.*', dotAll: true).firstMatch(src);
      expect(banner, isNotNull);
      // Silence is load-bearing: "risk hidden" would disclose the episode
      // that hiding exists to conceal.
      expect(banner!.group(0), contains('visibleRiskFor'));
      expect(banner.group(0), contains('SizedBox.shrink'));
      expect(banner.group(0), isNot(contains('presentingConcerns')));
    });
  });

  group('the risk alert narrows when an episode is hidden', () {
    final sql = File(
      'supabase/migrations/20260922700000_mhpss_risk_alerts.sql',
    ).readAsStringSync();

    test('it fires only on the transition into imminent', () {
      expect(sql, contains("new.risk_level <> 'imminent'"));
      expect(sql, contains("coalesce(old.risk_level, '') = 'imminent'"));
    });

    test('a confidential episode reaches the safety contact, not the ward', () {
      final fn = RegExp(r'if new\.is_confidential then(.*?)else(.*?)end if;',
              dotAll: true)
          .firstMatch(sql);
      expect(fn, isNotNull);
      // The confidential branch must not fan out to on-duty clinicians.
      expect(fn!.group(1), contains('safety_contact_id'));
      expect(fn.group(1), isNot(contains('responders_with_permission')));
      // The ordinary branch must.
      expect(fn.group(2), contains('responders_with_permission'));
    });

    test('the alert body names no concern', () {
      expect(sql, contains('Open the chart'));
      expect(sql, isNot(contains('presenting_concerns')));
      expect(sql, isNot(contains('risk_domains')));
    });
  });
}
