import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
export 'vital_entry.dart';

enum ErTriageLevel {
  nonUrgent, // Green (Minor)
  urgent, // Yellow (Urgent/Delayed)
  immediate, // Red (Immediate)
  expectant, // Blue (Expectant)
  deceased; // Black (Deceased)

  String get displayName {
    switch (this) {
      case ErTriageLevel.nonUrgent:
        return 'Green — Minor';
      case ErTriageLevel.urgent:
        return 'Yellow — Urgent / Delayed';
      case ErTriageLevel.immediate:
        return 'Red — Immediate';
      case ErTriageLevel.expectant:
        return 'Blue — Expectant';
      case ErTriageLevel.deceased:
        return 'Black — Deceased';
    }
  }

  String get shortName {
    switch (this) {
      case ErTriageLevel.nonUrgent:
        return 'GREEN';
      case ErTriageLevel.urgent:
        return 'YELLOW';
      case ErTriageLevel.immediate:
        return 'RED';
      case ErTriageLevel.expectant:
        return 'BLUE';
      case ErTriageLevel.deceased:
        return 'BLACK';
    }
  }

  Color get color {
    switch (this) {
      case ErTriageLevel.nonUrgent:
        return const Color(0xFF10B981);
      case ErTriageLevel.urgent:
        return const Color(0xFFF59E0B);
      case ErTriageLevel.immediate:
        return const Color(0xFFEF4444);
      case ErTriageLevel.expectant:
        return const Color(0xFF2563EB);
      case ErTriageLevel.deceased:
        return const Color(0xFF334155);
    }
  }

  IconData get icon {
    switch (this) {
      case ErTriageLevel.nonUrgent:
        return LucideIcons.circleCheckBig;
      case ErTriageLevel.urgent:
        return LucideIcons.triangleAlert;
      case ErTriageLevel.immediate:
        return LucideIcons.siren;
      case ErTriageLevel.expectant:
        return LucideIcons.activity;
      case ErTriageLevel.deceased:
        return LucideIcons.skull;
    }
  }

  static ErTriageLevel? fromString(String? s) {
    if (s == null || s.isEmpty) return null;
    final lower = s.toLowerCase();
    for (final e in ErTriageLevel.values) {
      if (e.name.toLowerCase() == lower || e.shortName.toLowerCase() == lower) {
        return e;
      }
    }
    return null;
  }
}

enum DischargeType {
  dischargeHome,
  referToHospital,
  scheduleOpd,
  scheduledAdmission,
  proceededToAdmission;

  String get displayName {
    switch (this) {
      case DischargeType.dischargeHome:
        return 'Discharged Home';
      case DischargeType.referToHospital:
        return 'Referred to Another Hospital';
      case DischargeType.scheduleOpd:
        return 'OPD Follow-up Scheduled';
      case DischargeType.scheduledAdmission:
        return 'Admission Scheduled';
      case DischargeType.proceededToAdmission:
        return 'Admitted to Hospital';
    }
  }

  static DischargeType fromString(String s) {
    return DischargeType.values.firstWhere(
      (e) => e.name.toLowerCase() == s.toLowerCase(),
      orElse: () => DischargeType.dischargeHome,
    );
  }
}

enum ServiceType {
  opd,
  er,
  admission;

  String get displayName {
    switch (this) {
      case ServiceType.opd:
        return 'OPD Visit';
      case ServiceType.er:
        return 'ER Visit';
      case ServiceType.admission:
        return 'Hospital Admission';
    }
  }

  static ServiceType fromString(String typeStr) {
    return ServiceType.values.firstWhere(
      (e) => e.name.toLowerCase() == typeStr.toLowerCase(),
      orElse: () => ServiceType.opd,
    );
  }
}

class ClinicalService {
  final String id;
  final String patientId;
  final ServiceType type;
  final DateTime timestamp;
  final String? createdBy;

  // Admission details
  final DateTime? admissionDateTime;
  final DateTime? dischargeDateTime;
  final String? wardNumber;
  final String? bedNumber;

