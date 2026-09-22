// The physiotherapist's own screen.
//
// The pathways portal answers "who is the hospital still carrying". This one
// answers the two questions a therapist starts the day with: who has been
// referred to me, and who am I already treating. Three things are worth
// defending here.
//
// The ordering: a caseload is read from the top and abandoned, so whoever is
// overdue for review has to be there, and after them the needs where a delay
// costs function that does not come back.
//
// The referral queue: a referral whose course is already open is not a queue
// item, or the therapist answers the same referral every morning forever.
//
// And the fallback. Every other portal opens a chart. Most of these patients
// have no encounter open at all, because a course of physiotherapy runs
// between visits by design — so falling back to the patient profile is the
// common path here, not the exception.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/routes/app_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_routes.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/physio_episode.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/views/physio_portal_view.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/views/workspace_shell.dart';

final _now = DateTime(2026, 9, 22);

Patient _patient(String id, String name) => Patient(
      id: id,
      name: name,
      dateOfBirth: DateTime(1990, 1, 1),
      nationalId: 'N-$id',
      gender: Gender.male,
      phoneNumbers: const [],
      createdAt: _now,
      updatedAt: _now,
    );

PhysioEpisode _episode(
  String id,
  String patientId, {
  PhysioPrimaryNeed need = PhysioPrimaryNeed.other,
  PhysioStatus status = PhysioStatus.active,
  DateTime? nextContactDue,
  String? referralActionId,
  int openedDaysAgo = 1,
}) =>
    PhysioEpisode(
      id: id,
      patientId: patientId,
      status: status,
      primaryNeed: need,
      nextContactDue: nextContactDue,
      referralActionId: referralActionId,
      createdAt: DateTime.now().subtract(Duration(days: openedDaysAgo)),
    );

