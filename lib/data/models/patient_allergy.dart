// A patient's allergies as rows (docs/allergy-design.md, phase 2), shaped
// after FHIR AllergyIntolerance. Every enum's .name is what
// public.patient_allergies stores; test/patient_allergy_model_test.dart
// holds each one to the migration's check constraint.

import '../../app/utils/app_datetime_utils.dart';

T _byName<T extends Enum>(List<T> values, Object? name, T fallback) {
  for (final v in values) {
    if (v.name == name) return v;
  }
  return fallback;
}

/// What an empty allergy list means. [hasAllergies] is derived from the
/// rows; the others are said by a clinician.
enum PatientAllergyStatus {
  unknown('Not recorded'),
  nkda('No known drug allergies'),
  hasAllergies('Allergies recorded');

  final String displayName;

  const PatientAllergyStatus(this.displayName);

  static PatientAllergyStatus fromString(Object? value) =>
      _byName(PatientAllergyStatus.values, value, PatientAllergyStatus.unknown);
}

enum AllergyCategory {
  drug('Drug'),
  food('Food'),
  environment('Environmental'),
  material('Material'),
  other('Other');

  final String displayName;

  const AllergyCategory(this.displayName);

  static AllergyCategory fromString(Object? value) =>
      _byName(AllergyCategory.values, value, AllergyCategory.other);
}

/// An allergy is immune-mediated and can be dangerous; an intolerance is a
/// side effect the patient does not want again (nausea on codeine).
enum AllergyType {
  allergy('Allergy'),
  intolerance('Intolerance');

  final String displayName;

  const AllergyType(this.displayName);

  static AllergyType fromString(Object? value) => _byName(AllergyType.values, value, AllergyType.allergy);
}

/// How bad the next reaction could be.
enum AllergyCriticality {
  low('Low'),
  high('High'),
  unableToAssess('Not assessed');

  final String displayName;

  const AllergyCriticality(this.displayName);

  static AllergyCriticality fromString(Object? value) =>
      _byName(AllergyCriticality.values, value, AllergyCriticality.unableToAssess);
}

/// How bad the last reaction was.
enum AllergySeverity {
  mild('Mild'),
  moderate('Moderate'),
  severe('Severe');

  final String displayName;

  const AllergySeverity(this.displayName);

  static AllergySeverity? fromString(Object? value) {
    for (final v in AllergySeverity.values) {
      if (v.name == value) return v;
    }
    return null;
  }
}

enum AllergyReaction {
  anaphylaxis('Anaphylaxis', 'anaphylaxis', isSevere: true),
  angioedema('Angioedema', 'angioedema', isSevere: true),
  bronchospasm('Bronchospasm', 'bronchospasm', isSevere: true),
  hypotension('Hypotension', 'hypotension', isSevere: true),
  urticaria('Urticaria (hives)', 'urticaria'),
  rash('Rash', 'rash'),
  pruritus('Itching', 'pruritus'),
  sjsTen('SJS / TEN', 'SJS/TEN', isSevere: true),
  dress('DRESS', 'DRESS', isSevere: true),
  giUpset('Nausea, vomiting or diarrhoea', 'GI upset'),
  other('Other', 'other reaction');

  final String displayName;

  /// How the summary on patients.allergies writes it.
  final String summaryLabel;

  /// A reaction that makes a match with this allergy a hard stop.
  final bool isSevere;

  const AllergyReaction(this.displayName, this.summaryLabel, {this.isSevere = false});

  static AllergyReaction? fromString(Object? value) {
    for (final v in AllergyReaction.values) {
      if (v.name == value) return v;
    }
    return null;
  }
}

/// Who said so.
enum AllergySource {
  patient('Patient'),
  relative('Relative or carer'),
  clinician('Clinician observed'),
  record('Previous record'),
  legacyImport('Imported from free text');

  final String displayName;

  const AllergySource(this.displayName);

  static AllergySource fromString(Object? value) => _byName(AllergySource.values, value, AllergySource.patient);
}

enum AllergyVerificationStatus {
  unverified('Unverified'),
  confirmed('Confirmed'),
  refuted('Refuted'),
  enteredInError('Entered in error');

  final String displayName;

  const AllergyVerificationStatus(this.displayName);

  static AllergyVerificationStatus fromString(Object? value) =>
      _byName(AllergyVerificationStatus.values, value, AllergyVerificationStatus.unverified);
}

enum AllergyClinicalStatus {
  active('Active'),
  inactive('Inactive'),
  resolved('Resolved');