  // Relational & workflow variables
  final String? parentEncounterId;
  final bool? isAdmissionScheduled;
  final String? icrcId;
  final String? referredHospitalName;
  final DischargeType? dischargeType;
  final String? followUpEncounterId;
  final bool? isDaycare;
  final bool? isNoShow;
  final String? clinicId;
  final String? clinicName;
  final ErTriageLevel? triageLevel;
  final String? referralSource;
  final String? arrivalMode;
  final String? arrivalMobility;
  final String? accompaniedBy;

  ClinicalService({
    required this.id,
    required this.patientId,
    required this.type,
    required this.timestamp,
    this.createdBy,
    this.admissionDateTime,
    this.dischargeDateTime,
    this.wardNumber,
    this.bedNumber,
    this.parentEncounterId,
    this.isAdmissionScheduled = false,
    this.icrcId,
    this.referredHospitalName,
    this.dischargeType,
    this.followUpEncounterId,
    this.isDaycare = false,
    this.isNoShow = false,
    this.clinicId,
    this.clinicName,
    this.triageLevel,
    this.referralSource,
    this.arrivalMode,
    this.arrivalMobility,
    this.accompaniedBy,
  });

  ClinicalService copyWith({
    String? id,
    String? patientId,
    ServiceType? type,
    DateTime? timestamp,
    String? createdBy,
    DateTime? admissionDateTime,
    DateTime? dischargeDateTime,
    String? wardNumber,
    String? bedNumber,
    String? parentEncounterId,
    bool? isAdmissionScheduled,
    String? icrcId,
    String? referredHospitalName,
    DischargeType? dischargeType,
    String? followUpEncounterId,
    bool? isDaycare,
    bool? isNoShow,
    String? clinicId,
    String? clinicName,
    ErTriageLevel? triageLevel,
    String? referralSource,
    String? arrivalMode,
    String? arrivalMobility,
    String? accompaniedBy,
    bool clearDischargeType = false,
    bool clearFollowUpEncounterId = false,
    bool clearReferredHospitalName = false,
  }) {
    return ClinicalService(
      id: id ?? this.id,
      patientId: patientId ?? this.patientId,
      type: type ?? this.type,
      timestamp: timestamp ?? this.timestamp,
      createdBy: createdBy ?? this.createdBy,
      admissionDateTime: admissionDateTime ?? this.admissionDateTime,
      dischargeDateTime: clearDischargeType
          ? null
          : (dischargeDateTime ?? this.dischargeDateTime),
      wardNumber: wardNumber ?? this.wardNumber,
      bedNumber: bedNumber ?? this.bedNumber,
      parentEncounterId: parentEncounterId ?? this.parentEncounterId,
      isAdmissionScheduled: isAdmissionScheduled ?? this.isAdmissionScheduled,
      icrcId: icrcId ?? this.icrcId,
      referredHospitalName: (clearDischargeType || clearReferredHospitalName)
          ? null
          : (referredHospitalName ?? this.referredHospitalName),
      dischargeType: clearDischargeType
          ? null
          : (dischargeType ?? this.dischargeType),
      followUpEncounterId: clearFollowUpEncounterId
          ? null
          : (followUpEncounterId ?? this.followUpEncounterId),
      isDaycare: isDaycare ?? this.isDaycare,
      isNoShow: isNoShow ?? this.isNoShow,
      clinicId: clinicId ?? this.clinicId,
      clinicName: clinicName ?? this.clinicName,
      triageLevel: triageLevel ?? this.triageLevel,
      referralSource: referralSource ?? this.referralSource,
      arrivalMode: arrivalMode ?? this.arrivalMode,
      arrivalMobility: arrivalMobility ?? this.arrivalMobility,
      accompaniedBy: accompaniedBy ?? this.accompaniedBy,
    );
  }

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'id': id,
      'patientId': patientId,
      'type': type.name,
      'timestamp': timestamp.toIso8601String(),
      'createdBy': createdBy,
      'admissionDateTime': admissionDateTime?.toIso8601String(),
      'dischargeDateTime': dischargeDateTime?.toIso8601String(),
      'wardNumber': wardNumber,
      'bedNumber': bedNumber,
      'parentEncounterId': parentEncounterId,
      'isAdmissionScheduled': isAdmissionScheduled,
      'icrcId': icrcId,
      'referredHospitalName': referredHospitalName,
      'dischargeType': dischargeType?.name,
      'followUpEncounterId': followUpEncounterId,
      'isDaycare': isDaycare,
      'isNoShow': isNoShow,
      'clinicId': clinicId,
      'clinicName': clinicName,
      'triageLevel': triageLevel?.name,
      'referralSource': referralSource,
      'arrivalMode': arrivalMode,
      'arrivalMobility': arrivalMobility,
      'accompaniedBy': accompaniedBy,
    };
    map.removeWhere((key, value) => value == null);
    return map;
  }

  factory ClinicalService.fromMap(Map<String, dynamic> map, {String? docId}) {
    return ClinicalService(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? '',
      type: ServiceType.fromString(map['type'] ?? 'opd'),
      timestamp: map['timestamp'] != null
          ? DateTime.parse(map['timestamp'])
          : DateTime.now(),
      createdBy: map['createdBy'] ?? map['providerId'] ?? map['providerName'],
      admissionDateTime: map['admissionDateTime'] != null
          ? DateTime.parse(map['admissionDateTime'])
          : null,
      dischargeDateTime: map['dischargeDateTime'] != null
          ? DateTime.parse(map['dischargeDateTime'])
          : null,
      wardNumber: map['wardNumber'],
      bedNumber: map['bedNumber'],
      parentEncounterId: map['parentEncounterId'],
      isAdmissionScheduled: map['isAdmissionScheduled'] ?? false,
      icrcId: map['icrcId'],
      referredHospitalName: map['referredHospitalName'],
      dischargeType: map['dischargeType'] != null
          ? DischargeType.fromString(map['dischargeType'])
          : null,
      followUpEncounterId: map['followUpEncounterId'],
      isDaycare: map['isDaycare'] ?? false,
      isNoShow: map['isNoShow'] ?? false,
      clinicId: map['clinicId'],
      clinicName: map['clinicName'],
      triageLevel: ErTriageLevel.fromString(map['triageLevel']),
      referralSource: map['referralSource'],
      arrivalMode: map['arrivalMode'],
      arrivalMobility: map['arrivalMobility'],
      accompaniedBy: map['accompaniedBy'],
    );
  }
}

