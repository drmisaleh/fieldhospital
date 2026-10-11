import '../../app/utils/app_datetime_utils.dart';
import '../services/allergy_check_service.dart';
import 'medical_record_number.dart';
import 'patient_allergy.dart';
import 'patient_identity.dart';

export 'medical_record_number.dart';
export 'patient_identity.dart';

enum Gender {
  male,
  female,
  other;

  String get displayName {
    switch (this) {
      case Gender.male:
        return 'Male';
      case Gender.female:
        return 'Female';
      case Gender.other:
        return 'Other';
    }
  }

  String get symbol {
    switch (this) {
      case Gender.male:
        return 'M';
      case Gender.female:
        return 'F';
      case Gender.other:
        return 'O';
    }
  }

  static Gender fromString(String? value) {
    if (value == null) return Gender.other;
    return Gender.values.firstWhere(
      (e) => e.name.toLowerCase() == value.toLowerCase(),
      orElse: () => Gender.other,
    );
  }
}

class Patient {
  final String id;

  /// The medical record number the database issued (20261223100000): what
  /// a wristband, a label and a clinician say. Null only for a patient not
  /// yet saved. The app never writes it.
  final String? mrn;
  final String name;
  final DateTime dateOfBirth;
  final String nationalId;
  final Gender gender;
  final List<String> phoneNumbers;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// The patient's blood group, "A+" to "O-": the one the whole app shows.
  /// Set by the first grouping the laboratory records and changed only with
  /// a reason (change_patient_blood_group); a client never writes it.
  final String? bloodGroup;

  /// When a later grouping disagreed with [bloodGroup]. Until someone
  /// changes the group with a reason, it is shown flagged.
  final DateTime? bloodGroupDisputedAt;

  bool get bloodGroupDisputed => bloodGroupDisputedAt != null;

  /// The summary of the allergy record, kept by the database
  /// (patient_allergies). Written by a client, it is imported as unverified
  /// rows; the rows are the record.
  final String? allergies;

  /// What an empty allergy list means, and whether any allergy is high
  /// risk. The database keeps these; nothing the app sends changes them.
  final PatientAllergyStatus allergyStatus;
  final bool allergyHighRisk;
  final DateTime? allergyReviewedAt;
  final String? allergyReviewedById;
  final String? allergyReviewedByName;

  /// A registered newborn's mother.
  final String? motherPatientId;

  /// MCI / Disaster sentinels for unidentified casualties
  final bool isUnidentified;
  final bool dobIsEstimated;
  final String? unidentifiedLabel;
  final DateTime? identifiedAt;
  final String? identifiedById;

  /// Where identification stands; null on a patient registered by name.
  /// Set only by the database (20261226200000).
  final PatientIdentityStatus? identityStatus;

  /// Post-MCI record reconciliation & merge tracking
  final bool isMerged;
  final String? mergedIntoId;
  final DateTime? mergedAt;
  final String? mergedById;
  final String? mergeNotes;

  /// Rapid intake & active MCI attribution
  final bool createdViaRapidIntake;
  final String? mciIncidentId;

  /// Auth user UUID or staff identifier who created this patient profile
  final String? createdBy;

  Patient({
    required this.id,
    this.mrn,
    required this.name,
    required this.dateOfBirth,
    required this.nationalId,
    required this.gender,
    required this.phoneNumbers,
    required this.createdAt,
    required this.updatedAt,
    this.bloodGroup,
    this.bloodGroupDisputedAt,
    this.allergies,
    this.allergyStatus = PatientAllergyStatus.unknown,
    this.allergyHighRisk = false,
    this.allergyReviewedAt,
    this.allergyReviewedById,
    this.allergyReviewedByName,
    this.motherPatientId,
    this.isUnidentified = false,
    this.dobIsEstimated = false,
    this.unidentifiedLabel,
    this.identifiedAt,
    this.identifiedById,
    this.identityStatus,
    this.isMerged = false,
    this.mergedIntoId,
    this.mergedAt,
    this.mergedById,
    this.mergeNotes,
    this.createdViaRapidIntake = false,
    this.mciIncidentId,
    this.createdBy,
  });

  /// `MRN 10000011`, the one way a record number is printed.
  String get mrnLabel => MedicalRecordNumber.label(mrn);

  /// Whether a directory search for [query] finds this patient: by name,
  /// national ID, or record number (typed with or without spaces/hyphens).
  bool matchesSearch(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    if (name.toLowerCase().contains(q)) return true;
    if (nationalId.toLowerCase().contains(q)) return true;
    final digits = MedicalRecordNumber.digitsOf(q);
    return digits != null && (mrn?.contains(digits) ?? false);
  }

  String get displayIdentifier =>
      isUnidentified && (unidentifiedLabel?.isNotEmpty ?? false)
          ? '$name ($unidentifiedLabel)'
          : name;

  String get allergiesDisplay =>
      (allergies != null && allergies!.trim().isNotEmpty) ? allergies!.trim() : 'Unknown';

  /// The record names at least one allergy. "NKDA" is a record, but not an
  /// allergy: shown red, it reads as the opposite of what it says.
  bool get hasKnownAllergies => AllergyCheck.entries(allergies).isNotEmpty;

