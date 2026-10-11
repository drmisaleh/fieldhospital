import 'clinical_action_models.dart';
import 'patient.dart';
import 'clinical_service.dart';
import 'lab_models.dart';
import 'ward.dart';
import 'lab_draw_schedule.dart';

// The laboratory portal's worklist (docs/blood-bank-design.md §4.4): every lab
// order the hospital has raised, with the patient it belongs to, how long it
// has waited and whether that is too long. Pure functions over what the app
// already streams, so the portal and its tests share one definition.
//
// The portal used to sort on the request time alone, so a STAT order placed at
// 09:00 sat below a routine one placed at 09:01. Priority is what the bench
// works to, and it is what this orders by.

/// The open view's triage chips: what needs the bench's attention first.
///
/// There used to be a "Blood bank" chip beside these, which tested exactly
/// what the Blood bank bench does; it is the bench now, and only that.
enum LabWorklistFilter {
  all('All'),
  urgent('STAT & urgent'),
  overdue('Waiting too long'),
  critical('Critical'),
  rejected('Rejected');

  final String label;

  const LabWorklistFilter(this.label);

  /// The chips the portal shows; [all] is what none of them selected means.
  static const triage = [urgent, overdue, critical, rejected];

  static LabWorklistFilter fromName(String? value) {
    for (final f in LabWorklistFilter.values) {
      if (f.name == value) return f;
    }
    return LabWorklistFilter.all;
  }
}

/// Where an open lab order has got to, in the words the ward and the bench
/// both read: rejected, preliminary, partly resulted, running, or the
/// specimen's stage. Null once it is complete; the chart has its own words
/// for a result then ("New result", "Reviewed").
String? labProgressLabel(LabActionOrder order, {DateTime? now}) {
  if (order.isCompleted) return null;
  if (order.isRejected) {
    return 'Rejected: ${LabRejectionReason.labelOf(order.rejectionReason)}';
  }
  if (order.hasPreliminaryResults) return 'Preliminary results';
  if (order.isPartiallyResulted) {
    return order.resultsProgress;
  }
  final started = order.currentRunStartedAt;
  if (started != null) {
    final ran = (now ?? DateTime.now()).difference(started);
    return 'Running ${LabWorklistItem.formatWaited(ran.isNegative ? Duration.zero : ran)}';
  }
  return LabSpecimenStage.of(order).label;
}

/// Why a specimen was refused: a code the database checks, and the words
/// for it. A code can be counted; "Grossly haemolysed, please redraw" cannot.
enum LabRejectionReason {
  hemolyzed('hemolyzed', 'Haemolysed'),
  clotted('clotted', 'Clotted'),
  qns('qns', 'Quantity not sufficient (QNS)'),
  wrongContainer('wrong_container', 'Wrong container or contaminated'),
  unlabeled('unlabeled', 'Unlabelled or label discrepancy'),
  damaged('damaged', 'Tube broken or leaked in transit'),
  other('other', 'Other (see notes)');

  final String code;
  final String label;

  const LabRejectionReason(this.code, this.label);

  static LabRejectionReason? fromCode(String? code) {
    if (code == null) return null;
    for (final r in LabRejectionReason.values) {
      if (r.code == code) return r;
    }
    return null;
  }

  /// The words for [code], or the code itself when it is not one of ours
  /// (a reason recorded before the codes existed).
  static String labelOf(String? code) =>
      fromCode(code)?.label ?? (code ?? 'Rejected').replaceAll('_', ' ');
}

/// Bench or laboratory analytical section.
enum LabBenchCategory {
  all('All benches'),
  hematology('Hematology'),
  biochemistry('Biochemistry'),
  microbiology('Microbiology / RDT'),
  coagulation('Coagulation'),
  bloodBank('Blood bank'),
  urinalysis('Urinalysis');

  final String label;

  const LabBenchCategory(this.label);

  static LabBenchCategory fromName(String? value) {
    for (final b in LabBenchCategory.values) {
      if (b.name == value) return b;
    }
    return LabBenchCategory.all;
  }
}

