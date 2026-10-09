import '../../app/utils/app_datetime_utils.dart';

/// The sections of a patient's history (20261229100000).
///
/// Each shows what this hospital recorded beside what was reported. Where
/// the reported part is kept differs: allergies in patient_allergies, past
/// medical history on the problem list (diagnoses, reported_source),
/// immunisations in immunisations, the rest in patient_history_entries.
enum HistorySection {
  allergies('allergies', 'Allergies', 90),
  medications('medications', 'Medications', 90),
  pastMedical('pastMedical', 'Past medical history', 365),
  pastSurgical('pastSurgical', 'Past surgical history', 365),
  transfusions('transfusions', 'Blood transfusions', 365),
  hospitalisations('hospitalisations', 'Hospitalisations', 365),
  immunisations('immunisations', 'Immunisations', 365),
  family('family', 'Family history', 365),
  social('social', 'Social history', 365);

  const HistorySection(this.wire, this.label, this.defaultReviewDays);
  final String wire;
  final String label;

  /// How long a review lasts unless the hospital sets otherwise.
  final int defaultReviewDays;

  /// Whether its reported part is kept in patient_history_entries.
  bool get keepsEntries => switch (this) {
        pastSurgical || transfusions || hospitalisations || family || social || medications => true,
        _ => false,
      };

  /// What "nothing to report" means for it, or null where it cannot be said
  /// here (allergies have NKDA on the allergy record).
  String? get nothingToReportLabel => switch (this) {
        allergies => null,
        medications => 'Takes no regular medicines',
        pastMedical => 'No past medical history',
        pastSurgical => 'No previous operations',
        transfusions => 'Never transfused',
        hospitalisations => 'Never admitted elsewhere',
        immunisations => 'No vaccinations',
        family => 'No family history of note',
        social => 'Nothing of note',
      };

  static HistorySection? fromWire(Object? v) {
    for (final s in values) {
      if (s.wire == v?.toString()) return s;
    }
    return null;
  }
}

/// Who said so.
enum HistorySource {
  patient('patient', 'Patient'),
  relative('relative', 'Relative or carer'),
  referral('referral', 'Referral letter'),
  oldRecords('oldRecords', 'Old records'),
  healthCard('healthCard', 'Health card'),
  other('other', 'Other');

  const HistorySource(this.wire, this.label);
  final String wire;
  final String label;

  static HistorySource fromWire(Object? v) =>
      values.firstWhere((s) => s.wire == v?.toString(), orElse: () => patient);
}

enum HistoryEntryStatus {
  /// Current (still taking, still smokes), or simply on the record.
  active('active'),

  /// Stopped, given up.
  inactive('inactive'),

  /// Struck out.
  enteredInError('enteredInError');

  const HistoryEntryStatus(this.wire);
  final String wire;

  static HistoryEntryStatus fromWire(Object? v) =>
      values.firstWhere((s) => s.wire == v?.toString(), orElse: () => active);
}

/// How well the date of an entry is known.
enum HistoryDatePrecision {
  day('day'),
  month('month'),
  year('year');

  const HistoryDatePrecision(this.wire);
  final String wire;

  static HistoryDatePrecision? fromWire(Object? v) {
    for (final p in values) {
      if (p.wire == v?.toString()) return p;
    }
    return null;
  }
}

/// A field of a section's own details, so one form serves every section.
class HistoryField {
  const HistoryField(this.key, this.label, {this.options = const [], this.isFlag = false, this.isNumber = false});

  final String key;
  final String label;

  /// A choice among these; empty for free text.
  final List<String> options;

  /// A yes/no.
  final bool isFlag;
  final bool isNumber;
}

/// What each entry section asks for: the headline's label, its choices if it
/// is picked from a list, and the details beside it.
class HistorySectionSpec {
  const HistorySectionSpec({
    required this.summaryLabel,
    this.summaryOptions = const [],
    this.fields = const [],
    this.whenLabel = 'When',
    this.statusLabels,
  });

  final String summaryLabel;
  final List<String> summaryOptions;
  final List<HistoryField> fields;
  final String whenLabel;

  /// Labels for active and inactive where the section has both (taking and
  /// stopped); null where every entry simply stands.
  final (String, String)? statusLabels;

  static const routes = ['Oral', 'IV', 'IM', 'Subcutaneous', 'Inhaled', 'Topical', 'Rectal', 'Eye/ear drops', 'Other'];

