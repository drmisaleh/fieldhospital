import 'package:flutter/painting.dart';

import 'app_permissions.dart';
import 'clinical_action_models.dart';
import 'clinical_plan_model.dart';
import 'lab_draw_schedule.dart';
import 'lab_models.dart';
import 'lab_worklist.dart';
import 'standing_order_schedule.dart';

// The one step the action centre offers on an order, and who may take it.
//
// The plan card used to carry its own switch of next statuses, which drifted
// from the rest of the app: it wrote lab states the laboratory does not have
// ("processing"), marked a lab done with no result, and offered steps that
// landed on a status it would offer again ("Schedule OR" -> scheduled ->
// "Schedule OR"). Orders whose lifecycle belongs to another screen are now
// handed to that screen, and every plain status step ends at a status the
// order counts as done.

/// How a step is carried out.
enum ActionStepKind {
  /// A plain status change on the order.
  status,

  /// Moves a lab specimen on through advance_lab_specimen, which stamps who
  /// and when, and refuses anything out of order.
  specimen,

  /// Carried out through the discharge dialog, which runs the bedside
  /// checklist and records the discharge with it.
  discharge,

  /// Scheduling and everything after it happens in the surgical dossier.
  dossier,

  /// A clinician signs off a result through review_result.
  review,

  /// A nurse records that a standing order was carried out, through
  /// record_standing_order_check. It stays in force.
  check,

  /// A nurse acknowledges the order through acknowledge_orders, which also
  /// puts a nursing instruction in force.
  acknowledge,

  /// Whoever may place orders stops it with a reason, through
  /// discontinue_order, which keeps the reason on its history.
  discontinue,

  /// A held order is started through release_orders.
  release,

  /// A doctor confirms a verbal or telephone order, through cosign_order.
  cosign,

  /// A follow-up was done, through complete_follow_up, with an optional
  /// note of how.
  completeFollowUp,

  /// A follow-up is no longer wanted, through cancel_follow_up, which keeps
  /// the reason on its history. Cancelled reads as withdrawn, not done.
  cancelFollowUp,

  /// A repeating lab series is stopped, through stop_lab_series: its draws
  /// not yet taken are cancelled, those drawn go on to their results.
  stopSeries,

  /// A lab, an imaging study, a procedure or a consult not yet done is
  /// withdrawn with a reason, through discontinue_order, which keeps the
  /// reason on its history and in its details (discontinueReason). It reads
  /// as withdrawn, not done, so a plan holding it can be closed.
  cancelOrder,
}

class ActionStep {
  final ActionStepKind kind;
  final String label;

  /// For [ActionStepKind.status]: the status the step writes.
  final String? toStatus;

  /// For [ActionStepKind.specimen]: where the specimen moves to.
  final LabSpecimenStage? toStage;

  const ActionStep._(this.kind, this.label, {this.toStatus, this.toStage});

  const ActionStep.status(String label, String toStatus)
      : this._(ActionStepKind.status, label, toStatus: toStatus);

  /// The lab portal's words for the same steps, so a nurse sees one name for
  /// one thing wherever they press it.
  ActionStep.specimen(LabSpecimenStage to, {bool redraw = false})
      : this._(
          ActionStepKind.specimen,
          switch (to) {
            LabSpecimenStage.collected => redraw ? 'Mark redrawn' : 'Mark drawn',
            LabSpecimenStage.sent => 'Mark sent',
            LabSpecimenStage.received => 'Mark received',
            _ => 'Advance',
          },
          toStage: to,
        );

  static const discharge = ActionStep._(ActionStepKind.discharge, 'Execute');
  static const dossier = ActionStep._(ActionStepKind.dossier, 'Open dossier');
  static const review = ActionStep._(ActionStepKind.review, 'Mark reviewed');

  /// A nurse takes on a standing order: seen, and now carried out.
  static const acknowledge = ActionStep._(ActionStepKind.acknowledge, 'Acknowledge');

  /// Whoever may place orders stops a standing order, and says why.
  static const discontinue =
      ActionStep._(ActionStepKind.discontinue, 'Discontinue', toStatus: 'discontinued');

