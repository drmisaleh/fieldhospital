import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_step.dart';
import 'package:icrc_fieldhospital/data/models/lab_models.dart';
import 'package:icrc_fieldhospital/data/models/standing_order_schedule.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';

final _now = DateTime(2026, 9, 29, 12);

ClinicalAction _order(
  String id,
  ActionCategory category, {
  String? status,
  Duration ago = const Duration(hours: 3),
  ActionPriority? priority,
  Map<String, dynamic> fields = const {},
}) {
  final at = _now.subtract(ago).toUtc().toIso8601String();
  return parseClinicalActionFromMap({
    'id': id,
    'patientId': 'p1',
    'encounterId': 'e1',
    'planId': 'plan1',
    'actionCategory': category.name,
    'createdAt': at,
    'updatedAt': at,
    'requestedBy': 'Dr. Haddad',
    'status': ?status,
    'priority': ?priority?.name,
    ...fields,
  });
}

/// Hourly (or [frequency]) neuro obs, which nursing has acknowledged.
ClinicalAction _obs(String frequency, {String id = 'mon1', Duration ago = const Duration(hours: 3)}) =>
    _order(id, ActionCategory.monitoring, ago: ago, fields: {
      'parameter': 'Neuro obs',
      'frequency': frequency,
      'acknowledgedAt': _now.subtract(ago).toUtc().toIso8601String(),
      'acknowledgedById': 'n1',
      'acknowledgedBy': 'Nurse Amal',
    });

StandingOrderCheck _done(String actionId, Duration ago, {String by = 'Nurse Amal'}) =>
    StandingOrderCheck(
      id: '$actionId-${ago.inMinutes}',
      actionId: actionId,
      encounterId: 'e1',
      doneAt: _now.subtract(ago),
      doneByName: by,
    );