  static HistorySectionSpec of(HistorySection section) => switch (section) {
        HistorySection.pastSurgical => const HistorySectionSpec(
            summaryLabel: 'Operation',
            fields: [
              HistoryField('place', 'Where'),
              HistoryField('complications', 'Complications'),
            ],
          ),
        HistorySection.transfusions => const HistorySectionSpec(
            summaryLabel: 'Product',
            summaryOptions: ['Whole blood', 'Red cells', 'Plasma', 'Platelets', 'Cryoprecipitate', 'Not known'],
            fields: [
              HistoryField('place', 'Where'),
              HistoryField('reaction', 'Had a reaction', isFlag: true),
              HistoryField('reactionDetails', 'Reaction'),
            ],
          ),
        HistorySection.hospitalisations => const HistorySectionSpec(
            summaryLabel: 'Reason for admission',
            whenLabel: 'Admitted',
            fields: [
              HistoryField('place', 'Where'),
              HistoryField('duration', 'How long'),
            ],
          ),
        HistorySection.family => const HistorySectionSpec(
            summaryLabel: 'Condition',
            whenLabel: 'Diagnosed',
            fields: [
              HistoryField('relation', 'Relative', options: [
                'Mother', 'Father', 'Sister', 'Brother', 'Daughter', 'Son',
                'Grandparent', 'Aunt or uncle', 'Cousin', 'Other',
              ]),
              HistoryField('ageAtOnset', 'Age at onset', isNumber: true),
              HistoryField('deceased', 'Has died', isFlag: true),
            ],
          ),
        HistorySection.social => const HistorySectionSpec(
            summaryLabel: 'Topic',
            summaryOptions: [
              'Tobacco', 'Alcohol', 'Other substances', 'Occupation', 'Living situation',
              'Dependants', 'Displacement', 'Education', 'Physical activity', 'Diet', 'Other',
            ],
            whenLabel: 'Since',
            fields: [
              HistoryField('use', 'Use', options: ['Current', 'Former', 'Never']),
              HistoryField('detail', 'Details'),
            ],
          ),
        HistorySection.medications => const HistorySectionSpec(
            summaryLabel: 'Medicine',
            whenLabel: 'Started',
            statusLabels: ('Taking', 'Stopped'),
            fields: [
              HistoryField('dose', 'Dose'),
              HistoryField('route', 'Route', options: routes),
              HistoryField('frequency', 'How often'),
              HistoryField('indication', 'What for'),
              HistoryField('lastTaken', 'Last taken'),
            ],
          ),
        _ => const HistorySectionSpec(summaryLabel: 'Entry'),
      };
}

/// One reported item of history (patient_history_entries).
class PatientHistoryEntry {
  const PatientHistoryEntry({
    required this.id,
    required this.patientId,
    required this.section,
    required this.summary,
    this.encounterId,
    this.occurredOn,
    this.occurredPrecision,
    this.occurredNote,
    this.source = HistorySource.patient,
    this.status = HistoryEntryStatus.active,
    this.statusReason,
    this.details = const {},
    this.notes,
    this.recordedByName,
    this.recordedAt,
    this.updatedByName,
    this.updatedAt,
  });

  final String id;
  final String patientId;
  final String? encounterId;
  final HistorySection section;
  final String summary;
  final DateTime? occurredOn;
  final HistoryDatePrecision? occurredPrecision;
  final String? occurredNote;
  final HistorySource source;
  final HistoryEntryStatus status;
  final String? statusReason;
  final Map<String, dynamic> details;
  final String? notes;
  final String? recordedByName;
  final DateTime? recordedAt;
  final String? updatedByName;
  final DateTime? updatedAt;

  bool get isStruckOut => status == HistoryEntryStatus.enteredInError;

  String? detail(String key) {
    final v = details[key];
    if (v == null) return null;
    final s = v.toString().trim();
    return s.isEmpty ? null : s;
  }

  bool flag(String key) => details[key] == true;

  /// "2015", "Mar 2015", "12 Mar 2015", or the words given.
  String? get whenLabel {
    final d = occurredOn;
    if (d == null) return occurredNote;
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final text = switch (occurredPrecision) {
      HistoryDatePrecision.year => '${d.year}',
      HistoryDatePrecision.month => '${months[d.month - 1]} ${d.year}',
      _ => '${d.day} ${months[d.month - 1]} ${d.year}',
    };
    return occurredNote == null ? text : '$text ($occurredNote)';
  }

