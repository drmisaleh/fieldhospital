import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/order_signals.dart';
import 'package:icrc_fieldhospital/data/models/standing_order_schedule.dart';

final _now = DateTime(2026, 9, 29, 12);

const _seen = {
  'acknowledgedAt': '2026-09-29T06:00:00.000Z',
  'acknowledgedById': 'n1',
  'acknowledgedBy': 'Nurse Amal',
};

ClinicalAction _order(
  String id,
  String encounterId,
  ActionCategory category, {
  String? status,
  Map<String, dynamic> fields = const {},
}) {
  final at = _now.subtract(const Duration(hours: 3)).toUtc().toIso8601String();
  return parseClinicalActionFromMap({
    'id': id,
    'patientId': 'p-$encounterId',
    'encounterId': encounterId,
    'planId': 'plan1',
    'actionCategory': category.name,
    'createdAt': at,
    'updatedAt': at,
    'status': ?status,
    ...fields,
  });
}

void main() {
  test('each patient counts new results, new orders and overdue obs', () {
    final signals = orderSignalsByEncounter(
      actions: [
        // e1: a result nobody has read, an order nursing has not seen, and
        // hourly obs never done.
        _order('lab1', 'e1', ActionCategory.laboratory, status: 'completed', fields: {
          'tests': ['FBC'],
          'completedAt': '2026-09-29T10:00:00.000Z',
          ..._seen,
        }),
        _order('proc1', 'e1', ActionCategory.procedure, fields: {'procedureName': 'Chest drain'}),
        _order('mon1', 'e1', ActionCategory.monitoring,
            fields: {'parameter': 'Neuro obs', 'frequency': 'q1h', ..._seen}),
        // e2: its obs done ten minutes ago, everything seen.
        _order('mon2', 'e2', ActionCategory.monitoring,
            fields: {'parameter': 'Neuro obs', 'frequency': 'q1h', ..._seen}),
      ],
      checks: [
        StandingOrderCheck(
          id: 'c1',
          actionId: 'mon2',
          encounterId: 'e2',
          doneAt: _now.subtract(const Duration(minutes: 10)),
        ),
      ],
      now: _now,
    );

    final e1 = signals['e1']!;
    expect(e1.newResults, 1);
    expect(e1.unacknowledged, 1);
    expect(e1.overdue, 1);
    expect(signals.containsKey('e2'), isFalse, reason: 'nothing waits on e2');
  });

  test('a vital-signs order is carried out by that patient\'s vitals', () {
    final vitalsOrder = _order('mon1', 'e1', ActionCategory.monitoring,
        fields: {'parameter': 'Vital signs', 'frequency': 'q4h', ..._seen});
    expect(orderSignalsByEncounter(actions: [vitalsOrder], now: _now)['e1']!.overdue, 1);
    expect(
      orderSignalsByEncounter(
        actions: [vitalsOrder],
        lastVitalsAt: {'e1': _now.subtract(const Duration(hours: 1))},
        now: _now,
      ),
      isEmpty,
    );
  });
}