void main() {
  group('a frequency is read as a clinician writes it', () {
    const cases = {
      'q15m': Duration(minutes: 15),
      'Q15min': Duration(minutes: 15),
      'q1h': Duration(hours: 1),
      'q4h': Duration(hours: 4),
      'q 4 hrs': Duration(hours: 4),
      'every 2 hours': Duration(hours: 2),
      'every 30 minutes': Duration(minutes: 30),
      'two-hourly': Duration(hours: 2),
      '4 hourly': Duration(hours: 4),
      'hourly': Duration(hours: 1),
      'QDS': Duration(hours: 6),
      'TDS': Duration(hours: 8),
      'BD': Duration(hours: 12),
      'twice daily': Duration(hours: 12),
      'daily': Duration(days: 1),
      'once a day': Duration(days: 1),
    };
    for (final e in cases.entries) {
      test(e.key, () => expect(parseStandingFrequency(e.key), e.value));
    }

    test('and nothing is made of what names no interval', () {
      for (final text in ['', 'continuous', 'PRN', 'q4h PRN', 'until mobilising', 'food chart']) {
        expect(parseStandingFrequency(text), isNull, reason: text);
      }
    });

    test('nor of an interval no ward keeps to', () {
      expect(parseStandingFrequency('q1m'), isNull);
      expect(parseStandingFrequency('every 30 days'), isNull);
    });
  });

  group('a nursing instruction', () {
    ClinicalAction instruction(String text, {String? frequency}) =>
        _order('ni1', ActionCategory.nursingInstruction,
            status: 'acknowledged',
            fields: {'instruction': text, 'frequency': ?frequency});

    test('is repeated at its own frequency', () {
      expect(standingOrderInterval(instruction('Turn patient', frequency: 'q2h')),
          const Duration(hours: 2));
    });

    test('or at the one its wording names, written before it had its own', () {
      expect(standingOrderInterval(instruction('Pin-site care twice daily with chlorhexidine')),
          const Duration(hours: 12));
    });

    test('and is never due when it is simply kept to', () {
      expect(standingOrderInterval(instruction('Keep nil by mouth')), isNull);
    });

    test('keeps its frequency through a save', () {
      final saved = parseClinicalActionFromMap(instruction('Turn patient', frequency: 'q2h').toMap());
      expect((saved as NursingInstructionActionOrder).frequency, 'q2h');
    });
  });

  group('when it is due', () {
    test('never done, it is due from the moment it was ordered', () {
      final obs = _obs('q4h', ago: const Duration(minutes: 10));
      final s = StandingSchedule.of(actions: [obs], now: _now);
      expect(s.dueOf(obs)!.lastDoneAt, isNull);
      expect(s.stateOf(obs), DueState.due);
    });

    test('written before due times were kept, it is due from when they began', () {
      // Neuro obs ordered six days ago, carried out all week unrecorded.
      final old = _order('mon1', ActionCategory.monitoring, ago: const Duration(days: 6), fields: {
        'parameter': 'Neuro obs',
        'frequency': 'q4h',
        'acknowledgedAt': _now.subtract(const Duration(days: 6)).toUtc().toIso8601String(),
        'acknowledgedById': 'n1',
        'dueFrom': _now.subtract(const Duration(minutes: 10)).toUtc().toIso8601String(),
      });
      final s = StandingSchedule.of(actions: [old], now: _now);
      expect(s.stateOf(old), DueState.upcoming, reason: 'not "overdue by 6d" on day one');
      expect(s.dueOf(old)!.dueAt, _now.add(const Duration(hours: 3, minutes: 50)),
          reason: 'one interval after due times began');
    });

    test('overdue once past its grace: a quarter of the interval, 5 to 30 minutes', () {
      expect(StandingOrderDue(interval: const Duration(minutes: 15), dueAt: _now).grace,
          const Duration(minutes: 5));
      expect(StandingOrderDue(interval: const Duration(hours: 1), dueAt: _now).grace,
          const Duration(minutes: 15));
      expect(StandingOrderDue(interval: const Duration(hours: 4), dueAt: _now).grace,
          const Duration(minutes: 30));

      final hourly = StandingOrderDue(interval: const Duration(hours: 1), dueAt: _now);
      expect(hourly.stateAt(_now.subtract(const Duration(minutes: 1))), DueState.upcoming);
      expect(hourly.stateAt(_now), DueState.due);
      expect(hourly.stateAt(_now.add(const Duration(minutes: 14))), DueState.due);
      expect(hourly.stateAt(_now.add(const Duration(minutes: 15))), DueState.overdue);
    });

    test('from the latest time it was done', () {
      final obs = _obs('q1h');
      final s = StandingSchedule.of(
        actions: [obs],
        checks: [
          _done('mon1', const Duration(minutes: 20), by: 'Nurse Amal'),
          _done('mon1', const Duration(hours: 2), by: 'Nurse Omar'),
        ],
        now: _now,
      );
      final due = s.dueOf(obs)!;
      expect(due.lastDoneBy, 'Nurse Amal');
      expect(due.dueAt, _now.add(const Duration(minutes: 40)));
      expect(s.stateOf(obs), DueState.upcoming);
    });

    test('a vital-signs order is done by taking the vitals; other monitoring is not', () {
      final vitals = _order('mon2', ActionCategory.monitoring,
          fields: {'parameter': 'Vital signs (HR, BP, RR)', 'frequency': 'q4h'});
      final neuro = _obs('q4h');
      final s = StandingSchedule.of(
        actions: [vitals, neuro],
        lastVitalsAt: _now.subtract(const Duration(hours: 1)),
        now: _now,
      );
      expect(s.dueOf(vitals)!.lastDoneBy, 'vitals');
      expect(s.stateOf(vitals), DueState.upcoming);
      expect(s.dueOf(neuro)!.lastDoneAt, isNull);
      expect(s.isOverdue(neuro), isTrue);
    });

    test('nothing is due on an order no longer in force, or not repeated', () {
      final stopped = _order('mon3', ActionCategory.monitoring,
          status: 'discontinued', fields: {'parameter': 'Neuro obs', 'frequency': 'q1h'});
      final continuous = _obs('continuous', id: 'mon4');
      final s = StandingSchedule.of(actions: [stopped, continuous], now: _now);
      expect(s.dueOf(stopped), isNull);
      expect(s.dueOf(continuous), isNull);
    });
  });

  group('on the worklist', () {
    final overdue = _obs('q1h');
    final recent = _obs('q1h', id: 'mon2');
    final schedule = StandingSchedule.of(
      actions: [overdue, recent],
      checks: [_done('mon2', const Duration(minutes: 5))],
      now: _now,
    );

    test('a due standing order is pending until it is done, then ongoing again', () {
      expect(ActionFilter.pending.admits(overdue, schedule: schedule), isTrue);
      expect(ActionFilter.ongoing.admits(overdue, schedule: schedule), isFalse);
      expect(ActionFilter.ongoing.admits(recent, schedule: schedule), isTrue);
      // Without a schedule it stands as it always did.
      expect(ActionFilter.ongoing.admits(overdue), isTrue);
      expect(categoryCounts([overdue, recent], ActionFilter.pending, schedule: schedule),
          {ActionCategory.monitoring: 1});
    });

    test('overdue comes before an urgent order, after an unread critical result', () {
      final urgent = _order('proc1', ActionCategory.procedure,
          priority: ActionPriority.emergency, ago: const Duration(minutes: 5),
          fields: {'procedureName': 'Chest drain'});
      final critical = _order('lab1', ActionCategory.laboratory, status: 'completed', fields: {
        'tests': ['U&E'],
        'completedAt': _now.toUtc().toIso8601String(),
      });
      final potassium = LabResult(
        id: 'k1',
        actionId: 'lab1',
        patientId: 'p1',
        encounterId: 'e1',
        componentCode: 'k',
        componentName: 'Potassium',
        textValue: '6.8',
        flag: LabResultFlag.criticalHigh,
        reportedAt: _now,
        createdAt: _now,
      );
      final sorted = [urgent, overdue, critical]
        ..sort(worklistOrder([potassium], schedule: schedule));
      expect(sorted.map((a) => a.id), ['lab1', 'mon1', 'proc1']);
    });

    test('the nurse records it done; the doctor discontinues it', () {
      bool nurse(String p) => p == AppPermissions.nursingCarePlans;
      bool doctor(String p) => p == AppPermissions.createClinicalPlan;
      ActionStep? offered(bool Function(String) can) => actionSteps(overdue)
          .where((s) => mayTakeActionStep(s, ActionCategory.monitoring, can))
          .firstOrNull;
      expect(offered(nurse), same(ActionStep.recordCheck));
      expect(offered(doctor), same(ActionStep.discontinue));
    });
  });

  test('an interval is said as the ward says it', () {
    expect(describeInterval(const Duration(minutes: 15)), '15 min');
    expect(describeInterval(const Duration(hours: 1)), 'hour');
    expect(describeInterval(const Duration(hours: 4)), '4 h');
    expect(describeInterval(const Duration(days: 1)), 'day');
    expect(describeInterval(const Duration(days: 2)), '2 days');
  });

  test('the mock records it as record_standing_order_check does', () async {
    final db = MockDatabaseService()
      ..addClinicalActionForTest(_obs('q1h'))
      ..addClinicalActionForTest(_order('mon9', ActionCategory.monitoring,
          status: 'discontinued', fields: {'parameter': 'Neuro obs', 'frequency': 'q1h'}))
      ..addClinicalActionForTest(_order('proc1', ActionCategory.procedure,
          fields: {'procedureName': 'Chest drain'}));

    await db.recordStandingOrderCheck('mon1', note: '  GCS 15  ');
    final checks = await db.getStandingOrderChecksForEncounterStream('e1').first;
    expect(checks.single.actionId, 'mon1');
    expect(checks.single.note, 'GCS 15');

    await expectLater(db.recordStandingOrderCheck('mon9'),
        throwsA(isA<StateError>().having((e) => e.message, 'message', 'This order is no longer in force.')));
    await expectLater(db.recordStandingOrderCheck('proc1'), throwsA(isA<StateError>()));
  });
}
