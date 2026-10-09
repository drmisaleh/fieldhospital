import 'package:flutter/material.dart';
import '../../app/utils/app_datetime_utils.dart';

enum DiagnosisStage {
  working,
  differential,
  confirmed,
  chronicCondition,
  complication,
  discharge,
  finalDiagnosis,
  ruledOut;

  String get displayName {
    switch (this) {
      case DiagnosisStage.working:
        return 'Working Diagnosis';
      case DiagnosisStage.differential:
        return 'Differential Diagnosis';
      case DiagnosisStage.confirmed:
        return 'Confirmed Diagnosis';
      case DiagnosisStage.chronicCondition:
        return 'Chronic Condition';
      case DiagnosisStage.complication:
        return 'Complication';
      case DiagnosisStage.discharge:
        return 'Discharge Diagnosis';
      case DiagnosisStage.finalDiagnosis:
        return 'Final Diagnosis';
      case DiagnosisStage.ruledOut:
        return 'Ruled Out';
    }
  }

  Color get color {
    switch (this) {
      case DiagnosisStage.working:
        return const Color(0xFFF59E0B); // Amber
      case DiagnosisStage.differential:
        return const Color(0xFF8B5CF6); // Purple
      case DiagnosisStage.confirmed:
        return const Color(0xFF10B981); // Emerald Green
      case DiagnosisStage.chronicCondition:
        return const Color(0xFF0284C7); // Sky Blue
      case DiagnosisStage.complication:
        return const Color(0xFFEF4444); // Red
      case DiagnosisStage.discharge:
        return const Color(0xFF0D9488); // Teal
      case DiagnosisStage.finalDiagnosis:
        return const Color(0xFF059669); // Dark Emerald
      case DiagnosisStage.ruledOut:
        return const Color(0xFF64748B); // Slate Grey
    }
  }

  static DiagnosisStage fromString(String str) {
    final lower = str.trim().toLowerCase();
    for (final val in DiagnosisStage.values) {
      if (val.name.toLowerCase() == lower || val.displayName.toLowerCase() == lower) {
        return val;
      }
    }
    if (lower.contains('work')) return DiagnosisStage.working;
    if (lower.contains('diff')) return DiagnosisStage.differential;
    if (lower.contains('confirm')) return DiagnosisStage.confirmed;
    if (lower.contains('chronic')) return DiagnosisStage.chronicCondition;
    if (lower.contains('complicat')) return DiagnosisStage.complication;
    if (lower.contains('discharge')) return DiagnosisStage.discharge;
    if (lower.contains('final')) return DiagnosisStage.finalDiagnosis;
    if (lower.contains('rule')) return DiagnosisStage.ruledOut;
    return DiagnosisStage.working;
  }
}

enum DiagnosisClinicalStatus {
  active,
  improving,
  resolved,
  cancelled,
  ruledOut;

  String get displayName {
    switch (this) {
      case DiagnosisClinicalStatus.active:
        return 'Active';
      case DiagnosisClinicalStatus.improving:
        return 'Improving';
      case DiagnosisClinicalStatus.resolved:
        return 'Resolved';
      case DiagnosisClinicalStatus.cancelled:
        return 'Cancelled';
      case DiagnosisClinicalStatus.ruledOut:
        return 'Ruled Out';
    }
  }

  Color get color {
    switch (this) {
      case DiagnosisClinicalStatus.active:
        return const Color(0xFFEF4444); // Red
      case DiagnosisClinicalStatus.improving:
        return const Color(0xFF3B82F6); // Blue
      case DiagnosisClinicalStatus.resolved:
        return const Color(0xFF10B981); // Emerald
      case DiagnosisClinicalStatus.cancelled:
        return const Color(0xFF94A3B8); // Slate Light
      case DiagnosisClinicalStatus.ruledOut:
        return const Color(0xFF64748B); // Slate Dark
    }
  }

  static DiagnosisClinicalStatus fromString(String str) {
    final lower = str.trim().toLowerCase();
    for (final val in DiagnosisClinicalStatus.values) {
      if (val.name.toLowerCase() == lower || val.displayName.toLowerCase() == lower) {
        return val;
      }
    }
    if (lower.contains('activ')) return DiagnosisClinicalStatus.active;
    if (lower.contains('improv')) return DiagnosisClinicalStatus.improving;
    if (lower.contains('resolv')) return DiagnosisClinicalStatus.resolved;
    if (lower.contains('cancel')) return DiagnosisClinicalStatus.cancelled;
    if (lower.contains('rule')) return DiagnosisClinicalStatus.ruledOut;
    return DiagnosisClinicalStatus.active;
  }
}

