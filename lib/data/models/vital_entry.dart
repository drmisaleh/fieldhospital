import '../../app/utils/app_datetime_utils.dart';

/// Timing/context of a blood glucose measurement.
enum BloodGlucoseContext {
  fasting,
  preMeal,
  postMeal,
  random,
  bedtime,
  other;

  String get displayName {
    switch (this) {
      case BloodGlucoseContext.fasting:
        return 'Fasting';
      case BloodGlucoseContext.preMeal:
        return 'Pre-meal';
      case BloodGlucoseContext.postMeal:
        return 'Post-meal';
      case BloodGlucoseContext.random:
        return 'Random';
      case BloodGlucoseContext.bedtime:
        return 'Bedtime';
      case BloodGlucoseContext.other:
        return 'Other';
    }
  }
}

class VitalEntry {
  final String id;
  final String patientId;
  final String encounterId;
  final DateTime timestamp;
  final DateTime? updatedAt;
  final String? bloodPressure;
  final int? heartRate;
  final double? temperature;
  final double? weight;
  final int? respiratoryRate;
  final int? spo2;
  final int? painLevel;
  final String? takenBy;
  final String? createdBy;
  final String? respiratoryDistress;
  final String? oxygenSource;
  final double? oxygenFlowRate;
  final String? capillaryRefill;
  final String? consciousLevel;
  final double? bloodGlucoseLevel;
  final BloodGlucoseContext? bloodGlucoseContext;
  final double? urineOutput;

  VitalEntry({
    required this.id,
    required this.patientId,
    required this.encounterId,
    required this.timestamp,
    this.updatedAt,
    this.bloodPressure,
    this.heartRate,
    this.temperature,
    this.weight,
    this.respiratoryRate,
    this.spo2,
    this.painLevel,
    this.takenBy,
    this.createdBy,
    this.respiratoryDistress,
    this.oxygenSource,
    this.oxygenFlowRate,
    this.capillaryRefill,
    this.consciousLevel,
    this.bloodGlucoseLevel,
    this.bloodGlucoseContext,
    this.urineOutput,
  });

  VitalEntry copyWith({
    String? id,
    String? patientId,
    String? encounterId,
    DateTime? timestamp,
    DateTime? updatedAt,
    String? bloodPressure,
    int? heartRate,
    double? temperature,
    double? weight,
    int? respiratoryRate,
    int? spo2,
    int? painLevel,
    String? takenBy,
    String? createdBy,
    String? respiratoryDistress,
    String? oxygenSource,
    double? oxygenFlowRate,
    String? capillaryRefill,
    String? consciousLevel,
    double? bloodGlucoseLevel,
    BloodGlucoseContext? bloodGlucoseContext,
    double? urineOutput,
  }) {
    return VitalEntry(
      id: id ?? this.id,
      patientId: patientId ?? this.patientId,
      encounterId: encounterId ?? this.encounterId,
      timestamp: timestamp ?? this.timestamp,
      updatedAt: updatedAt ?? this.updatedAt,
      bloodPressure: bloodPressure ?? this.bloodPressure,
      heartRate: heartRate ?? this.heartRate,
      temperature: temperature ?? this.temperature,
      weight: weight ?? this.weight,
      respiratoryRate: respiratoryRate ?? this.respiratoryRate,
      spo2: spo2 ?? this.spo2,
      painLevel: painLevel ?? this.painLevel,
      takenBy: takenBy ?? this.takenBy,
      createdBy: createdBy ?? this.createdBy,
      respiratoryDistress: respiratoryDistress ?? this.respiratoryDistress,
      oxygenSource: oxygenSource ?? this.oxygenSource,
      oxygenFlowRate: oxygenFlowRate ?? this.oxygenFlowRate,
      capillaryRefill: capillaryRefill ?? this.capillaryRefill,
      consciousLevel: consciousLevel ?? this.consciousLevel,
      bloodGlucoseLevel: bloodGlucoseLevel ?? this.bloodGlucoseLevel,
      bloodGlucoseContext: bloodGlucoseContext ?? this.bloodGlucoseContext,
      urineOutput: urineOutput ?? this.urineOutput,
    );
  }

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'timestamp': AppDateTimeUtils.toUtcIsoRequired(timestamp),
      'updatedAt': AppDateTimeUtils.toUtcIso(updatedAt),
      'bloodPressure': bloodPressure,
      'heartRate': heartRate,
      'temperature': temperature,
      'weight': weight,
      'respiratoryRate': respiratoryRate,
      'spo2': spo2,
      'painLevel': painLevel,
      'takenBy': takenBy,
      'createdBy': createdBy,
      'respiratoryDistress': respiratoryDistress,
      'oxygenSource': oxygenSource,
      'oxygenFlowRate': oxygenFlowRate,
      'capillaryRefill': capillaryRefill,
      'consciousLevel': consciousLevel,
      'bloodGlucoseLevel': bloodGlucoseLevel,
      'bloodGlucoseContext': bloodGlucoseContext?.name,
      'urineOutput': urineOutput,
    };
    map.removeWhere((key, value) => value == null);
    return map;
  }

  factory VitalEntry.fromMap(Map<String, dynamic> map, {String? docId, String? defaultPatientId, String? defaultEncounterId}) {
    return VitalEntry(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? defaultPatientId ?? '',
      encounterId: map['encounterId'] ?? defaultEncounterId ?? '',
      timestamp: AppDateTimeUtils.parseToLocalRequired(map['timestamp']),
      updatedAt: AppDateTimeUtils.parseToLocal(map['updatedAt']),
      bloodPressure: map['bloodPressure'],
      heartRate: map['heartRate'] != null ? (map['heartRate'] as num).toInt() : null,
      temperature: map['temperature']?.toDouble(),
      weight: map['weight']?.toDouble(),
      respiratoryRate: map['respiratoryRate'] != null ? (map['respiratoryRate'] as num).toInt() : null,
      spo2: map['spo2'] != null ? (map['spo2'] as num).toInt() : null,
      painLevel: map['painLevel'] != null ? (map['painLevel'] as num).toInt() : null,
      takenBy: map['takenBy'] ?? map['createdBy'],
      createdBy: map['createdBy'] ?? map['takenBy'],
      respiratoryDistress: map['respiratoryDistress'],
      oxygenSource: map['oxygenSource'],
      oxygenFlowRate: map['oxygenFlowRate']?.toDouble(),
      capillaryRefill: map['capillaryRefill'],
      consciousLevel: map['consciousLevel'],
      bloodGlucoseLevel: map['bloodGlucoseLevel']?.toDouble(),
      bloodGlucoseContext: map['bloodGlucoseContext'] != null
          ? BloodGlucoseContext.values.firstWhere(
              (e) => e.name == map['bloodGlucoseContext'],
              orElse: () => BloodGlucoseContext.random,
            )
          : null,
      urineOutput: map['urineOutput']?.toDouble(),
    );
  }
}
