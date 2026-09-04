import '../../app/utils/app_datetime_utils.dart';

class AnthropometricMeasurement {
  final String id;
  final String patientId;
  final String? encounterId;
  final DateTime timestamp;
  final double? height; // in cm
  final double? weight; // in kg
  final double? muac; // Mid-Upper Arm Circumference in cm
  final double? headCircumference; // in cm
  final double? waistCircumference; // in cm
  final double? hipCircumference; // in cm
  final double? skinfoldThickness; // in mm
  final String? notes;
  final String? recordedById;
  final String? createdBy;

  AnthropometricMeasurement({
    required this.id,
    required this.patientId,
    this.encounterId,
    required this.timestamp,
    this.height,
    this.weight,
    this.muac,
    this.headCircumference,
    this.waistCircumference,
    this.hipCircumference,
    this.skinfoldThickness,
    this.notes,
    this.recordedById,
    this.createdBy,
  });

  /// Calculates Body Mass Index (BMI) in kg/m²
  double? get bmi {
    if (height != null && weight != null && height! > 0 && weight! > 0) {
      final heightInMeters = height! / 100.0;
      return weight! / (heightInMeters * heightInMeters);
    }
    return null;
  }

  /// Classifies adult BMI into standard WHO risk categories
  String? get bmiCategory {
    final value = bmi;
    if (value == null) return null;
    if (value < 18.5) return 'Underweight';
    if (value < 25.0) return 'Normal weight';
    if (value < 30.0) return 'Overweight';
    return 'Obese';
  }

  /// Classifies Mid-Upper Arm Circumference (MUAC) for acute malnutrition risk
  String? get muacCategory {
    if (muac == null) return null;
    if (muac! < 11.5) return 'SAM (Severe Acute Malnutrition)';
    if (muac! <= 12.5) return 'MAM (Moderate Acute Malnutrition)';
    return 'Normal / Well Nourished';
  }

  /// Calculates Waist-to-Hip Ratio
  double? get waistToHipRatio {
    if (waistCircumference != null &&
        hipCircumference != null &&
        hipCircumference! > 0) {
      return waistCircumference! / hipCircumference!;
    }
    return null;
  }

  AnthropometricMeasurement copyWith({
    String? id,
    String? patientId,
    String? encounterId,
    DateTime? timestamp,
    double? height,
    double? weight,
    double? muac,
    double? headCircumference,
    double? waistCircumference,
    double? hipCircumference,
    double? skinfoldThickness,
    String? notes,
    String? recordedById,
    String? createdBy,
  }) {
    return AnthropometricMeasurement(
      id: id ?? this.id,
      patientId: patientId ?? this.patientId,
      encounterId: encounterId ?? this.encounterId,
      timestamp: timestamp ?? this.timestamp,
      height: height ?? this.height,
      weight: weight ?? this.weight,
      muac: muac ?? this.muac,
      headCircumference: headCircumference ?? this.headCircumference,
      waistCircumference: waistCircumference ?? this.waistCircumference,
      hipCircumference: hipCircumference ?? this.hipCircumference,
      skinfoldThickness: skinfoldThickness ?? this.skinfoldThickness,
      notes: notes ?? this.notes,
      recordedById: recordedById ?? this.recordedById,
      createdBy: createdBy ?? this.createdBy,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'timestamp': AppDateTimeUtils.toUtcIsoRequired(timestamp),
      'height': height,
      'weight': weight,
      'muac': muac,
      'headCircumference': headCircumference,
      'waistCircumference': waistCircumference,
      'hipCircumference': hipCircumference,
      'skinfoldThickness': skinfoldThickness,
      'notes': notes,
      'recordedById': recordedById,
      'createdBy': createdBy,
    };
  }

  factory AnthropometricMeasurement.fromMap(Map<String, dynamic> map, {String? docId}) {
    return AnthropometricMeasurement(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'],
      timestamp: AppDateTimeUtils.parseToLocalRequired(map['timestamp']),
      height: map['height']?.toDouble(),
      weight: map['weight']?.toDouble(),
      muac: map['muac']?.toDouble(),
      headCircumference: map['headCircumference']?.toDouble(),
      waistCircumference: map['waistCircumference']?.toDouble(),
      hipCircumference: map['hipCircumference']?.toDouble(),
      skinfoldThickness: map['skinfoldThickness']?.toDouble(),
      notes: map['notes'],
      recordedById: map['recordedById'] ?? map['recordedBy'] ?? map['createdBy'],
      createdBy: map['createdBy'] ?? map['recordedById'] ?? map['recordedBy'],
    );
  }
}
