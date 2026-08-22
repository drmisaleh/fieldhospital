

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

  static Gender fromString(String genderStr) {
    return Gender.values.firstWhere(
      (e) => e.name.toLowerCase() == genderStr.toLowerCase(),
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
  });

  String get allergiesDisplay =>
      (allergies != null && allergies!.trim().isNotEmpty) ? allergies!.trim() : 'Unknown';

  bool get hasKnownAllergies => allergies != null && allergies!.trim().isNotEmpty;

  String get ageFormatted => ageString;

  String get ageString {
    final now = DateTime.now();
    if (now.isBefore(dateOfBirth)) return '0 days';

    final years = now.year - dateOfBirth.year;
    final months = now.month - dateOfBirth.month;
    final days = now.day - dateOfBirth.day;

    int adjustedYears = years;
    int adjustedMonths = months;
    if (days < 0) {
      adjustedMonths--;
    }
    if (adjustedMonths < 0) {
      adjustedYears--;
      adjustedMonths += 12;
    }

    if (adjustedYears >= 2) {
      return '$adjustedYears yrs';
    }

    final totalMonths = (now.year - dateOfBirth.year) * 12 + now.month - dateOfBirth.month - (now.day < dateOfBirth.day ? 1 : 0);

    if (totalMonths >= 1) {
      return '$totalMonths mths';
    }

    final totalDays = now.difference(dateOfBirth).inDays;
    return '$totalDays ${totalDays == 1 ? "day" : "days"}';
  }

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
    );
  }

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'id': id,
      'name': name,
      'dateOfBirth': dateOfBirth.toIso8601String(),
      'nationalId': nationalId,
      'gender': gender.name,
      'phoneNumbers': phoneNumbers,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'bloodGroup': bloodGroup,
      'allergies': allergies,
    };
    map.removeWhere((key, value) => value == null);
    return map;
  }

  factory Patient.fromMap(Map<String, dynamic> map, {String? docId}) {
    return Patient(
      id: docId ?? map['id'] ?? '',
      name: map['name'] ?? '',
      dateOfBirth: map['dateOfBirth'] != null 
          ? DateTime.parse(map['dateOfBirth']) 
          : DateTime.now(),
      nationalId: map['nationalId'] ?? '',
      gender: Gender.fromString(map['gender'] ?? 'other'),
      phoneNumbers: List<String>.from(map['phoneNumbers'] ?? []),
      createdAt: map['createdAt'] != null 
          ? DateTime.parse(map['createdAt']) 
          : DateTime.now(),
      updatedAt: map['updatedAt'] != null 
          ? DateTime.parse(map['updatedAt']) 
          : DateTime.now(),
      bloodGroup: map['bloodGroup'],
      allergies: map['allergies'],
    );
  }
}

