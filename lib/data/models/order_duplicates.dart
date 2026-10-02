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
    // A medicine started again while the patient is still on it: one dose
    // twice over, or a second course of the same antibiotic.
    if (s is MedicationActionOrder) {
      if (!isMedicationStart(s)) continue;
      final wantedDrug = s.toMedicationOrder();
      for (final e in existing) {
        if (e is! MedicationActionOrder || e.id == s.id) continue;
        final current = e.toMedicationOrder();
        if (current.isLive && sameMedicine(current, wantedDrug)) {
          found.add(DuplicateOrder(s, e));
          break;
        }
      }
      continue;
    }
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

/// One medicine, as the medications tab stages it: the same product, or -
/// for a drug typed rather than picked - the same name on the same route
/// (Metronidazole IV and Metronidazole PO are two orders).
bool sameMedicine(MedicationOrder a, MedicationOrder b) {
  if (a.drugProductId != null && b.drugProductId != null) {
    return a.drugProductId == b.drugProductId;
  }
  String k(String s) => s.trim().toLowerCase();
  final sameName = (k(a.medicationName).isNotEmpty && k(a.medicationName) == k(b.medicationName)) ||
      (a.medicationId.trim().isNotEmpty && a.medicationId == b.medicationId);
  return sameName && k(a.route) == k(b.route);
}

/// Whether [m] starts a medicine, rather than changing one on the chart.
bool isMedicationStart(MedicationActionOrder m) =>
    MedicationActionOrder.planKindOf(m.orderType) == 'start';

/// What staging an order adds to what a form already holds.
class OrderStaging {
  /// What to stage: the order as given, or a lab request without the tests
  /// already staged. Null when everything it asks for is staged already.
  final ClinicalAction? add;

  /// The staged change this one takes the place of: a second change to the
  /// same medicine on the chart (hold, then stop) replaces the first.
  final int? replaces;

  /// What was already staged and so left out, by name.
  final List<String> alreadyStaged;

  const OrderStaging({this.add, this.replaces, this.alreadyStaged = const []});
}

/// Stages [incoming] against [staged] - the orders a form holds - so that a
/// form never carries the same order twice: an order picked twice, an order
/// set repeating one already added, a drug started twice. Unlike
/// [duplicateOrders], which asks about what the patient already has, there is
/// no good reason for this, so it is not asked about: the second is left out.
/// [skipIndex] is the staged order being edited, which [incoming] replaces.
OrderStaging stageOrder(
  List<ClinicalAction> staged,
  ClinicalAction incoming, {
  int? skipIndex,
}) {
  final others = [
    for (var i = 0; i < staged.length; i++)
      if (i != skipIndex) (i, staged[i]),
  ];

  if (incoming is MedicationActionOrder) {
    if (isMedicationStart(incoming)) {
      final drug = incoming.toMedicationOrder();
      final twice = others.any((o) =>
          o.$2 is MedicationActionOrder &&
          isMedicationStart(o.$2 as MedicationActionOrder) &&
          sameMedicine((o.$2 as MedicationActionOrder).toMedicationOrder(), drug));
      return twice ? OrderStaging(alreadyStaged: [incoming.title]) : OrderStaging(add: incoming);
    }
    // A change to a medicine on the chart: the latest says what happens to it.
    final earlier = others
        .where((o) =>
            o.$2 is MedicationActionOrder &&
            !isMedicationStart(o.$2 as MedicationActionOrder) &&
            o.$2.id.isNotEmpty &&
            o.$2.id == incoming.id)
        .firstOrNull;
    return OrderStaging(add: incoming, replaces: earlier?.$1);
  }

  if (incoming is LabActionOrder) {
    String k(String t) => t.trim().toLowerCase();
    // The same test at another time is another draw: an FBC now and one at
    // 06:00, or a series beside a one-off.
    bool sameTiming(LabActionOrder lab) =>
        lab.drawAt == incoming.drawAt &&
        lab.seriesCount == incoming.seriesCount &&
        lab.seriesEveryHours == incoming.seriesEveryHours;
    final stagedTests = {
      for (final o in others)
        if (o.$2 case final LabActionOrder lab when sameTiming(lab)) ...lab.tests.map(k),
    };
    final already = incoming.tests.where((t) => stagedTests.contains(k(t))).toList();
    if (already.isEmpty) return OrderStaging(add: incoming);
    final rest = incoming.tests.where((t) => !stagedTests.contains(k(t))).toList();
    return OrderStaging(
      add: rest.isEmpty ? null : incoming.copyWith(tests: rest),
      alreadyStaged: already,
    );
  }

  final wanted = _whatFor(incoming);
  if (wanted.isEmpty) return OrderStaging(add: incoming);
  final twice = others.any((o) =>
      filterCategory(o.$2) == filterCategory(incoming) &&
      _whatFor(o.$2).intersection(wanted).isNotEmpty);
  return twice ? OrderStaging(alreadyStaged: [incoming.title]) : OrderStaging(add: incoming);
}
