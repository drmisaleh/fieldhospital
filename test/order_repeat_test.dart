import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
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
}