  final String displayName;

  const AllergyClinicalStatus(this.displayName);

  static AllergyClinicalStatus fromString(Object? value) =>
      _byName(AllergyClinicalStatus.values, value, AllergyClinicalStatus.active);
}

/// One allergy or intolerance on a patient's record.
class PatientAllergy {
  final String id;
  final String patientId;
  final String? encounterId;

  /// The catalog code, or null for one recorded in the words given.
  final String? allergenCode;
  final String substance;
  final AllergyCategory category;
  final AllergyType type;
  final AllergyCriticality criticality;
  final AllergySeverity? severity;
  final List<AllergyReaction> reactions;
  final String? reactionNote;
  final DateTime? onsetDate;
  final String? onsetNote;
  final DateTime? lastOccurrence;
  final AllergySource source;
  final AllergyVerificationStatus verificationStatus;
  final AllergyClinicalStatus clinicalStatus;
  final String? statusReason;
  final String? note;

  /// The free-text entry this was imported from.
  final String? legacyText;
  final DateTime recordedAt;
  final String? recordedById;
  final String? recordedByName;
  final DateTime? verifiedAt;
  final String? verifiedByName;
  final DateTime? updatedAt;
  final List<Map<String, dynamic>> history;

  const PatientAllergy({
    this.id = '',
    required this.patientId,
    this.encounterId,
    this.allergenCode,
    required this.substance,
    this.category = AllergyCategory.other,
    this.type = AllergyType.allergy,
    this.criticality = AllergyCriticality.unableToAssess,
    this.severity,
    this.reactions = const [],
    this.reactionNote,
    this.onsetDate,
    this.onsetNote,
    this.lastOccurrence,
    this.source = AllergySource.patient,
    this.verificationStatus = AllergyVerificationStatus.unverified,
    this.clinicalStatus = AllergyClinicalStatus.active,
    this.statusReason,
    this.note,
    this.legacyText,
    required this.recordedAt,
    this.recordedById,
    this.recordedByName,
    this.verifiedAt,
    this.verifiedByName,
    this.updatedAt,
    this.history = const [],
  });

  bool get isCoded => allergenCode != null;

  /// On the record as far as prescribing is concerned: active, and not
  /// refuted or struck out.
  bool get countsForChecking =>
      clinicalStatus == AllergyClinicalStatus.active &&
      verificationStatus != AllergyVerificationStatus.refuted &&
      verificationStatus != AllergyVerificationStatus.enteredInError;

  /// A history that makes a match a hard stop.
  bool get isSevereHistory =>
      type == AllergyType.allergy &&
      (criticality == AllergyCriticality.high ||
          severity == AllergySeverity.severe ||
          reactions.any((r) => r.isSevere));

  /// Imported from free text and not yet looked at by anyone.
  bool get needsReconciling =>
      source == AllergySource.legacyImport &&
      verificationStatus == AllergyVerificationStatus.unverified &&
      clinicalStatus == AllergyClinicalStatus.active;

  /// Counts towards [PatientAllergyStatus.hasAllergies]: NKDA is about drugs.
  bool get isDrugOrUnknownKind =>
      category == AllergyCategory.drug || category == AllergyCategory.other;

  Map<String, dynamic> toMap() => {
        'id': id,
        'patientId': patientId,
        'encounterId': encounterId,
        'allergenCode': allergenCode,
        'substance': substance,
        'category': category.name,
        'type': type.name,
        'criticality': criticality.name,
        'severity': severity?.name,
        'reactions': [for (final r in reactions) r.name],
        'reactionNote': reactionNote,
        'onsetDate': onsetDate == null ? null : AppDateTimeUtils.toDateOnlyIsoRequired(onsetDate!),
        'onsetNote': onsetNote,
        'lastOccurrence':
            lastOccurrence == null ? null : AppDateTimeUtils.toDateOnlyIsoRequired(lastOccurrence!),
        'source': source.name,
        'verificationStatus': verificationStatus.name,
        'clinicalStatus': clinicalStatus.name,
        'statusReason': statusReason,
        'note': note,
        'legacyText': legacyText,
        'recordedAt': AppDateTimeUtils.toUtcIsoRequired(recordedAt),
        'recordedById': recordedById,
        'recordedByName': recordedByName,
        'verifiedAt': AppDateTimeUtils.toUtcIso(verifiedAt),
        'verifiedByName': verifiedByName,
        'updatedAt': AppDateTimeUtils.toUtcIso(updatedAt),
        'history': history,
      };