  factory PatientHistoryEntry.fromMap(Map<String, dynamic> map, {String? docId}) => PatientHistoryEntry(
        id: docId ?? map['id']?.toString() ?? '',
        patientId: map['patientId']?.toString() ?? '',
        encounterId: map['encounterId']?.toString(),
        section: HistorySection.fromWire(map['section']) ?? HistorySection.social,
        summary: map['summary']?.toString() ?? '',
        occurredOn: AppDateTimeUtils.parseDateOnly(map['occurredOn']),
        occurredPrecision: HistoryDatePrecision.fromWire(map['occurredPrecision']),
        occurredNote: map['occurredNote']?.toString(),
        source: HistorySource.fromWire(map['source']),
        status: HistoryEntryStatus.fromWire(map['status']),
        statusReason: map['statusReason']?.toString(),
        details: map['details'] is Map ? Map<String, dynamic>.from(map['details'] as Map) : const {},
        notes: map['notes']?.toString(),
        recordedByName: map['recordedByName']?.toString(),
        recordedAt: AppDateTimeUtils.parseToLocal(map['recordedAt']),
        updatedByName: map['updatedByName']?.toString(),
        updatedAt: AppDateTimeUtils.parseToLocal(map['updatedAt']),
      );
}

/// One review of one section (patient_history_reviews).
class PatientHistoryReview {
  const PatientHistoryReview({
    required this.id,
    required this.patientId,
    required this.section,
    required this.reviewedAt,
    this.encounterId,
    this.nothingToReport = false,
    this.reviewedByName,
  });

  final String id;
  final String patientId;
  final String? encounterId;
  final HistorySection section;
  final bool nothingToReport;
  final String? reviewedByName;
  final DateTime reviewedAt;

  /// Null for a row of a section this build does not know.
  static PatientHistoryReview? fromMap(Map<String, dynamic> map, {String? docId}) {
    final section = HistorySection.fromWire(map['section']);
    if (section == null) return null;
    return PatientHistoryReview(
      id: docId ?? map['id']?.toString() ?? '',
      patientId: map['patientId']?.toString() ?? '',
      encounterId: map['encounterId']?.toString(),
      section: section,
      nothingToReport: map['nothingToReport'] == true,
      reviewedByName: map['reviewedByName']?.toString(),
      reviewedAt: AppDateTimeUtils.parseToLocalRequired(map['reviewedAt']),
    );
  }
}

/// How long a review of each section lasts (hospital_settings.history_review_days).
class HistoryReviewPolicy {
  const HistoryReviewPolicy([this._days = const {}]);

  final Map<HistorySection, int> _days;

  int daysFor(HistorySection s) => _days[s] ?? s.defaultReviewDays;

  factory HistoryReviewPolicy.fromJson(Object? raw) {
    final days = <HistorySection, int>{};
    if (raw is Map) {
      for (final e in raw.entries) {
        final s = HistorySection.fromWire(e.key);
        if (s != null && e.value is num) days[s] = (e.value as num).toInt();
      }
    }
    return HistoryReviewPolicy(days);
  }

  Map<String, int> toJson() => {for (final s in HistorySection.values) s.wire: daysFor(s)};
}

enum HistoryReviewState { never, current, due }

/// Where a section's review stands: who last reviewed it and when, and
/// whether that has run out.
class HistorySectionReview {
  const HistorySectionReview({
    required this.section,
    required this.state,
    this.reviewedAt,
    this.reviewedByName,
    this.nothingToReport = false,
    this.encounterId,
  });

  final HistorySection section;
  final HistoryReviewState state;
  final DateTime? reviewedAt;
  final String? reviewedByName;
  final bool nothingToReport;
  final String? encounterId;

  bool get needsReview => state != HistoryReviewState.current;

  /// [reviewedAt] against [days]: due once that many days have passed.
  static HistorySectionReview of(
    HistorySection section, {
    required DateTime now,
    required int days,
    DateTime? reviewedAt,
    String? reviewedByName,
    bool nothingToReport = false,
    String? encounterId,
  }) {
    final state = reviewedAt == null
        ? HistoryReviewState.never
        : now.difference(reviewedAt) >= Duration(days: days)
            ? HistoryReviewState.due
            : HistoryReviewState.current;
    return HistorySectionReview(
      section: section,
      state: state,
      reviewedAt: reviewedAt,
      reviewedByName: reviewedByName,
      nothingToReport: nothingToReport,
      encounterId: encounterId,
    );
  }

