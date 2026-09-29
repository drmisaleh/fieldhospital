import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_step.dart';
import 'package:icrc_fieldhospital/data/models/order_history.dart';
import 'package:icrc_fieldhospital/data/models/standing_order_schedule.dart';

ClinicalAction _lab(Map<String, dynamic> extra) => parseClinicalActionFromMap({
      'id': 'lab1',
      'patientId': 'p1',
      'encounterId': 'e1',
      'planId': 'plan1',
      'actionCategory': ActionCategory.laboratory.name,
      'createdAt': '2026-09-29T08:00:00.000Z',
      'updatedAt': '2026-09-29T08:00:00.000Z',
      'requestedById': 'u1',
      'tests': ['U&E'],
      ...extra,
    });

ActionEvent _event(String kind, String at, {String? to, String? by, String? note}) => ActionEvent(
      id: '$kind-$at',
      actionId: 'lab1',
      at: DateTime.parse(at),
      kind: kind,
      toStatus: to,
      byName: by,
      note: note,
    );

List<String> _titles(List<OrderHistoryEntry> entries) => [for (final e in entries) e.title];

void main() {
  test('an order from before events were kept is told from its own times', () {
    final lab = _lab({
      'status': 'completed',
      'collectedAt': '2026-09-29T08:30:00.000Z',
      'receivedAt': '2026-09-29T09:00:00.000Z',
      'completedAt': '2026-09-29T10:00:00.000Z',
      'resultReviewedAt': '2026-09-29T11:00:00.000Z',
      'resultReviewedById': 'u1',
      'resultReviewedBy': 'Dr Haddad',
      'resultReviewedFor': '2026-09-29T10:00:00.000Z',
      'resultReviewCriticalResponse': 'Calcium gluconate given',
    });
    final history = orderHistory(lab);
    expect(_titles(history), [
      'Ordered',
      'Specimen drawn',
      'Specimen received by the laboratory',
      'Result entered',
      'Result reviewed',
    ]);
    expect(history.first.by, 'u1', reason: 'the id, which the sheet names');
    expect(history.last.note, 'Acted on: Calcium gluconate given');
  });

  test('once events are kept, they tell it - with who changed its status', () {
    final lab = _lab({
      'status': 'collected',
      'collectedAt': '2026-09-29T08:30:00.000Z',
    });
    final history = orderHistory(lab, events: [
      _event('ordered', '2026-09-29T08:00:01.000Z', by: 'Dr Haddad'),
      _event('status', '2026-09-29T08:30:00.000Z', to: 'collected', by: 'Nurse Amal'),
    ]);
    // Not twice: the order's own times give way to the events.
    expect(_titles(history), ['Ordered', 'Specimen drawn']);
    expect(history.last.by, 'Nurse Amal');
  });

  test('what happened before the first event is kept beside the events after it', () {
    final lab = _lab({
      'status': 'received',
      'collectedAt': '2026-09-29T08:30:00.000Z',
    });
    final history = orderHistory(lab, events: [
      _event('status', '2026-09-29T09:00:00.000Z', to: 'received', by: 'Lab Tech'),
    ]);
    expect(_titles(history), ['Ordered', 'Specimen drawn', 'Specimen received by the laboratory']);
  });

  test('a stop carries its reason, and each round of a standing order is there', () {
    final obs = parseClinicalActionFromMap({
      'id': 'mon1',
      'patientId': 'p1',
      'encounterId': 'e1',
      'planId': 'plan1',
      'actionCategory': ActionCategory.monitoring.name,
      'createdAt': '2026-09-29T08:00:00.000Z',
      'updatedAt': '2026-09-29T08:00:00.000Z',
      'status': 'discontinued',
      'parameter': 'Neuro obs',
      'frequency': 'q1h',
    });
    final history = orderHistory(
      obs,
      events: [
        ActionEvent(
          id: 'e',
          actionId: 'mon1',
          at: DateTime.parse('2026-09-29T12:00:00.000Z'),
          kind: 'status',
          toStatus: 'discontinued',
          byName: 'Dr Haddad',
          note: 'GCS 15 for 24 h',
        ),
      ],
      checks: [
        StandingOrderCheck(
          id: 'c',
          actionId: 'mon1',
          encounterId: 'e1',
          doneAt: DateTime.parse('2026-09-29T09:00:00.000Z'),
          doneByName: 'Nurse Amal',
          note: 'GCS 15',
        ),
      ],
    );
    expect(_titles(history), ['Ordered', 'Carried out', 'Discontinued']);
    expect(history.last.note, 'Reason: GCS 15 for 24 h');
    expect(history.last.closing, isTrue);
  });

  test('a verbal order asks for its cosign, finished or not, and its history says whose it was', () {
    final done = _lab({
      'status': 'completed',
      'completedAt': '2026-09-29T10:00:00.000Z',
      'resultReviewedAt': '2026-09-29T11:00:00.000Z',
      'resultReviewedById': 'u1',
      'resultReviewedFor': '2026-09-29T10:00:00.000Z',
      'orderMode': 'telephone',
      'enteredBy': 'Nurse Amal',
    });
    expect(awaitsCosign(done), isTrue);
    expect(actionSteps(done), [ActionStep.cosign]);

    final history = orderHistory(done, events: [
      _event('ordered', '2026-09-29T08:00:01.000Z',
          by: 'Nurse Amal', note: 'Telephone order from Dr Haddad, read back'),
      ActionEvent(
        id: 'c',
        actionId: 'lab1',
        at: DateTime.parse('2026-09-29T12:00:00.000Z'),
        kind: 'cosigned',
        byName: 'Dr Haddad',
      ),
    ]);
    expect(history.first.note, 'Telephone order from Dr Haddad, read back');
    expect(history.last.title, 'Cosigned');
  });
}
