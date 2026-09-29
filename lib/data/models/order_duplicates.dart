import 'clinical_action_models.dart';
import 'clinical_action_step.dart';

// "CBC already pending": a new order for something the patient already has
// waiting, under way, or done in the last day. Asked about, never refused -
// a second FBC six hours after a transfusion is often exactly right - but
// the clinician should know before a patient is bled twice for one test.

/// A staged order, and the one already on the encounter it repeats.
class DuplicateOrder {
  final ClinicalAction staged;
  final ClinicalAction existing;

  const DuplicateOrder(this.staged, this.existing);
}

/// What an order is for, compared across orders: each test of a lab, the
/// study of an imaging request, the name of anything else. Empty for what
/// is not compared - a medication, a surgery, a disposition have their own
/// checks.
Set<String> _whatFor(ClinicalAction a) {
  String k(String? s) => (s ?? '').trim().toLowerCase();
  final keys = switch (a) {
    LabActionOrder o => {for (final t in o.tests) k(t)},
    RadiologyActionOrder o => {'${k(o.modality)} ${k(o.bodySite)}'},
    ProcedureActionOrder o => {k(o.procedureName)},
    BedsideActionOrder o => {k(o.interventionName)},
    MonitoringActionOrder o => {k(o.parameter)},
    NursingInstructionActionOrder o => {k(o.instruction)},
    ConsultationActionOrder o => {k(o.specialty)},
    FollowUpActionOrder o => {k(o.followUpTitle)},
    _ => <String>{},
  };
  return keys.where((key) => key.trim().isNotEmpty).toSet();
}

/// When [a] was finished with, for "done in the last day".
DateTime _finishedAt(ClinicalAction a) => switch (a) {
      LabActionOrder o => o.completedAt ?? o.updatedAt,
      RadiologyActionOrder o => o.completedAt ?? o.updatedAt,
      _ => a.updatedAt,
    };

/// Each of [staged] that asks for what one of [existing] already does: of
/// the same category, still pending, under way or held - or done within
/// [recent] of [now]. A withdrawn order repeats nothing.
List<DuplicateOrder> duplicateOrders(
  Iterable<ClinicalAction> staged,
  Iterable<ClinicalAction> existing, {
  required DateTime now,
  Duration recent = const Duration(hours: 24),
}) {
  final found = <DuplicateOrder>[];
  for (final s in staged) {
    final wanted = _whatFor(s);
    if (wanted.isEmpty) continue;
    for (final e in existing) {
      // The same order, when one being edited is checked against its own row.
      if (s.id.isNotEmpty && e.id == s.id) continue;
      if (filterCategory(e) != filterCategory(s)) continue;
      final standing = actionStanding(e);
      // Stopped is not done: ordering it again is starting it again.
      if (standing == ActionStanding.withdrawn || e.status.toLowerCase() == 'discontinued') {
        continue;
      }
      // A result waiting to be signed off is still a test that was done.
      final done = standing == ActionStanding.done || hasResult(e);
      if (done && now.difference(_finishedAt(e)) > recent) continue;
      if (_whatFor(e).intersection(wanted).isEmpty) continue;
      found.add(DuplicateOrder(s, e));
      break;
    }
  }
  return found;
}
