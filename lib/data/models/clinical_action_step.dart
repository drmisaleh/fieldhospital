import 'app_permissions.dart';
import 'clinical_action_models.dart';
import 'lab_worklist.dart';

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
  ActionStep.specimen(LabSpecimenStage to)
      : this._(
          ActionStepKind.specimen,
          switch (to) {
            LabSpecimenStage.collected => 'Mark drawn',
            LabSpecimenStage.sent => 'Mark sent',
            LabSpecimenStage.received => 'Mark received',
            _ => 'Advance',
          },
          toStage: to,
        );

  static const discharge = ActionStep._(ActionStepKind.discharge, 'Execute');
  static const dossier = ActionStep._(ActionStepKind.dossier, 'Open dossier');
}

/// Closed without being done. Nothing follows either.
const _withdrawnStatuses = {'cancelled', 'discontinued'};

/// The next step on [action], or null when the action centre has none to
/// offer: it is done, withdrawn, a medication (whose changes have their own
/// trail), or waiting on someone else's screen.
ActionStep? nextActionStep(ClinicalAction action) {
  if (action is MedicationActionOrder ||
      action.actionCategory == ActionCategory.medication) {
    return null;
  }
  if (action.isCompleted) return null;
  final status = action.status.toLowerCase();
  if (_withdrawnStatuses.contains(status)) return null;

  switch (action.actionCategory) {
    case ActionCategory.laboratory:
      if (action is! LabActionOrder) return null;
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
      return status == 'requested'
          ? const ActionStep.status('Schedule', 'scheduled')
          : const ActionStep.status('Complete', 'completed');
    case ActionCategory.procedure:
      return const ActionStep.status('Perform', 'performed');
    case ActionCategory.bedsideIntervention:
      return const ActionStep.status('Mark completed', 'completed');
    case ActionCategory.consultation:
      return const ActionStep.status('Mark seen', 'seen');
    case ActionCategory.monitoring:
      return const ActionStep.status('Done', 'completed');
    case ActionCategory.nursingInstruction:
      // Acknowledging is not doing: an acknowledged instruction is still open.
      return status == 'acknowledged'
          ? const ActionStep.status('Mark done', 'completed')
          : const ActionStep.status('Acknowledge', 'acknowledged');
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
  }
}

/// Whether [action] is still open: not done, and not withdrawn. An active
/// medication is open - it is still being given.
bool isActionOpen(ClinicalAction action) =>
    !action.isCompleted &&
    !_withdrawnStatuses.contains(action.status.toLowerCase());