  /// A nurse records a scheduled standing order as carried out now.
  static const recordCheck = ActionStep._(ActionStepKind.check, 'Record done');

  /// A held order is started: the patient is back from theatre.
  static const release = ActionStep._(ActionStepKind.release, 'Release');

  /// A doctor confirms the verbal or telephone order nursing entered.
  static const cosign = ActionStep._(ActionStepKind.cosign, 'Cosign');

  /// A follow-up was done: the CT was repeated, the wound was seen.
  static const completeFollowUp =
      ActionStep._(ActionStepKind.completeFollowUp, 'Mark done', toStatus: 'completed');

  /// A follow-up is withdrawn, with a reason.
  static const cancelFollowUp =
      ActionStep._(ActionStepKind.cancelFollowUp, 'Cancel', toStatus: 'cancelled');

  /// The rest of a repeating lab series is cancelled, with a reason.
  static const stopSeries = ActionStep._(ActionStepKind.stopSeries, 'Stop series');

  /// An order not yet done is withdrawn, with a reason (discontinue_order).
  static const cancelOrder =
      ActionStep._(ActionStepKind.cancelOrder, 'Cancel', toStatus: 'discontinued');

  /// Whether taking the step closes the order - it leaves the pending list
  /// for Completed - so it is asked before it is taken, never one tap:
  /// Complete, Perform, Mark completed, Mark seen, Dispatch, Handover
  /// complete. Schedule leaves the order open.
  bool get closesOrder =>
      kind == ActionStepKind.status && toStatus != null && toStatus != 'scheduled';
}

/// Orders of these kinds are withdrawn with a reason while not yet done
/// ([cancelStepFor]). They had no way to be cancelled, so a plan holding one
/// could never be closed.
const cancellableCategories = {
  ActionCategory.laboratory,
  ActionCategory.radiology,
  ActionCategory.procedure,
  ActionCategory.consultation,
};

/// The Cancel step on [action], or null when it has none: it is not of
/// [cancellableCategories], or it is done, withdrawn, or has a result.
ActionStep? cancelStepFor(ClinicalAction action) {
  if (!cancellableCategories.contains(action.actionCategory)) return null;
  if (action.isCompleted || hasResult(action)) return null;
  if (_withdrawnStatuses.contains(action.status.toLowerCase())) return null;
  return ActionStep.cancelOrder;
}

/// Closed without being done. Nothing follows either.
const _withdrawnStatuses = {'cancelled', 'discontinued'};

/// Orders that stay in force until they are stopped: a nursing instruction
/// ("Keep nil by mouth", "Turn two-hourly") and a monitoring order ("Neuro
/// obs hourly"). They are carried out shift after shift, never finished, so
/// the next nurse must find them under way - not among the completed, where
/// "Mark done" used to put them. Whoever may place orders discontinues them;
/// actions_guard_standing_order (20261008100000) refuses anyone else.
const standingOrderCategories = {
  ActionCategory.nursingInstruction,
  ActionCategory.monitoring,
};

bool isStandingOrder(ClinicalAction action) =>
    standingOrderCategories.contains(action.actionCategory);

/// Statuses, lower-cased, of a standing order a nurse has taken on. A
/// monitoring order is written active.
const _inForceStatuses = {'acknowledged', 'active'};

bool _inForce(ClinicalAction action) =>
    isStandingOrder(action) &&
    _inForceStatuses.contains(action.status.toLowerCase());

/// The next step on [action], or null when the action centre has none to
/// offer: it is done, withdrawn, a medication (whose changes have their own
/// trail), or waiting on someone else's screen. The first of [actionSteps].
ActionStep? nextActionStep(ClinicalAction action) =>
    actionSteps(action).firstOrNull;

/// The steps on [action], the one to offer first leading. Only a standing
/// order has more than one: a nurse acknowledges it and, when it is repeated
/// on a schedule, records each time it is done; whoever may place orders may
/// discontinue it at any time - each is offered the one they may take
/// ([mayTakeActionStep]).
///
/// A verbal order not yet cosigned offers Cosign before anything else, to
/// whoever may place orders - done or not, it is still to be attested -
/// while the ward carries on with the steps after it.
List<ActionStep> actionSteps(ClinicalAction action) {
  final rest = _stepsOf(action);
  return awaitsCosign(action) ? [ActionStep.cosign, ...rest] : rest;
}