enum DiagnosisScope {
  encounter,
  chronicProblem;

  String get displayName {
    switch (this) {
      case DiagnosisScope.encounter:
        return 'Encounter Diagnosis';
      case DiagnosisScope.chronicProblem:
        return 'Patient Problem List (Chronic)';
    }
  }

  static DiagnosisScope fromString(String str) {
    final lower = str.trim().toLowerCase();
    if (lower.contains('chronic') || lower.contains('problem')) {
      return DiagnosisScope.chronicProblem;
    }
    return DiagnosisScope.encounter;
  }
}

enum DiagnosisPriority {
  primary,
  secondary;

  String get displayName {
    switch (this) {
      case DiagnosisPriority.primary:
        return 'Primary';
      case DiagnosisPriority.secondary:
        return 'Secondary';
    }
  }

  static DiagnosisPriority fromString(String str) {
    final lower = str.trim().toLowerCase();
    if (lower == 'primary' || lower == '1st') return DiagnosisPriority.primary;
    return DiagnosisPriority.secondary;
  }
}

enum DiagnosisSeverity {
  mild,
  moderate,
  severe,
  critical;

  String get displayName {
    switch (this) {
      case DiagnosisSeverity.mild:
        return 'Mild';
      case DiagnosisSeverity.moderate:
        return 'Moderate';
      case DiagnosisSeverity.severe:
        return 'Severe';
      case DiagnosisSeverity.critical:
        return 'Critical';
    }
  }

  Color get color {
    switch (this) {
      case DiagnosisSeverity.mild:
        return const Color(0xFF10B981);
      case DiagnosisSeverity.moderate:
        return const Color(0xFFF59E0B);
      case DiagnosisSeverity.severe:
        return const Color(0xFFF97316);
      case DiagnosisSeverity.critical:
        return const Color(0xFFDC2626);
    }
  }

  static DiagnosisSeverity fromString(String str) {
    final lower = str.trim().toLowerCase();
    for (final val in DiagnosisSeverity.values) {
      if (val.name.toLowerCase() == lower) return val;
    }
    if (lower.contains('crit')) return DiagnosisSeverity.critical;
    if (lower.contains('sev')) return DiagnosisSeverity.severe;
    if (lower.contains('mod')) return DiagnosisSeverity.moderate;
    return DiagnosisSeverity.mild;
  }
}

enum DiagnosisCertainty {
  suspected,
  probable,
  confirmed;

  String get displayName {
    switch (this) {
      case DiagnosisCertainty.suspected:
        return 'Suspected';
      case DiagnosisCertainty.probable:
        return 'Probable';
      case DiagnosisCertainty.confirmed:
        return 'Confirmed';
    }
  }

  static DiagnosisCertainty fromString(String str) {
    final lower = str.trim().toLowerCase();
    for (final val in DiagnosisCertainty.values) {
      if (val.name.toLowerCase() == lower) return val;
    }
    if (lower.contains('suspect')) return DiagnosisCertainty.suspected;
    if (lower.contains('prob')) return DiagnosisCertainty.probable;
    return DiagnosisCertainty.confirmed;
  }
}

class DiagnosisAuditEvent {
  final String eventId;
  final DateTime timestamp;
  final String userId;
  final String userName;
  final String? userRole;
  final String action;
  final String? fromStage;
  final String? toStage;
  final String? fromStatus;
  final String? toStatus;
  final String? note;

  DiagnosisAuditEvent({
    required this.eventId,
    required this.timestamp,
    required this.userId,
    required this.userName,
    this.userRole,
    required this.action,
    this.fromStage,
    this.toStage,
    this.fromStatus,
    this.toStatus,
    this.note,
  });

  Map<String, dynamic> toMap() {
    return {
      'eventId': eventId,
      'timestamp': AppDateTimeUtils.toUtcIsoRequired(timestamp),
      'userId': userId,
      'userName': userName,
      'userRole': userRole,
      'action': action,
      'fromStage': fromStage,
      'toStage': toStage,
      'fromStatus': fromStatus,
      'toStatus': toStatus,
      'note': note,
    };
  }

