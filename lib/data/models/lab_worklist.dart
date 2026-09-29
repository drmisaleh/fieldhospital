import 'clinical_action_models.dart';
import 'clinical_service.dart';

// The laboratory portal's worklist (docs/blood-bank-design.md §4.4): every lab
// order the hospital has raised, with the patient it belongs to, how long it
// has waited and whether that is too long. Pure functions over what the app
// already streams, so the portal and its tests share one definition.
//
// The portal used to sort on the request time alone, so a STAT order placed at
// 09:00 sat below a routine one placed at 09:01. Priority is what the bench
// works to, and it is what this orders by.

/// The worklist's filter chips. These narrow what the scope and status
/// filters have already chosen; they do not replace them.
enum LabWorklistFilter {
  all('All'),
  urgent('STAT & urgent'),
  blood('Blood bank'),
  overdue('Waiting too long');

  final String label;

  const LabWorklistFilter(this.label);

  static LabWorklistFilter fromName(String? value) {
    for (final f in LabWorklistFilter.values) {
      if (f.name == value) return f;
    }
    return LabWorklistFilter.all;
  }
}

/// Where a request's specimen has got to.
///
/// The portal could say a request had been waiting three hours but not
/// whether anybody had drawn the blood yet, and those are different telephone
/// calls. Mirrors lab_specimen_states() plus the terminal one.
enum LabSpecimenStage {
  requested('Not drawn', 'waiting to be drawn'),
  collected('Drawn', 'drawn, waiting to go to the lab'),
  sent('In transit', 'on its way to the lab'),
  received('On the bench', 'with the laboratory'),
  resulted('Resulted', 'resulted');

  /// For a badge.
  final String label;

  /// For a sentence: "waiting 3h, <waitingFor>".
  final String waitingFor;

  const LabSpecimenStage(this.label, this.waitingFor);

  /// Whose move it is next, or null when there is nothing left to do.
  LabSpecimenStage? get next => switch (this) {
        LabSpecimenStage.requested => LabSpecimenStage.collected,
        LabSpecimenStage.collected => LabSpecimenStage.sent,
        LabSpecimenStage.sent => LabSpecimenStage.received,
        LabSpecimenStage.received || LabSpecimenStage.resulted => null,
      };

  /// The name advance_lab_specimen takes. Null for the terminal stage, which
  /// that function will not write.
  String? get serverName =>
      this == LabSpecimenStage.resulted ? null : name;

  static LabSpecimenStage of(LabActionOrder request) {
    if (request.isCompleted) return LabSpecimenStage.resulted;
    for (final stage in LabSpecimenStage.values) {
      if (stage.name == request.status) return stage;
    }
    // An unknown status is not assumed to be further along than it is.
    return LabSpecimenStage.requested;
  }
}

/// How long an order of each priority may wait before the portal calls it
/// overdue. These are a field hospital's working expectations, not a reference
/// laboratory's contracted turnaround.
const Map<ActionPriority, Duration> labTurnaroundTargets = {
  ActionPriority.emergency: Duration(minutes: 15),
  ActionPriority.stat: Duration(minutes: 30),
  ActionPriority.urgent: Duration(hours: 2),
  ActionPriority.routine: Duration(hours: 24),
};

/// Tests belonging to the blood bank rather than the bench. Matched on whole
/// words and specific phrases, so "Blood Culture x2" and "Random and Fasting
/// Blood Sugar" — which merely contain "blood" — stay out of it.
final RegExp _bloodBankTest = RegExp(
  r'\b(?:'
  r'blood\s*group|group\s*(?:and|&)\s*screen|type\s*(?:and|&)\s*screen|'
  r'cross\s*-?\s*match(?:ing)?|compatibility|'
  r'abo|rh|rhesus|antibody\s*screen|coombs|antiglobulin|transfusion'
  r')\b',
  caseSensitive: false,
);

/// One lab order in the worklist.
class LabWorklistItem {
  final LabActionOrder request;
  final ClinicalService encounter;
  final String patientName;

  /// How long the order had waited when the worklist was built. Never
  /// negative: a request timestamped in the future reads as no wait at all.
  final Duration waited;

  const LabWorklistItem({
    required this.request,
    required this.encounter,
    required this.patientName,
    this.waited = Duration.zero,
  });

  bool get isCompleted => request.isCompleted;

  /// Where the specimen has got to.
  LabSpecimenStage get stage => LabSpecimenStage.of(request);

  /// "2h 15m, waiting to be drawn" — the wait, and what it is waiting for.
  String get waitingLabel =>
      isCompleted ? waitedLabel : '$waitedLabel, ${stage.waitingFor}';

  /// 0 emergency, 1 STAT, 2 urgent, 3 routine.
  int get priorityRank => switch (request.priority) {
        ActionPriority.emergency => 0,
        ActionPriority.stat => 1,
        ActionPriority.urgent => 2,
        ActionPriority.routine => 3,
      };