/// Whether [action] is a verbal or telephone order no doctor has cosigned.
bool awaitsCosign(ClinicalAction action) =>
    action.verbal != null && !action.verbal!.isCosigned;

List<ActionStep> _stepsOf(ClinicalAction action) {
  if (action is MedicationActionOrder ||
      action.actionCategory == ActionCategory.medication) {
    return const [];
  }
  // Nothing is done on a held order until it is released.
  if (action.isHeld) return const [ActionStep.release];
  // A result is not done until a clinician has seen it.
  if (awaitsResultReview(action)) return const [ActionStep.review];
  if (action.isCompleted) return const [];
  final status = action.status.toLowerCase();
  if (_withdrawnStatuses.contains(status)) return const [];
  // A follow-up outlives its visit until it is done, or withdrawn with a
  // reason (complete_follow_up, cancel_follow_up).
  if (action.actionCategory == ActionCategory.followUp) {
    return const [ActionStep.completeFollowUp, ActionStep.cancelFollowUp];
  }
  if (isStandingOrder(action)) {
    if (!_inForce(action) || awaitsAcknowledgement(action)) {
      return const [ActionStep.acknowledge, ActionStep.discontinue];
    }
    return standingOrderInterval(action) == null
        ? const [ActionStep.discontinue]
        : const [ActionStep.recordCheck, ActionStep.discontinue];
  }
  final step = _nextStep(action, status);
  return step == null ? const [] : [step];
}

ActionStep? _nextStep(ClinicalAction action, String status) {
  switch (action.actionCategory) {
    case ActionCategory.laboratory:
      if (action is! LabActionOrder) return null;
      // A refused specimen is drawn again; that is the ward's next move.
      if (action.isRejected) {
        return ActionStep.specimen(LabSpecimenStage.collected, redraw: true);
      }
      // Once the laboratory has the specimen, what remains is its result,
      // which is entered in the lab portal - never a status set from here.
      final next = LabSpecimenStage.of(action).next;
      return next == null ? null : ActionStep.specimen(next);
    case ActionCategory.surgery:
      return ActionStep.dossier;
    case ActionCategory.disposition:
      return ActionStep.discharge;
    default:
      return nextStatusStep(action.actionCategory, status);
  }
}

/// The status step for an order of [category] now at [status], for the
/// categories moved on by status alone. Each path ends at a status the order
/// counts as done, so no step is offered twice.
ActionStep? nextStatusStep(ActionCategory category, String status) {
  switch (category) {
    case ActionCategory.radiology:
      // Once scheduled, what remains is the report, written in the
      // radiology portal (RadiologyFormView), which completes the study with
      // it. "Complete" here marked it completed - and resulted, for review -
      // with no report at all.
      return status == 'requested'
          ? const ActionStep.status('Schedule', 'scheduled')
          : null;
    case ActionCategory.procedure:
      return const ActionStep.status('Perform', 'performed');
    case ActionCategory.bedsideIntervention:
      return const ActionStep.status('Mark completed', 'completed');
    case ActionCategory.consultation:
      return const ActionStep.status('Mark seen', 'seen');
    case ActionCategory.monitoring:
    case ActionCategory.nursingInstruction:
      // Standing orders are never done, only discontinued (actionSteps).
      return _inForceStatuses.contains(status)
          ? ActionStep.discontinue
          : ActionStep.acknowledge;
    case ActionCategory.followUp:
      return const ActionStep.status('Complete', 'completed');
    case ActionCategory.referral:
      // Referral orders written before referral became a disposition.
      return status == 'ordered'
          ? const ActionStep.status('Dispatch', 'dispatched')
          : const ActionStep.status('Handover complete', 'completed');
    case ActionCategory.laboratory:
    case ActionCategory.medication:
    case ActionCategory.surgery:
    case ActionCategory.disposition:
      return null;
  }
}

