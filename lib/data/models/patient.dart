import '../../app/utils/app_datetime_utils.dart';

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
  final String name;
  final DateTime dateOfBirth;
  final String nationalId;
  final Gender gender;
  final List<String> phoneNumbers;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? bloodGroup;
  final String? allergies;

  /// A registered newborn's mother.
  final String? motherPatientId;

  Patient({
    required this.id,
    required this.name,
    required this.dateOfBirth,
    required this.nationalId,
    required this.gender,
    required this.phoneNumbers,
    required this.createdAt,
    required this.updatedAt,
    this.bloodGroup,
    this.allergies,
    this.motherPatientId,
  });

  String get allergiesDisplay =>
      (allergies != null && allergies!.trim().isNotEmpty) ? allergies!.trim() : 'Unknown';

  bool get hasKnownAllergies => allergies != null && allergies!.trim().isNotEmpty;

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
    );
  }

  Patient copyWith({
    String? id,
    String? name,
    DateTime? dateOfBirth,
    String? nationalId,
    Gender? gender,
    List<String>? phoneNumbers,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? bloodGroup,
    String? allergies,
    String? motherPatientId,
  }) {
    return Patient(
      id: id ?? this.id,
      name: name ?? this.name,
      dateOfBirth: dateOfBirth ?? this.dateOfBirth,
      nationalId: nationalId ?? this.nationalId,
      gender: gender ?? this.gender,
      phoneNumbers: phoneNumbers ?? this.phoneNumbers,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      bloodGroup: bloodGroup ?? this.bloodGroup,
      allergies: allergies ?? this.allergies,
      motherPatientId: motherPatientId ?? this.motherPatientId,
    );
  }

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'id': id,
      'name': name,
      'dateOfBirth': AppDateTimeUtils.toDateOnlyIsoRequired(dateOfBirth),
      'nationalId': nationalId,
      'gender': gender.name,
      'phoneNumbers': phoneNumbers,
      'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      'updatedAt': AppDateTimeUtils.toUtcIsoRequired(updatedAt),
      'bloodGroup': bloodGroup,
      'allergies': allergies,
      'motherPatientId': motherPatientId,
    };
    map.removeWhere((key, value) => value == null);
    return map;
  }

  factory Patient.fromMap(Map<String, dynamic> map, {String? docId}) {
    return Patient(
      id: docId ?? map['id'] ?? '',
      name: map['name'] ?? '',
      dateOfBirth: AppDateTimeUtils.parseDateOnlyRequired(map['dateOfBirth']),
      nationalId: map['nationalId'] ?? '',
      gender: Gender.fromString(map['gender'] ?? 'other'),
      phoneNumbers: List<String>.from(map['phoneNumbers'] ?? []),
      createdAt: AppDateTimeUtils.parseToLocalRequired(map['createdAt']),
      updatedAt: AppDateTimeUtils.parseToLocalRequired(map['updatedAt']),
      bloodGroup: map['bloodGroup'],
      allergies: map['allergies'],
      motherPatientId: map['motherPatientId'] ?? map['mother_patient_id'],
    );
  }
}
