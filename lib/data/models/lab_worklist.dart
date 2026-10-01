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
  overdue('Waiting too long'),
  critical('Critical findings'),
  rejected('Rejected / Redraw');

  final String label;

  const LabWorklistFilter(this.label);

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
    return '${order.resultedTests.length} of ${order.tests.length} tests resulted';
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
  all('All Benches'),
  hematology('Hematology'),
  biochemistry('Biochemistry'),
  microbiology('Microbiology / RDT'),
  coagulation('Coagulation'),
  bloodBank('Blood Bank'),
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
  all('All Locations'),
  emergency('ER / Resus'),
  inpatient('Inpatient Wards'),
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

  /// Whether this order has any critical findings or callback documentation.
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

  bool get isCritical =>
      hasCriticalResult ||
      request.criticalCallbackAt != null ||
      request.testResults.values.any((v) =>
          v.toLowerCase().contains('critical') ||
          v.toLowerCase().contains('panic'));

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
      return '$waitedLabel, ${request.resultedTests.length} of ${request.tests.length} tests resulted';
    }
    if (request.isRunning) return '$waitedLabel, running on the bench';
    return '$waitedLabel, ${stage.waitingFor}';
  }

  /// Where the order has got to, for its badge; see [labProgressLabel].
  String get progressLabel => labProgressLabel(request) ?? 'Completed';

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
  bool get isOverdue => !isCompleted && !isRejected && waited > target;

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
    Set<String> criticalActionIds = const {},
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
          hasCriticalResult: criticalActionIds.contains(r.id),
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
  /// the patient, their ICRC id and the tests requested.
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