/// Categories a nurse moves on under nursing_care_plans.
const _nursingCategories = {
  ActionCategory.bedsideIntervention,
  ActionCategory.monitoring,
  ActionCategory.nursingInstruction,
  ActionCategory.followUp,
};

/// Whether someone holding the permissions [can] answers for may take [step]
/// on an order of [category].
///
/// Mirrors what the server enforces, so a step is only offered to someone it
/// will not refuse. A refused table write changes no row and raises no error,
/// which used to end in a success message for a change that never happened.
///   - status: the actions_update policy (20260904120000)
///   - specimen: advance_lab_specimen (20260917300000)
///   - discharge: execute_encounter_discharge (20260911020000)
///   - dossier: the dossier route's guard
bool mayTakeActionStep(
  ActionStep step,
  ActionCategory category,
  bool Function(String permission) can,
) {
  switch (step.kind) {
    case ActionStepKind.status:
      if (standingOrderCategories.contains(category)) {
        // Stopping a standing order is the orderer's
        // (actions_guard_standing_order).
        return can(AppPermissions.createClinicalPlan);
      }
      return can(AppPermissions.createClinicalPlan) ||
          (can(AppPermissions.nursingCarePlans) &&
              _nursingCategories.contains(category)) ||
          (can(AppPermissions.enterLabResults) &&
              category == ActionCategory.laboratory) ||
          (can(AppPermissions.uploadImaging) &&
              category == ActionCategory.radiology);
    case ActionStepKind.specimen:
      if (step.toStage == LabSpecimenStage.received) {
        return can(AppPermissions.enterLabResults);
      }
      return can(AppPermissions.collectSpecimen) ||
          can(AppPermissions.enterLabResults);
    case ActionStepKind.discharge:
      return can(AppPermissions.closeEncounter) ||
          can(AppPermissions.createClinicalPlan) ||
          can(AppPermissions.nursingCarePlans);
    case ActionStepKind.dossier:
      return can(AppPermissions.accessOtPortal);
    case ActionStepKind.review:
      // Whoever may place orders reviews what comes back (review_result).
      return can(AppPermissions.createClinicalPlan);
    case ActionStepKind.check:
      // The nurse carrying it out. record_standing_order_check lets whoever
      // may place orders record one too, but a doctor is offered Discontinue.
      return can(AppPermissions.nursingCarePlans);
    case ActionStepKind.acknowledge:
      // Nursing's receipt of the order (acknowledge_orders).
      return can(AppPermissions.nursingCarePlans);
    case ActionStepKind.discontinue:
      // The orderer's (discontinue_order, actions_guard_standing_order).
      return can(AppPermissions.createClinicalPlan);
    case ActionStepKind.release:
      // The ward, when the patient arrives, or whoever ordered it
      // (release_orders).
      return can(AppPermissions.nursingCarePlans) || can(AppPermissions.createClinicalPlan);
    case ActionStepKind.cosign:
      // Whoever may give a verbal order attests one (cosign_order).
      return can(AppPermissions.cosignVerbalOrder);
    case ActionStepKind.completeFollowUp:
      // The doctors who order and the nurses who carry out (complete_follow_up).
      return can(AppPermissions.createClinicalPlan) || can(AppPermissions.nursingCarePlans);
    case ActionStepKind.cancelFollowUp:
      // Withdrawing one is a clinical decision (cancel_follow_up).
      return can(AppPermissions.createClinicalPlan);
    case ActionStepKind.stopSeries:
      // The orderer's, as discontinuing is (stop_lab_series).
      return can(AppPermissions.createClinicalPlan);
    case ActionStepKind.cancelOrder:
      // Whoever may place orders (discontinue_order).
      return can(AppPermissions.createClinicalPlan);
  }
}

/// Whether nursing has yet to see [action]: an open order nobody who carries
/// out nursing care has acknowledged, or acted on. A medication has its own
/// verification, and a closed order nothing left to see. A nursing
/// instruction acknowledged before acknowledgements were stamped reads as
/// acknowledged by its status.
bool awaitsAcknowledgement(ClinicalAction action, {DateTime? now}) {
  if (action.acknowledgement != null) return false;
  // Seen once it is released: there is nothing to take on before.
  if (action.isHeld) return false;
  // Nor before a timed draw comes due.
  if (isScheduledDraw(action, now ?? DateTime.now())) return false;
  if (action is MedicationActionOrder ||
      action.actionCategory == ActionCategory.medication) {
    return false;
  }
  if (actionStanding(action).isClosed) return false;
  return !(isStandingOrder(action) && action.status.toLowerCase() == 'acknowledged');
}

