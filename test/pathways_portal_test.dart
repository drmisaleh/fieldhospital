// The waiting lists a longitudinal pathway (20260916300000) makes possible.
//
// Every other portal answers "who is in front of me now". This one answers
// the question an encounter-scoped record cannot: who is the hospital still
// carrying between visits. A stoma formed at a laparotomy in January belongs
// to no ward until somebody books its takedown.
//
// The ordering is what these tests defend. A surgeon reads the top of this
// list and stops, so bookable patients must be there, and after them whoever
// has waited longest.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:fieldhospital/app/routes/app_router.dart';
import 'package:fieldhospital/app/routes/app_routes.dart';
import 'package:fieldhospital/ui/design_system/design_system.dart';
import 'package:fieldhospital/data/models/labour_record.dart';
import 'package:fieldhospital/data/models/patient.dart';
import 'package:fieldhospital/data/models/pregnancy.dart';
import 'package:fieldhospital/data/models/stoma_pathway.dart';
import 'package:fieldhospital/data/models/stump_pathway.dart';
import 'package:fieldhospital/data/models/surgical_procedure.dart'
    show Laterality;
import 'package:fieldhospital/data/models/user_profile.dart';
import 'package:fieldhospital/data/repositories/auth_repository.dart';
import 'package:fieldhospital/data/repositories/patient_repository.dart';
import 'package:fieldhospital/data/services/auth_service.dart';
import 'package:fieldhospital/data/services/database_service.dart';
import 'package:fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:fieldhospital/ui/features/dashboard/views/pathways_portal_view.dart';
import 'package:fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:fieldhospital/ui/features/workspace/views/workspace_shell.dart';

final _now = DateTime(2026, 9, 16);

// Each seeded patient needs an id of its own. This used to pass any id at all,
// because the mock discarded it and generated one; it no longer does, and two
// patients sharing an id resolve every row to whichever was added last.
int _seedSeq = 0;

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

Pregnancy _pregnancy(
  String id,
  String patientId, {
  DateTime? edd,
  DateTime? lmp,
  List<String> riskFactors = const [],
  PregnancyStatus status = PregnancyStatus.active,
  Rhesus? rhesus,
  String? bloodGroup,
}) =>
    Pregnancy(
      id: id,
      patientId: patientId,
      status: status,
      edd: edd,
      lmp: lmp,
      riskFactors: riskFactors,
      rhesus: rhesus,
      bloodGroup: bloodGroup,
      gravida: 3,
      para: 2,
      createdAt: _now,
    );

