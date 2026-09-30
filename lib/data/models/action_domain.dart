import 'clinical_action_models.dart';

// The order types grouped the way a clinician thinks of them when choosing
// what to order: tests, treatment, nursing, procedures, and who else is
// involved. Only the pickers use this - the worklist stays in order of what
// is most pressing, whatever its kind.

enum ActionDomain {
  diagnostics('Diagnostics', [ActionCategory.laboratory, ActionCategory.radiology]),
  therapeutics('Therapeutics', [ActionCategory.medication]),
  nursing('Nursing & care', [
    ActionCategory.monitoring,
    ActionCategory.nursingInstruction,
    ActionCategory.bedsideIntervention,
  ]),
  procedures('Procedures & OR', [ActionCategory.procedure, ActionCategory.surgery]),
  coordination('Coordination', [
    ActionCategory.consultation,
    ActionCategory.followUp,
    ActionCategory.disposition,
  ]);

  const ActionDomain(this.label, this.categories);

  final String label;
  final List<ActionCategory> categories;

  /// The domain [category] is chosen from. An external referral is ordered
  /// as a disposition, so it falls under coordination.
  static ActionDomain of(ActionCategory category) {
    for (final d in values) {
      if (d.categories.contains(category)) return d;
    }
    return coordination;
  }

  /// Every category a clinician starts an order in, domain by domain.
  static List<ActionCategory> get pickable => [for (final d in values) ...d.categories];
}