/// Where an order stands. The action centre used to split orders into
/// completed and everything else, so a cancelled surgery and a running
/// antibiotic both read as pending.
enum ActionStanding {
  /// Waiting for someone to do something.
  pending(Color(0xFFD97706)),

  /// Under way: a medication being given or paused, monitoring in force, a
  /// surgery on its way through theatre.
  ongoing(Color(0xFF2563EB)),

  /// Done.
  done(Color(0xFF10B981)),

  /// Cancelled, or stopped before it was done.
  withdrawn(Color(0xFF64748B)),

  /// Written to start later, and not yet released.
  held(Color(0xFF6366F1)),

  /// Timed for later - the 06:00 bloods ordered on the evening round - and
  /// not yet due (LabDrawDue): nobody's to do yet.
  scheduled(Color(0xFF0891B2));

  /// Its badge's colour.
  final Color color;

  const ActionStanding(this.color);

  /// Whether the order is finished with, one way or the other.
  bool get isClosed => this == done || this == withdrawn;
}

/// Statuses, lower-cased, of an order that is under way.
const _ongoingStatuses = {
  // A medication being given, or held.
  'active', 'onhold', 'on_hold',
  // A surgery past scheduling: called, in pre-op holding, in theatre, in
  // recovery (SurgeryStatus).
  'called', 'preopcheckedin', 'inprogress', 'in_progress', 'postoprecovery',
};

ActionStanding actionStanding(ClinicalAction action, {DateTime? now}) {
  final status = action.status.toLowerCase();
  if (status == 'cancelled') return ActionStanding.withdrawn;
  // A procedure or consult withdrawn before it was done (Cancel, through
  // discontinue_order): their isCompleted counts discontinued as done.
  if (status == 'discontinued' && cancellableCategories.contains(action.actionCategory)) {
    return ActionStanding.withdrawn;
  }
  if (action.isHeld) return ActionStanding.held;
  if (isScheduledDraw(action, now ?? DateTime.now())) return ActionStanding.scheduled;
  // Resulted but not yet read by a clinician: still something to do.
  if (awaitsResultReview(action)) return ActionStanding.pending;
  if (action.isCompleted) return ActionStanding.done;
  // Discontinued is done for most orders (a stopped medication has run);
  // where an order's own isCompleted leaves it out - a lab, an imaging
  // request - it was stopped before it was done.
  if (status == 'discontinued') return ActionStanding.withdrawn;
  // An acknowledged instruction used to wait here as pending, until "Mark
  // done" moved it among the completed.
  if (_inForce(action)) return ActionStanding.ongoing;
  if (_ongoingStatuses.contains(status)) return ActionStanding.ongoing;
  return ActionStanding.pending;
}

/// When the laboratory or radiology entered [action]'s result, or whether it
/// has one at all: the same test review_result makes.
bool hasResult(ClinicalAction action) {
  final (status, completedAt) = switch (action) {
    LabActionOrder a => (a.status, a.completedAt),
    RadiologyActionOrder a => (a.status, a.completedAt),
    _ => (null, null),
  };
  if (status == null) return false;
  return const {'completed', 'reported'}.contains(status.toLowerCase()) ||
      completedAt != null;
}

/// A clinician's sign-off of [action]'s result, if it has one.
ResultReview? resultReviewOf(ClinicalAction action) => switch (action) {
      LabActionOrder a => a.resultReview,
      RadiologyActionOrder a => a.resultReview,
      _ => null,
    };

/// Whether [action]'s result is critical: a lab whose latest entry holds a
/// critical value, or an imaging report marked with a critical finding. Such
/// a result raises a critical alert and is signed off only with what was
/// done about it (review_result).
bool hasCriticalResult(ClinicalAction action, Iterable<LabResult> labResults) =>
    switch (action) {
      LabActionOrder a => LabResult.latestFor(a.id, labResults).any((r) => r.isCritical),
      RadiologyActionOrder a => a.criticalFinding != null,
      _ => false,
    };