  bool get isUrgent => priorityRank < 3;

  /// The badge for an order the bench should not work in order, e.g. "STAT";
  /// null for a routine one, which needs no badge.
  String? get priorityLabel =>
      isUrgent ? request.priority.displayName.toUpperCase() : null;

  /// How long this order may wait before it is overdue.
  Duration get target =>
      labTurnaroundTargets[request.priority] ?? const Duration(hours: 24);

  /// Still outstanding, and past its target. A completed order is never
  /// overdue however long it took — that is a turnaround report, not a
  /// worklist.
  bool get isOverdue => !isCompleted && waited > target;

  /// Whether this order is the blood bank's work rather than the bench's.
  bool get isBloodBank => request.tests.any(_bloodBankTest.hasMatch);

  /// "45m", "2h 15m", "3d 4h" — the coarsest useful unit, never more than two.
  String get waitedLabel => formatWaited(waited);

  static String formatWaited(Duration d) {
    if (d.inMinutes < 1) return 'just now';
    if (d.inHours < 1) return '${d.inMinutes}m';
    if (d.inDays < 1) {
      final minutes = d.inMinutes.remainder(60);
      return minutes == 0 ? '${d.inHours}h' : '${d.inHours}h ${minutes}m';
    }
    final hours = d.inHours.remainder(24);
    return hours == 0 ? '${d.inDays}d' : '${d.inDays}d ${hours}h';
  }
}

class LabWorklist {
  LabWorklist._();

  /// The encounter a request names, when it has not loaded yet. The portal
  /// showed the request either way; this keeps that so a slow encounter
  /// stream never hides work from the bench.
  static ClinicalService placeholderEncounter(LabActionOrder request) =>
      ClinicalService(
        id: request.encounterId,
        patientId: request.patientId,
        type: ServiceType.opd,
        timestamp: request.timestamp,
      );

  /// The worklist: [requests] resolved against the patients and encounters,
  /// with each wait measured at [now]. Outstanding orders first, then by
  /// priority; within a priority the longest wait leads, because that is the
  /// one the bench should pick up. Completed orders sort newest first, as a
  /// log rather than a queue, and ties break on id so the list never
  /// reshuffles between rebuilds.
  static List<LabWorklistItem> build({
    required Iterable<LabActionOrder> requests,
    Map<String, String> patientNames = const {},
    Iterable<ClinicalService> encounters = const [],
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final encounterById = {for (final e in encounters) e.id: e};
    final items = [
      // A held order - post-op bloods waiting for the patient to arrive - is
      // not the laboratory's work until the ward releases it.
      for (final r in requests.where((r) => !r.isHeld))
        LabWorklistItem(
          request: r,
          encounter: encounterById[r.encounterId] ?? placeholderEncounter(r),
          patientName: patientNames[r.patientId] ?? 'Unknown Patient',
          waited: at.isAfter(r.timestamp)
              ? at.difference(r.timestamp)
              : Duration.zero,
        ),
    ];
    items.sort((a, b) {
      if (a.isCompleted != b.isCompleted) return a.isCompleted ? 1 : -1;
      if (a.priorityRank != b.priorityRank) {
        return a.priorityRank.compareTo(b.priorityRank);
      }
      final byTime = a.isCompleted
          ? b.request.timestamp.compareTo(a.request.timestamp)
          : a.request.timestamp.compareTo(b.request.timestamp);
      return byTime != 0 ? byTime : a.request.id.compareTo(b.request.id);
    });
    return items;
  }

  static bool matches(LabWorklistItem item, LabWorklistFilter filter) {
    switch (filter) {
      case LabWorklistFilter.all:
        return true;
      case LabWorklistFilter.urgent:
        return item.isUrgent;
      case LabWorklistFilter.blood:
        return item.isBloodBank;
      case LabWorklistFilter.overdue:
        return item.isOverdue;
    }
  }

  /// [items] narrowed by [filter] and by [query] against the patient, their
  /// ICRC id and the tests requested.
  static List<LabWorklistItem> apply(
    List<LabWorklistItem> items, {
    LabWorklistFilter filter = LabWorklistFilter.all,
    String query = '',
  }) {
    final q = query.trim().toLowerCase();
    return [
      for (final item in items)
        if (matches(item, filter) &&
            (q.isEmpty ||
                [
                  item.patientName,
                  item.encounter.icrcId ?? '',
                  item.request.tests.join(' '),
                ].any((s) => s.toLowerCase().contains(q))))
          item,
    ];
  }

  /// How many of [items] each filter chip would show.
  static Map<LabWorklistFilter, int> counts(List<LabWorklistItem> items) => {
        for (final f in LabWorklistFilter.values)
          f: items.where((i) => matches(i, f)).length,
      };
}