  int get age {
    final now = DateTime.now();
    int age = now.year - dateOfBirth.year;
    if (now.month < dateOfBirth.month ||
        (now.month == dateOfBirth.month && now.day < dateOfBirth.day)) {
      age--;
    }
    return age;
  }

  String get ageFormatted => ageString;

  String get ageString {
    final now = DateTime.now();
    final difference = now.difference(dateOfBirth);
    final days = difference.inDays;

    if (days < 30) {
      return '$days ${days == 1 ? 'day' : 'days'}';
    } else if (days < 365) {
      final months = (days / 30.44).floor();
      return '$months ${months == 1 ? 'month' : 'months'}';
    } else {
      final years = age;
      return '$years ${years == 1 ? 'year' : 'years'}';
    }
  }

  /// Whether the recorded sex leaves a pregnancy possible: female, or other
  /// - where the recorded sex does not settle the anatomy, so every
  /// pregnancy check takes the stricter branch (20261207200000).
  bool get mayBePregnant => gender != Gender.male;

  bool get isPediatric => age < 18;
  bool get isNeonate => DateTime.now().difference(dateOfBirth).inDays <= 28;
  bool get isInfant => age < 1;

  /// Factory constructor to create a new Patient
  factory Patient.create({
    required String name,
    required DateTime dateOfBirth,
    required String nationalId,
    required Gender gender,
    required List<String> phoneNumbers,
    String? bloodGroup,
    String? allergies,
    String? customId,
    String? createdBy,
    bool isUnidentified = false,
    bool dobIsEstimated = false,
    String? unidentifiedLabel,
    bool createdViaRapidIntake = false,
  }) {
    final now = DateTime.now();
    
    return Patient(
      id: customId ?? '',
      name: name,
      dateOfBirth: dateOfBirth,
      nationalId: nationalId,
      gender: gender,
      phoneNumbers: phoneNumbers,
      createdAt: now,
      updatedAt: now,
      bloodGroup: bloodGroup,
      allergies: allergies,
      isUnidentified: isUnidentified,
      dobIsEstimated: dobIsEstimated,
      unidentifiedLabel: unidentifiedLabel,
      createdViaRapidIntake: createdViaRapidIntake,
      createdBy: createdBy,
    );
  }