  factory PatientAllergy.fromMap(Map<String, dynamic> map, {String? docId}) => PatientAllergy(
        id: docId ?? (map['id'] as String?) ?? '',
        patientId: map['patientId'] as String,
        encounterId: map['encounterId'] as String?,
        allergenCode: map['allergenCode'] as String?,
        substance: (map['substance'] as String?) ?? '',
        category: AllergyCategory.fromString(map['category']),
        type: AllergyType.fromString(map['type']),
        criticality: AllergyCriticality.fromString(map['criticality']),
        severity: AllergySeverity.fromString(map['severity']),
        reactions: [
          for (final r in (map['reactions'] as List?) ?? const [])
            if (AllergyReaction.fromString(r) != null) AllergyReaction.fromString(r)!,
        ],
        reactionNote: map['reactionNote'] as String?,
        onsetDate: map['onsetDate'] == null ? null : AppDateTimeUtils.parseDateOnlyRequired(map['onsetDate']),
        onsetNote: map['onsetNote'] as String?,
        lastOccurrence:
            map['lastOccurrence'] == null ? null : AppDateTimeUtils.parseDateOnlyRequired(map['lastOccurrence']),
        source: AllergySource.fromString(map['source']),
        verificationStatus: AllergyVerificationStatus.fromString(map['verificationStatus']),
        clinicalStatus: AllergyClinicalStatus.fromString(map['clinicalStatus']),
        statusReason: map['statusReason'] as String?,
        note: map['note'] as String?,
        legacyText: map['legacyText'] as String?,
        recordedAt: AppDateTimeUtils.parseToLocal(map['recordedAt']) ?? DateTime.now(),
        recordedById: map['recordedById'] as String?,
        recordedByName: map['recordedByName'] as String?,
        verifiedAt: AppDateTimeUtils.parseToLocal(map['verifiedAt']),
        verifiedByName: map['verifiedByName'] as String?,
        updatedAt: AppDateTimeUtils.parseToLocal(map['updatedAt']),
        history: [
          for (final h in (map['history'] as List?) ?? const [])
            if (h is Map) Map<String, dynamic>.from(h),
        ],
      );

  PatientAllergy copyWith({
    String? id,
    String? patientId,
    String? encounterId,
    String? allergenCode,
    bool clearAllergenCode = false,
    String? substance,
    AllergyCategory? category,
    AllergyType? type,
    AllergyCriticality? criticality,
    AllergySeverity? severity,
    bool clearSeverity = false,
    List<AllergyReaction>? reactions,
    String? reactionNote,
    DateTime? onsetDate,
    String? onsetNote,
    DateTime? lastOccurrence,
    AllergySource? source,
    AllergyVerificationStatus? verificationStatus,
    AllergyClinicalStatus? clinicalStatus,
    String? statusReason,
    String? note,
    DateTime? verifiedAt,
    String? verifiedByName,
    DateTime? updatedAt,
    List<Map<String, dynamic>>? history,
  }) =>
      PatientAllergy(
        id: id ?? this.id,
        patientId: patientId ?? this.patientId,
        encounterId: encounterId ?? this.encounterId,
        allergenCode: clearAllergenCode ? null : (allergenCode ?? this.allergenCode),
        substance: substance ?? this.substance,
        category: category ?? this.category,
        type: type ?? this.type,
        criticality: criticality ?? this.criticality,
        severity: clearSeverity ? null : (severity ?? this.severity),
        reactions: reactions ?? this.reactions,
        reactionNote: reactionNote ?? this.reactionNote,
        onsetDate: onsetDate ?? this.onsetDate,
        onsetNote: onsetNote ?? this.onsetNote,
        lastOccurrence: lastOccurrence ?? this.lastOccurrence,
        source: source ?? this.source,
        verificationStatus: verificationStatus ?? this.verificationStatus,
        clinicalStatus: clinicalStatus ?? this.clinicalStatus,
        statusReason: statusReason ?? this.statusReason,
        note: note ?? this.note,
        legacyText: legacyText,
        recordedAt: recordedAt,
        recordedById: recordedById,
        recordedByName: recordedByName,
        verifiedAt: verifiedAt ?? this.verifiedAt,
        verifiedByName: verifiedByName ?? this.verifiedByName,
        updatedAt: updatedAt ?? this.updatedAt,
        history: history ?? this.history,
      );

