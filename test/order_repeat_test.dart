import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_step.dart';
import 'package:icrc_fieldhospital/data/models/lab_worklist.dart';
import 'package:icrc_fieldhospital/data/models/order_duplicates.dart';
import 'package:icrc_fieldhospital/data/models/order_history.dart';
import 'package:icrc_fieldhospital/data/models/standing_order_schedule.dart';
import 'package:icrc_fieldhospital/data/models/order_repeat.dart';

final _now = DateTime.utc(2026, 9, 30, 8);

ClinicalAction _order(ActionCategory category, Map<String, dynamic> fields) =>
    parseClinicalActionFromMap({
      'id': 'a1',
      'patientId': 'p1',
      'encounterId': 'e1',
      'planId': 'plan1',
      'actionCategory': category.name,
      'createdAt': '2026-09-29T08:00:00.000Z',
      'updatedAt': '2026-09-29T12:00:00.000Z',
      'requestedById': 'u2',
      'priority': 'urgent',
      ...fields,
    });

void main() {
  test('a repeated lab asks for the same tests, and carries nothing of what came back', () {
    final done = _order(ActionCategory.laboratory, {
      'status': 'completed',
      'tests': ['FBC', 'U&E'],
      'specimenSource': 'Venous',
      'testResults': {'Hb': '9.2'},
      'collectedAt': '2026-09-29T09:00:00.000Z',
      'completedAt': '2026-09-29T10:00:00.000Z',
      'technicianNotes': 'Haemolysed, repeated',
      'resultReviewedAt': '2026-09-29T11:00:00.000Z',
      'resultReviewedById': 'u2',
    });
    final again = repeatOf(done, planId: 'plan2', now: _now, requestedById: 'u1')! as LabActionOrder;
    expect(again.tests, ['FBC', 'U&E']);
    expect(again.specimenSource, 'Venous');
    expect(again.priority, ActionPriority.urgent);
    expect(again.planId, 'plan2');
    expect(again.requestedById, 'u1');
    expect(again.createdAt.isAtSameMomentAs(_now), isTrue);
    expect(again.status, 'requested');
    expect(again.testResults, isEmpty);
    expect(again.collectedAt, isNull);
    expect(again.completedAt, isNull);
    expect(again.technicianNotes, isNull);
    expect(again.resultReview, isNull);
    expect(again.id, isEmpty, reason: 'a new order');
  });

  test('a repeated procedure carries no findings', () {
    final done = _order(ActionCategory.procedure, {
      'status': 'performed',
      'procedureName': 'Wound debridement',
      'findings': 'Clean',
      'outcome': 'Good',
    });
    final again = repeatOf(done, planId: 'plan1', now: _now)! as ProcedureActionOrder;
    expect(again.procedureName, 'Wound debridement');
    expect(again.findings, isNull);
    expect(again.outcome, isNull);
  });

  test('a surgery, a medication or a disposition is ordered through its own screen', () {
    for (final category in [ActionCategory.surgery, ActionCategory.disposition]) {
      final order = _order(category, {'procedureName': 'Laparotomy'});
      expect(isRepeatable(order), isFalse, reason: category.name);
      expect(repeatOf(order, planId: 'plan1', now: _now), isNull);
    }
  });

  test('a modified standing order is the same order with its changes', () {
    final obs = _order(ActionCategory.monitoring, {
      'status': 'active',
      'parameter': 'Neuro obs',
      'frequency': 'q1h',
      'instructions': 'Call for GCS drop',
    });
    final changed = modifiedStandingOrder(obs, {'frequency': ' q4h '}, now: _now, requestedById: 'u1')
        as MonitoringActionOrder;
    expect(changed.frequency, 'q4h');
    expect(changed.parameter, 'Neuro obs');
    expect(changed.instructions, 'Call for GCS drop');
    expect(changed.title, 'Neuro obs (q4h)');
    expect(changed.planId, 'plan1');
  });

  group('a held order', () {
    final obs = _order(ActionCategory.monitoring, {
      'status': 'active',
      'parameter': 'Neuro obs',
      'frequency': 'q1h',
    });
    final held = heldUntil([obs], 'On arrival from theatre').single;

    test('is saved held, keeping the status it starts in and what it waits for', () {
      expect(held.isHeld, isTrue);
      expect(held.releaseStatus, 'active');
      expect(held.holdUntil, 'On arrival from theatre');
      expect(held.carriedDetails, {'releaseStatus': 'active', 'holdUntil': 'On arrival from theatre'});
    });

    test('offers only Release, waits for nobody, and is in no status list', () {
      expect(actionSteps(held), [ActionStep.release]);
      expect(actionStanding(held), ActionStanding.held);
      expect(actionStanding(held).isClosed, isFalse, reason: 'it keeps its plan open');
      expect(statusLabel(held), 'Held');
      expect(awaitsAcknowledgement(held), isFalse);
      for (final f in [ActionFilter.pending, ActionFilter.ongoing, ActionFilter.done]) {
        expect(f.admits(held), isFalse, reason: f.label);
      }
      expect(ActionFilter.all.admits(held), isTrue);
    });

    test('is not due while held, and due from its release, not from when it was written', () {
      final now = DateTime.utc(2026, 9, 29, 12);
      expect(StandingSchedule.of(actions: [held], now: now).dueOf(held), isNull);
      final released = parseClinicalActionFromMap({
        ...obs.toMap(),
        'releasedAt': now.subtract(const Duration(minutes: 5)).toIso8601String(),
      });
      final schedule = StandingSchedule.of(actions: [released], now: now);
      expect(schedule.isOverdue(released), isFalse,
          reason: 'written a day ago, released five minutes ago');
    });

    test('its release reads as released in its history', () {
      final history = orderHistory(obs, events: [
        ActionEvent(
          id: 'e',
          actionId: 'a1',
          at: DateTime.utc(2026, 9, 29, 12),
          kind: 'status',
          fromStatus: 'held',
          toStatus: 'active',
          byName: 'Nurse Amal',
        ),
      ]);
      expect(history.map((e) => e.title), contains('Released'));
    });

    test('a held lab is not on the laboratory\'s worklist until released', () {
      final lab = _order(ActionCategory.laboratory, {'status': 'requested', 'tests': ['FBC']});
      final heldLab = heldUntil([lab], 'On arrival from theatre').single as LabActionOrder;
      expect(LabWorklist.build(requests: [heldLab]), isEmpty);
      expect(LabWorklist.build(requests: [lab as LabActionOrder]), hasLength(1));
    });

    test('a medication in the same plan starts as written', () {
      final med = parseClinicalActionFromMap({
        'id': 'm1',
        'patientId': 'p1',
        'encounterId': 'e1',
        'planId': 'plan1',
        'actionCategory': ActionCategory.medication.name,
        'createdAt': '2026-09-29T08:00:00.000Z',
        'updatedAt': '2026-09-29T08:00:00.000Z',
        'medication': 'Ceftriaxone',
        'dose': '1 g',
        'route': 'IV',
        'frequency': 'OD',
      });
      final saved = heldUntil([med, obs], 'On arrival from theatre');
      expect(saved.first.isHeld, isFalse);
      expect(saved.last.isHeld, isTrue);
    });
  });

  group('an order the patient already has is asked about', () {
    ClinicalAction lab(String id, List<String> tests, {String status = 'requested', String? completedAt}) =>
        parseClinicalActionFromMap({
          'id': id,
          'patientId': 'p1',
          'encounterId': 'e1',
          'planId': 'plan1',
          'actionCategory': ActionCategory.laboratory.name,
          'createdAt': '2026-09-30T02:00:00.000Z',
          'updatedAt': completedAt ?? '2026-09-30T02:00:00.000Z',
          'status': status,
          'tests': tests,
          'completedAt': ?completedAt,
        });
    final newFbc = lab('', ['FBC', 'CRP']);

    test('pending, or done within the day', () {
      expect(duplicateOrders([newFbc], [lab('a', ['FBC'])], now: _now).single.existing.id, 'a');
      expect(
        duplicateOrders([newFbc], [lab('b', ['fbc'], status: 'completed', completedAt: '2026-09-30T06:00:00.000Z')],
            now: _now),
        hasLength(1),
        reason: 'resulted two hours ago',
      );
    });

    test('not when it was done yesterday, cancelled, or is another test', () {
      expect(
        duplicateOrders([newFbc],
            [lab('b', ['FBC'], status: 'completed', completedAt: '2026-09-28T06:00:00.000Z')], now: _now),
        isEmpty,
      );
      expect(duplicateOrders([newFbc], [lab('c', ['FBC'], status: 'cancelled')], now: _now), isEmpty);
      expect(duplicateOrders([newFbc], [lab('d', ['U&E'])], now: _now), isEmpty);
    });

    test('a standing order stopped is started again, not repeated', () {
      final obs = _order(ActionCategory.monitoring,
          {'status': 'discontinued', 'parameter': 'Neuro obs', 'frequency': 'q1h'});
      final again = repeatOf(obs, planId: 'plan1', now: _now)!;
      expect(duplicateOrders([again], [obs], now: _now), isEmpty);
      final running = _order(ActionCategory.monitoring,
          {'status': 'active', 'parameter': 'Neuro obs', 'frequency': 'q1h'});
      expect(duplicateOrders([again], [running], now: _now), hasLength(1));
    });
  });
}