  Patient copyWith({
    String? id,
    String? mrn,
    String? name,
    DateTime? dateOfBirth,
    String? nationalId,
    Gender? gender,
    List<String>? phoneNumbers,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? bloodGroup,
    String? allergies,
    PatientAllergyStatus? allergyStatus,
    bool? allergyHighRisk,
    DateTime? allergyReviewedAt,
    String? allergyReviewedById,
    String? allergyReviewedByName,
    String? motherPatientId,
    bool? isUnidentified,
    bool? dobIsEstimated,
    String? unidentifiedLabel,
    DateTime? identifiedAt,
    String? identifiedById,
    PatientIdentityStatus? identityStatus,
    bool? isMerged,
    String? mergedIntoId,
    DateTime? mergedAt,
    String? mergedById,
    String? mergeNotes,
    bool? createdViaRapidIntake,
    String? mciIncidentId,
    String? createdBy,
  }) {
    return Patient(
      id: id ?? this.id,
      mrn: mrn ?? this.mrn,
      name: name ?? this.name,
      dateOfBirth: dateOfBirth ?? this.dateOfBirth,
      nationalId: nationalId ?? this.nationalId,
      gender: gender ?? this.gender,
      phoneNumbers: phoneNumbers ?? this.phoneNumbers,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      bloodGroup: bloodGroup ?? this.bloodGroup,
      bloodGroupDisputedAt: bloodGroupDisputedAt,
      allergies: allergies ?? this.allergies,
      allergyStatus: allergyStatus ?? this.allergyStatus,
      allergyHighRisk: allergyHighRisk ?? this.allergyHighRisk,
      allergyReviewedAt: allergyReviewedAt ?? this.allergyReviewedAt,
      allergyReviewedById: allergyReviewedById ?? this.allergyReviewedById,
      allergyReviewedByName: allergyReviewedByName ?? this.allergyReviewedByName,
      motherPatientId: motherPatientId ?? this.motherPatientId,
      isUnidentified: isUnidentified ?? this.isUnidentified,
      dobIsEstimated: dobIsEstimated ?? this.dobIsEstimated,
      unidentifiedLabel: unidentifiedLabel ?? this.unidentifiedLabel,
      identifiedAt: identifiedAt ?? this.identifiedAt,
      identifiedById: identifiedById ?? this.identifiedById,
      identityStatus: identityStatus ?? this.identityStatus,
      isMerged: isMerged ?? this.isMerged,
      mergedIntoId: mergedIntoId ?? this.mergedIntoId,
      mergedAt: mergedAt ?? this.mergedAt,
      mergedById: mergedById ?? this.mergedById,
      mergeNotes: mergeNotes ?? this.mergeNotes,
      createdViaRapidIntake: createdViaRapidIntake ?? this.createdViaRapidIntake,
      mciIncidentId: mciIncidentId ?? this.mciIncidentId,
      createdBy: createdBy ?? this.createdBy,
    );
  }

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'id': id,
      'mrn': mrn,
      'name': name,
      'dateOfBirth': AppDateTimeUtils.toDateOnlyIsoRequired(dateOfBirth),
      'nationalId': nationalId,
      'gender': gender.name,
      'phoneNumbers': phoneNumbers,
      'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      'updatedAt': AppDateTimeUtils.toUtcIsoRequired(updatedAt),
      'bloodGroup': bloodGroup,
      'bloodGroupDisputedAt': AppDateTimeUtils.toUtcIso(bloodGroupDisputedAt),
      'allergies': allergies,
      'allergyStatus': allergyStatus.name,
      'allergyHighRisk': allergyHighRisk,
      'allergyReviewedAt': AppDateTimeUtils.toUtcIso(allergyReviewedAt),
      'allergyReviewedById': allergyReviewedById,
      'allergyReviewedByName': allergyReviewedByName,
      'motherPatientId': motherPatientId,
      'is_unidentified': isUnidentified,
      'dob_is_estimated': dobIsEstimated,
      'unidentified_label': unidentifiedLabel,
      'identified_at': AppDateTimeUtils.toUtcIso(identifiedAt),
      'identified_by_id': identifiedById,
      'identity_status': identityStatus?.wire,
      'is_merged': isMerged,
      'merged_into_id': mergedIntoId,
      'merged_at': AppDateTimeUtils.toUtcIso(mergedAt),
      'merged_by_id': mergedById,
      'merge_notes': mergeNotes,
      'created_via_rapid_intake': createdViaRapidIntake,
      'mci_incident_id': mciIncidentId,
      'created_by': createdBy,
    };
    map.removeWhere((key, value) => value == null);
    return map;
  }

  factory Patient.fromMap(Map<String, dynamic> map, {String? docId}) {
    final rawDob = map['dateOfBirth'] ?? map['date_of_birth'];
    return Patient(
      id: docId ?? map['id'] ?? '',
      mrn: map['mrn'] as String?,
      name: map['name'] ?? '',
      dateOfBirth: rawDob != null
          ? AppDateTimeUtils.parseDateOnlyRequired(rawDob)
          : DateTime(2000, 1, 1),
      nationalId: map['nationalId'] ?? map['national_id'] ?? '',
      gender: Gender.fromString(map['gender'] ?? 'other'),
      phoneNumbers: List<String>.from(
          map['phoneNumbers'] ?? map['phone_numbers'] ?? []),
      createdAt: AppDateTimeUtils.parseToLocalRequired(
          map['createdAt'] ?? map['created_at']),
      updatedAt: AppDateTimeUtils.parseToLocalRequired(
          map['updatedAt'] ?? map['updated_at']),
      bloodGroup: map['bloodGroup'] ?? map['blood_group'],
      bloodGroupDisputedAt: AppDateTimeUtils.parseToLocal(
          map['bloodGroupDisputedAt'] ?? map['blood_group_disputed_at']),
      allergies: map['allergies'],
      allergyStatus: PatientAllergyStatus.fromString(map['allergyStatus'] ?? map['allergy_status']),
      allergyHighRisk: (map['allergyHighRisk'] ?? map['allergy_high_risk']) == true,
      allergyReviewedAt: AppDateTimeUtils.parseToLocal(map['allergyReviewedAt'] ?? map['allergy_reviewed_at']),
      allergyReviewedById: map['allergyReviewedById'] ?? map['allergy_reviewed_by_id'],
      allergyReviewedByName: map['allergyReviewedByName'] ?? map['allergy_reviewed_by_name'],
      motherPatientId: map['motherPatientId'] ?? map['mother_patient_id'],
      isUnidentified:
          map['is_unidentified'] ?? map['isUnidentified'] ?? false,
      dobIsEstimated:
          map['dob_is_estimated'] ?? map['dobIsEstimated'] ?? false,
      unidentifiedLabel: map['unidentified_label'] ?? map['unidentifiedLabel'],
      identifiedAt: AppDateTimeUtils.parseToLocal(
          map['identified_at'] ?? map['identifiedAt']),
      identifiedById: map['identified_by_id'] ?? map['identifiedById'],
      identityStatus: PatientIdentityStatus.fromWire(
          map['identity_status'] ?? map['identityStatus']),
      isMerged: map['is_merged'] ?? map['isMerged'] ?? false,
      mergedIntoId: map['merged_into_id'] ?? map['mergedIntoId'],
      mergedAt: AppDateTimeUtils.parseToLocal(
          map['merged_at'] ?? map['mergedAt']),
      mergedById: map['merged_by_id'] ?? map['mergedById'],
      mergeNotes: map['merge_notes'] ?? map['mergeNotes'],
      createdViaRapidIntake: map['created_via_rapid_intake'] ??
          map['createdViaRapidIntake'] ??
          false,
      mciIncidentId: map['mci_incident_id'] ?? map['mciIncidentId'],
      createdBy: map['created_by'] ?? map['createdBy'],
    );
  }
}