  /// Each section's latest review from [reviews], with allergies from the
  /// patient's own stamp.
  static Map<HistorySection, HistorySectionReview> all({
    required Iterable<PatientHistoryReview> reviews,
    required HistoryReviewPolicy policy,
    required DateTime now,
    DateTime? allergyReviewedAt,
    String? allergyReviewedByName,
  }) {
    final latest = <HistorySection, PatientHistoryReview>{};
    for (final r in reviews) {
      final have = latest[r.section];
      if (have == null || r.reviewedAt.isAfter(have.reviewedAt)) latest[r.section] = r;
    }
    return {
      for (final s in HistorySection.values)
        s: s == HistorySection.allergies
            ? of(s, now: now, days: policy.daysFor(s), reviewedAt: allergyReviewedAt, reviewedByName: allergyReviewedByName)
            : of(
                s,
                now: now,
                days: policy.daysFor(s),
                reviewedAt: latest[s]?.reviewedAt,
                reviewedByName: latest[s]?.reviewedByName,
                nothingToReport: latest[s]?.nothingToReport ?? false,
                encounterId: latest[s]?.encounterId,
              ),
    };
  }
}

/// When home medicines are reconciled (medication_reconciliations,
/// 20261229200000).
enum ReconciliationKind {
  admission('admission', 'At admission'),
  discharge('discharge', 'For discharge');

  const ReconciliationKind(this.wire, this.label);
  final String wire;
  final String label;

  /// What may be decided for a home medicine at this point.
  List<ReconciliationDecision> get decisions => switch (this) {
        admission => const [ReconciliationDecision.continueHere, ReconciliationDecision.hold, ReconciliationDecision.stop],
        discharge => const [ReconciliationDecision.resume, ReconciliationDecision.stop],
      };

  static ReconciliationKind fromWire(Object? v) =>
      values.firstWhere((k) => k.wire == v?.toString(), orElse: () => admission);
}

enum ReconciliationDecision {
  /// Carried on as an order here.
  continueHere('continue', 'Continue'),

  /// Not given while in hospital.
  hold('hold', 'Hold'),
  stop('stop', 'Stop'),

  /// Taken again after discharge.
  resume('resume', 'Resume');

  const ReconciliationDecision(this.wire, this.label);
  final String wire;
  final String label;

  static ReconciliationDecision? fromWire(Object? v) {
    for (final d in values) {
      if (d.wire == v?.toString()) return d;
    }
    return null;
  }
}

/// One home medicine as decided.
class ReconciledMedicine {
  const ReconciledMedicine({required this.entryId, required this.medicine, required this.decision, this.note});

  final String entryId;
  final String medicine;
  final ReconciliationDecision decision;
  final String? note;

  Map<String, dynamic> toJson() => {'entryId': entryId, 'decision': decision.wire, if (note != null) 'note': note};

  static ReconciledMedicine? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final d = ReconciliationDecision.fromWire(raw['decision']);
    if (d == null) return null;
    return ReconciledMedicine(
      entryId: raw['entryId']?.toString() ?? '',
      medicine: raw['medicine']?.toString() ?? '',
      decision: d,
      note: raw['note']?.toString(),
    );
  }
}

/// A visit's home medicines gone through, at admission or for discharge.
class MedicationReconciliation {
  const MedicationReconciliation({
    required this.id,
    required this.patientId,
    required this.encounterId,
    required this.kind,
    required this.decisions,
    required this.completedAt,
    this.note,
    this.completedByName,
  });

  final String id;
  final String patientId;
  final String encounterId;
  final ReconciliationKind kind;
  final List<ReconciledMedicine> decisions;
  final String? note;
  final String? completedByName;
  final DateTime completedAt;

  factory MedicationReconciliation.fromMap(Map<String, dynamic> map, {String? docId}) => MedicationReconciliation(
        id: docId ?? map['id']?.toString() ?? '',
        patientId: map['patientId']?.toString() ?? '',
        encounterId: map['encounterId']?.toString() ?? '',
        kind: ReconciliationKind.fromWire(map['kind']),
        decisions: [
          for (final d in (map['decisions'] as List? ?? const [])) ?ReconciledMedicine.fromJson(d),
        ],
        note: map['note']?.toString(),
        completedByName: map['completedByName']?.toString(),
        completedAt: AppDateTimeUtils.parseToLocalRequired(map['completedAt']),
      );

  /// The latest of [kind] among [all], if any.
  static MedicationReconciliation? latest(Iterable<MedicationReconciliation> all, ReconciliationKind kind) {
    MedicationReconciliation? best;
    for (final r in all) {
      if (r.kind == kind && (best == null || r.completedAt.isAfter(best.completedAt))) best = r;
    }
    return best;
  }
}