class LabRequest {
  final String id;
  final String patientId;
  final String encounterId;
  final DateTime timestamp;
  final List<String> tests;
  final bool isCompleted;
  final String? result;
  final Map<String, String> testResults;
  final String? technicianNotes;
  final DateTime? completedAt;
  final List<String> attachments;

  LabRequest({
    required this.id,
    required this.patientId,
    required this.encounterId,
    required this.timestamp,
    required this.tests,
    this.isCompleted = false,
    this.result,
    this.testResults = const {},
    this.technicianNotes,
    this.completedAt,
    this.attachments = const [],
  });

  LabRequest copyWith({
    String? id,
    String? patientId,
    String? encounterId,
    DateTime? timestamp,
    List<String>? tests,
    bool? isCompleted,
    String? result,
    Map<String, String>? testResults,
    String? technicianNotes,
    DateTime? completedAt,
    List<String>? attachments,
  }) {
    return LabRequest(
      id: id ?? this.id,
      patientId: patientId ?? this.patientId,
      encounterId: encounterId ?? this.encounterId,
      timestamp: timestamp ?? this.timestamp,
      tests: tests ?? this.tests,
      isCompleted: isCompleted ?? this.isCompleted,
      result: result ?? this.result,
      testResults: testResults ?? this.testResults,
      technicianNotes: technicianNotes ?? this.technicianNotes,
      completedAt: completedAt ?? this.completedAt,
      attachments: attachments ?? this.attachments,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'timestamp': timestamp.toIso8601String(),
      'tests': tests,
      'isCompleted': isCompleted,
      'result': result,
      'testResults': testResults,
      'technicianNotes': technicianNotes,
      'completedAt': completedAt?.toIso8601String(),
      'attachments': attachments,
    };
  }