StomaPathway _stoma(
  String id,
  String patientId, {
  required int daysAgo,
  StomaStatus status = StomaStatus.diverted,
  DistalClearance clearance = DistalClearance.notDone,
}) =>
    StomaPathway(
      id: id,
      patientId: patientId,
      status: status,
      clearanceStatus: clearance,
      creationDate: DateTime.now().subtract(Duration(days: daysAgo)),
      createdAt: _now,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('The portal is reachable and gated', () {
    test('it has a route of its own', () {
      expect(Routes.PATHWAYS_PORTAL, '/pathways-portal');
    });

    test('it carries the workspace chrome like every other portal', () {
      expect(
        WorkspaceShell.sectionIndexForLocation(Routes.PATHWAYS_PORTAL),
        isNotNull,
        reason: 'without a section index it would render without a sidebar',
      );
    });

    test('it is gated, not open to anyone signed in', () {
      expect(AppRouter.sectionPermissionFor(Routes.PATHWAYS_PORTAL), isNotNull);
    });
  });

  group('The takedown list', () {
    late MockDatabaseService db;

    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      auth.user.value = UserProfile(
        uid: 'u1',
        name: 'Test Surgeon',
        email: 't@x.org',
        role: 'surgeon',
      );
      Get.put(PatientController(PatientRepository(db)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: PathwaysPortalTab())),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      // The portal opens on the queue across every register; these tests
      // read the registers themselves, starting from the takedown list.
      await tester.tap(find.byKey(const Key('pathways-list-stoma')));
      await tester.pump();
    }

    /// The mock's addPatient sleeps 200ms and mints its own id. A real delay
    /// never completes under testWidgets' fake clock, so seeding runs in the
    /// real zone, and the pathway has to use the id the mock gives back.
    Future<String> seedPatient(WidgetTester tester, String name) async {
      late String id;
      await tester.runAsync(() async {
        id = await db.addPatient(_patient('seed${_seedSeq++}', name));
      });
      return id;
    }

    Future<void> seed(WidgetTester tester, Future<void> Function() body) async {
      await tester.runAsync(body);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
    }

    setUp(Get.reset);
    tearDown(Get.reset);

    testWidgets('says so plainly when nothing is waiting', (tester) async {
      await pump(tester);
      expect(find.text('No stoma is waiting to be closed.'), findsOneWidget);
    });

    testWidgets('lists a stoma nobody is currently admitting', (tester) async {
      await pump(tester);
      final p1 = await seedPatient(tester, 'Amir Hassan');
      await seed(tester, () => db.addStomaPathway(
          _stoma('st1', p1, daysAgo: 90)));

      expect(find.text('Amir Hassan'), findsOneWidget,
          reason: 'this patient has no open encounter at all - that is the '
              'entire point of a waiting list');
      expect(find.text('90'), findsOneWidget);
    });

    testWidgets('puts the bookable patient above the one who waited longer',
        (tester) async {
      await pump(tester);
      final p1 = await seedPatient(tester, 'Waited Longest');
      final p2 = await seedPatient(tester, 'Ready To Book');
      await seed(tester, () async {
        // Waiting nearly two years, but the study has not been done.
        await db.addStomaPathway(_stoma('st1', p1, daysAgo: 700));
        // Waiting three months, and cleared.
        await db.addStomaPathway(_stoma('st2', p2,
            daysAgo: 90,
            status: StomaStatus.readyForTakedown,
            clearance: DistalClearance.clear));
      });

      final ready = tester.getTopLeft(find.text('Ready To Book')).dy;
      final longest = tester.getTopLeft(find.text('Waited Longest')).dy;
      expect(ready, lessThan(longest),
          reason: 'a surgeon reads the top of this list and stops, so the '
              'patient who can actually be booked has to be there');
      // The row's pill; the count tile above says it too.
      expect(find.widgetWithText(AppBadge, 'Ready to book'), findsOneWidget);
    });

    testWidgets('a stricture is flagged, not buried', (tester) async {
      await pump(tester);
      final p1 = await seedPatient(tester, 'Needs Restudy');
      await seed(tester, () => db.addStomaPathway(_stoma('st1', p1,
          daysAgo: 120,
          status: StomaStatus.awaitingContrastStudy,
          clearance: DistalClearance.strictured)));

      expect(find.text('Study: stricture'), findsOneWidget);
    });

    testWidgets('a closed stoma drops off the list', (tester) async {
      await pump(tester);
      final p1 = await seedPatient(tester, 'Already Closed');
      await seed(tester, () => db.addStomaPathway(_stoma('st1', p1,
          daysAgo: 200, status: StomaStatus.closed)));

      expect(find.text('Already Closed'), findsNothing);
      expect(find.text('No stoma is waiting to be closed.'), findsOneWidget);
    });

    testWidgets('the prosthetic list puts a limb needing revision first',
        (tester) async {
      await pump(tester);
      final p1 = await seedPatient(tester, 'Slow Progress');
      final p2 = await seedPatient(tester, 'Needs Revision');
      await seed(tester, () async {
        await db.addStumpPathway(StumpPathway(
          id: 'sp1',
          patientId: p1,
          status: StumpStatus.scarMaturation,
          laterality: Laterality.left,
          amputationDate: DateTime.now().subtract(const Duration(days: 400)),
          createdAt: _now,
        ));
        await db.addStumpPathway(StumpPathway(
          id: 'sp2',
          patientId: p2,
          status: StumpStatus.revisionRequired,
          laterality: Laterality.right,
          amputationLevel: AmputationLevel.transfemoral,
          amputationDate: DateTime.now().subtract(const Duration(days: 60)),
          createdAt: _now,
        ));
      });

      await tester.tap(find.textContaining('Prosthetic fitting ('));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      final revision = tester.getTopLeft(find.text('Needs Revision')).dy;
      final slow = tester.getTopLeft(find.text('Slow Progress')).dy;
      expect(revision, lessThan(slow),
          reason: 'a limb needing revision blocks everything downstream');
    });
  });

  group('The maternity and antenatal care cohort registry', () {
    late MockDatabaseService db;

    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      auth.user.value = UserProfile(
        uid: 'u1',
        name: 'Test Midwife',
        email: 'm@x.org',
        // There is no midwife role: midwives hold the nurse's. A role nobody
        // defines holds no permissions, and since 20261028100000 the cohort
        // is streamed only to someone who may read charts.
        role: 'nurse',
      );
      Get.put(PatientController(PatientRepository(db)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: PathwaysPortalTab())),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      // The portal opens on the queue across every register; these tests
      // read the registers themselves, starting from the takedown list.
      await tester.tap(find.byKey(const Key('pathways-list-stoma')));
      await tester.pump();
    }

    Future<String> seedPatient(WidgetTester tester, String name) async {
      late String id;
      await tester.runAsync(() async {
        id = await db.addPatient(_patient('seed${_seedSeq++}', name));
      });
      return id;
    }

    Future<void> seed(WidgetTester tester, Future<void> Function() body) async {
      await tester.runAsync(() async {
        await body();
        await Future.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
    }

    setUp(Get.reset);
    tearDown(Get.reset);

    testWidgets('shows empty state when no active pregnancy matches', (tester) async {
      await pump(tester);
      await tester.tap(find.textContaining('Maternity & ANC ('));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('No active pregnancy matches the current filters.'), findsOneWidget);
    });

    testWidgets('lists active pregnancy with gestation and EDD', (tester) async {
      await pump(tester);
      final p1 = await seedPatient(tester, 'Amina Yusuf');
      final edd = DateTime.now().add(const Duration(days: 42));
      await seed(tester, () => db.addPregnancy(_pregnancy('preg1', p1, edd: edd)));

      await tester.tap(find.textContaining('Maternity & ANC ('));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.textContaining('Amina Yusuf'), findsOneWidget);
      expect(find.textContaining('EDD:'), findsOneWidget);
      expect(find.text('Active Pregnancies'), findsOneWidget);
    });

    testWidgets('ranks active labour above high-risk and routine pregnancies', (tester) async {
      await pump(tester);
      final pRoutine = await seedPatient(tester, 'Routine Mother');
      final pRisk = await seedPatient(tester, 'High Risk Mother');
      final pLabour = await seedPatient(tester, 'Labouring Mother');

      await seed(tester, () => db.addPregnancy(_pregnancy('pr1', pRoutine,
          edd: DateTime.now().add(const Duration(days: 80)))));
      await seed(tester, () => db.addPregnancy(_pregnancy('pr2', pRisk,
          edd: DateTime.now().add(const Duration(days: 40)),
          riskFactors: const ['Pre-eclampsia', 'Previous caesarean section'])));
      await seed(tester, () => db.addPregnancy(_pregnancy('pr3', pLabour,
          edd: DateTime.now().add(const Duration(days: 2)))));
      await seed(tester, () => db.addLabourRecord(LabourRecord(
        id: 'lab1',
        pregnancyId: 'pr3',
        encounterId: 'enc-labour',
        patientId: pLabour,
        createdAt: _now,
      )));

      await tester.tap(find.textContaining('Maternity & ANC ('));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('In Active Labour'), findsWidgets);
      final labourY = tester.getTopLeft(find.textContaining('Labouring Mother')).dy;
      final riskY = tester.getTopLeft(find.textContaining('High Risk Mother')).dy;
      final routineY = tester.getTopLeft(find.textContaining('Routine Mother')).dy;

      expect(labourY, lessThan(riskY),
          reason: 'active labour must appear before high risk');
      expect(riskY, lessThan(routineY),
          reason: 'high risk must appear before routine');
    });

    testWidgets('filters cohort by high risk and term chips', (tester) async {
      await pump(tester);
      final pRoutine = await seedPatient(tester, 'Routine Pregnancy');
      final pRisk = await seedPatient(tester, 'Complicated Pregnancy');

      await seed(tester, () async {
        await db.addPregnancy(_pregnancy('pr1', pRoutine,
            edd: DateTime.now().add(const Duration(days: 120))));
        await db.addPregnancy(_pregnancy('pr2', pRisk,
            edd: DateTime.now().add(const Duration(days: 50)),
            riskFactors: const ['Hypertension / pre-eclampsia']));
      });

      await tester.tap(find.textContaining('Maternity & ANC ('));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.textContaining('Routine Pregnancy'), findsOneWidget);
      expect(find.textContaining('Complicated Pregnancy'), findsOneWidget);

      // Filter by High Risk
      await tester.tap(find.text('High risk'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.textContaining('Complicated Pregnancy'), findsOneWidget);
      expect(find.textContaining('Routine Pregnancy'), findsNothing);
    });
  });

  group('Pathway quick action dialogs', () {
    late MockDatabaseService db;

    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      auth.user.value = UserProfile(
        uid: 'u1',
        name: 'Test Surgeon',
        email: 't@x.org',
        role: 'surgeon',
      );
      Get.put(PatientController(PatientRepository(db)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: PathwaysPortalTab())),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      // The portal opens on the queue across every register; these tests
      // read the registers themselves, starting from the takedown list.
      await tester.tap(find.byKey(const Key('pathways-list-stoma')));
      await tester.pump();
    }

    Future<String> seedPatient(WidgetTester tester, String name) async {
      late String id;
      await tester.runAsync(() async {
        id = await db.addPatient(_patient('seed${_seedSeq++}', name));
      });
      return id;
    }

    Future<void> seed(WidgetTester tester, Future<void> Function() body) async {
      await tester.runAsync(body);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
    }

    setUp(Get.reset);
    tearDown(Get.reset);

    testWidgets('stoma row action button opens update dialog and saves', (tester) async {
      await pump(tester);
      final p1 = await seedPatient(tester, 'Action Test Stoma');
      await seed(tester, () => db.addStomaPathway(_stoma('st-act', p1, daysAgo: 60)));

      expect(find.text('Action Test Stoma'), findsOneWidget);
      // Find the action button on the pathway row
      final actionButton = find.byTooltip('Update record');
      expect(actionButton, findsOneWidget);

      await tester.tap(actionButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.textContaining('Update Stoma Pathway'), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);

      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.textContaining('Update Stoma Pathway'), findsNothing);
    });

    testWidgets('stump row action button opens update dialog and saves', (tester) async {
      await pump(tester);
      final p1 = await seedPatient(tester, 'Action Test Stump');
      await seed(tester, () => db.addStumpPathway(StumpPathway(
        id: 'sp-act',
        patientId: p1,
        status: StumpStatus.scarMaturation,
        laterality: Laterality.left,
        amputationDate: DateTime.now().subtract(const Duration(days: 45)),
        createdAt: _now,
      )));

      await tester.tap(find.textContaining('Prosthetic fitting ('));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Action Test Stump'), findsOneWidget);
      final actionButton = find.byTooltip('Update record');
      expect(actionButton, findsOneWidget);

      await tester.tap(actionButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.textContaining('Update Residual Limb'), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);

      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.textContaining('Update Residual Limb'), findsNothing);
    });

    testWidgets('pregnancy row action button opens update dialog and saves', (tester) async {
      await pump(tester);
      final p1 = await seedPatient(tester, 'Action Test Mother');
      await seed(tester, () => db.addPregnancy(_pregnancy('preg-act', p1,
          edd: DateTime.now().add(const Duration(days: 60)))));

      await tester.tap(find.textContaining('Maternity & ANC ('));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.textContaining('Action Test Mother'), findsOneWidget);
      final actionButton = find.byTooltip('Update record');
      expect(actionButton, findsOneWidget);

      await tester.tap(actionButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.textContaining('Update Maternity Care'), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);

      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.textContaining('Update Maternity Care'), findsNothing);
    });
  });
}
