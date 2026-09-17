import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_routes.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/lab_worklist.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/views/lab_portal_view.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

final DateTime now = DateTime(2026, 9, 16, 12, 0);

LabActionOrder request(
  String id, {
  String patientId = 'p1',
  String encounterId = 'e1',
  List<String> tests = const ['CBC'],
  ActionPriority priority = ActionPriority.routine,
  String status = 'requested',
  DateTime? at,
}) {
  final t = at ?? now;
  return LabActionOrder(
    id: id,
    patientId: patientId,
    encounterId: encounterId,
    planId: 'plan1',
    createdAt: t,
    updatedAt: t,
    priority: priority,
    status: status,
    tests: tests,
  );
}

ClinicalService encounter(String id, {String patientId = 'p1', String? icrcId}) =>
    ClinicalService(
      id: id,
      patientId: patientId,
      type: ServiceType.opd,
      timestamp: now,
      icrcId: icrcId,
    );

List<LabWorklistItem> build(
  List<LabActionOrder> requests, {
  List<ClinicalService> encounters = const [],
  Map<String, String> names = const {'p1': 'Amal Haddad'},
}) =>
    LabWorklist.build(
      requests: requests,
      patientNames: names,
      encounters: encounters,
      now: now,
    );

List<String> ids(List<LabWorklistItem> items) =>
    [for (final i in items) i.request.id];