  factory DiagnosisAuditEvent.fromMap(Map<String, dynamic> map) {
    return DiagnosisAuditEvent(
      eventId: map['eventId'] ?? '',
      timestamp: AppDateTimeUtils.parseToLocalRequired(map['timestamp']),
      userId: map['userId'] ?? '',
      userName: map['userName'] ?? 'Unknown Staff',
      userRole: map['userRole'],
      action: map['action'] ?? 'update',
      fromStage: map['fromStage'],
      toStage: map['toStage'],
      fromStatus: map['fromStatus'],
      toStatus: map['toStatus'],
      note: map['note'],
    );
  }
}

class DiagnosisModel {
  final String id;
  final String patientId;
  final String? encounterId;
  final DiagnosisScope scope;

  // Clinical Details
  final String diagnosisName;
  final String? icd10Code;
  final String? icd10Title;
  final String? snomedCode;
  final String? snomedTitle;
  final String? bodySystem;
  final String? bodySite;
  final String? laterality; // 'left', 'right', 'bilateral', 'unspecified'
  final DiagnosisSeverity severity;
  final DiagnosisCertainty certainty;
  final DiagnosisStage stage;
  final DiagnosisClinicalStatus status;
  final DiagnosisPriority priority;
  final DateTime? onsetDate;
  final DateTime? resolutionDate;

  // Contextual Clinical Information
  final bool isPrimary;
  final List<String> associatedSymptoms;
  final List<String> associatedFindings;
  final List<String> differentialDiagnoses;
  final String? suspectedCause;
  final List<String> complications;
  final String? relatedChronicConditionId;
  final String? notes;

  /// Set when the condition was reported (by the patient, a relative, a
  /// referral letter, old records) rather than diagnosed here: patient,
  /// relative, referral, oldRecords, healthCard, other.
  final String? reportedSource;

  // Audit Metadata
  final String diagnosedById;
  final String diagnosedByName;
  final String? diagnosedByRole;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? resolvedById;
  final String? resolvedByName;
  final DateTime? resolvedAt;
  final List<DiagnosisAuditEvent> history;

  // Problem-Oriented Activity Relationships (References Only)
  final List<String> linkedLabRequestIds;
  final List<String> linkedRadiologyRequestIds;
  final List<String> linkedMedicationOrderIds;
  final List<String> linkedProcedureIds;
  final List<String> linkedConsultationIds;
  final List<String> linkedSurgicalRecordIds;
  final List<String> linkedClinicalEntryIds;

  DiagnosisModel({
    required this.id,
    required this.patientId,
    this.encounterId,
    required this.scope,
    required this.diagnosisName,
    this.icd10Code,
    this.icd10Title,
    this.snomedCode,
    this.snomedTitle,
    this.bodySystem,
    this.bodySite,
    this.laterality,
    this.severity = DiagnosisSeverity.moderate,
    this.certainty = DiagnosisCertainty.confirmed,
    required this.stage,
    required this.status,
    this.priority = DiagnosisPriority.primary,
    this.onsetDate,
    this.resolutionDate,
    this.isPrimary = true,
    this.associatedSymptoms = const [],
    this.associatedFindings = const [],
    this.differentialDiagnoses = const [],
    this.suspectedCause,
    this.complications = const [],
    this.relatedChronicConditionId,
    this.notes,
    this.reportedSource,
    required this.diagnosedById,
    required this.diagnosedByName,
    this.diagnosedByRole,
    required this.createdAt,
    required this.updatedAt,
    this.resolvedById,
    this.resolvedByName,
    this.resolvedAt,
    this.history = const [],
    this.linkedLabRequestIds = const [],
    this.linkedRadiologyRequestIds = const [],
    this.linkedMedicationOrderIds = const [],
    this.linkedProcedureIds = const [],
    this.linkedConsultationIds = const [],
    this.linkedSurgicalRecordIds = const [],
    this.linkedClinicalEntryIds = const [],
  });

