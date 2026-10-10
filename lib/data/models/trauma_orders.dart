import 'clinical_action_models.dart';
import 'clinical_action_step.dart';

/// The orders a trauma resuscitation is checked for. They are orders, not
/// survey findings (docs/trauma-assessment-design.md): placed from the ER's
/// STAT orders, given on the MAR. The trauma card says where each stands.
enum TraumaOrder {
  txa('TXA', ['tranexamic', 'txa']),
  tetanus('Tetanus', ['tetanus']),
  blood('Blood', ['blood', 'o-neg', 'o neg', 'packed red', 'prbc']);

  const TraumaOrder(this.label, this.words);

  final String label;

  /// What an order's title holds when it is this one, lower case.
  final List<String> words;

  bool matches(ClinicalAction action) {
    final title = action.title.toLowerCase();
    return words.any(title.contains);
  }
}

/// For each trauma order, where the visit's orders of it stand: given
/// (done) over under way over waiting; null when none was placed. A
/// cancelled order counts as none.
Map<TraumaOrder, ActionStanding?> traumaOrderStandings(
  Iterable<ClinicalAction> actions, {
  DateTime? now,
}) {
  int rank(ActionStanding s) => switch (s) {
    ActionStanding.done => 3,
    ActionStanding.ongoing => 2,
    ActionStanding.pending ||
    ActionStanding.held ||
    ActionStanding.scheduled => 1,
    ActionStanding.withdrawn => 0,
  };
  return {
    for (final order in TraumaOrder.values)
      order: actions
          .where(order.matches)
          .map((a) => actionStanding(a, now: now))
          .where((s) => s != ActionStanding.withdrawn)
          .fold<ActionStanding?>(
            null,
            (best, s) => best == null || rank(s) > rank(best) ? s : best,
          ),
  };
}
