import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_step.dart';
import 'package:icrc_fieldhospital/data/models/follow_up_due.dart';
import 'package:icrc_fieldhospital/data/models/standing_order_schedule.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';

/// A follow-up outlives its visit (20261109100000): due on its last day,
/// overdue once its date has passed, open until it is marked done or
/// cancelled with a reason.
final _now = DateTime(2026, 10, 2, 12);

FollowUpActionOrder _followUp(
  String id, {
  Duration? dueIn,
  String status = 'ordered',
  Duration ago = const Duration(hours: 3),
}) {
  final at = _now.subtract(ago).toUtc().toIso8601String();
  return parseClinicalActionFromMap({
    'id': id,
    'patientId': 'p1',
    'encounterId': 'e1',
    'planId': 'plan1',
    'actionCategory': ActionCategory.followUp.name,
    'createdAt': at,
    'updatedAt': at,
    'requestedBy': 'Dr. Haddad',
    'status': status,
    'followUpTitle': 'Repeat CT ($id)',
    if (dueIn != null) 'targetDate': _now.add(dueIn).toUtc().toIso8601String(),
  }) as FollowUpActionOrder;
}

void main() {
  group('a follow-up runs against its date', () {
    DueState? state(FollowUpActionOrder f) => FollowUpDue.of(f)?.stateAt(_now);

    test('upcoming until its last day, due on it, overdue once it passes', () {
      expect(state(_followUp('a', dueIn: const Duration(hours: 48))), DueState.upcoming);
      expect(state(_followUp('b', dueIn: const Duration(hours: 24))), DueState.upcoming,
          reason: 'exactly a day out is not yet due');
      expect(state(_followUp('c', dueIn: const Duration(hours: 23))), DueState.due);
      expect(state(_followUp('d', dueIn: Duration.zero)), DueState.due,
          reason: 'its date, to the minute, is still due');
      expect(state(_followUp('e', dueIn: const Duration(minutes: -1))), DueState.overdue);
    });

    test('with no date, or closed, it has no due state', () {
      expect(FollowUpDue.of(_followUp('a')), isNull);
      expect(FollowUpDue.of(_followUp('b', dueIn: const Duration(hours: -5), status: 'completed')),
          isNull);
      expect(FollowUpDue.of(_followUp('c', dueIn: const Duration(hours: -5), status: 'cancelled')),
          isNull);
    });

    test('the schedule reads it as late, and the worklist puts it first', () {
      final late = _followUp('late', dueIn: const Duration(hours: -2));
      final soon = _followUp('soon', dueIn: const Duration(hours: 30), ago: const Duration(minutes: 5));
      final schedule = StandingSchedule.of(actions: [late, soon], now: _now);
      expect(schedule.isOverdue(late), isTrue);
      expect(schedule.isOverdue(soon), isFalse);
      final sorted = [soon, late]..sort(worklistOrder(const [], schedule: schedule));
      expect(sorted.map((a) => a.id), ['late', 'soon']);
    });

    test('open follow-ups are read by date, the undated last', () {
      final list = [
        _followUp('undated'),
        _followUp('week', dueIn: const Duration(days: 7)),
        _followUp('overdue', dueIn: const Duration(days: -1)),
        _followUp('tomorrow', dueIn: const Duration(days: 1)),
      ]..sort(compareFollowUps);
      expect(list.map((f) => f.id), ['overdue', 'tomorrow', 'week', 'undated']);
    });
  });

  group('it is closed as done, or cancelled with a reason', () {
    test('a nurse marks it done; only whoever places orders cancels it', () {
      bool nurse(String p) => p == AppPermissions.nursingCarePlans;
      bool doctor(String p) => p == AppPermissions.createClinicalPlan;
      final steps = actionSteps(_followUp('a', dueIn: const Duration(days: 1)));
      expect(steps, [ActionStep.completeFollowUp, ActionStep.cancelFollowUp]);
      List<ActionStep> offered(bool Function(String) can) =>
          steps.where((s) => mayTakeActionStep(s, ActionCategory.followUp, can)).toList();
      expect(offered(nurse), [ActionStep.completeFollowUp]);
      expect(offered(doctor), [ActionStep.completeFollowUp, ActionStep.cancelFollowUp]);
    });

    test('cancelled reads as withdrawn, not done', () {
      expect(actionStanding(_followUp('a', status: 'cancelled')), ActionStanding.withdrawn);
      expect(actionSteps(_followUp('a', status: 'cancelled')), isEmpty);
      expect(actionSteps(_followUp('b', status: 'completed')), isEmpty);
    });

    test('the mock refuses as complete_follow_up and cancel_follow_up do', () async {
      final db = MockDatabaseService()
        ..addClinicalActionForTest(_followUp('f1', dueIn: const Duration(days: 1)))
        ..addClinicalActionForTest(_followUp('f2', dueIn: const Duration(days: 1)))
        ..addClinicalActionForTest(parseClinicalActionFromMap({
          'id': 'proc1',
          'patientId': 'p1',
          'encounterId': 'e1',
          'planId': 'plan1',
          'actionCategory': ActionCategory.procedure.name,
          'createdAt': _now.toUtc().toIso8601String(),
          'updatedAt': _now.toUtc().toIso8601String(),
          'procedureName': 'Chest drain',
        }));

      await expectLater(db.cancelFollowUp('f1', '   '), throwsA(isA<StateError>()));
      await expectLater(db.completeFollowUp('proc1'), throwsA(isA<StateError>()));

      await db.completeFollowUp('f1', note: ' CT repeated, no change ');
      await db.cancelFollowUp('f2', 'Seen at the referral hospital');
      final actions = await db.getActionsForEncounterStream('e1').first;
      expect(actions.firstWhere((a) => a.id == 'f1').status, 'completed');
      expect(actions.firstWhere((a) => a.id == 'f2').status, 'cancelled');
      expect((await db.getActionEvents('f2')).single.note, 'Seen at the referral hospital');

      await expectLater(db.completeFollowUp('f1'),
          throwsA(isA<StateError>().having((e) => e.message, 'message', 'This follow-up is already closed.')));
    });
  });
}