  /// Reported history rather than a diagnosis made here.
  bool get isReported => reportedSource != null;

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'scope': scope.name,
      'diagnosisName': diagnosisName,
      'icd10Code': icd10Code,
      'icd10Title': icd10Title,
      'snomedCode': snomedCode,
      'snomedTitle': snomedTitle,
      'bodySystem': bodySystem,
      'bodySite': bodySite,
      'laterality': laterality,
      'severity': severity.name,
      'certainty': certainty.name,
      'stage': stage.name,
      'status': status.name,
      'priority': priority.name,
      'onsetDate': AppDateTimeUtils.toUtcIso(onsetDate),
      'resolutionDate': AppDateTimeUtils.toUtcIso(resolutionDate),
      'isPrimary': isPrimary,
      'associatedSymptoms': associatedSymptoms,
      'associatedFindings': associatedFindings,
      'differentialDiagnoses': differentialDiagnoses,
      'suspectedCause': suspectedCause,
      'complications': complications,
      'relatedChronicConditionId': relatedChronicConditionId,
      'notes': notes,
      'reportedSource': reportedSource,
      'diagnosedById': diagnosedById,
      'diagnosedByName': diagnosedByName,
      'diagnosedByRole': diagnosedByRole,
      'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      'updatedAt': AppDateTimeUtils.toUtcIsoRequired(updatedAt),
      'resolvedById': resolvedById,
      'resolvedByName': resolvedByName,
      'resolvedAt': AppDateTimeUtils.toUtcIso(resolvedAt),
      'history': history.map((e) => e.toMap()).toList(),
      'linkedLabRequestIds': linkedLabRequestIds,
      'linkedRadiologyRequestIds': linkedRadiologyRequestIds,
      'linkedMedicationOrderIds': linkedMedicationOrderIds,
      'linkedProcedureIds': linkedProcedureIds,
      'linkedConsultationIds': linkedConsultationIds,
      'linkedSurgicalRecordIds': linkedSurgicalRecordIds,
      'linkedClinicalEntryIds': linkedClinicalEntryIds,
    };
  }

  factory DiagnosisModel.fromMap(Map<String, dynamic> map, {String? documentId}) {
    return DiagnosisModel(
      id: documentId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'],
      scope: DiagnosisScope.fromString(map['scope'] ?? 'encounter'),
      diagnosisName: map['diagnosisName'] ?? 'Unspecified Diagnosis',
      icd10Code: map['icd10Code'],
      icd10Title: map['icd10Title'],
      snomedCode: map['snomedCode'],
      snomedTitle: map['snomedTitle'],
      bodySystem: map['bodySystem'],
      bodySite: map['bodySite'],
      laterality: map['laterality'],
      severity: DiagnosisSeverity.fromString(map['severity'] ?? 'moderate'),
      certainty: DiagnosisCertainty.fromString(map['certainty'] ?? 'confirmed'),
      stage: DiagnosisStage.fromString(map['stage'] ?? 'working'),
      status: DiagnosisClinicalStatus.fromString(map['status'] ?? 'active'),
      priority: DiagnosisPriority.fromString(map['priority'] ?? 'primary'),
      onsetDate: AppDateTimeUtils.parseToLocal(map['onsetDate']),
      resolutionDate: AppDateTimeUtils.parseToLocal(map['resolutionDate']),
      isPrimary: map['isPrimary'] ?? (map['priority'] == 'primary'),
      associatedSymptoms: List<String>.from(map['associatedSymptoms'] ?? []),
      associatedFindings: List<String>.from(map['associatedFindings'] ?? []),
      differentialDiagnoses: List<String>.from(map['differentialDiagnoses'] ?? []),
      suspectedCause: map['suspectedCause'],
      complications: List<String>.from(map['complications'] ?? []),
      relatedChronicConditionId: map['relatedChronicConditionId'],
      notes: map['notes'],
      reportedSource: map['reportedSource'],
      diagnosedById: map['diagnosedById'] ?? map['authorId'] ?? '',
      diagnosedByName: map['diagnosedByName'] ?? map['authorName'] ?? 'Clinician',
      diagnosedByRole: map['diagnosedByRole'] ?? map['authorRole'],
      createdAt: AppDateTimeUtils.parseToLocalRequired(map['createdAt']),
      updatedAt: AppDateTimeUtils.parseToLocalRequired(map['updatedAt']),
      resolvedById: map['resolvedById'],
      resolvedByName: map['resolvedByName'],
      resolvedAt: AppDateTimeUtils.parseToLocal(map['resolvedAt']),
      history: (map['history'] as List<dynamic>?)
              ?.map((x) => DiagnosisAuditEvent.fromMap(Map<String, dynamic>.from(x)))
              .toList() ??
          [],
      linkedLabRequestIds: List<String>.from(map['linkedLabRequestIds'] ?? []),
      linkedRadiologyRequestIds: List<String>.from(map['linkedRadiologyRequestIds'] ?? []),
      linkedMedicationOrderIds: List<String>.from(map['linkedMedicationOrderIds'] ?? []),
      linkedProcedureIds: List<String>.from(map['linkedProcedureIds'] ?? []),
      linkedConsultationIds: List<String>.from(map['linkedConsultationIds'] ?? []),
      linkedSurgicalRecordIds: List<String>.from(map['linkedSurgicalRecordIds'] ?? []),
      linkedClinicalEntryIds: List<String>.from(map['linkedClinicalEntryIds'] ?? []),
    );
  }

  DiagnosisModel copyWith({
    String? id,
    String? patientId,
    String? encounterId,
    DiagnosisScope? scope,
    String? diagnosisName,
    String? icd10Code,
    String? icd10Title,
    String? snomedCode,
    String? snomedTitle,
    String? bodySystem,
    String? bodySite,
    String? laterality,
    DiagnosisSeverity? severity,
    DiagnosisCertainty? certainty,
    DiagnosisStage? stage,
    DiagnosisClinicalStatus? status,
    DiagnosisPriority? priority,
    DateTime? onsetDate,
    DateTime? resolutionDate,
    bool? isPrimary,
    List<String>? associatedSymptoms,
    List<String>? associatedFindings,
    List<String>? differentialDiagnoses,
    String? suspectedCause,
    List<String>? complications,
    String? relatedChronicConditionId,
    String? notes,
    String? reportedSource,
    String? diagnosedById,
    String? diagnosedByName,
    String? diagnosedByRole,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? resolvedById,
    String? resolvedByName,
    DateTime? resolvedAt,
    List<DiagnosisAuditEvent>? history,
    List<String>? linkedLabRequestIds,
    List<String>? linkedRadiologyRequestIds,
    List<String>? linkedMedicationOrderIds,
    List<String>? linkedProcedureIds,
    List<String>? linkedConsultationIds,
    List<String>? linkedSurgicalRecordIds,
    List<String>? linkedClinicalEntryIds,
  }) {
    return DiagnosisModel(
      id: id ?? this.id,
      patientId: patientId ?? this.patientId,
      encounterId: encounterId ?? this.encounterId,
      scope: scope ?? this.scope,
      diagnosisName: diagnosisName ?? this.diagnosisName,
      icd10Code: icd10Code ?? this.icd10Code,
      icd10Title: icd10Title ?? this.icd10Title,
      snomedCode: snomedCode ?? this.snomedCode,
      snomedTitle: snomedTitle ?? this.snomedTitle,
      bodySystem: bodySystem ?? this.bodySystem,
      bodySite: bodySite ?? this.bodySite,
      laterality: laterality ?? this.laterality,
      severity: severity ?? this.severity,
      certainty: certainty ?? this.certainty,
      stage: stage ?? this.stage,
      status: status ?? this.status,
      priority: priority ?? this.priority,
      onsetDate: onsetDate ?? this.onsetDate,
      resolutionDate: resolutionDate ?? this.resolutionDate,
      isPrimary: isPrimary ?? this.isPrimary,
      associatedSymptoms: associatedSymptoms ?? this.associatedSymptoms,
      associatedFindings: associatedFindings ?? this.associatedFindings,
      differentialDiagnoses: differentialDiagnoses ?? this.differentialDiagnoses,
      suspectedCause: suspectedCause ?? this.suspectedCause,
      complications: complications ?? this.complications,
      relatedChronicConditionId: relatedChronicConditionId ?? this.relatedChronicConditionId,
      notes: notes ?? this.notes,
      reportedSource: reportedSource ?? this.reportedSource,
      diagnosedById: diagnosedById ?? this.diagnosedById,
      diagnosedByName: diagnosedByName ?? this.diagnosedByName,
      diagnosedByRole: diagnosedByRole ?? this.diagnosedByRole,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      resolvedById: resolvedById ?? this.resolvedById,
      resolvedByName: resolvedByName ?? this.resolvedByName,
      resolvedAt: resolvedAt ?? this.resolvedAt,
      history: history ?? this.history,
      linkedLabRequestIds: linkedLabRequestIds ?? this.linkedLabRequestIds,
      linkedRadiologyRequestIds: linkedRadiologyRequestIds ?? this.linkedRadiologyRequestIds,
      linkedMedicationOrderIds: linkedMedicationOrderIds ?? this.linkedMedicationOrderIds,
      linkedProcedureIds: linkedProcedureIds ?? this.linkedProcedureIds,
      linkedConsultationIds: linkedConsultationIds ?? this.linkedConsultationIds,
      linkedSurgicalRecordIds: linkedSurgicalRecordIds ?? this.linkedSurgicalRecordIds,
      linkedClinicalEntryIds: linkedClinicalEntryIds ?? this.linkedClinicalEntryIds,
    );
  }
}
