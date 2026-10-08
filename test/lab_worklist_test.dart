import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_routes.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/lab_models.dart';
import 'package:icrc_fieldhospital/data/models/lab_worklist.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/models/ward.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/views/lab_portal_view.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/lab_quick_result_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/lab_request_card.dart';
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
  group('quick result', () {
    const catalog = BuiltInLabCatalog.standard;

    test('takes a test of one value, and one the catalog does not list', () {
      expect(LabTest.takesOneValue('GLUC', catalog), isTrue);
      expect(LabTest.takesOneValue('Random Blood Sugar (RBS)', catalog), isTrue);
      expect(LabTest.takesOneValue('Malaria RDT', catalog), isTrue);
    });

    test('leaves a panel and a blood group to the lab form', () {
      expect(LabTest.takesOneValue('CBC', catalog), isFalse);
      expect(LabTest.takesOneValue('ABO & Rh grouping', catalog), isFalse);
    });

    test('takes nothing while the catalog is not loaded', () {
      expect(LabTest.takesOneValue('GLUC', const []), isFalse);
      expect(LabTest.takesOneValue('Malaria RDT', const []), isFalse);
    });
  });

  group('cancelled', () {
    test('a cancelled lab is neither waiting nor done, so the bench never sees it', () {
      // Cancel on the chart (cancel_order) writes cancelled; a lab withdrawn
      // before that was stored as discontinued. Both used to sit among the
      // outstanding, waiting for a specimen nobody would send.
      final items = build([
        request('open'),
        request('cancelled', status: 'cancelled'),
        request('old-cancel', status: 'discontinued'),
        request('done', status: 'completed'),
      ]);
      expect(ids(items), ['open', 'done']);
    });

    test('withdrawn is cancelled, or discontinued where that is not done', () {
      expect(request('a', status: 'cancelled').isWithdrawn, isTrue);
      expect(request('b', status: 'discontinued').isWithdrawn, isTrue);
      expect(request('c', status: 'completed').isWithdrawn, isFalse);
      expect(request('d').isWithdrawn, isFalse);
    });
  });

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

    test('the blood bank bench keeps the blood bank\'s orders', () {
      expect(
        ids(LabWorklist.apply(items, bench: LabBenchCategory.bloodBank)),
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
      expect(counts[LabWorklistFilter.overdue], 1);
    });
  });

  group('the completed view', () {
    LabActionOrder done(
      String id, {
      required DateTime ordered,
      DateTime? completed,
      ResultReview? review,
    }) =>
        LabActionOrder(
          id: id,
          patientId: 'p1',
          encounterId: 'e1',
          planId: 'plan1',
          createdAt: ordered,
          updatedAt: ordered,
          status: 'completed',
          tests: const ['CBC'],
          completedAt: completed,
          resultReview: review,
        );

    test('a completion time falls back to the last save', () {
      final item = build([done('a', ordered: now)]).single;
      expect(item.completedAt, now, reason: 'updatedAt, for an old row with no stamp');
      expect(build([request('o')]).single.completedAt, isNull);
    });

    test('turnaround runs from order to result, and is never negative', () {
      final ordered = now.subtract(const Duration(hours: 3));
      final took = build([done('a', ordered: ordered, completed: now)]).single;
      expect(took.turnaround, const Duration(hours: 3));
      // The seed data has results stamped before their orders.
      final impossible = build([
        done('b', ordered: now, completed: now.subtract(const Duration(days: 1))),
      ]).single;
      expect(impossible.turnaround, isNull);
      expect(build([request('o')]).single.turnaround, isNull);
    });

    test('awaiting review until a clinician has really signed it off', () {
      final at = now;
      expect(build([done('a', ordered: at)]).single.isAwaitingReview, isTrue);
      expect(
        build([done('b', ordered: at, review: ResultReview(reviewedAt: at, backfilled: true))])
            .single
            .isAwaitingReview,
        isTrue,
        reason: 'backfilled is not a review',
      );
      expect(
        build([done('c', ordered: at, review: ResultReview(reviewedAt: at, reviewedBy: 'Dr A'))])
            .single
            .isAwaitingReview,
        isFalse,
      );
      expect(build([request('o')]).single.isAwaitingReview, isFalse);
    });

    test('groups by calendar day, wherever the month ends', () {
      // now is 16 Sep 12:00.
      expect(LabCompletedGroup.of(DateTime(2026, 9, 16), now), LabCompletedGroup.today);
      expect(LabCompletedGroup.of(DateTime(2026, 9, 16, 18), now), LabCompletedGroup.today,
          reason: 'a clock a little ahead is still today');
      expect(LabCompletedGroup.of(DateTime(2026, 9, 15, 23, 59), now), LabCompletedGroup.yesterday);
      expect(LabCompletedGroup.of(DateTime(2026, 9, 14), now), LabCompletedGroup.thisWeek);
      expect(LabCompletedGroup.of(DateTime(2026, 9, 10), now), LabCompletedGroup.thisWeek);
      expect(LabCompletedGroup.of(DateTime(2026, 9, 9, 23, 59), now), LabCompletedGroup.earlier);
      final october = DateTime(2026, 10, 2, 9);
      expect(LabCompletedGroup.of(DateTime(2026, 10, 1, 8), october), LabCompletedGroup.yesterday);
      expect(LabCompletedGroup.of(DateTime(2026, 9, 26), october), LabCompletedGroup.thisWeek);
      expect(LabCompletedGroup.of(DateTime(2026, 9, 25, 23), october), LabCompletedGroup.earlier);
    });

    test('completed groups hold every group, newest first, and no open order', () {
      final items = build([
        request('open'),
        done('today_early', ordered: now, completed: DateTime(2026, 9, 16, 8)),
        done('today_late', ordered: now, completed: DateTime(2026, 9, 16, 11)),
        done('last_month', ordered: now, completed: DateTime(2026, 8, 1)),
      ]);
      final groups = LabWorklist.completedGroups(items, now: now);
      expect(groups.keys, LabCompletedGroup.values);
      expect(ids(groups[LabCompletedGroup.today]!), ['today_late', 'today_early']);
      expect(groups[LabCompletedGroup.yesterday], isEmpty);
      expect(ids(groups[LabCompletedGroup.earlier]!), ['last_month']);
    });

    test('a test ordered earlier but finished later is listed first', () {
      final items = build([
        done('ordered_late_done_early',
            ordered: DateTime(2026, 9, 16, 10), completed: DateTime(2026, 9, 16, 10, 30)),
        done('ordered_early_done_late',
            ordered: DateTime(2026, 9, 15, 9), completed: DateTime(2026, 9, 16, 11)),
      ]);
      expect(ids(items), ['ordered_early_done_late', 'ordered_late_done_early']);
    });

    test('today counts by completion, and so does the median turnaround', () {
      final items = build([
        done('a', ordered: DateTime(2026, 9, 16, 8), completed: DateTime(2026, 9, 16, 9)),
        done('b', ordered: DateTime(2026, 9, 16, 8), completed: DateTime(2026, 9, 16, 11)),
        // Ordered yesterday, finished today: today's.
        done('c', ordered: DateTime(2026, 9, 15, 20), completed: DateTime(2026, 9, 16, 0, 30)),
        done('other_day', ordered: DateTime(2026, 9, 14, 8), completed: DateTime(2026, 9, 14, 9)),
      ]);
      expect(LabWorklist.completedOn(items, now), 3);
      // 1h, 3h, 4h30m: the middle one.
      expect(LabWorklist.medianTurnaround(items, now), const Duration(hours: 3));
      final even = build([
        done('a', ordered: DateTime(2026, 9, 16, 8), completed: DateTime(2026, 9, 16, 9)),
        done('b', ordered: DateTime(2026, 9, 16, 8), completed: DateTime(2026, 9, 16, 11)),
      ]);
      expect(LabWorklist.medianTurnaround(even, now), const Duration(hours: 2));
      expect(LabWorklist.medianTurnaround(build([request('o')]), now), isNull);
    });

    test('the views split open from completed, and count both', () {
      final items = build([request('o'), done('d', ordered: now)]);
      expect(ids(LabWorklist.inView(items, LabWorklistView.open)), ['o']);
      expect(ids(LabWorklist.inView(items, LabWorklistView.completed)), ['d']);
      expect(LabWorklist.viewCounts(items),
          {LabWorklistView.open: 1, LabWorklistView.completed: 1});
    });

    test('chip counts match the list they sit over', () {
      final items = build([
        request('stat', priority: ActionPriority.stat, tests: ['Crossmatch']),
        request('old', at: now.subtract(const Duration(days: 2))),
        request('cbc'),
      ]);
      // Narrowed by search first, as the portal does.
      final narrowed = LabWorklist.apply(items, query: 'cbc');
      final counts = LabWorklist.counts(narrowed);
      for (final f in LabWorklistFilter.triage) {
        expect(counts[f], LabWorklist.apply(narrowed, filter: f).length, reason: f.name);
      }
      expect(counts[LabWorklistFilter.urgent], 0, reason: 'the STAT order is not a CBC');
    });
  });

  group('the card\'s words', () {
    test('a location names the ward, never its id', () {
      final ward = Ward(id: 'w1', name: 'Surgical', code: 'SW', capacity: 10, createdAt: now);
      ClinicalService admitted({String? wardId, String? wardNumber, String? bed}) => ClinicalService(
            id: 'e',
            patientId: 'p1',
            type: ServiceType.admission,
            timestamp: now,
            wardId: wardId,
            wardNumber: wardNumber,
            bedNumber: bed,
          );
      expect(labLocationLabel(admitted(wardId: 'w1', bed: '4'), [ward]), 'Surgical · Bed 4');
      expect(labLocationLabel(admitted(wardNumber: 'w9', bed: '9'), [ward]), 'Inpatient · Bed 9',
          reason: 'an unresolved id is not printed');
      expect(labLocationLabel(encounter('e'), [ward]), 'OPD');
      expect(
        labLocationLabel(
            ClinicalService(id: 'e', patientId: 'p1', type: ServiceType.er, timestamp: now), []),
        'ER',
      );
    });

    test('results are mapped to the test they were ordered under', () {
      const lft = LabTest(
        id: 't', code: 'LFT', name: 'Liver Function Test (LFT)', category: 'Chemistry',
        components: [
          LabTestComponent(id: 'c1', labTestId: 't', code: 'alt', name: 'ALT'),
          LabTestComponent(id: 'c2', labTestId: 't', code: 'alb', name: 'Albumin'),
        ],
      );
      LabResult result(String code) => LabResult(
            id: code, actionId: 'o', patientId: 'p1', encounterId: 'e1',
            componentCode: code, componentName: code, textValue: '1',
            reportedAt: now, createdAt: now,
          );
      final order = request('o', tests: ['LFT', 'Malaria RDT']);
      final byTest = labResultsByTest(order, [result('alt'), result('other')], const [lft]);
      expect(byTest['LFT']!.map((r) => r.componentCode), ['alt']);
      expect(byTest['Malaria RDT'], isEmpty, reason: 'no catalog entry: its text is its result');
    });
  });

  group('the tab\'s url', () {
    test('round trips, leaving out what is default and the search', () {
      const q = LabWorklistQuery(
        filter: LabWorklistFilter.overdue,
        bench: LabBenchCategory.hematology,
        location: LabLocationFilter.inpatient,
        query: 'amal',
      );
      final params = q.toParams();
      // The search is a patient's name; it stays out of the address.
      expect(params, {'filter': 'overdue', 'bench': 'hematology', 'loc': 'inpatient'});
      final back = LabWorklistQuery.fromParams(params);
      expect(back.filter, q.filter);
      expect(back.bench, q.bench);
      expect(back.location, q.location);
      expect(LabWorklistQuery.fromParams(const {'q': 'amal'}).query, isEmpty);
      expect(const LabWorklistQuery().toParams(), isEmpty);
    });

    test('old links still land where they meant', () {
      final completed = LabWorklistQuery.fromParams({'status': 'completed', 'scope': 'singleDay', 'date': '2026-01-01'});
      expect(completed.view, LabWorklistView.completed);
      expect(completed.toParams(), {'view': 'completed'});

      final blood = LabWorklistQuery.fromParams({'filter': 'blood'});
      expect(blood.bench, LabBenchCategory.bloodBank);
      expect(blood.filter, LabWorklistFilter.all);
      expect(LabWorklistQuery.fromParams({'filter': 'blood', 'bench': 'hematology'}).bench,
          LabBenchCategory.hematology, reason: 'a bench named outright wins');

      expect(LabWorklistQuery.isLegacy({'filter': 'blood'}), isTrue);
      expect(LabWorklistQuery.isLegacy({'date': 'x'}), isTrue);
      expect(LabWorklistQuery.isLegacy({'view': 'completed', 'q': 'x'}), isFalse);
    });

    test('the completed view has no triage chip', () {
      const open = LabWorklistQuery(filter: LabWorklistFilter.critical);
      final moved = open.copyWith(view: LabWorklistView.completed);
      expect(moved.filter, LabWorklistFilter.all);
      expect(moved.toParams(), {'view': 'completed'});
      expect(LabWorklistQuery.fromParams({'view': 'completed', 'filter': 'critical'}).filter,
          LabWorklistFilter.all);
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

    late MockDatabaseService db;
    late String statId;
    late String routineId;

    /// The portal over a STAT crossmatch (an hour old, past its target) and a
    /// routine amylase (two hours old, well within its), plus the mock's two
    /// completed orders - one three days old, one ten.
    Future<GoRouter> pumpPortal(
      WidgetTester tester, {
      String location = Routes.LAB_PORTAL,
      Future<void> Function(String patientId, String encounterId)? more,
    }) async {
      tester.view.physicalSize = const Size(1400, 2200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final auth = MockAuthService();
      Get.put<AuthService>(auth);
      final authRepo = AuthRepository(auth);
      Get.put<AuthRepository>(authRepo);
      final authController = Get.put<AuthController>(AuthController(authRepo));
      db = MockDatabaseService();
      Get.put<DatabaseService>(db);

      await tester.runAsync(() async {
        // Sign in before the controller binds: its streams wait for a
        // session. The mock's labTech account is deliberately disabled, so
        // this signs in as the admin, who also holds enter_lab_results.
        await auth.login('admin@icrc-hospital.org', 'pw');
        await authController.loadRolesCache();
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
        // priority lifts the STAT order above it.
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
        await more?.call(patient.id, encounterId);
      });

      Get.put(PatientController(PatientRepository(db)));
      Get.put(DashboardController());

      final router = GoRouter(initialLocation: location, routes: [
        GoRoute(
          path: Routes.LAB_PORTAL,
          builder: (_, _) => const Scaffold(body: LabPortalTab()),
        ),
      ]);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      return router;
    }

    Map<String, String> params(GoRouter router) =>
        router.routerDelegate.currentConfiguration.uri.queryParameters;

    testWidgets('leads with the STAT order, and the filters narrow to it',
        (tester) async {
      final router = await pumpPortal(tester);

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

      // It is badged, and both cards say once what they have waited.
      expect(find.text('STAT'), findsOneWidget);
      expect(find.textContaining(RegExp(r'Waiting \d')), findsNWidgets(2));

      // Only the STAT order is past its target, so only it is counted overdue
      // — the routine one has the same age against a 24-hour target.
      expect(find.text('Waiting too long · 1'), findsOneWidget);

      // The Blood bank bench narrows to it, and survives in the url. There is
      // no separate blood chip any more: the bench is that filter.
      await tester.tap(find.byKey(const Key('lab-bench')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('lab-bench-bloodBank')));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey(statId)), findsOneWidget);
      expect(find.byKey(ValueKey(routineId)), findsNothing);
      expect(params(router)['bench'], 'bloodBank');

      await tester.tap(find.byKey(const Key('lab-bench')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('lab-bench-all')));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey(routineId)), findsOneWidget);

      // The chip counts follow the search: they count the cards beneath them.
      await tester.enterText(find.byKey(const Key('lab-search')), 'Amylase');
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey(statId)), findsNothing);
      expect(find.text('STAT & urgent · 0'), findsOneWidget);
      expect(find.text('Waiting too long · 0'), findsOneWidget);
      expect(params(router).containsKey('q'), isFalse,
          reason: 'the search stays out of the address');
    });

    testWidgets('a patient outside the app\'s own list is named from the order, and can be resulted',
        (tester) async {
      late String id;
      await pumpPortal(tester, more: (patientId, encounterId) async {
        // Past the patient list (a whole-table read held 1000): the
        // worklist reads who the order is for with it (lab_live_orders).
        final order = request(
          '',
          patientId: 'p-unlisted',
          encounterId: encounterId,
          tests: ['Amylase'],
          status: 'received',
          at: DateTime.now().subtract(const Duration(minutes: 30)),
        );
        id = await db.addLabRequest(LabActionOrder.fromMap({
          ...order.toMap(),
          'patient': {
            'id': 'p-unlisted',
            'name': 'Rahma Unlisted',
            'gender': 'female',
            'date_of_birth': '1990-05-01',
          },
        }));
      });

      final card = find.byKey(ValueKey(id));
      expect(card, findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('Rahma Unlisted')), findsOneWidget);
      expect(find.text('Unknown Patient'), findsNothing);
      expect(find.byKey(Key('lab-enter-$id')), findsOneWidget,
          reason: 'results are entered for a patient known only from the order');
    });

    testWidgets('a long worklist builds the cards in view, not all of them', (tester) async {
      await pumpPortal(tester, more: (patientId, encounterId) async {
        for (var i = 0; i < 60; i++) {
          await db.addLabRequest(request(
            '',
            patientId: patientId,
            encounterId: encounterId,
            tests: ['CRP'],
            status: 'received',
            at: DateTime.now().subtract(Duration(minutes: i)),
          ));
        }
      });
      final built = find.byType(LabRequestCard, skipOffstage: false).evaluate().length;
      expect(built, greaterThan(0));
      expect(built, lessThan(62), reason: 'every card was built, and subscribed, at once');
    });

    testWidgets('an old link to the blood filter lands on the Blood bank bench',
        (tester) async {
      final router = await pumpPortal(
        tester,
        location: '${Routes.LAB_PORTAL}?filter=blood&scope=singleDay&date=2026-01-01',
      );
      expect(find.byKey(ValueKey(statId)), findsOneWidget);
      expect(find.byKey(ValueKey(routineId)), findsNothing);
      // Rewritten to the shape the tab writes now.
      expect(params(router), {'bench': 'bloodBank'});
    });

    testWidgets('finished work is found by when it finished, not by date',
        (tester) async {
      late String doneId;
      final router = await pumpPortal(tester, more: (patientId, encounterId) async {
        final now = DateTime.now();
        doneId = await db.addLabRequest(request(
          '',
          patientId: patientId,
          encounterId: encounterId,
          tests: ['CRP'],
          status: 'completed',
          // Ordered yesterday, finished today: today's.
          at: now.subtract(const Duration(days: 1)),
        ).copyWith(completedAt: now));
      });

      expect(find.byKey(ValueKey(doneId)), findsNothing, reason: 'the open view');
      await tester.tap(find.byKey(const Key('lab-view-completed')));
      await tester.pumpAndSettle();
      expect(params(router)['view'], 'completed');

      expect(find.byKey(ValueKey(doneId)), findsOneWidget);
      final review = tester.widget<Text>(find.descendant(of: find.byKey(Key('lab-review-$doneId')), matching: find.byType(Text)));
      expect(review.data, 'Awaiting review');
      expect(find.byKey(const Key('lab-filter-overdue')), findsNothing,
          reason: 'triage is for open work');

      // Three days ago is folded under This week until it is opened.
      expect(find.byKey(const ValueKey('lab_2')), findsNothing);
      await tester.tap(find.byKey(const Key('lab-completed-thisWeek')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('lab_2')), findsOneWidget);

      // Ten days ago is a search away: the group with a match opens itself.
      expect(find.byKey(const ValueKey('lab_1')), findsNothing);
      await tester.enterText(find.byKey(const Key('lab-search')), 'Electrolytes');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('lab_1')), findsOneWidget);
    });

    testWidgets('an old completed-status link opens the completed view', (tester) async {
      final router = await pumpPortal(
        tester,
        location: '${Routes.LAB_PORTAL}?scope=singleDay&status=completed&date=2026-01-01',
      );
      expect(find.byKey(const Key('lab-completed-thisWeek')), findsOneWidget);
      expect(params(router), {'view': 'completed'});
    });

    testWidgets('switches to test catalog tab and shows catalog panel', (tester) async {
      final router = await pumpPortal(tester);

      expect(find.text('Test catalog'), findsOneWidget);
      await tester.tap(find.text('Test catalog'));
      await tester.pumpAndSettle();

      expect(find.text('Laboratory Test & Diagnostic Catalog'), findsOneWidget);
      expect(params(router)['mode'], 'catalog');
    });

    testWidgets('hides patient profile and encounter actions when user lacks viewPatientChart permission',
        (tester) async {
      await pumpPortal(tester);
      final auth = Get.find<AuthController>();

      // Change user to lab technician who lacks viewPatientChart permission
      auth.user.value = UserProfile(
        uid: 'u_tech',
        name: 'Lab Tech',
        email: 'tech@hospital.org',
        role: 'labTech',
      );
      await tester.pumpAndSettle();
      expect(auth.can(AppPermissions.viewPatientChart), isFalse);

      // Open the more menu on statCard
      await tester.tap(find.byKey(Key('lab-more-$statId')));
      await tester.pumpAndSettle();

      // Related actions/buttons to view patient chart or encounter are hidden
      expect(find.byKey(Key('lab-patient-$statId')), findsNothing);
      expect(find.byKey(Key('lab-encounter-$statId')), findsNothing);
      expect(find.byKey(Key('lab-encounter-btn-$statId')), findsNothing);
    });

    testWidgets('shows patient profile and encounter actions when user has viewPatientChart permission',
        (tester) async {
      await pumpPortal(tester);
      final auth = Get.find<AuthController>();
      expect(auth.can(AppPermissions.viewPatientChart), isTrue);

      // Open the more menu on statCard
      await tester.tap(find.byKey(Key('lab-more-$statId')));
      await tester.pumpAndSettle();

      // Related actions to view patient profile and encounter are available
      expect(find.byKey(Key('lab-patient-$statId')), findsOneWidget);
      expect(find.byKey(Key('lab-encounter-$statId')), findsOneWidget);
    });

    testWidgets('completed lab card displays formatted results panel and action buttons',
        (tester) async {
      late String doneId;
      await pumpPortal(tester, more: (patientId, encounterId) async {
        final db = Get.find<DatabaseService>();
        final now = DateTime.now();
        doneId = await db.addLabRequest(request(
          '',
          patientId: patientId,
          encounterId: encounterId,
          tests: ['CBC'],
          status: 'completed',
          at: now.subtract(const Duration(hours: 1)),
        ).copyWith(
          completedAt: now,
          testResults: {'WBC': '11.5', 'Hgb': '14.2'},
        ));
      });

      await tester.tap(find.byKey(const Key('lab-view-completed')));
      await tester.pumpAndSettle();

      // Card is rendered in completed view
      expect(find.byKey(ValueKey(doneId)), findsOneWidget);
      // Results container is rendered
      expect(find.byKey(Key('lab-flags-$doneId')), findsOneWidget);
      // View full report button is available
      expect(find.byKey(Key('lab-view-$doneId')), findsOneWidget);
      // Review badge is present
      expect(find.byKey(Key('lab-review-$doneId')), findsOneWidget);
    });

    testWidgets('the status chips and the menu sit at the right of the card',
        (tester) async {
      late String doneId;
      await pumpPortal(tester, more: (patientId, encounterId) async {
        final db = Get.find<DatabaseService>();
        final now = DateTime.now();
        doneId = await db.addLabRequest(request(
          '',
          patientId: patientId,
          encounterId: encounterId,
          tests: ['CBC'],
          status: 'completed',
          at: now.subtract(const Duration(hours: 1)),
        ).copyWith(
          completedAt: now,
          testResults: {'WBC': '11.5', 'Hgb': '14.2'},
        ));
      });

      await tester.tap(find.byKey(const Key('lab-view-completed')));
      await tester.pumpAndSettle();

      final card = tester.getRect(find.byKey(ValueKey(doneId)));
      final menu = tester.getRect(find.byKey(Key('lab-more-$doneId')));
      final review = tester.getRect(find.byKey(Key('lab-review-$doneId')));
      // The menu ends at the card's padding, not mid-card.
      expect(card.right - menu.right, lessThan(24));
      // The last chip sits just before the menu.
      expect(menu.left - review.right, lessThan(24));
    });

    testWidgets('quick result takes single-value tests, never a panel',
        (tester) async {
      late String panelId;
      late String mixedId;
      await pumpPortal(tester, more: (patientId, encounterId) async {
        final db = Get.find<DatabaseService>();
        final at = DateTime.now().subtract(const Duration(hours: 3));
        panelId = await db.addLabRequest(request('',
            patientId: patientId,
            encounterId: encounterId,
            tests: ['CBC'],
            at: at));
        mixedId = await db.addLabRequest(request('',
            patientId: patientId,
            encounterId: encounterId,
            tests: ['CBC', 'GLUC'],
            at: at));
      });

      // A panel alone: no quick result, the rest of the menu as before.
      await tester.ensureVisible(find.byKey(Key('lab-more-$panelId')));
      await tester.tap(find.byKey(Key('lab-more-$panelId')));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('lab-quick-result-$panelId')), findsNothing);
      expect(find.byKey(Key('lab-reject-$panelId')), findsOneWidget);
      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();

      // A panel beside a glucose: the dialog takes the glucose only.
      await tester.ensureVisible(find.byKey(Key('lab-more-$mixedId')));
      await tester.tap(find.byKey(Key('lab-more-$mixedId')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('lab-quick-result-$mixedId')));
      await tester.pumpAndSettle();
      final dialog = find.byType(LabQuickResultDialog);
      expect(
        find.descendant(of: dialog, matching: find.byType(TextField)),
        findsNWidgets(2), // the glucose, and the overall interpretation
      );
      expect(find.descendant(of: dialog, matching: find.text('GLUC')),
          findsOneWidget);
      expect(find.descendant(of: dialog, matching: find.text('CBC')),
          findsNothing);
      final note = tester
          .widget<Text>(find.byKey(const Key('lab-quick-form-only')))
          .data!;
      expect(note, contains(LabTest.labelFor('CBC', BuiltInLabCatalog.standard)));
    });
  });

  group('who an order is for', () {
    final order = LabActionOrder.fromMap({
      'id': 'o1',
      'patientId': 'p9',
      'encounterId': 'e1',
      'planId': 'plan1',
      'actionCategory': 'laboratory',
      'createdAt': '2026-10-08T08:00:00.000Z',
      'updatedAt': '2026-10-08T08:00:00.000Z',
      'tests': ['K'],
      'patient': {'id': 'p9', 'name': 'Omar Haddad', 'gender': 'male', 'date_of_birth': '1980-01-02'},
    });

    test('is read with the order, and stands in for a patient the app does not hold', () {
      final p = labPatientFor(order, null)!;
      expect(p.id, 'p9');
      expect(p.name, 'Omar Haddad');
      expect(p.gender, Gender.male);
      expect(p.dateOfBirth, DateTime(1980, 1, 2));
    });

    test('the app\'s own record wins, and nobody is invented', () {
      final known = labPatientFor(order, null)!.copyWith(name: 'Omar H. Haddad');
      expect(labPatientFor(order, known)!.name, 'Omar H. Haddad');
      expect(labPatientFor(order.copyWith(), null), isNotNull, reason: 'kept across a copy');
      final bare = LabActionOrder.fromMap({...order.toMap()});
      expect(bare.patientIdentity, isNull, reason: 'never saved with the order');
      expect(labPatientFor(bare, null), isNull);
    });
  });

  group('when an order is late', () {
    final at = DateTime(2026, 10, 8, 9);

    test('a timed draw is late an hour after its time, as the ward judges it', () {
      final draw = LabActionOrder.fromMap({
        ...request('t1', at: DateTime(2026, 10, 7, 20)).toMap(),
        'drawAt': DateTime(2026, 10, 8, 7, 30).toUtc().toIso8601String(),
      });
      final item = LabWorklist.build(requests: [draw], now: at).single;
      expect(item.waited, const Duration(minutes: 90), reason: 'from its draw time, not its ordering');
      expect(item.isOverdue, isTrue, reason: 'a routine draw used to wait a whole day');
    });

    test('a rejected specimen waits from its rejection, can be late, and leads its priority', () {
      final rejected = LabActionOrder.fromMap({
        ...request('r1', priority: ActionPriority.stat, status: 'rejected', at: DateTime(2026, 10, 8, 6)).toMap(),
        'rejectedAt': DateTime(2026, 10, 8, 8).toUtc().toIso8601String(),
      });
      final waiting = request('w1', priority: ActionPriority.stat, at: DateTime(2026, 10, 8, 7));
      final items = LabWorklist.build(requests: [waiting, rejected], now: at);
      expect(items.first.request.id, 'r1');
      final r = items.firstWhere((i) => i.request.id == 'r1');
      expect(r.waited, const Duration(hours: 1));
      expect(r.isOverdue, isTrue, reason: 'a STAT redraw an hour old is late');
    });
  });
}