/// Whether [action] has a result no clinician has signed off: none yet, or
/// one entered again since the last review (a different completedAt from the
/// one reviewed).
bool awaitsResultReview(ClinicalAction action) {
  if (!hasResult(action)) return false;
  final review = resultReviewOf(action);
  if (review == null) return true;
  final completedAt = switch (action) {
    LabActionOrder a => a.completedAt,
    RadiologyActionOrder a => a.completedAt,
    _ => null,
  };
  if (completedAt == null) return false;
  final reviewedFor = review.reviewedFor;
  return reviewedFor == null || !reviewedFor.isAtSameMomentAs(completedAt);
}

/// [plans] in the order they need attention: each by its most pressing
/// order under [filter], ranked as [worklistOrder] ranks orders - a critical
/// result nobody has read, then what waits by urgency and age, then what is
/// under way, then what is finished. A plan with no order to show comes
/// last; between equals, the newer plan first, as the list used to run.
List<ClinicalPlan> plansByUrgency(
  Iterable<ClinicalPlan> plans,
  Iterable<ClinicalAction> actions,
  Iterable<LabResult> labResults,
  ActionFilter filter, {
  StandingSchedule? schedule,
}) {
  final order = worklistOrder(labResults, schedule: schedule);
  final head = <String, ClinicalAction>{};
  for (final a in actions) {
    if (!filter.admits(a, schedule: schedule)) continue;
    final held = head[a.planId];
    if (held == null || order(a, held) < 0) head[a.planId] = a;
  }
  return plans.toList()
    ..sort((x, y) {
      final hx = head[x.id], hy = head[y.id];
      if (hx != null && hy != null) {
        final byHead = order(hx, hy);
        if (byHead != 0) return byHead;
      } else if (hx != null || hy != null) {
        return hx != null ? -1 : 1;
      }
      return y.createdAt.compareTo(x.createdAt);
    });
}

/// The category an order is filtered under. External referral is a
/// disposition order now, and older referral orders go with the rest.
ActionCategory filterCategory(ClinicalAction action) =>
    action.actionCategory == ActionCategory.referral
        ? ActionCategory.disposition
        : action.actionCategory;

/// How many of [actions] pass [filter] in each category, for the category
/// chips. A category with none is absent.
Map<ActionCategory, int> categoryCounts(
  Iterable<ClinicalAction> actions,
  ActionFilter filter, {
  StandingSchedule? schedule,
}) {
  final counts = <ActionCategory, int>{};
  for (final a in actions) {
    if (!filter.admits(a, schedule: schedule)) continue;
    final category = filterCategory(a);
    counts[category] = (counts[category] ?? 0) + 1;
  }
  return counts;
}

/// How far a plan has got: its orders done, of those still meant to happen.
/// A cancelled order is out of the count rather than held against the plan;
/// an unread result is not yet done. From the encounter's list, as closing a
/// plan counts its open orders.
({int done, int total}) planProgress(String planId, Iterable<ClinicalAction> encounterActions) {
  var done = 0, total = 0;
  for (final a in encounterActions) {
    if (a.planId != planId) continue;
    final standing = actionStanding(a);
    if (standing == ActionStanding.withdrawn) continue;
    total++;
    if (standing == ActionStanding.done) done++;
  }
  return (done: done, total: total);
}

/// Whether [action] is still open: pending or under way. An active
/// medication is open - it is still being given.
bool isActionOpen(ClinicalAction action) => !actionStanding(action).isClosed;