ConsultationActionOrder _referral(String id, String patientId,
        {String specialty = 'physiotherapy'}) =>
    ConsultationActionOrder(
      id: id,
      patientId: patientId,
      encounterId: 'e-$patientId',
      planId: 'pl-$patientId',
      createdAt: _now,
      updatedAt: _now,
      specialty: specialty,
      reason: 'Mobilise after fixation',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the portal is reachable and gated', () {
    test('it has a route of its own', () {
      expect(Routes.PHYSIO_PORTAL, '/physio-portal');
    });

    test('it carries the workspace chrome like every other portal', () {
      expect(
        WorkspaceShell.sectionIndexForLocation(Routes.PHYSIO_PORTAL),
        isNotNull,
        reason: 'without a section index it renders with no sidebar',
      );
    });

    test('it is gated on its own permission, not on an inpatient one', () {
      expect(
        AppRouter.sectionPermissionFor(Routes.PHYSIO_PORTAL),
        AppPermissions.accessPhysioPortal,
      );
    });
  });

  group('the caseload', () {
    late MockDatabaseService db;

    /// The mock's addPatient sleeps 200ms and mints its own id. A real delay
    /// never completes under testWidgets' fake clock, so seeding runs in the
    /// real zone — the same workaround pathways_portal_test.dart documents.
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
        name: 'Test Physio',
        email: 't@x.org',
        role: 'physiotherapist',
      );
      Get.put(PatientController(PatientRepository(db)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: PhysioPortalTab())),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
    }

    setUp(Get.reset);
    tearDown(Get.reset);

    testWidgets('mounts with no GoRouter above it', (tester) async {
      // The ?list= read sits in a try/catch for exactly this: an isolated
      // widget test has no router, and the portal must still render.
      await pump(tester);
      expect(find.text('Physiotherapy'), findsWidgets);
    });

    testWidgets('an empty queue says so rather than showing nothing',
        (tester) async {
      await pump(tester);
      expect(find.textContaining('No physiotherapy referrals waiting'),
          findsOneWidget);
    });

    testWidgets('overdue reviews lead the caseload', (tester) async {
      await pump(tester);
      final p1 = await seedPatient(tester, 'p1', 'Comfortable Patient');
      final p2 = await seedPatient(tester, 'p2', 'Overdue Patient');
      // p1 is an amputation, which outranks an ordinary course — but p2 is
      // overdue, and overdue outranks everything.
      await seed(tester, () async {
        await db.addPhysioEpisode(_episode('ep1', p1,
            need: PhysioPrimaryNeed.amputation,
            nextContactDue: DateTime.now().add(const Duration(days: 7))));
        await db.addPhysioEpisode(_episode('ep2', p2,
            need: PhysioPrimaryNeed.deconditioning,
            nextContactDue: DateTime.now().subtract(const Duration(days: 3))));
      });

      await tester.tap(find.textContaining('Caseload ('));
      await tester.pump();

      expect(
        tester.getTopLeft(find.text('Overdue Patient')).dy,
        lessThan(tester.getTopLeft(find.text('Comfortable Patient')).dy),
        reason: 'a caseload is read from the top and abandoned',
      );
    });

    testWidgets('an amputation outranks deconditioning when neither is overdue',
        (tester) async {
      await pump(tester);
      final p1 = await seedPatient(tester, 'p1', 'Deconditioned Patient');
      final p2 = await seedPatient(tester, 'p2', 'Amputee Patient');
      await seed(tester, () async {
        await db.addPhysioEpisode(_episode('ep1', p1,
            need: PhysioPrimaryNeed.deconditioning, openedDaysAgo: 9));
        await db.addPhysioEpisode(_episode('ep2', p2,
            need: PhysioPrimaryNeed.amputation, openedDaysAgo: 1));
      });

      await tester.tap(find.textContaining('Caseload ('));
      await tester.pump();

      expect(
        tester.getTopLeft(find.text('Amputee Patient')).dy,
        lessThan(tester.getTopLeft(find.text('Deconditioned Patient')).dy),
        reason: 'a delay here costs function that does not come back',
      );
    });

    testWidgets('a referral whose course is already open leaves the queue',
        (tester) async {
      await pump(tester);
      final p1 = await seedPatient(tester, 'p1', 'Referred Patient');
      await seed(tester,
          () async => db.addClinicalActionForTest(_referral('a1', p1)));
      expect(find.text('Referred Patient'), findsOneWidget);

      // Accepting it opens a course that names the referral.
      await seed(
          tester,
          () async => db.addPhysioEpisode(
              _episode('ep1', p1, referralActionId: 'a1')));

      expect(find.textContaining('No physiotherapy referrals waiting'),
          findsOneWidget,
          reason: 'otherwise the therapist answers it again every morning');
    });
  });

  group('the referral queue filters on the wire value', () {
    late MockDatabaseService db;

    setUp(() {
      Get.reset();
      db = MockDatabaseService();
    });
    tearDown(Get.reset);

    test("only this discipline's referrals reach the queue", () async {
      db.addClinicalActionForTest(_referral('a1', 'p1'));
      db.addClinicalActionForTest(
          _referral('a2', 'p2', specialty: 'Cardiology'));
      db.addClinicalActionForTest(_referral('a3', 'p3', specialty: 'mhpss'));

      final queue = await db
          .getDisciplineReferralsStream(ConsultSpecialty.physiotherapy.wire)
          .first;
      expect(queue.map((r) => r.id), ['a1']);
    });

    test('the match is case-insensitive on the stored wire value', () async {
      // A row written before the dropdown was the only writer.
      db.addClinicalActionForTest(
          _referral('a1', 'p1', specialty: 'Physiotherapy'));
      final queue = await db
          .getDisciplineReferralsStream(ConsultSpecialty.physiotherapy.wire)
          .first;
      expect(queue.map((r) => r.id), ['a1']);
    });

    test('an MHPSS referral is not a physiotherapy one', () async {
      db.addClinicalActionForTest(_referral('a1', 'p1', specialty: 'mhpss'));
      final queue = await db
          .getDisciplineReferralsStream(ConsultSpecialty.mhpss.wire)
          .first;
      expect(queue.map((r) => r.id), ['a1']);
    });
  });
}