void main() {
  group('ordering', () {
    test('priority outranks request time', () {
      // The defect this worklist exists to fix: a STAT order placed a minute
      // earlier used to sort below a routine one, because the portal sorted
      // on the timestamp alone.
      final items = build([
        request('routine', at: DateTime(2026, 9, 16, 9, 1)),
        request('stat',
            priority: ActionPriority.stat, at: DateTime(2026, 9, 16, 9, 0)),
      ]);
      expect(ids(items), ['stat', 'routine']);
    });

    test('orders by emergency, stat, urgent, routine', () {
      final items = build([
        request('r', priority: ActionPriority.routine),
        request('u', priority: ActionPriority.urgent),
        request('e', priority: ActionPriority.emergency),
        request('s', priority: ActionPriority.stat),
      ]);
      expect(ids(items), ['e', 's', 'u', 'r']);
    });

    test('within a priority the longest wait leads', () {
      final items = build([
        request('new', at: DateTime(2026, 9, 16, 11)),
        request('old', at: DateTime(2026, 9, 16, 8)),
        request('mid', at: DateTime(2026, 9, 16, 10)),
      ]);
      expect(ids(items), ['old', 'mid', 'new']);
    });

    test('completed orders sort last, newest first', () {
      final items = build([
        request('done_old',
            status: 'completed', at: DateTime(2026, 9, 16, 8)),
        request('pending', at: DateTime(2026, 9, 16, 11)),
        request('done_new',
            status: 'reported', at: DateTime(2026, 9, 16, 10)),
      ]);
      expect(ids(items), ['pending', 'done_new', 'done_old']);
    });

    test('a completed STAT never outranks an outstanding routine', () {
      final items = build([
        request('done', priority: ActionPriority.stat, status: 'completed'),
        request('waiting'),
      ]);
      expect(ids(items), ['waiting', 'done']);
    });

    test('ties break on id, so the list does not reshuffle', () {
      final at = DateTime(2026, 9, 16, 9);
      final forward = ids(build([request('b', at: at), request('a', at: at)]));
      final reverse = ids(build([request('a', at: at), request('b', at: at)]));
      expect(forward, ['a', 'b']);
      expect(reverse, forward);
    });
  });

  group('where the specimen is', () {
    LabWorklistItem at(String status) =>
        build([request('x', status: status)]).single;

    test('reads the stage off the status', () {
      expect(at('requested').stage, LabSpecimenStage.requested);
      expect(at('collected').stage, LabSpecimenStage.collected);
      expect(at('sent').stage, LabSpecimenStage.sent);
      expect(at('received').stage, LabSpecimenStage.received);
      expect(at('completed').stage, LabSpecimenStage.resulted);
      expect(at('reported').stage, LabSpecimenStage.resulted);
    });

    test('a status nobody recognises is not assumed to be further along', () {
      // Guessing forwards would tell a clinician the lab has the sample when
      // nobody has drawn it.
      expect(at('somethingElse').stage, LabSpecimenStage.requested);
    });

    test('the wait says what it is waiting for', () {
      final waiting = build([
        request('x', at: now.subtract(const Duration(hours: 3))),
      ]).single;
      expect(waiting.waitingLabel, '3h, waiting to be drawn');

      final onBench = build([
        request('y',
            status: 'received', at: now.subtract(const Duration(hours: 3))),
      ]).single;
      expect(onBench.waitingLabel, '3h, with the laboratory');
    });

    test('a resulted order says how long it took, not what it is waiting for',
        () {
      final done = build([
        request('x',
            status: 'completed', at: now.subtract(const Duration(hours: 3))),
      ]).single;
      expect(done.waitingLabel, '3h');
    });

    test('each stage knows whose move is next, and the last one does not', () {
      expect(LabSpecimenStage.requested.next, LabSpecimenStage.collected);
      expect(LabSpecimenStage.collected.next, LabSpecimenStage.sent);
      expect(LabSpecimenStage.sent.next, LabSpecimenStage.received);
      expect(LabSpecimenStage.received.next, isNull);
      expect(LabSpecimenStage.resulted.next, isNull);
    });

    test('the terminal stage is not a state the server will write', () {
      expect(LabSpecimenStage.resulted.serverName, isNull);
      for (final s in LabSpecimenStage.values) {
        if (s != LabSpecimenStage.resulted) {
          expect(s.serverName, s.name);
        }
      }
    });

    test('a specimen still in transit is still pending work', () {
      for (final status in ['requested', 'collected', 'sent', 'received']) {
        expect(at(status).isCompleted, isFalse, reason: status);
      }
    });

    test('the stages match the ones the server moves through', () {
      final sql = File('supabase/migrations/20260917300000_lab_specimen_states.sql')
          .readAsStringSync()
          .replaceAll(RegExp(r'\s+'), ' ');
      final match =
          RegExp(r"select array\[([^\]]*)\]").firstMatch(sql);
      expect(match, isNotNull,
          reason: 'lab_specimen_states() no longer lists them');
      final states = RegExp(r"'([a-z]+)'")
          .allMatches(match!.group(1)!)
          .map((m) => m.group(1)!);
      expect(
        states,
        [
          for (final s in LabSpecimenStage.values)
            if (s != LabSpecimenStage.resulted) s.name,
        ],
      );
    });
  });

  group('waiting', () {
    test('measures from the request against now', () {
      final item = build([request('x', at: DateTime(2026, 9, 16, 9, 30))]).single;
      expect(item.waited, const Duration(hours: 2, minutes: 30));
      expect(item.waitedLabel, '2h 30m');
    });

    test('a request timestamped in the future reads as no wait', () {
      final item = build([request('x', at: DateTime(2026, 9, 16, 18))]).single;
      expect(item.waited, Duration.zero);
      expect(item.isOverdue, isFalse);
    });

    test('labels the coarsest useful unit', () {
      expect(LabWorklistItem.formatWaited(const Duration(seconds: 20)),
          'just now');
      expect(LabWorklistItem.formatWaited(const Duration(minutes: 45)), '45m');
      expect(LabWorklistItem.formatWaited(const Duration(hours: 3)), '3h');
      expect(LabWorklistItem.formatWaited(const Duration(hours: 3, minutes: 5)),
          '3h 5m');
      expect(LabWorklistItem.formatWaited(const Duration(days: 2)), '2d');
      expect(LabWorklistItem.formatWaited(const Duration(days: 2, hours: 4)),
          '2d 4h');
    });

    test('each priority is overdue at its own target', () {
      const cases = {
        ActionPriority.emergency: Duration(minutes: 15),
        ActionPriority.stat: Duration(minutes: 30),
        ActionPriority.urgent: Duration(hours: 2),
        ActionPriority.routine: Duration(hours: 24),
      };
      cases.forEach((priority, target) {
        final within = build([
          request('w', priority: priority, at: now.subtract(target)),
        ]).single;
        final past = build([
          request('p',
              priority: priority,
              at: now.subtract(target + const Duration(minutes: 1))),
        ]).single;
        expect(within.isOverdue, isFalse,
            reason: '${priority.name} at exactly its target is not yet overdue');
        expect(past.isOverdue, isTrue,
            reason: '${priority.name} past its target is overdue');
      });
    });

    test('a completed order is never overdue, however long it took', () {
      final item = build([
        request('x', status: 'completed', at: DateTime(2026, 9, 1)),
      ]).single;
      expect(item.isOverdue, isFalse);
    });
  });

  group('blood bank', () {
    LabWorklistItem itemFor(List<String> tests) =>
        build([request('x', tests: tests)]).single;

    test('recognises the blood bank\'s own work', () {
      for (final test in [
        'Blood group',
        'Blood Group & Rh',
        'Group and Screen',
        'Group & Screen',
        'Type and Screen',
        'Crossmatch',
        'Cross-match 2 units',
        'Cross match',
        'ABO/Rh',
        'Antibody screen',
        'Direct Coombs',
        'Antiglobulin test',
        'Compatibility testing',
      ]) {
        expect(itemFor([test]).isBloodBank, isTrue, reason: test);
      }
    });

    test('leaves bench tests that merely contain "blood" alone', () {
      for (final test in [
        'Blood Culture x2',
        'Random and Fasting Blood Sugar',
        'CBC',
        'Blood urea nitrogen',
        'Occult blood',
      ]) {
        expect(itemFor([test]).isBloodBank, isFalse, reason: test);
      }
    });

    test('one blood bank test in a panel marks the order', () {
      expect(itemFor(['CBC', 'Crossmatch', 'CRP']).isBloodBank, isTrue);
    });
  });

  group('badges', () {
    test('only a more-than-routine order carries a priority badge', () {
      String? labelFor(ActionPriority p) =>
          build([request('x', priority: p)]).single.priorityLabel;
      expect(labelFor(ActionPriority.emergency), 'EMERGENCY');
      expect(labelFor(ActionPriority.stat), 'STAT');
      expect(labelFor(ActionPriority.urgent), 'URGENT');
      expect(labelFor(ActionPriority.routine), isNull);
    });
  });

  group('resolution', () {
    test('resolves the patient and encounter', () {
      final item = build(
        [request('x')],
        encounters: [encounter('e1', icrcId: 'ICRC-7')],
      ).single;
      expect(item.patientName, 'Amal Haddad');
      expect(item.encounter.icrcId, 'ICRC-7');
    });

    test('an order whose encounter has not loaded still reaches the bench', () {
      final item = build([request('x')]).single;
      expect(item.encounter.id, 'e1');
      expect(item.encounter.patientId, 'p1');
    });

    test('an unknown patient is named, not dropped', () {
      final item = build([request('x')], names: const {}).single;
      expect(item.patientName, 'Unknown Patient');
    });
  });

  group('filters and search', () {
    final items = build([
      request('stat_blood',
          priority: ActionPriority.stat, tests: ['Crossmatch']),
      request('routine_cbc', tests: ['CBC']),
      request('old_routine', at: DateTime(2026, 9, 14), tests: ['CRP']),
    ]);

    test('all keeps everything', () {
      expect(LabWorklist.apply(items).length, 3);
    });

    test('urgent keeps more-than-routine orders', () {
      expect(
        ids(LabWorklist.apply(items, filter: LabWorklistFilter.urgent)),
        ['stat_blood'],
      );
    });

    test('blood bank keeps the blood bank\'s orders', () {
      expect(
        ids(LabWorklist.apply(items, filter: LabWorklistFilter.blood)),
        ['stat_blood'],
      );
    });

    test('overdue keeps orders past their target', () {
      expect(
        ids(LabWorklist.apply(items, filter: LabWorklistFilter.overdue)),
        ['old_routine'],
      );
    });

    test('search matches patient, ICRC id and test name', () {
      final withIcrc = build(
        [request('x', tests: ['CBC'])],
        encounters: [encounter('e1', icrcId: 'ICRC-7')],
      );
      expect(LabWorklist.apply(withIcrc, query: 'amal').length, 1);
      expect(LabWorklist.apply(withIcrc, query: 'icrc-7').length, 1);
      expect(LabWorklist.apply(withIcrc, query: 'cbc').length, 1);
      expect(LabWorklist.apply(withIcrc, query: 'nothing').length, 0);
    });

    test('a filter and a query both narrow', () {
      expect(
        LabWorklist.apply(items,
            filter: LabWorklistFilter.urgent, query: 'CBC'),
        isEmpty,
      );
    });

    test('counts say how much each chip would keep', () {
      final counts = LabWorklist.counts(items);
      expect(counts[LabWorklistFilter.all], 3);
      expect(counts[LabWorklistFilter.urgent], 1);
      expect(counts[LabWorklistFilter.blood], 1);
      expect(counts[LabWorklistFilter.overdue], 1);
    });
  });

  group('url round trip', () {
    test('a filter survives being written to the url and read back', () {
      for (final f in LabWorklistFilter.values) {
        expect(LabWorklistFilter.fromName(f.name), f);
      }
    });

    test('an unknown or missing filter falls back to all', () {
      expect(LabWorklistFilter.fromName(null), LabWorklistFilter.all);
      expect(LabWorklistFilter.fromName('nonsense'), LabWorklistFilter.all);
    });
  });

  group('LabPortalTab', () {
    setUp(Get.reset);
    tearDown(Get.reset);

    testWidgets('leads with the STAT order, badges it, and filters to it',
        (tester) async {
      tester.view.physicalSize = const Size(1400, 2200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final auth = MockAuthService();
      Get.put<AuthService>(auth);
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);

      late String statId;
      late String routineId;
      await tester.runAsync(() async {
        // Sign in before the controller binds: its streams wait for a
        // session. The mock's labTech account is deliberately disabled, so
        // this signs in as the admin, who also holds enter_lab_results.
        await auth.login('admin@icrc-hospital.org', 'pw');
        final patient = (await db.getPatientsOnce()).first;
        final encounterId = await db.addEncounter(ClinicalService(
          id: '',
          patientId: patient.id,
          type: ServiceType.admission,
          timestamp: DateTime.now(),
          wardNumber: '3',
          bedNumber: '9',
        ));
        // Relative to the clock the portal itself reads, so this test does
        // not start failing a day after it was written. The routine order is
        // the *older* of the two, so age alone would put it on top: only
        // priority lifts the STAT order above it. The STAT order is past its
        // 30-minute target; the routine one is nowhere near its 24-hour one.
        final clock = DateTime.now();
        statId = await db.addLabRequest(request(
          '',
          patientId: patient.id,
          encounterId: encounterId,
          tests: ['Crossmatch 2 units'],
          priority: ActionPriority.stat,
          at: clock.subtract(const Duration(hours: 1)),
        ));
        routineId = await db.addLabRequest(request(
          '',
          patientId: patient.id,
          encounterId: encounterId,
          tests: ['Amylase'],
          at: clock.subtract(const Duration(hours: 2)),
        ));
      });

      Get.put(PatientController(PatientRepository(db)));
      Get.put(DashboardController());

      final router = GoRouter(initialLocation: Routes.LAB_PORTAL, routes: [
        GoRoute(
          path: Routes.LAB_PORTAL,
          builder: (_, _) => const Scaffold(body: LabPortalTab()),
        ),
      ]);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      expect(find.text('Laboratory Portal'), findsOneWidget);

      final statCard = find.byKey(ValueKey(statId));
      final routineCard = find.byKey(ValueKey(routineId));
      expect(statCard, findsOneWidget);
      expect(routineCard, findsOneWidget);

      // The STAT order is above the routine one that was ordered later.
      expect(
        tester.getTopLeft(statCard).dy,
        lessThan(tester.getTopLeft(routineCard).dy),
      );

      // It is badged, marked as the blood bank's, and both cards show what
      // they have waited.
      expect(find.text('STAT'), findsOneWidget);
      expect(find.text('Blood bank'), findsOneWidget);
      expect(find.textContaining(RegExp(r'Waiting \d')), findsNWidgets(2));

      // Only the STAT order is past its target, so only it is counted overdue
      // — the routine one has the same age against a 24-hour target.
      expect(find.text('Waiting too long (1)'), findsOneWidget);

      // The blood chip narrows to it, and survives in the url.
      await tester.tap(find.byKey(const Key('lab-filter-blood')));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey(statId)), findsOneWidget);
      expect(find.byKey(ValueKey(routineId)), findsNothing);
      expect(
        router.routerDelegate.currentConfiguration.uri.queryParameters['filter'],
        'blood',
      );

      // Tapping the chip again clears it.
      await tester.tap(find.byKey(const Key('lab-filter-blood')));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey(routineId)), findsOneWidget);
    });

    testWidgets('switches to test catalog tab and shows catalog panel', (tester) async {
      tester.view.physicalSize = const Size(1400, 2200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final auth = MockAuthService();
      Get.put<AuthService>(auth);
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);

      await tester.runAsync(() async {
        await auth.login('admin@icrc-hospital.org', 'pw');
      });

      Get.put(PatientController(PatientRepository(db)));
      Get.put(DashboardController());

      final router = GoRouter(initialLocation: Routes.LAB_PORTAL, routes: [
        GoRoute(
          path: Routes.LAB_PORTAL,
          builder: (_, _) => const Scaffold(body: LabPortalTab()),
        ),
      ]);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      expect(find.text('Test Catalog'), findsOneWidget);
      await tester.tap(find.text('Test Catalog'));
      await tester.pumpAndSettle();

      expect(find.text('Laboratory Test & Diagnostic Catalog'), findsOneWidget);
      expect(
        router.routerDelegate.currentConfiguration.uri.queryParameters['mode'],
        'catalog',
      );
    });
  });
}