/// An order's status in words, for its badge. Badges used to show the raw
/// code in capitals: ON_HOLD, PREOPCHECKEDIN.
String statusLabel(ClinicalAction action) {
  if (awaitsResultReview(action)) return 'New result';
  if (action.isHeld) return 'Held';
  if (isScheduledDraw(action, DateTime.now())) return 'Scheduled';
  if (resultReviewOf(action) case final review? when !review.backfilled) {
    return 'Reviewed';
  }
  if (action is LabActionOrder) {
    // The lab portal's words for where the order has got to.
    return labProgressLabel(action) ?? LabSpecimenStage.of(action).label;
  }
  if (action is SurgeryActionOrder) {
    return SurgeryStatus.fromString(action.status).displayName;
  }
  if (_inForce(action)) return 'In progress';
  // "on_hold", "onHold", "in_transit" -> "On hold", "In transit".
  final words = action.status
      .replaceAllMapped(RegExp(r'(?<=[a-z])(?=[A-Z])'), (_) => ' ')
      .replaceAll('_', ' ')
      .trim()
      .toLowerCase();
  return words.isEmpty ? '' : words[0].toUpperCase() + words.substring(1);
}

/// The order a worklist reads in: what is still to do before what is under
/// way, then what is finished. Open orders run most urgent first, and within
/// the same urgency the one waiting longest first. Finished ones run most
/// recent first.
int compareForWorklist(ClinicalAction a, ClinicalAction b) =>
    _compareForWorklist(a, b, actionStanding);

int _compareForWorklist(
  ClinicalAction a,
  ClinicalAction b,
  ActionStanding Function(ClinicalAction) standingOf,
) {
  final sa = standingOf(a), sb = standingOf(b);
  if (sa != sb) return sa.index.compareTo(sb.index);
  if (sa.isClosed) return b.updatedAt.compareTo(a.updatedAt);
  final byPriority = b.priority.level.compareTo(a.priority.level);
  if (byPriority != 0) return byPriority;
  return a.createdAt.compareTo(b.createdAt);
}

/// The worklist's order given the encounter's lab results: a result nobody
/// has read with a critical value in its latest entry comes first of all,
/// whatever its order's priority or age - it is the thing to act on now.
/// Within those, and for everything else, [compareForWorklist].
///
/// Only the latest entry counts, and only while unread: once a clinician
/// signs it off, or the value is entered again and is no longer critical,
/// the order goes back to its usual place.
///
/// With a [schedule], an overdue standing order comes next - obs an hour
/// late are the next thing to do - and one that is due waits with the
/// pending orders rather than among those under way.
Comparator<ClinicalAction> worklistOrder(
  Iterable<LabResult> labResults, {
  StandingSchedule? schedule,
}) {
  final entries = <String, List<LabResult>>{};
  for (final r in labResults) {
    (entries[r.actionId] ??= []).add(r);
  }
  final criticalLatest = {
    for (final e in entries.entries)
      if (LabResult.latestFor(e.key, e.value).any((r) => r.isCritical)) e.key,
  };
  bool first(ClinicalAction a) =>
      awaitsResultReview(a) &&
      switch (a) {
        LabActionOrder _ => criticalLatest.contains(a.id),
        RadiologyActionOrder r => r.criticalFinding != null,
        _ => false,
      };

  final standingOf = schedule?.standingOf ?? actionStanding;
  bool late(ClinicalAction a) => schedule?.isOverdue(a) ?? false;

  return (a, b) {
    final fa = first(a), fb = first(b);
    if (fa != fb) return fa ? -1 : 1;
    final la = late(a), lb = late(b);
    if (la != lb) return la ? -1 : 1;
    return _compareForWorklist(a, b, standingOf);
  };
}

/// The action centre's filter chips. Each chooses orders by where they stand,
/// in the list of every order and inside each plan alike.
enum ActionFilter {
  all('All'),
  pending('Pending'),
  ongoing('Ongoing'),
  done('Completed');

  final String label;

  const ActionFilter(this.label);

  /// With a [schedule], a standing order that is due is pending until it is
  /// done, then ongoing again (StandingSchedule.standingOf).
  bool admits(ClinicalAction action, {StandingSchedule? schedule}) {
    final standing = schedule?.standingOf(action) ?? actionStanding(action);
    return switch (this) {
      ActionFilter.all => true,
      ActionFilter.pending => standing == ActionStanding.pending,
      ActionFilter.ongoing => standing == ActionStanding.ongoing,
      ActionFilter.done => standing == ActionStanding.done,
    };
  }
}