/// Patient care unit / originating location.
enum LabLocationFilter {
  all('All locations'),
  emergency('ER / resus'),
  inpatient('Inpatient wards'),
  outpatient('Outpatient (OPD)');

  final String label;

  const LabLocationFilter(this.label);

  static LabLocationFilter fromName(String? value) {
    for (final l in LabLocationFilter.values) {
      if (l.name == value) return l;
    }
    return LabLocationFilter.all;
  }
}

/// The Requests tab's two lists: what the bench still has to do, and what it
/// has finished.
///
/// Finished work used to appear only in a single-day view keyed on the day
/// the test was ordered, so finding yesterday's result meant knowing when it
/// had been requested.
enum LabWorklistView {
  open('Open'),
  completed('Completed');

  final String label;

  const LabWorklistView(this.label);

  static LabWorklistView fromName(String? value) {
    for (final v in LabWorklistView.values) {
      if (v.name == value) return v;
    }
    return LabWorklistView.open;
  }
}

/// When a completed order finished, as the completed view groups it.
///
/// Calendar days in local time: "This week" is two to six days ago rather than
/// since Monday, so it never shrinks to nothing at the start of a week.
enum LabCompletedGroup {
  today('Today'),
  yesterday('Yesterday'),
  thisWeek('This week'),
  earlier('Earlier');

  final String label;

  const LabCompletedGroup(this.label);