  /// "Penicillins (anaphylaxis, rash) [unverified]": one entry of the
  /// summary refresh_patient_allergy_summary writes.
  String get summaryEntry {
    final b = StringBuffer(substance);
    if (reactions.isNotEmpty) b.write(' (${reactions.map((r) => r.summaryLabel).join(', ')})');
    if (type == AllergyType.intolerance) b.write(' [intolerance]');
    if (verificationStatus == AllergyVerificationStatus.unverified) b.write(' [unverified]');
    return b.toString();
  }
}

/// A patient's allergy record as a whole: the status, the review, and the
/// rows. What the banner, the prescribing check and @ALLERGIES@ read.
class PatientAllergyProfile {
  final PatientAllergyStatus status;
  final bool highRisk;
  final DateTime? reviewedAt;
  final String? reviewedByName;

  /// Every row, whatever its state.
  final List<PatientAllergy> entries;

  const PatientAllergyProfile({
    this.status = PatientAllergyStatus.unknown,
    this.highRisk = false,
    this.reviewedAt,
    this.reviewedByName,
    this.entries = const [],
  });

  static const empty = PatientAllergyProfile();

  /// What prescribing checks against, most dangerous first.
  List<PatientAllergy> get active {
    final list = entries.where((a) => a.countsForChecking).toList()
      ..sort((a, b) {
        final c = (b.isSevereHistory ? 1 : 0) - (a.isSevereHistory ? 1 : 0);
        if (c != 0) return c;
        final d = (b.category == AllergyCategory.drug ? 1 : 0) - (a.category == AllergyCategory.drug ? 1 : 0);
        return d != 0 ? d : a.substance.toLowerCase().compareTo(b.substance.toLowerCase());
      });
    return list;
  }

  int get unverifiedCount =>
      active.where((a) => a.verificationStatus == AllergyVerificationStatus.unverified).length;

  int get toReconcileCount => entries.where((a) => a.needsReconciling).length;

  bool get hasDrugAllergy => active.any((a) => a.isDrugOrUnknownKind);

  /// The status the rows imply, whatever was last stored: a drug allergy
  /// on the record is hasAllergies; none, after there were some, is unknown.
  PatientAllergyStatus get effectiveStatus {
    if (hasDrugAllergy) return PatientAllergyStatus.hasAllergies;
    if (status == PatientAllergyStatus.hasAllergies) return PatientAllergyStatus.unknown;
    return status;
  }

  bool get isHighRisk => active.any((a) => a.isSevereHistory) || (entries.isEmpty && highRisk);

  /// The record as a note says it (@ALLERGIES@): each allergy with what it
  /// did and how sure we are, NKDA with when it was checked, or that
  /// nobody has recorded it - never NKDA by default.
  String get noteText {
    final rows = active;
    final parts = <String>[
      if (effectiveStatus == PatientAllergyStatus.nkda)
        'NKDA${reviewedAt == null ? '' : ' (reviewed ${_noteDate(reviewedAt!)})'}',
      for (final a in rows)
        [
          a.substance,
          if (a.reactions.isNotEmpty) ' - ${a.reactions.map((r) => r.displayName.toLowerCase()).join(', ')}',
          ' (${[
            if (a.type == AllergyType.intolerance) 'intolerance',
            if (a.isSevereHistory) 'high risk',
            a.verificationStatus == AllergyVerificationStatus.confirmed ? 'confirmed' : 'unverified',
          ].join(', ')})',
        ].join(),
    ];
    if (parts.isEmpty) return 'Allergy status not recorded';
    return parts.join('; ');
  }

  static String _noteDate(DateTime d) {
    const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final l = d.toLocal();
    return '${l.day} ${m[l.month - 1]} ${l.year}';
  }

  /// The text refresh_patient_allergy_summary keeps on patients.allergies:
  /// high criticality first, then drugs, then by name.
  String? get summaryText {
    final rows = entries.where((a) => a.countsForChecking).toList()
      ..sort((a, b) {
        int rank(bool x) => x ? 0 : 1;
        final c = rank(a.criticality == AllergyCriticality.high) - rank(b.criticality == AllergyCriticality.high);
        if (c != 0) return c;
        final d = rank(a.category == AllergyCategory.drug) - rank(b.category == AllergyCategory.drug);
        return d != 0 ? d : a.substance.compareTo(b.substance);
      });
    final parts = [
      if (effectiveStatus == PatientAllergyStatus.nkda) 'NKDA',
      for (final a in rows) a.summaryEntry,
    ];
    return parts.isEmpty ? null : parts.join('; ');
  }
}
