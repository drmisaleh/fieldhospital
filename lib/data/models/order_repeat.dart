import '../../app/utils/app_datetime_utils.dart';
import 'clinical_action_models.dart';

// Repeating, modifying and holding an order.
//
// A repeat is a new order for the same thing - another FBC, the dressing
// again - so it carries over what was asked for and nothing of what came of
// it: no result, no specimen times, no sign-off, no findings. What each
// category asks for is listed rather than what it gathers struck out, so a
// field added to an order's outcome is never copied onto a new one.

/// What each category asks for, by its map's keys.
const _orderedFields = <ActionCategory, Set<String>>{
  ActionCategory.laboratory: {'tests', 'specimenSource', 'clinicalNotes'},
  ActionCategory.radiology: {'modality', 'bodySite', 'clinicalIndication', 'contrast', 'tests'},
  ActionCategory.procedure: {'procedureName', 'indication'},
  ActionCategory.bedsideIntervention: {'interventionName', 'instructions'},
  ActionCategory.consultation: {'specialty', 'reason', 'urgency'},
  ActionCategory.monitoring: {'parameter', 'frequency', 'instructions'},
  // A care order's kind and what it says, so a repeated diet is a diet.
  ActionCategory.nursingInstruction: {'instruction', 'notes', 'frequency', 'kind', 'spec', 'careScope'},
  ActionCategory.followUp: {'followUpTitle', 'reminderNotes'},
};

/// Whether [action] can be ordered again from its own row. A surgery is
/// booked through theatre, a medication through its chart, a disposition
/// through the Disposition tab.
bool isRepeatable(ClinicalAction action) =>
    action is! MedicationActionOrder && _orderedFields.containsKey(action.actionCategory);

/// A new order for what [action] asked for, into [planId], ordered now by
/// [requestedById]: written as a new order is, waiting to be done - or, when
/// [action] is still held, held until the same thing, so a repeat of a
/// post-op order does not start before theatre. Null when [action] is not
/// repeatable.
ClinicalAction? repeatOf(
  ClinicalAction action, {
  required String planId,
  required DateTime now,
  String? requestedById,
  String? requestedBy,
}) {
  final fields = _orderedFields[action.actionCategory];
  if (fields == null || action is MedicationActionOrder) return null;
  final source = action.toMap();
  final at = AppDateTimeUtils.toUtcIsoRequired(now);
  final copy = parseClinicalActionFromMap({
    'id': '',
    'patientId': action.patientId,
    'encounterId': action.encounterId,
    'planId': planId,
    'diagnosisId': action.diagnosisId,
    'priority': action.priority.name,
    'actionCategory': action.actionCategory.name,
    'requestedById': requestedById,
    'requestedBy': requestedBy,
    'createdAt': at,
    'updatedAt': at,
    for (final key in fields)
      if (source[key] != null) key: source[key],
  });
  return action.isHeld ? heldUntil([copy], action.holdUntil ?? _untilReleased).single : copy;
}

/// What a hold waits for when the held order did not say.
const _untilReleased = 'Until released';

/// The order that replaces standing order [action] with [changes] - its
/// fields by key ("frequency": "q4h") - ordered now by [requestedById]. A
/// held order's replacement is held until the same thing (replace_order
/// holds it too): it used to come into force at once, and a care order's
/// replacement then stopped the one in force.
ClinicalAction modifiedStandingOrder(
  ClinicalAction action,
  Map<String, String?> changes, {
  required DateTime now,
  String? requestedById,
  String? requestedBy,
}) {
  final repeated = repeatOf(
    action,
    planId: action.planId,
    now: now,
    requestedById: requestedById,
    requestedBy: requestedBy,
  )!;
  return parseClinicalActionFromMap({
    ...repeated.toMap(),
    // toMap leaves the hold out (carriedDetails): it is put back here.
    if (repeated.isHeld) ...repeated.carriedDetails,
    for (final e in changes.entries) e.key: (e.value?.trim().isEmpty ?? true) ? null : e.value!.trim(),
  });
}

/// [actions] written to start later: each order held until [until] - "On
/// arrival from theatre" - keeping the status it starts in for when it is
/// released (release_orders). A medication starts as written: its doses are
/// scheduled by the medication chart, not held here.
List<ClinicalAction> heldUntil(List<ClinicalAction> actions, String until) => [
      for (final a in actions)
        if (a is MedicationActionOrder || a.actionCategory == ActionCategory.medication)
          a
        else
          parseClinicalActionFromMap({
            ...a.toMap(),
            'status': 'held',
            'releaseStatus': a.status,
            'holdUntil': until.trim(),
          }),
    ];
