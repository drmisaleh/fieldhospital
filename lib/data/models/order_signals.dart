import 'clinical_action_models.dart';
import 'clinical_action_step.dart';
import 'lab_draw_schedule.dart';
import 'standing_order_schedule.dart';

/// What waits on one patient's orders, for the ward list: results nobody has
/// signed off, orders nursing has not seen, and standing orders and
/// follow-ups overdue. The
/// same rules the chart's Orders tab applies, counted without opening it.
class EncounterOrderSignals {
  final int newResults;
  final int unacknowledged;
  final int overdue;

  /// Timed lab draws due now or overdue: the round's bloods still to take.
  final int drawsDue;

  const EncounterOrderSignals({
    this.newResults = 0,
    this.unacknowledged = 0,
    this.overdue = 0,
    this.drawsDue = 0,
  });

  static const none = EncounterOrderSignals();

  bool get isEmpty => newResults == 0 && unacknowledged == 0 && overdue == 0 && drawsDue == 0;
}

/// [actions] counted by encounter. [lastVitalsAt] gives, per encounter, when
/// vitals were last taken - which carries out a vital-signs order.
Map<String, EncounterOrderSignals> orderSignalsByEncounter({
  required Iterable<ClinicalAction> actions,
  Iterable<StandingOrderCheck> checks = const [],
  Map<String, DateTime> lastVitalsAt = const {},
  required DateTime now,
}) {
  final actionsByEncounter = <String, List<ClinicalAction>>{};
  for (final a in actions) {
    (actionsByEncounter[a.encounterId] ??= []).add(a);
  }
  final checksByEncounter = <String, List<StandingOrderCheck>>{};
  for (final c in checks) {
    (checksByEncounter[c.encounterId] ??= []).add(c);
  }

  final signals = <String, EncounterOrderSignals>{};
  actionsByEncounter.forEach((encounterId, orders) {
    final schedule = StandingSchedule.of(
      actions: orders,
      checks: checksByEncounter[encounterId] ?? const [],
      lastVitalsAt: lastVitalsAt[encounterId],
      now: now,
    );
    final counted = EncounterOrderSignals(
      newResults: orders.where(awaitsResultReview).length,
      unacknowledged: orders.where((a) => awaitsAcknowledgement(a, now: now)).length,
      overdue: orders.where((a) => schedule.isOverdue(a) && LabDrawDue.of(a) == null).length,
      drawsDue: orders.where((a) => LabDrawDue.of(a) != null && schedule.isDue(a)).length,
    );
    if (!counted.isEmpty) signals[encounterId] = counted;
  });
  return signals;
}
