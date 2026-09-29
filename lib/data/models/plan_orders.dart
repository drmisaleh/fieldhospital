import 'package:collection/collection.dart';

import 'clinical_action_models.dart';
import 'clinical_plan_model.dart';

/// The orders a plan's card lists, built from what the encounter chart
/// already streams rather than from three live queries of the plan's own.
///
/// [encounterActions] is the encounter's orders and medication orders, as
/// getActionsForEncounterStream gives them. [logs] is what was done to
/// medications under this plan. A medication something was done to under
/// the plan shows by those entries - so a plan keeps a record of its own
/// decisions after a later plan takes the order over - and one nothing was
/// done to shows by the order itself.
///
/// The same list getActionsForPlanStream gives, except that every entry now
/// carries its order. That query had none to hand it, so a medication
/// started under a plan read as active there whatever became of it, with no
/// dose or route.
List<ClinicalAction> planOrders({
  required String planId,
  required List<ClinicalAction> encounterActions,
  required List<MedicationOrderActionLog> logs,
  List<ClinicalPlan> plans = const [],
}) {
  final medicationOrders = {
    for (final order in encounterActions
        .whereType<MedicationActionOrder>()
        .map((a) => a.underlyingOrder)
        .nonNulls)
      order.id: order,
  };
  final logged = {for (final log in logs) log.medicationOrderId};

  return [
    for (final a in encounterActions)
      if (a.planId == planId &&
          !(a is MedicationActionOrder &&
              a.underlyingOrder != null &&
              logged.contains(a.id)))
        a,
    for (final log in logs)
      MedicationActionOrder.fromOrderActionLog(
        log,
        originOrder: medicationOrders[log.medicationOrderId],
        originPlanTitle: plans
            .firstWhereOrNull(
              (p) => p.id == medicationOrders[log.medicationOrderId]?.planId,
            )
            ?.title,
      ),
  ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
}