  /// The group for something finished [at], seen from [now]. A time after
  /// [now] - a clock a little ahead - counts as today. The days are the
  /// hospital's when [offset] is its offset from UTC
  /// (hospital_settings.time_zone), else the device's.
  static LabCompletedGroup of(DateTime at, DateTime now, {Duration? offset}) {
    final n = onHospitalClock(now, offset);
    final a = onHospitalClock(at, offset);
    // Built from the calendar date, not by subtracting hours, so a daylight
    // saving change or the end of a month cannot move a boundary.
    DateTime day(int back) => offset == null
        ? DateTime(n.year, n.month, n.day - back)
        : DateTime.utc(n.year, n.month, n.day - back);
    final today = day(0);
    final yesterday = day(1);
    final weekStart = day(6);
    final at_ = a;
    if (!at_.isBefore(today)) return LabCompletedGroup.today;
    if (!at_.isBefore(yesterday)) return LabCompletedGroup.yesterday;
    if (!at_.isBefore(weekStart)) return LabCompletedGroup.thisWeek;
    return LabCompletedGroup.earlier;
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

  /// For a sentence: "waiting 3h, `<waitingFor>`".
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

/// The analytical stage of a specimen on the laboratory bench.
enum LabAnalyticalStage {
  queued('In Queue', 'Awaiting bench analysis'),
  processing('In Analysis', 'Actively running on analyzer / bench'),
  preliminary('Preliminary', 'Partial / preliminary findings entered'),
  resulted('Resulted', 'Analysis complete, pending clinical review'),
  reviewed('Reviewed & Signed', 'Signed off by clinician');

  final String label;
  final String description;
  const LabAnalyticalStage(this.label, this.description);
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

final RegExp _hematologyTest = RegExp(
  r'\b(?:cbc|fbc|wbc|rbc|platelet|diff|blood film|smear|hgb|hemoglobin|hematocrit|esr|retic|mcv|mch)\b',
  caseSensitive: false,
);

final RegExp _biochemistryTest = RegExp(
  r'\b(?:lft|renal|bun|creatinine|electrolytes?|sodium|potassium|chloride|glucose|rbs|fbs|alt|ast|alp|bilirubin|troponin|ck|crp|abg|blood gas|amylase|lipase|lactate|urea|bicarb)\b',
  caseSensitive: false,
);

final RegExp _microbiologyTest = RegExp(
  r'\b(?:malaria|rdt|hiv|syphilis|vdrl|rpr|hepatitis|hcv|hbsag|culture|gram stain|dengue|covid|rapid|afb|parasite)\b',
  caseSensitive: false,
);

final RegExp _coagulationTest = RegExp(
  r'\b(?:pt|inr|aptt|ptt|coagulation|fibrinogen|d-dimer)\b',
  caseSensitive: false,
);

final RegExp _urinalysisTest = RegExp(
  r'\b(?:urine|urinalysis|dipstick|proteinuria|sediment|microscopy|stool)\b',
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

  /// Whether this order is known to hold a critical value from elsewhere
  /// than the order itself; the order says so itself (criticalResult).
  final bool hasCriticalResult;

  const LabWorklistItem({
    required this.request,
    required this.encounter,
    required this.patientName,
    this.waited = Duration.zero,
    this.hasCriticalResult = false,
  });

  bool get isCompleted => request.isCompleted;

  bool get isRejected => request.isRejected;

  /// A critical value among the order's latest results, as the server
  /// judged it. It used to be read from a logged call-back - a critical
  /// value already handled - or from the words "critical" and "panic" in
  /// the text, and missed every flagged value not yet phoned through.
  bool get isCritical => hasCriticalResult || request.criticalResult;

  /// A critical value the laboratory has still to phone through.
  bool get needsCallback => isCritical && request.criticalCallbackAt == null;

  /// Done at the bench, but not yet by the laboratory: a call-back to make,
  /// or a second check. It stays in the open view until it is.
  bool get needsLabAction => needsCallback || request.secondCheckDue;

  /// Work the laboratory still has on this order.
  bool get isOutstanding => !isCompleted || needsLabAction;

  /// Where the specimen has got to.
  LabSpecimenStage get stage => LabSpecimenStage.of(request);

  /// The analytical stage of this order's processing on the laboratory bench.
  LabAnalyticalStage get analyticalStage {
    if (isCompleted) {
      final review = request.resultReview;
      if (review != null && !review.backfilled) {
        return LabAnalyticalStage.reviewed;
      }
      return LabAnalyticalStage.resulted;
    }
    if (request.hasPreliminaryResults || request.isPartiallyResulted) {
      return LabAnalyticalStage.preliminary;
    }
    if (request.isRunning) {
      return LabAnalyticalStage.processing;
    }
    return LabAnalyticalStage.queued;
  }

  /// "2h 15m, waiting to be drawn" — the wait, and what it is waiting for.
  String get waitingLabel {
    if (isCompleted) return waitedLabel;
    if (isRejected) return 'Specimen rejected (redraw needed)';
    if (request.hasPreliminaryResults) return '$waitedLabel, preliminary results out';
    if (request.isPartiallyResulted) {
      return '$waitedLabel, ${request.resultsProgress}';
    }
    if (request.isRunning) return '$waitedLabel, running on the bench';
    return '$waitedLabel, ${stage.waitingFor}';
  }

  /// Where the order has got to, for its badge; see [labProgressLabel].
  String get progressLabel => labProgressLabel(request) ?? 'Completed';

  /// When a completed order finished: its completion stamp, or for a row
  /// written before orders kept one, when it was last saved. Null while open.
  DateTime? get completedAt =>
      isCompleted ? (request.completedAt ?? request.updatedAt) : null;

  /// From the order to its result. Null while open, and for a completion
  /// stamped before the order itself - a clock out, or an imported row -
  /// rather than show a turnaround nobody could have achieved.
  Duration? get turnaround {
    final done = completedAt;
    if (done == null) return null;
    final took = done.difference(request.timestamp);
    return took.isNegative ? null : took;
  }

  /// Completed and not yet signed off by a clinician. A review recorded for
  /// a result that was never really looked at (backfilled) does not count.
  bool get isAwaitingReview {
    if (!isCompleted) return false;
    final review = request.resultReview;
    return review == null || review.backfilled;
  }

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

  /// How long this order may wait before it is overdue. A timed draw not
  /// yet taken is judged as the ward judges it (LabDrawDue): overdue an hour
  /// after its time, whatever its priority - the portal used to wait a day
  /// for a routine one the ward had flagged since 07:00.
  Duration get target {
    if (request.drawAt != null && !isRejected && stage == LabSpecimenStage.requested) {
      return LabDrawDue.grace;
    }
    return labTurnaroundTargets[request.priority] ?? const Duration(hours: 24);
  }

  /// Still outstanding, and past its target. A completed order is never
  /// overdue however long it took — that is a turnaround report, not a
  /// worklist. A rejected one is: its wait runs from the rejection, and a
  /// STAT redraw nobody takes is as late as any.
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

/// The patient [request] is for: [known] when the app's own lists hold
/// them, else as the worklist read them with the order
/// (LabActionOrder.patientIdentity). Null only when neither has them.
Patient? labPatientFor(LabActionOrder request, Patient? known) {
  if (known != null) return known;
  final identity = request.patientIdentity;
  if (identity == null || (identity['name'] ?? '').toString().isEmpty) return null;
  return Patient.fromMap({
    ...identity,
    'created_at': identity['created_at'] ?? request.createdAt.toUtc().toIso8601String(),
    'updated_at': identity['updated_at'] ?? request.updatedAt.toUtc().toIso8601String(),
  }, docId: request.patientId);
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
  /// one the bench should pick up. Completed orders sort newest first by when
  /// they were completed - a log of finished work reads by when it finished,
  /// not by when it was asked for - and ties break on id so the list never
  /// reshuffles between rebuilds.
  static List<LabWorklistItem> build({
    required Iterable<LabActionOrder> requests,
    Map<String, String> patientNames = const {},
    Iterable<ClinicalService> encounters = const [],
    Set<String> criticalActionIds = const {},
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final encounterById = {for (final e in encounters) e.id: e};
    final items = [
      // A held order - post-op bloods waiting for the patient to arrive - is
      // not the laboratory's work until the ward releases it, nor a timed
      // draw before it comes due, and an outside lab's results, entered
      // from the chart, never were. A cancelled one no longer is: it is
      // neither waiting nor done.
      for (final r in requests.where(
          (r) => !r.isHeld && !r.isExternal && !r.isWithdrawn && !isScheduledDraw(r, at)))
        LabWorklistItem(
          request: r,
          encounter: encounterById[r.encounterId] ?? placeholderEncounter(r),
          patientName: patientNames[r.patientId] ?? 'Unknown Patient',
          // A timed draw has waited from its draw time, not from when it
          // was ordered the evening before; a rejected specimen from its
          // rejection, which is when the redraw was asked for.
          waited: at.isAfter(_waitingSince(r)) ? at.difference(_waitingSince(r)) : Duration.zero,
          hasCriticalResult: criticalActionIds.contains(r.id),
        ),
    ];
    items.sort((a, b) {
      // A critical value to phone through, then a second check, before any
      // other work: the patient is waiting on the call, not the bench.
      if (a.needsCallback != b.needsCallback) return a.needsCallback ? -1 : 1;
      if (a.needsLabAction != b.needsLabAction) return a.needsLabAction ? -1 : 1;
      if (a.isCompleted != b.isCompleted) return a.isCompleted ? 1 : -1;
      if (a.isCompleted) return _newestCompletedFirst(a, b);
      if (a.priorityRank != b.priorityRank) {
        return a.priorityRank.compareTo(b.priorityRank);
      }
      // Within a priority, a redraw waits on the ward and comes first; then
      // the longest wait, measured as the wait is.
      if (a.isRejected != b.isRejected) return a.isRejected ? -1 : 1;
      final byTime = _waitingSince(a.request).compareTo(_waitingSince(b.request));
      return byTime != 0 ? byTime : a.request.id.compareTo(b.request.id);
    });
    return items;
  }

  /// When [r] began waiting: its rejection for a redraw, its draw time for a
  /// timed draw, else when it was ordered.
  static DateTime _waitingSince(LabActionOrder r) =>
      (r.isRejected ? r.rejectedAt : null) ?? r.drawAt ?? r.timestamp;

  static int _newestCompletedFirst(LabWorklistItem a, LabWorklistItem b) {
    final byTime = b.completedAt!.compareTo(a.completedAt!);
    return byTime != 0 ? byTime : a.request.id.compareTo(b.request.id);
  }

  /// The items belonging to [view].
  static List<LabWorklistItem> inView(
    Iterable<LabWorklistItem> items,
    LabWorklistView view,
  ) =>
      [
        for (final i in items)
          // An order still needing its call-back or second check is the
          // bench's work, and in the open view, though its results are in;
          // the completed log keeps it too.
          if (view == LabWorklistView.completed ? i.isCompleted : i.isOutstanding) i,
      ];

  /// How many of [items] each view holds, for the switch between them.
  static Map<LabWorklistView, int> viewCounts(Iterable<LabWorklistItem> items) {
    return {
      LabWorklistView.open: items.where((i) => i.isOutstanding).length,
      LabWorklistView.completed: items.where((i) => i.isCompleted).length,
    };
  }

  /// The completed items in [items], grouped by when they finished, newest
  /// first within each group. Every group is present, empty or not.
  static Map<LabCompletedGroup, List<LabWorklistItem>> completedGroups(
    Iterable<LabWorklistItem> items, {
    DateTime? now,
    Duration? offset,
  }) {
    final at = now ?? DateTime.now();
    final groups = {for (final g in LabCompletedGroup.values) g: <LabWorklistItem>[]};
    for (final i in items) {
      if (!i.isCompleted) continue;
      groups[LabCompletedGroup.of(i.completedAt!, at, offset: offset)]!.add(i);
    }
    for (final list in groups.values) {
      list.sort(_newestCompletedFirst);
    }
    return groups;
  }

  static bool _sameDay(DateTime a, DateTime b, Duration? offset) {
    final x = onHospitalClock(a, offset), y = onHospitalClock(b, offset);
    return x.year == y.year && x.month == y.month && x.day == y.day;
  }

  /// How many of [items] were completed on [day] - by when they finished,
  /// whenever they were ordered - by the hospital's days when [offset] is
  /// given.
  static int completedOn(Iterable<LabWorklistItem> items, DateTime day, {Duration? offset}) =>
      items.where((i) => i.isCompleted && _sameDay(i.completedAt!, day, offset)).length;

  /// The median turnaround of the orders completed on [day], or null when
  /// none finished that day with a turnaround to measure.
  static Duration? medianTurnaround(Iterable<LabWorklistItem> items, DateTime day, {Duration? offset}) {
    final times = [
      for (final i in items)
        if (i.isCompleted && _sameDay(i.completedAt!, day, offset) && i.turnaround != null)
          i.turnaround!,
    ]..sort();
    if (times.isEmpty) return null;
    final mid = times.length ~/ 2;
    if (times.length.isOdd) return times[mid];
    return Duration(
      microseconds: (times[mid - 1].inMicroseconds + times[mid].inMicroseconds) ~/ 2,
    );
  }

  static bool matches(LabWorklistItem item, LabWorklistFilter filter) {
    switch (filter) {
      case LabWorklistFilter.all:
        return true;
      case LabWorklistFilter.urgent:
        return item.isUrgent;
      case LabWorklistFilter.overdue:
        return item.isOverdue;
      case LabWorklistFilter.critical:
        return item.isCritical;
      case LabWorklistFilter.rejected:
        return item.isRejected;
    }
  }

  static bool matchesBench(LabWorklistItem item, LabBenchCategory bench) {
    switch (bench) {
      case LabBenchCategory.all:
        return true;
      case LabBenchCategory.bloodBank:
        return item.isBloodBank;
      case LabBenchCategory.hematology:
        return item.request.tests.any(_hematologyTest.hasMatch);
      case LabBenchCategory.biochemistry:
        return item.request.tests.any(_biochemistryTest.hasMatch);
      case LabBenchCategory.microbiology:
        return item.request.tests.any(_microbiologyTest.hasMatch);
      case LabBenchCategory.coagulation:
        return item.request.tests.any(_coagulationTest.hasMatch);
      case LabBenchCategory.urinalysis:
        return item.request.tests.any(_urinalysisTest.hasMatch) ||
            (item.request.specimenSource?.toLowerCase().contains('urine') ?? false);
    }
  }

  static bool matchesLocation(LabWorklistItem item, LabLocationFilter loc) {
    switch (loc) {
      case LabLocationFilter.all:
        return true;
      case LabLocationFilter.emergency:
        return item.encounter.type == ServiceType.er;
      case LabLocationFilter.inpatient:
        return item.encounter.type == ServiceType.admission;
      case LabLocationFilter.outpatient:
        return item.encounter.type == ServiceType.opd;
    }
  }

  /// [items] narrowed by [filter], [bench], [location], and by [query] against
  /// the patient, their visit ID and the tests requested.
  static List<LabWorklistItem> apply(
    List<LabWorklistItem> items, {
    LabWorklistFilter filter = LabWorklistFilter.all,
    LabBenchCategory bench = LabBenchCategory.all,
    LabLocationFilter location = LabLocationFilter.all,
    String query = '',
  }) {
    final q = query.trim().toLowerCase();
    return [
      for (final item in items)
        if (matches(item, filter) &&
            matchesBench(item, bench) &&
            matchesLocation(item, location) &&
            (q.isEmpty ||
                [
                  item.patientName,
                  item.encounter.visitId ?? '',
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

/// Where the patient of [encounter] is, for the card: the ward and bed of an
/// admission, or ER / OPD.
///
/// An admission's wardNumber is not printed as it stands: on some paths it
/// holds the ward's id rather than its name, so the ward is looked up.
String labLocationLabel(ClinicalService encounter, Iterable<Ward> wards) {
  switch (encounter.type) {
    case ServiceType.er:
      return 'ER';
    case ServiceType.opd:
      return 'OPD';
    case ServiceType.admission:
      Ward? ward;
      for (final w in wards) {
        if (encounter.isOnWard(w)) {
          ward = w;
          break;
        }
      }
      final bed = encounter.bedNumber?.trim() ?? '';
      return [ward?.name ?? 'Inpatient', if (bed.isNotEmpty) 'Bed $bed'].join(' · ');
  }
}

/// [latest] results of [order], by the ordered test each belongs to.
///
/// A structured result names its parameter, not the test it was ordered
/// under; the catalog says which parameters a test has. A test with no
/// catalog entry, or no result yet, maps to an empty list - its value is
/// only the line of text on the order.
Map<String, List<LabResult>> labResultsByTest(
  LabActionOrder order,
  Iterable<LabResult> latest,
  Iterable<LabTest> catalog,
) {
  return {
    for (final test in order.tests)
      test: () {
        final match = LabTest.forOrderedTest(test, catalog);
        if (match == null) return <LabResult>[];
        final codes = {for (final c in match.components) c.code.toLowerCase()};
        return [
          for (final r in latest)
            if (codes.contains(r.componentCode.toLowerCase())) r,
        ];
      }(),
  };
}

/// What the Requests tab is showing: its view, triage chip, bench, location
/// and search. Kept in the URL, so a link or a restored tab reopens the same
/// list; held here so the reading and writing of it can be tested without a
/// screen.
class LabWorklistQuery {
  final LabWorklistView view;
  final LabWorklistFilter filter;
  final LabBenchCategory bench;
  final LabLocationFilter location;
  final String query;

  const LabWorklistQuery({
    this.view = LabWorklistView.open,
    this.filter = LabWorklistFilter.all,
    this.bench = LabBenchCategory.all,
    this.location = LabLocationFilter.all,
    this.query = '',
  });

  /// Reads [params], including links written before the open and completed
  /// views: status=completed opens the completed view, filter=blood is the
  /// Blood bank bench, and the old scope and date are let go.
  factory LabWorklistQuery.fromParams(Map<String, String> params) {
    final view = params.containsKey('view')
        ? LabWorklistView.fromName(params['view'])
        : (params['status'] == 'completed'
            ? LabWorklistView.completed
            : LabWorklistView.open);
    final legacyBlood = params['filter'] == 'blood';
    final bench = params.containsKey('bench')
        ? LabBenchCategory.fromName(params['bench'])
        : (legacyBlood ? LabBenchCategory.bloodBank : LabBenchCategory.all);
    return LabWorklistQuery(
      view: view,
      filter: view == LabWorklistView.completed
          ? LabWorklistFilter.all
          : LabWorklistFilter.fromName(params['filter']),
      bench: bench,
      location: LabLocationFilter.fromName(params['loc']),
    );
  }

  /// Whether [params] were written in an older shape, which the portal
  /// rewrites into this one.
  static bool isLegacy(Map<String, String> params) =>
      params.containsKey('status') ||
      params.containsKey('scope') ||
      params.containsKey('date') ||
      params['filter'] == 'blood';

  /// The non-default parts, as URL parameters. Not the search: it is usually
  /// a patient's name, which has no place in the browser history of a shared
  /// workstation. The portal's tab keeps it instead (PortalTabMemory).
  Map<String, String> toParams() => {
        if (view != LabWorklistView.open) 'view': view.name,
        if (view == LabWorklistView.open && filter != LabWorklistFilter.all)
          'filter': filter.name,
        if (bench != LabBenchCategory.all) 'bench': bench.name,
        if (location != LabLocationFilter.all) 'loc': location.name,
      };

  /// A triage chip narrows the open list only, so moving to the completed
  /// view lets it go.
  LabWorklistQuery copyWith({
    LabWorklistView? view,
    LabWorklistFilter? filter,
    LabBenchCategory? bench,
    LabLocationFilter? location,
    String? query,
  }) {
    final nextView = view ?? this.view;
    return LabWorklistQuery(
      view: nextView,
      filter: nextView == LabWorklistView.completed
          ? LabWorklistFilter.all
          : (filter ?? this.filter),
      bench: bench ?? this.bench,
      location: location ?? this.location,
      query: query ?? this.query,
    );
  }

  /// Bench, location and search back to their defaults; the view stays.
  LabWorklistQuery cleared() => LabWorklistQuery(view: view);

  bool get isNarrowed =>
      filter != LabWorklistFilter.all ||
      bench != LabBenchCategory.all ||
      location != LabLocationFilter.all ||
      query.isNotEmpty;
}

/// Specimen tube representation.
class LabTubeSpec {
  final String label;
  final String colorName;
  final int colorHex;

  const LabTubeSpec({
    required this.label,
    required this.colorName,
    required this.colorHex,
  });
}

/// Laboratory tube mapping helper.
class LabTubeHelper {
  LabTubeHelper._();

  static const LabTubeSpec edta = LabTubeSpec(
    label: 'EDTA (Lavender)',
    colorName: 'Lavender',
    colorHex: 0xFF9333EA,
  );

  static const LabTubeSpec serum = LabTubeSpec(
    label: 'Serum / Gel (Gold/Red)',
    colorName: 'Gold',
    colorHex: 0xFFD97706,
  );

  static const LabTubeSpec citrate = LabTubeSpec(
    label: 'Citrate (Light Blue)',
    colorName: 'Light Blue',
    colorHex: 0xFF0284C7,
  );

  static const LabTubeSpec bloodBank = LabTubeSpec(
    label: 'Blood Bank (Pink/Red)',
    colorName: 'Pink',
    colorHex: 0xFFDB2777,
  );

  static const LabTubeSpec urine = LabTubeSpec(
    label: 'Sterile Cup (Yellow)',
    colorName: 'Yellow',
    colorHex: 0xFFEAB308,
  );

  static const LabTubeSpec heparin = LabTubeSpec(
    label: 'Heparin (Green)',
    colorName: 'Green',
    colorHex: 0xFF16A34A,
  );

  static const LabTubeSpec generic = LabTubeSpec(
    label: 'Standard Container',
    colorName: 'Gray',
    colorHex: 0xFF64748B,
  );

  static LabTubeSpec forTest(String test, {String? specimenSource}) {
    final t = test.toLowerCase();
    final s = (specimenSource ?? '').toLowerCase();
    if (s.contains('urine') || t.contains('urine') || t.contains('urinalysis') || t.contains('stool')) {
      return urine;
    }
    if (_bloodBankTest.hasMatch(test)) {
      return bloodBank;
    }
    if (_coagulationTest.hasMatch(test)) {
      return citrate;
    }
    if (_hematologyTest.hasMatch(test)) {
      return edta;
    }
    if (t.contains('abg') || t.contains('blood gas')) {
      return heparin;
    }
    if (_biochemistryTest.hasMatch(test) || _microbiologyTest.hasMatch(test)) {
      return serum;
    }
    return generic;
  }
}