  factory LabRequest.fromMap(Map<String, dynamic> map, {String? docId, String? defaultPatientId, String? defaultEncounterId}) {
    return LabRequest(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? defaultPatientId ?? '',
      encounterId: map['encounterId'] ?? defaultEncounterId ?? '',
      timestamp: map['timestamp'] != null
          ? DateTime.parse(map['timestamp'])
          : DateTime.now(),
      tests: List<String>.from(map['tests'] ?? []),
      isCompleted: map['isCompleted'] ?? false,
      result: map['result'],
      testResults: Map<String, String>.from(map['testResults'] ?? {}),
      technicianNotes: map['technicianNotes'],
      completedAt: map['completedAt'] != null
          ? DateTime.parse(map['completedAt'])
          : null,
      attachments: List<String>.from(map['attachments'] ?? []),
    );
  }
}

class RadiologyRequest {
  final String id;
  final String patientId;
  final String encounterId;
  final DateTime timestamp;
  final List<String> tests;
  final bool isCompleted;
  final String? result;
  final String? technicianNotes;
  final DateTime? completedAt;
  final List<String> attachments;

  RadiologyRequest({
    required this.id,
    required this.patientId,
    required this.encounterId,
    required this.timestamp,
    required this.tests,
    this.isCompleted = false,
    this.result,
    this.technicianNotes,
    this.completedAt,
    this.attachments = const [],
  });

  RadiologyRequest copyWith({
    String? id,
    String? patientId,
    String? encounterId,
    DateTime? timestamp,
    List<String>? tests,
    bool? isCompleted,
    String? result,
    String? technicianNotes,
    DateTime? completedAt,
    List<String>? attachments,
  }) {
    return RadiologyRequest(
      id: id ?? this.id,
      patientId: patientId ?? this.patientId,
      encounterId: encounterId ?? this.encounterId,
      timestamp: timestamp ?? this.timestamp,
      tests: tests ?? this.tests,
      isCompleted: isCompleted ?? this.isCompleted,
      result: result ?? this.result,
      technicianNotes: technicianNotes ?? this.technicianNotes,
      completedAt: completedAt ?? this.completedAt,
      attachments: attachments ?? this.attachments,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'timestamp': timestamp.toIso8601String(),
      'tests': tests,
      'isCompleted': isCompleted,
      'result': result,
      'technicianNotes': technicianNotes,
      'completedAt': completedAt?.toIso8601String(),
      'attachments': attachments,
    };
  }

  factory RadiologyRequest.fromMap(Map<String, dynamic> map, {String? docId, String? defaultPatientId, String? defaultEncounterId}) {
    return RadiologyRequest(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? defaultPatientId ?? '',
      encounterId: map['encounterId'] ?? defaultEncounterId ?? '',
      timestamp: map['timestamp'] != null
          ? DateTime.parse(map['timestamp'])
          : DateTime.now(),
      tests: List<String>.from(map['tests'] ?? []),
      isCompleted: map['isCompleted'] ?? false,
      result: map['result'],
      technicianNotes: map['technicianNotes'],
      completedAt: map['completedAt'] != null
          ? DateTime.parse(map['completedAt'])
          : null,
      attachments: List<String>.from(map['attachments'] ?? []),
    );
  }
}

const Map<String, List<String>> labCategories = {
  'Hematology': ['CBC', 'Hb', 'WBC', 'Blood group'],
  'Electrolytes': [
    'Electrolytes (Full Panel)',
    'Sodium (Na+)',
    'Potassium (K+)',
    'Chloride (Cl-)',
    'Bicarbonate (HCO3-)',
    'Calcium (Ca2+)',
    'Magnesium (Mg2+)',
    'Phosphate (PO4)',
  ],
  'Chemistry': [
    'AST',
    'ALT',
    'Amylase',
    'Total Bilirubin',
    'Direct Bilirubin',
    'Random and Fasting Blood Sugar',
    'HbA1c',
    'Creatinine',
    'BUN / Urea',
  ],
  'Coagulation': ['PT', 'PTT', 'INR'],
  'Urine Analysis': ['Urine Analysis'],
  'Stool Analysis': ['Stool Analysis'],
};
