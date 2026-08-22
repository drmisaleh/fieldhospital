import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'surgical_record.dart';
import 'medication_models.dart';
export 'surgical_record.dart' show SurgeryStatus;
export 'medication_models.dart';

enum ActionCategory {
  laboratory,
  radiology,
  medication,
  procedure,
  bedsideIntervention,
  consultation,
  surgery,
  monitoring,
  nursingInstruction,
  followUp,
  referral,
  disposition;

  String get displayName {
    switch (this) {
      case ActionCategory.laboratory:
        return 'Laboratory';
      case ActionCategory.radiology:
        return 'Imaging / Radiology';
      case ActionCategory.medication:
        return 'Medication';
      case ActionCategory.procedure:
        return 'Procedure';
      case ActionCategory.bedsideIntervention:
        return 'Bedside Intervention';
      case ActionCategory.consultation:
        return 'Consultation';
      case ActionCategory.surgery:
        return 'Surgery';
      case ActionCategory.monitoring:
        return 'Monitoring';
      case ActionCategory.nursingInstruction:
        return 'Nursing Instructions';
      case ActionCategory.followUp:
        return 'Follow-up';
      case ActionCategory.referral:
        return 'Referral';
      case ActionCategory.disposition:
        return 'Disposition';
    }
  }

  String get collectionName {
    switch (this) {
      case ActionCategory.laboratory:
        return 'laboratory_requests';
      case ActionCategory.radiology:
        return 'radiology_requests';
      case ActionCategory.medication:
        return 'medication_orders';
      case ActionCategory.procedure:
        return 'procedures';
      case ActionCategory.bedsideIntervention:
        return 'bedside_interventions';
      case ActionCategory.consultation:
        return 'consultations';
      case ActionCategory.surgery:
        return 'surgery_requests';
      case ActionCategory.monitoring:
        return 'monitoring_orders';
      case ActionCategory.nursingInstruction:
        return 'nursing_instructions';
      case ActionCategory.followUp:
        return 'follow_up_orders';
      case ActionCategory.referral:
        return 'referrals';
      case ActionCategory.disposition:
        return 'disposition_orders';
    }
  }

  IconData get icon {
    switch (this) {
      case ActionCategory.laboratory:
        return LucideIcons.flaskConical;
      case ActionCategory.radiology:
        return LucideIcons.scanLine;
      case ActionCategory.medication:
        return LucideIcons.pill;
      case ActionCategory.procedure:
        return LucideIcons.wrench;
      case ActionCategory.bedsideIntervention:
        return LucideIcons.stethoscope;
      case ActionCategory.consultation:
        return LucideIcons.userPlus;
      case ActionCategory.surgery:
        return LucideIcons.scissors;
      case ActionCategory.monitoring:
        return LucideIcons.activity;
      case ActionCategory.nursingInstruction:
        return LucideIcons.bandage;
      case ActionCategory.followUp:
        return LucideIcons.calendarClock;
      case ActionCategory.referral:
        return LucideIcons.share2;
      case ActionCategory.disposition:
        return LucideIcons.building2;
    }
  }

  Color get color {
    switch (this) {
      case ActionCategory.laboratory:
        return const Color(0xFF0284C7); // Sky Blue
      case ActionCategory.radiology:
        return const Color(0xFF7C3AED); // Purple
      case ActionCategory.medication:
        return const Color(0xFF059669); // Emerald
      case ActionCategory.procedure:
        return const Color(0xFFD97706); // Amber
      case ActionCategory.bedsideIntervention:
        return const Color(0xFF0891B2); // Cyan
      case ActionCategory.consultation:
        return const Color(0xFF8D5CF6); // Violet
      case ActionCategory.surgery:
        return const Color(0xFFDC2626); // Red
      case ActionCategory.monitoring:
        return const Color(0xFF2563EB); // Royal Blue
      case ActionCategory.nursingInstruction:
        return const Color(0xFFE11D48); // Rose
      case ActionCategory.followUp:
        return const Color(0xFF10B981); // Teal
      case ActionCategory.referral:
        return const Color(0xFF4F46E5); // Indigo
      case ActionCategory.disposition:
        return const Color(0xFF475569); // Slate
    }
  }

  static ActionCategory fromString(String? val) {
    if (val == null || val.isEmpty) return ActionCategory.laboratory;
    final lower = val.toLowerCase();
    for (final c in ActionCategory.values) {
      if (c.name.toLowerCase() == lower ||
          c.collectionName.toLowerCase() == lower ||
          c.displayName.toLowerCase() == lower) {
        return c;
      }
    }
    return ActionCategory.laboratory;
  }
}

enum ActionPriority {
  routine,
  urgent,
  stat,
  emergency;

  String get displayName {
    switch (this) {
      case ActionPriority.routine:
        return 'Routine';
      case ActionPriority.urgent:
        return 'Urgent';
      case ActionPriority.stat:
        return 'STAT';
      case ActionPriority.emergency:
        return 'Emergency';
    }
  }

  Color get color {
    switch (this) {
      case ActionPriority.routine:
        return const Color(0xFF64748B);
      case ActionPriority.urgent:
        return const Color(0xFFF59E0B);
      case ActionPriority.stat:
        return const Color(0xFFEF4444);
      case ActionPriority.emergency:
        return const Color(0xFFB91C1C);
    }
  }

  static ActionPriority fromString(String? val) {
    if (val == null || val.isEmpty) return ActionPriority.routine;
    final lower = val.toLowerCase();
    for (final p in ActionPriority.values) {
      if (p.name.toLowerCase() == lower) return p;
    }
    return ActionPriority.routine;
  }

  int get level {
    switch (this) {
      case ActionPriority.routine:
        return 1;
      case ActionPriority.urgent:
        return 2;
      case ActionPriority.stat:
        return 3;
      case ActionPriority.emergency:
        return 4;
    }
  }

  static ActionPriority fromLevel(int level) {
    switch (level) {
      case 1:
        return ActionPriority.routine;
      case 2:
        return ActionPriority.urgent;
      case 3:
        return ActionPriority.stat;
      case 4:
        return ActionPriority.emergency;
      default:
        return ActionPriority.routine;
    }
  }
}

abstract class ClinicalAction {
  final String id;
  final String patientId;
  final String encounterId;
  final String planId;
  final String? diagnosisId;
  final String requestedBy;
  final String? requestedById;
  final DateTime createdAt;
  final DateTime updatedAt;
  final ActionPriority priority;
  final String status;
  final ActionCategory actionCategory;
  final String title;
  final String? description;

  ClinicalAction({
    required this.id,
    required this.patientId,
    required this.encounterId,
    required this.planId,
    this.diagnosisId,
    required this.requestedBy,
    this.requestedById,
    required this.createdAt,
    required this.updatedAt,
    this.priority = ActionPriority.routine,
    required this.status,
    required this.actionCategory,
    required this.title,
    this.description,
  });

  Map<String, dynamic> toMap();

  bool get isCompleted => [
    'completed',
    'reviewed',
    'discontinued',
    'executed',
    'seen',
    'performed',
    'reported',
  ].contains(status.toLowerCase());
}

// 1. Lab Request Action
class LabActionOrder extends ClinicalAction {
  final List<String> tests;
  final String? specimenSource;
  final String? clinicalNotes;
  final Map<String, String> testResults;
  final String? technicianNotes;
  final DateTime? completedAt;
  final String? result;
  final List<String> attachments;

  LabActionOrder({
    required super.id,
    required super.patientId,
    required super.encounterId,
    required super.planId,
    super.diagnosisId,
    required super.requestedBy,
    super.requestedById,
    required super.createdAt,
    required super.updatedAt,
    super.priority,
    super.status = 'requested',
    required this.tests,
    this.specimenSource,
    this.clinicalNotes,
    this.testResults = const {},
    this.technicianNotes,
    this.completedAt,
    this.result,
    this.attachments = const [],
  }) : super(
         actionCategory: ActionCategory.laboratory,
         title: tests.isEmpty ? 'Laboratory Test' : tests.join(', '),
         description: clinicalNotes ?? specimenSource,
       );

  @override
  bool get isCompleted =>
      ['completed', 'reported'].contains(status.toLowerCase()) ||
      completedAt != null;

  DateTime get timestamp => createdAt;

  @override
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'planId': planId,
      'diagnosisId': diagnosisId,
      'requestedBy': requestedBy,
      'requestedById': requestedById,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'priority': priority.name,
      'status': status,
      'actionCategory': actionCategory.name,
      'tests': tests,
      'specimenSource': specimenSource,
      'clinicalNotes': clinicalNotes,
      'testResults': testResults,
      'technicianNotes': technicianNotes,
      'completedAt': completedAt?.toIso8601String(),
      'result': result,
      'attachments': attachments,
    };
  }

  factory LabActionOrder.fromMap(Map<String, dynamic> map, {String? docId}) {
    return LabActionOrder(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'] ?? '',
      planId: map['planId'] ?? '',
      diagnosisId: map['diagnosisId'],
      requestedBy: map['requestedBy'] ?? 'Clinician',
      requestedById: map['requestedById'],
      createdAt: map['createdAt'] != null
          ? DateTime.parse(map['createdAt'])
          : DateTime.now(),
      updatedAt: map['updatedAt'] != null
          ? DateTime.parse(map['updatedAt'])
          : DateTime.now(),
      priority: ActionPriority.fromString(map['priority']),
      status: map['status'] ?? 'requested',
      tests: List<String>.from(map['tests'] ?? []),
      specimenSource: map['specimenSource'],
      clinicalNotes: map['clinicalNotes'],
      testResults: Map<String, String>.from(map['testResults'] ?? {}),
      technicianNotes: map['technicianNotes'],
      completedAt: map['completedAt'] != null
          ? DateTime.parse(map['completedAt'])
          : null,
      result: map['result'],
      attachments: List<String>.from(map['attachments'] ?? []),
    );
  }
}

// 2. Radiology Request Action
class RadiologyActionOrder extends ClinicalAction {
  final String modality; // X-ray, CT, MRI, Ultrasound, Echocardiography
  final String bodySite;
  final String? clinicalIndication;
  final bool contrast;
  final String? reportSummary;
  final String? technicianNotes;
  final DateTime? completedAt;
  final List<String> tests;
  final List<String> attachments;

  RadiologyActionOrder({
    required super.id,
    required super.patientId,
    required super.encounterId,
    required super.planId,
    super.diagnosisId,
    required super.requestedBy,
    required super.createdAt,
    required super.updatedAt,
    super.priority,
    super.status = 'requested',
    required this.modality,
    required this.bodySite,
    this.clinicalIndication,
    this.contrast = false,
    this.reportSummary,
    this.technicianNotes,
    this.completedAt,
    List<String>? tests,
    this.attachments = const [],
  })  : tests = tests ?? [if (modality.isNotEmpty && bodySite.isNotEmpty) '$modality $bodySite' else modality],
        super(
          actionCategory: ActionCategory.radiology,
          title: '$modality $bodySite${contrast ? ' (with contrast)' : ''}',
          description: clinicalIndication,
        );

  String? get result => reportSummary;

  @override
  bool get isCompleted =>
      ['completed', 'reported'].contains(status.toLowerCase()) ||
      completedAt != null;

  DateTime get timestamp => createdAt;

  @override
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'planId': planId,
      'diagnosisId': diagnosisId,
      'requestedBy': requestedBy,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'priority': priority.name,
      'status': status,
      'actionCategory': actionCategory.name,
      'modality': modality,
      'bodySite': bodySite,
      'clinicalIndication': clinicalIndication,
      'contrast': contrast,
      'reportSummary': reportSummary,
      'technicianNotes': technicianNotes,
      'completedAt': completedAt?.toIso8601String(),
      'tests': tests,
      'attachments': attachments,
    };
  }

  factory RadiologyActionOrder.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    return RadiologyActionOrder(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'] ?? '',
      planId: map['planId'] ?? '',
      diagnosisId: map['diagnosisId'],
      requestedBy: map['requestedBy'] ?? 'Clinician',
      createdAt: map['createdAt'] != null
          ? DateTime.parse(map['createdAt'])
          : DateTime.now(),
      updatedAt: map['updatedAt'] != null
          ? DateTime.parse(map['updatedAt'])
          : DateTime.now(),
      priority: ActionPriority.fromString(map['priority']),
      status: map['status'] ?? 'requested',
      modality: map['modality'] ?? 'X-ray',
      bodySite: map['bodySite'] ?? 'Chest',
      clinicalIndication: map['clinicalIndication'],
      contrast: map['contrast'] ?? false,
      reportSummary: map['reportSummary'] ?? map['result'],
      technicianNotes: map['technicianNotes'],
      completedAt: map['completedAt'] != null
          ? DateTime.parse(map['completedAt'])
          : null,
      tests: map['tests'] != null ? List<String>.from(map['tests']) : null,
      attachments: List<String>.from(map['attachments'] ?? []),
    );
  }
}

// 3. Medication Order Action
class MedicationActionOrder extends ClinicalAction {
  final String
  orderType; // start, stop, hold, resume, increaseDose, reduceDose, changeFrequency, changeRoute
  final String medication;
  final String dose;
  final String route;
  final String frequency;
  final String? duration;
  final String? indication;

  // Embedded MedicationOrder reference or fields
  final MedicationOrder? _underlyingOrder;

  MedicationActionOrder({
    required super.id,
    required super.patientId,
    required super.encounterId,
    required super.planId,
    super.diagnosisId,
    required super.requestedBy,
    super.requestedById,
    required super.createdAt,
    required super.updatedAt,
    super.priority,
    super.status = 'active',
    required this.orderType,
    required this.medication,
    required this.dose,
    required this.route,
    required this.frequency,
    this.duration,
    this.indication,
    MedicationOrder? underlyingOrder,
  })  : _underlyingOrder = underlyingOrder,
        super(
          actionCategory: ActionCategory.medication,
          title:
              '${orderType.toUpperCase()}: $medication $dose $route $frequency',
          description: indication != null ? 'Indication: $indication' : duration,
        );

  MedicationOrder toMedicationOrder() {
    if (_underlyingOrder != null) return _underlyingOrder;
    final parts = dose.split(' ');
    final numericDose = parts.isNotEmpty ? parts.first : dose;
    final unit = parts.length > 1 ? parts.sublist(1).join(' ') : 'mg';

    return MedicationOrder(
      id: id,
      patientId: patientId,
      encounterId: encounterId,
      planId: planId,
      diagnosisId: diagnosisId,
      medicationId: medication,
      medicationName: medication,
      dose: numericDose,
      unit: unit,
      route: route,
      frequency: frequency,
      scheduleType: frequency == 'STAT'
          ? MedicationScheduleType.stat
          : (indication?.toLowerCase().contains('prn') == true || frequency.contains('PRN')
              ? MedicationScheduleType.prn
              : MedicationScheduleType.scheduled),
      duration: duration,
      startAt: createdAt,
      indication: indication,
      priority: priority,
      prescribingClinician: requestedBy,
      prescribingClinicianId: requestedById,
      createdAt: createdAt,
      updatedAt: updatedAt,
      status: MedicationOrderStatus.fromString(status),
    );
  }

  factory MedicationActionOrder.fromMedicationOrder(MedicationOrder order) {
    return MedicationActionOrder(
      id: order.id,
      patientId: order.patientId,
      encounterId: order.encounterId,
      planId: order.planId,
      diagnosisId: order.diagnosisId,
      requestedBy: order.prescribingClinician,
      requestedById: order.prescribingClinicianId,
      createdAt: order.createdAt,
      updatedAt: order.updatedAt,
      priority: order.priority,
      status: order.status.name,
      orderType: (order.parentOrderId != null && order.parentOrderId!.isNotEmpty) ||
              order.version > 1
          ? 'adjust'
          : 'start',
      medication: order.medicationName,
      dose: '${order.dose} ${order.unit}'.trim(),
      route: order.route,
      frequency: order.frequency,
      duration: order.duration,
      indication: order.indication,
      underlyingOrder: order,
    );
  }

  @override
  Map<String, dynamic> toMap() {
    if (_underlyingOrder != null) {
      final map = _underlyingOrder.toMap();
      map['actionCategory'] = actionCategory.name;
      map['orderType'] = orderType;
      map['medication'] = medication;
      map['requestedBy'] = requestedBy;
      map['requestedById'] = requestedById;
      return map;
    }
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'planId': planId,
      'diagnosisId': diagnosisId,
      'requestedBy': requestedBy,
      'requestedById': requestedById,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'priority': priority.name,
      'status': status,
      'actionCategory': actionCategory.name,
      'orderType': orderType,
      'medication': medication,
      'dose': dose,
      'route': route,
      'frequency': frequency,
      'duration': duration,
      'indication': indication,
    };
  }

  factory MedicationActionOrder.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    final medOrder = MedicationOrder.fromMap(map, docId: docId);
    return MedicationActionOrder(
      id: medOrder.id,
      patientId: medOrder.patientId,
      encounterId: medOrder.encounterId,
      planId: medOrder.planId,
      diagnosisId: medOrder.diagnosisId,
      requestedBy: medOrder.prescribingClinician,
      createdAt: medOrder.createdAt,
      updatedAt: medOrder.updatedAt,
      priority: medOrder.priority,
      status: medOrder.status.name,
      orderType: map['orderType'] ??
          ((medOrder.parentOrderId != null && medOrder.parentOrderId!.isNotEmpty) ||
                  medOrder.version > 1
              ? 'adjust'
              : 'start'),
      medication: medOrder.medicationName,
      dose: medOrder.dose.isNotEmpty ? '${medOrder.dose} ${medOrder.unit}'.trim() : (map['dose'] ?? ''),
      route: medOrder.route,
      frequency: medOrder.frequency,
      duration: medOrder.duration,
      indication: medOrder.indication,
      underlyingOrder: medOrder,
    );
  }
}

// 4. Procedure Action
class ProcedureActionOrder extends ClinicalAction {
  final String procedureName;
  final String? indication;
  final bool consentObtained;
  final String? performer;
  final List<String> assistants;
  final String? findings;
  final String? complications;
  final String? outcome;

  ProcedureActionOrder({
    required super.id,
    required super.patientId,
    required super.encounterId,
    required super.planId,
    super.diagnosisId,
    required super.requestedBy,
    required super.createdAt,
    required super.updatedAt,
    super.priority,
    super.status = 'requested',
    required this.procedureName,
    this.indication,
    this.consentObtained = false,
    this.performer,
    this.assistants = const [],
    this.findings,
    this.complications,
    this.outcome,
  }) : super(
         actionCategory: ActionCategory.procedure,
         title: procedureName,
         description: indication,
       );

  @override
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'planId': planId,
      'diagnosisId': diagnosisId,
      'requestedBy': requestedBy,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'priority': priority.name,
      'status': status,
      'actionCategory': actionCategory.name,
      'procedureName': procedureName,
      'indication': indication,
      'consentObtained': consentObtained,
      'performer': performer,
      'assistants': assistants,
      'findings': findings,
      'complications': complications,
      'outcome': outcome,
    };
  }

  factory ProcedureActionOrder.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    return ProcedureActionOrder(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'] ?? '',
      planId: map['planId'] ?? '',
      diagnosisId: map['diagnosisId'],
      requestedBy: map['requestedBy'] ?? 'Clinician',
      createdAt: map['createdAt'] != null
          ? DateTime.parse(map['createdAt'])
          : DateTime.now(),
      updatedAt: map['updatedAt'] != null
          ? DateTime.parse(map['updatedAt'])
          : DateTime.now(),
      priority: ActionPriority.fromString(map['priority']),
      status: map['status'] ?? 'requested',
      procedureName: map['procedureName'] ?? '',
      indication: map['indication'],
      consentObtained: map['consentObtained'] ?? false,
      performer: map['performer'],
      assistants: List<String>.from(map['assistants'] ?? []),
      findings: map['findings'],
      complications: map['complications'],
      outcome: map['outcome'],
    );
  }
}

// 5. Bedside Intervention Action
class BedsideActionOrder extends ClinicalAction {
  final String interventionName;
  final String? instructions;
  final DateTime? completedAt;

  BedsideActionOrder({
    required super.id,
    required super.patientId,
    required super.encounterId,
    required super.planId,
    super.diagnosisId,
    required super.requestedBy,
    required super.createdAt,
    required super.updatedAt,
    super.priority,
    super.status = 'ordered',
    required this.interventionName,
    this.instructions,
    this.completedAt,
  }) : super(
         actionCategory: ActionCategory.bedsideIntervention,
         title: interventionName,
         description: instructions,
       );

  @override
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'planId': planId,
      'diagnosisId': diagnosisId,
      'requestedBy': requestedBy,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'priority': priority.name,
      'status': status,
      'actionCategory': actionCategory.name,
      'interventionName': interventionName,
      'instructions': instructions,
      'completedAt': completedAt?.toIso8601String(),
    };
  }

  factory BedsideActionOrder.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    return BedsideActionOrder(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'] ?? '',
      planId: map['planId'] ?? '',
      diagnosisId: map['diagnosisId'],
      requestedBy: map['requestedBy'] ?? 'Clinician',
      createdAt: map['createdAt'] != null
          ? DateTime.parse(map['createdAt'])
          : DateTime.now(),
      updatedAt: map['updatedAt'] != null
          ? DateTime.parse(map['updatedAt'])
          : DateTime.now(),
      priority: ActionPriority.fromString(map['priority']),
      status: map['status'] ?? 'ordered',
      interventionName: map['interventionName'] ?? '',
      instructions: map['instructions'],
      completedAt: map['completedAt'] != null
          ? DateTime.parse(map['completedAt'])
          : null,
    );
  }
}

// 6. Consultation Action
class ConsultationActionOrder extends ClinicalAction {
  final String specialty;
  final String reason;
  final String urgency;
  final String? consultantNotes;

  ConsultationActionOrder({
    required super.id,
    required super.patientId,
    required super.encounterId,
    required super.planId,
    super.diagnosisId,
    required super.requestedBy,
    required super.createdAt,
    required super.updatedAt,
    super.priority,
    super.status = 'requested',
    required this.specialty,
    required this.reason,
    this.urgency = 'routine',
    this.consultantNotes,
  }) : super(
         actionCategory: ActionCategory.consultation,
         title: 'Consultation: $specialty',
         description: reason,
       );

  @override
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'planId': planId,
      'diagnosisId': diagnosisId,
      'requestedBy': requestedBy,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'priority': priority.name,
      'status': status,
      'actionCategory': actionCategory.name,
      'specialty': specialty,
      'reason': reason,
      'urgency': urgency,
      'consultantNotes': consultantNotes,
    };
  }

  factory ConsultationActionOrder.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    return ConsultationActionOrder(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'] ?? '',
      planId: map['planId'] ?? '',
      diagnosisId: map['diagnosisId'],
      requestedBy: map['requestedBy'] ?? 'Clinician',
      createdAt: map['createdAt'] != null
          ? DateTime.parse(map['createdAt'])
          : DateTime.now(),
      updatedAt: map['updatedAt'] != null
          ? DateTime.parse(map['updatedAt'])
          : DateTime.now(),
      priority: ActionPriority.fromString(map['priority']),
      status: map['status'] ?? 'requested',
      specialty: map['specialty'] ?? '',
      reason: map['reason'] ?? '',
      urgency: map['urgency'] ?? 'routine',
      consultantNotes: map['consultantNotes'],
    );
  }
}

// 7. Multi-Source Perioperative Records & Surgery Action
class AnesthesiaRecord {
  final String? providerName;
  final String? technicianName;
  final String? anesthesiaType;
  final String? asaScore;
  final String? airwayAssessment;
  final String? preOpNotes;
  final String? intraOpNotes;
  final DateTime? completedAt;
  final String? completedBy;

  const AnesthesiaRecord({
    this.providerName,
    this.technicianName,
    this.anesthesiaType,
    this.asaScore,
    this.airwayAssessment,
    this.preOpNotes,
    this.intraOpNotes,
    this.completedAt,
    this.completedBy,
  });

  bool get isCompleted =>
      completedAt != null ||
      (providerName != null && providerName!.trim().isNotEmpty);

  Map<String, dynamic> toMap() {
    return {
      'providerName': providerName,
      'technicianName': technicianName,
      'anesthesiaType': anesthesiaType,
      'asaScore': asaScore,
      'airwayAssessment': airwayAssessment,
      'preOpNotes': preOpNotes,
      'intraOpNotes': intraOpNotes,
      'completedAt': completedAt?.toIso8601String(),
      'completedBy': completedBy,
    };
  }

  factory AnesthesiaRecord.fromMap(Map<String, dynamic> map) {
    return AnesthesiaRecord(
      providerName: map['providerName'] ?? map['anesthesiaDoctor'],
      technicianName: map['technicianName'] ?? map['anesthesiaTechnician'],
      anesthesiaType: map['anesthesiaType'],
      asaScore: map['asaScore'],
      airwayAssessment: map['airwayAssessment'],
      preOpNotes: map['preOpNotes'],
      intraOpNotes: map['intraOpNotes'],
      completedAt: map['completedAt'] != null
          ? DateTime.tryParse(map['completedAt'])
          : null,
      completedBy: map['completedBy'],
    );
  }

  AnesthesiaRecord copyWith({
    String? providerName,
    String? technicianName,
    String? anesthesiaType,
    String? asaScore,
    String? airwayAssessment,
    String? preOpNotes,
    String? intraOpNotes,
    DateTime? completedAt,
    String? completedBy,
  }) {
    return AnesthesiaRecord(
      providerName: providerName ?? this.providerName,
      technicianName: technicianName ?? this.technicianName,
      anesthesiaType: anesthesiaType ?? this.anesthesiaType,
      asaScore: asaScore ?? this.asaScore,
      airwayAssessment: airwayAssessment ?? this.airwayAssessment,
      preOpNotes: preOpNotes ?? this.preOpNotes,
      intraOpNotes: intraOpNotes ?? this.intraOpNotes,
      completedAt: completedAt ?? this.completedAt,
      completedBy: completedBy ?? this.completedBy,
    );
  }
}

class NursingRecord {
  final String? scrubNurse;
  final String? circulatingNurse;
  final DateTime? timeIn;
  final DateTime? incisionTime;
  final DateTime? closureTime;
  final DateTime? timeOut;
  final bool whoChecklistDone;
  final bool countsCorrect;
  final String? nursingNotes;
  final DateTime? completedAt;
  final String? completedBy;

  const NursingRecord({
    this.scrubNurse,
    this.circulatingNurse,
    this.timeIn,
    this.incisionTime,
    this.closureTime,
    this.timeOut,
    this.whoChecklistDone = false,
    this.countsCorrect = true,
    this.nursingNotes,
    this.completedAt,
    this.completedBy,
  });

  bool get isCompleted =>
      completedAt != null ||
      (scrubNurse != null && scrubNurse!.trim().isNotEmpty) ||
      (circulatingNurse != null && circulatingNurse!.trim().isNotEmpty);

  Map<String, dynamic> toMap() {
    return {
      'scrubNurse': scrubNurse,
      'circulatingNurse': circulatingNurse,
      'timeIn': timeIn?.toIso8601String(),
      'incisionTime': incisionTime?.toIso8601String(),
      'closureTime': closureTime?.toIso8601String(),
      'timeOut': timeOut?.toIso8601String(),
      'whoChecklistDone': whoChecklistDone,
      'countsCorrect': countsCorrect,
      'nursingNotes': nursingNotes,
      'completedAt': completedAt?.toIso8601String(),
      'completedBy': completedBy,
    };
  }

  factory NursingRecord.fromMap(Map<String, dynamic> map) {
    return NursingRecord(
      scrubNurse: map['scrubNurse'],
      circulatingNurse: map['circulatingNurse'],
      timeIn: map['timeIn'] != null ? DateTime.tryParse(map['timeIn']) : null,
      incisionTime: map['incisionTime'] != null
          ? DateTime.tryParse(map['incisionTime'])
          : null,
      closureTime: map['closureTime'] != null
          ? DateTime.tryParse(map['closureTime'])
          : null,
      timeOut: map['timeOut'] != null
          ? DateTime.tryParse(map['timeOut'])
          : null,
      whoChecklistDone: map['whoChecklistDone'] ?? false,
      countsCorrect: map['countsCorrect'] ?? true,
      nursingNotes: map['nursingNotes'],
      completedAt: map['completedAt'] != null
          ? DateTime.tryParse(map['completedAt'])
          : null,
      completedBy: map['completedBy'],
    );
  }

  NursingRecord copyWith({
    String? scrubNurse,
    String? circulatingNurse,
    DateTime? timeIn,
    DateTime? incisionTime,
    DateTime? closureTime,
    DateTime? timeOut,
    bool? whoChecklistDone,
    bool? countsCorrect,
    String? nursingNotes,
    DateTime? completedAt,
    String? completedBy,
  }) {
    return NursingRecord(
      scrubNurse: scrubNurse ?? this.scrubNurse,
      circulatingNurse: circulatingNurse ?? this.circulatingNurse,
      timeIn: timeIn ?? this.timeIn,
      incisionTime: incisionTime ?? this.incisionTime,
      closureTime: closureTime ?? this.closureTime,
      timeOut: timeOut ?? this.timeOut,
      whoChecklistDone: whoChecklistDone ?? this.whoChecklistDone,
      countsCorrect: countsCorrect ?? this.countsCorrect,
      nursingNotes: nursingNotes ?? this.nursingNotes,
      completedAt: completedAt ?? this.completedAt,
      completedBy: completedBy ?? this.completedBy,
    );
  }
}

class OperativeReport {
  final String? primarySurgeon;
  final String? assistantSurgeon;
  final String? patientPosition;
  final String? preOpDiagnosis;
  final String? postOpDiagnosis;
  final String? procedureDescription;
  final String? findings;
  final String? specimens;
  final int? estimatedBloodLossMl;
  final String? postOpPlan;
  final String? surgicalNotes;
  final DateTime? completedAt;
  final String? completedBy;

  const OperativeReport({
    this.primarySurgeon,
    this.assistantSurgeon,
    this.patientPosition,
    this.preOpDiagnosis,
    this.postOpDiagnosis,
    this.procedureDescription,
    this.findings,
    this.specimens,
    this.estimatedBloodLossMl,
    this.postOpPlan,
    this.surgicalNotes,
    this.completedAt,
    this.completedBy,
  });

  bool get isCompleted =>
      completedAt != null ||
      (procedureDescription != null && procedureDescription!.trim().isNotEmpty) ||
      (postOpDiagnosis != null && postOpDiagnosis!.trim().isNotEmpty);

  Map<String, dynamic> toMap() {
    return {
      'primarySurgeon': primarySurgeon,
      'assistantSurgeon': assistantSurgeon,
      'patientPosition': patientPosition,
      'preOpDiagnosis': preOpDiagnosis,
      'postOpDiagnosis': postOpDiagnosis,
      'procedureDescription': procedureDescription,
      'findings': findings,
      'specimens': specimens,
      'estimatedBloodLossMl': estimatedBloodLossMl,
      'postOpPlan': postOpPlan,
      'surgicalNotes': surgicalNotes,
      'completedAt': completedAt?.toIso8601String(),
      'completedBy': completedBy,
    };
  }

  factory OperativeReport.fromMap(Map<String, dynamic> map) {
    return OperativeReport(
      primarySurgeon: map['primarySurgeon'] ??
          map['operatingSurgeon'] ??
          map['surgeonName'],
      assistantSurgeon: map['assistantSurgeon'],
      patientPosition: map['patientPosition'],
      preOpDiagnosis: map['preOpDiagnosis'],
      postOpDiagnosis: map['postOpDiagnosis'],
      procedureDescription: map['procedureDescription'],
      findings: map['findings'],
      specimens: map['specimens'],
      estimatedBloodLossMl: map['estimatedBloodLossMl'],
      postOpPlan: map['postOpPlan'],
      surgicalNotes: map['surgicalNotes'],
      completedAt: map['completedAt'] != null
          ? DateTime.tryParse(map['completedAt'])
          : null,
      completedBy: map['completedBy'],
    );
  }

  OperativeReport copyWith({
    String? primarySurgeon,
    String? assistantSurgeon,
    String? patientPosition,
    String? preOpDiagnosis,
    String? postOpDiagnosis,
    String? procedureDescription,
    String? findings,
    String? specimens,
    int? estimatedBloodLossMl,
    String? postOpPlan,
    String? surgicalNotes,
    DateTime? completedAt,
    String? completedBy,
  }) {
    return OperativeReport(
      primarySurgeon: primarySurgeon ?? this.primarySurgeon,
      assistantSurgeon: assistantSurgeon ?? this.assistantSurgeon,
      patientPosition: patientPosition ?? this.patientPosition,
      preOpDiagnosis: preOpDiagnosis ?? this.preOpDiagnosis,
      postOpDiagnosis: postOpDiagnosis ?? this.postOpDiagnosis,
      procedureDescription:
          procedureDescription ?? this.procedureDescription,
      findings: findings ?? this.findings,
      specimens: specimens ?? this.specimens,
      estimatedBloodLossMl:
          estimatedBloodLossMl ?? this.estimatedBloodLossMl,
      postOpPlan: postOpPlan ?? this.postOpPlan,
      surgicalNotes: surgicalNotes ?? this.surgicalNotes,
      completedAt: completedAt ?? this.completedAt,
      completedBy: completedBy ?? this.completedBy,
    );
  }
}

class SurgeryActionOrder extends ClinicalAction {
  final String procedureName;
  final String urgency;
  final DateTime? preferredDate;
  final String? operatingRoom;
  final String? operatingRoomBooking;
  final bool consentObtained;
  final bool isTimeTBD;
  final String? cancelReason;
  final String? postponementReason;
  final List<String> attachments;

  // Multi-Source Perioperative Records
  final AnesthesiaRecord? anesthesiaRecord;
  final NursingRecord? nursingRecord;
  final OperativeReport? operativeReport;

  // Perioperative Workflow Milestones & Notes
  final DateTime? calledAt;
  final DateTime? preOpCheckedInAt;
  final DateTime? wheelsInAt;
  final DateTime? pacuArrivedAt;
  final DateTime? dischargedAt;
  final String? preOpNotes;
  final String? pacuNotes;
  final String? dischargeNotes;

  SurgeryActionOrder({
    required super.id,
    required super.patientId,
    required super.encounterId,
    required super.planId,
    super.diagnosisId,
    required super.requestedBy,
    required super.createdAt,
    required super.updatedAt,
    super.priority,
    super.status = 'pending',
    required this.procedureName,
    this.urgency = 'urgent',
    this.preferredDate,
    this.operatingRoom,
    this.operatingRoomBooking,
    this.consentObtained = false,
    this.isTimeTBD = false,
    this.cancelReason,
    this.postponementReason,
    this.attachments = const [],
    this.anesthesiaRecord,
    this.nursingRecord,
    this.operativeReport,
    this.calledAt,
    this.preOpCheckedInAt,
    this.wheelsInAt,
    this.pacuArrivedAt,
    this.dischargedAt,
    this.preOpNotes,
    this.pacuNotes,
    this.dischargeNotes,
    // Helper constructor parameters mapped to sub-records
    String? operatingSurgeon,
    String? assistantSurgeon,
    String? preOpDiagnosis,
    String? postOpDiagnosis,
    String? patientPosition,
    String? findings,
    String? procedureDescription,
    String? surgicalNotes,
    String? postOpPlan,
    String? anesthesiaDoctor,
    String? anesthesiaTechnician,
    String? anesthesiaType,
    String? scrubNurse,
    String? circulatingNurse,
  }) : super(
         actionCategory: ActionCategory.surgery,
         title: 'Surgical Request: $procedureName',
         description:
             'Surgeon: ${(operativeReport?.primarySurgeon ?? operatingSurgeon ?? "TBD (Day of Surgery)")}${isTimeTBD ? " • Time: TBD (Queue)" : ""} | Urgency: $urgency',
       );

  // Helper Accessors
  String? get operationName => procedureName;
  String get surgeonName =>
      operativeReport?.primarySurgeon ?? 'TBD (Day of Surgery)';
  String? get operatingSurgeon => operativeReport?.primarySurgeon;
  String? get assistantSurgeon => operativeReport?.assistantSurgeon;
  String? get preOpDiagnosis => operativeReport?.preOpDiagnosis;
  String? get postOpDiagnosis => operativeReport?.postOpDiagnosis;
  String? get patientPosition => operativeReport?.patientPosition;
  String? get procedureDescription => operativeReport?.procedureDescription;
  String? get findings => operativeReport?.findings;
  String? get surgicalNotes => operativeReport?.surgicalNotes;
  String? get postOpPlan => operativeReport?.postOpPlan;

  String? get anesthesiaDoctor => anesthesiaRecord?.providerName;
  String? get anesthesiaTechnician => anesthesiaRecord?.technicianName;
  String? get anesthesiaType => anesthesiaRecord?.anesthesiaType;
  String get effectiveAnesthesiaDoctor =>
      anesthesiaRecord?.providerName ?? 'Unassigned';

  String? get scrubNurse => nursingRecord?.scrubNurse;
  String? get circulatingNurse => nursingRecord?.circulatingNurse;

  String get effectiveOperatingRoom => operatingRoom ?? 'Unassigned';
  DateTime get scheduledDateTime => preferredDate ?? createdAt;

  int get currentStageIndex {
    final s = SurgeryStatus.fromString(status);
    switch (s) {
      case SurgeryStatus.pending:
      case SurgeryStatus.scheduled:
        return 0;
      case SurgeryStatus.called:
        return 1;
      case SurgeryStatus.preOpCheckedIn:
        return 2;
      case SurgeryStatus.inProgress:
        return 3;
      case SurgeryStatus.postOpRecovery:
        return 4;
      case SurgeryStatus.completed:
        return 5;
      case SurgeryStatus.cancelled:
      case SurgeryStatus.postponed:
        return -1;
    }
  }

  @override
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'planId': planId,
      'diagnosisId': diagnosisId,
      'requestedBy': requestedBy,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'priority': priority.name,
      'status': status,
      'actionCategory': actionCategory.name,
      'procedureName': procedureName,
      'urgency': urgency,
      'preferredDate': preferredDate?.toIso8601String(),
      'operatingRoom': operatingRoom,
      'operatingRoomBooking': operatingRoomBooking,
      'consentObtained': consentObtained,
      'isTimeTBD': isTimeTBD,
      'cancelReason': cancelReason,
      'postponementReason': postponementReason,
      'attachments': attachments,
      'calledAt': calledAt?.toIso8601String(),
      'preOpCheckedInAt': preOpCheckedInAt?.toIso8601String(),
      'wheelsInAt': wheelsInAt?.toIso8601String(),
      'pacuArrivedAt': pacuArrivedAt?.toIso8601String(),
      'dischargedAt': dischargedAt?.toIso8601String(),
      'preOpNotes': preOpNotes,
      'pacuNotes': pacuNotes,
      'dischargeNotes': dischargeNotes,
      if (anesthesiaRecord != null) 'anesthesiaRecord': anesthesiaRecord!.toMap(),
      if (nursingRecord != null) 'nursingRecord': nursingRecord!.toMap(),
      if (operativeReport != null) 'operativeReport': operativeReport!.toMap(),
      // Top-level mirrors for legacy query indexing
      'operatingSurgeon': operatingSurgeon,
      'anesthesiaDoctor': anesthesiaDoctor,
      'scrubNurse': scrubNurse,
      'circulatingNurse': circulatingNurse,
      'preOpDiagnosis': preOpDiagnosis,
      'postOpDiagnosis': postOpDiagnosis,
      'procedureDescription': procedureDescription,
      'findings': findings,
      'postOpPlan': postOpPlan,
      'anesthesiaType': anesthesiaType,
      'patientPosition': patientPosition,
      'surgicalNotes': surgicalNotes,
    };
  }

  factory SurgeryActionOrder.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    final anesthesiaRec = map['anesthesiaRecord'] != null
        ? AnesthesiaRecord.fromMap(Map<String, dynamic>.from(map['anesthesiaRecord']))
        : ((map['anesthesiaDoctor'] != null ||
                map['anesthesiaTechnician'] != null ||
                map['anesthesiaType'] != null)
            ? AnesthesiaRecord(
                providerName: map['anesthesiaDoctor'],
                technicianName: map['anesthesiaTechnician'],
                anesthesiaType: map['anesthesiaType'],
              )
            : null);

    final nursingRec = map['nursingRecord'] != null
        ? NursingRecord.fromMap(Map<String, dynamic>.from(map['nursingRecord']))
        : ((map['scrubNurse'] != null || map['circulatingNurse'] != null)
            ? NursingRecord(
                scrubNurse: map['scrubNurse'],
                circulatingNurse: map['circulatingNurse'],
              )
            : null);

    final opReportRec = map['operativeReport'] != null
        ? OperativeReport.fromMap(Map<String, dynamic>.from(map['operativeReport']))
        : ((map['operatingSurgeon'] != null ||
                map['surgeonName'] != null ||
                map['preOpDiagnosis'] != null ||
                map['postOpDiagnosis'] != null ||
                map['procedureDescription'] != null ||
                map['findings'] != null ||
                map['postOpPlan'] != null)
            ? OperativeReport(
                primarySurgeon: map['operatingSurgeon'] ?? map['surgeonName'],
                assistantSurgeon: map['assistantSurgeon'],
                patientPosition: map['patientPosition'],
                preOpDiagnosis: map['preOpDiagnosis'],
                postOpDiagnosis: map['postOpDiagnosis'],
                procedureDescription: map['procedureDescription'],
                findings: map['findings'],
                postOpPlan: map['postOpPlan'],
                surgicalNotes: map['surgicalNotes'],
              )
            : null);

    return SurgeryActionOrder(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'] ?? '',
      planId: map['planId'] ?? '',
      diagnosisId: map['diagnosisId'],
      requestedBy: map['requestedBy'] ?? 'Clinician',
      createdAt: map['createdAt'] != null
          ? DateTime.parse(map['createdAt'])
          : DateTime.now(),
      updatedAt: map['updatedAt'] != null
          ? DateTime.parse(map['updatedAt'])
          : DateTime.now(),
      priority: ActionPriority.fromString(map['priority']),
      status: map['status'] ?? 'pending',
      procedureName: map['procedureName'] ?? map['operationName'] ?? '',
      urgency: map['urgency'] ?? 'urgent',
      preferredDate: map['preferredDate'] != null
          ? DateTime.parse(map['preferredDate'])
          : (map['scheduledDateTime'] != null
              ? DateTime.parse(map['scheduledDateTime'])
              : null),
      operatingRoom: map['operatingRoom'],
      operatingRoomBooking: map['operatingRoomBooking'],
      consentObtained: map['consentObtained'] ?? false,
      isTimeTBD: map['isTimeTBD'] ?? false,
      cancelReason: map['cancelReason'],
      postponementReason: map['postponementReason'],
      attachments: List<String>.from(map['attachments'] ?? []),
      anesthesiaRecord: anesthesiaRec,
      nursingRecord: nursingRec,
      operativeReport: opReportRec,
      calledAt: map['calledAt'] != null ? DateTime.parse(map['calledAt']) : null,
      preOpCheckedInAt: map['preOpCheckedInAt'] != null
          ? DateTime.parse(map['preOpCheckedInAt'])
          : null,
      wheelsInAt: map['wheelsInAt'] != null
          ? DateTime.parse(map['wheelsInAt'])
          : null,
      pacuArrivedAt: map['pacuArrivedAt'] != null
          ? DateTime.parse(map['pacuArrivedAt'])
          : null,
      dischargedAt: map['dischargedAt'] != null
          ? DateTime.parse(map['dischargedAt'])
          : null,
      preOpNotes: map['preOpNotes'],
      pacuNotes: map['pacuNotes'],
      dischargeNotes: map['dischargeNotes'],
    );
  }

  SurgeryActionOrder copyWith({
    String? id,
    String? patientId,
    String? encounterId,
    String? planId,
    String? diagnosisId,
    String? requestedBy,
    DateTime? createdAt,
    DateTime? updatedAt,
    ActionPriority? priority,
    String? status,
    String? procedureName,
    String? urgency,
    DateTime? preferredDate,
    String? operatingRoom,
    String? operatingRoomBooking,
    bool? consentObtained,
    bool? isTimeTBD,
    String? cancelReason,
    String? postponementReason,
    List<String>? attachments,
    AnesthesiaRecord? anesthesiaRecord,
    NursingRecord? nursingRecord,
    OperativeReport? operativeReport,
    DateTime? calledAt,
    DateTime? preOpCheckedInAt,
    DateTime? wheelsInAt,
    DateTime? pacuArrivedAt,
    DateTime? dischargedAt,
    String? preOpNotes,
    String? pacuNotes,
    String? dischargeNotes,
  }) {
    return SurgeryActionOrder(
      id: id ?? this.id,
      patientId: patientId ?? this.patientId,
      encounterId: encounterId ?? this.encounterId,
      planId: planId ?? this.planId,
      diagnosisId: diagnosisId ?? this.diagnosisId,
      requestedBy: requestedBy ?? this.requestedBy,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      priority: priority ?? this.priority,
      status: status ?? this.status,
      procedureName: procedureName ?? this.procedureName,
      urgency: urgency ?? this.urgency,
      preferredDate: preferredDate ?? this.preferredDate,
      operatingRoom: operatingRoom ?? this.operatingRoom,
      operatingRoomBooking: operatingRoomBooking ?? this.operatingRoomBooking,
      consentObtained: consentObtained ?? this.consentObtained,
      isTimeTBD: isTimeTBD ?? this.isTimeTBD,
      cancelReason: cancelReason ?? this.cancelReason,
      postponementReason: postponementReason ?? this.postponementReason,
      attachments: attachments ?? this.attachments,
      anesthesiaRecord: anesthesiaRecord ?? this.anesthesiaRecord,
      nursingRecord: nursingRecord ?? this.nursingRecord,
      operativeReport: operativeReport ?? this.operativeReport,
      calledAt: calledAt ?? this.calledAt,
      preOpCheckedInAt: preOpCheckedInAt ?? this.preOpCheckedInAt,
      wheelsInAt: wheelsInAt ?? this.wheelsInAt,
      pacuArrivedAt: pacuArrivedAt ?? this.pacuArrivedAt,
      dischargedAt: dischargedAt ?? this.dischargedAt,
      preOpNotes: preOpNotes ?? this.preOpNotes,
      pacuNotes: pacuNotes ?? this.pacuNotes,
      dischargeNotes: dischargeNotes ?? this.dischargeNotes,
    );
  }
}

// 8. Monitoring Action
class MonitoringActionOrder extends ClinicalAction {
  final String parameter;
  final String frequency;
  final String? instructions;

  MonitoringActionOrder({
    required super.id,
    required super.patientId,
    required super.encounterId,
    required super.planId,
    super.diagnosisId,
    required super.requestedBy,
    required super.createdAt,
    required super.updatedAt,
    super.priority,
    super.status = 'active',
    required this.parameter,
    required this.frequency,
    this.instructions,
  }) : super(
         actionCategory: ActionCategory.monitoring,
         title: '$parameter ($frequency)',
         description: instructions,
       );

  @override
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'planId': planId,
      'diagnosisId': diagnosisId,
      'requestedBy': requestedBy,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'priority': priority.name,
      'status': status,
      'actionCategory': actionCategory.name,
      'parameter': parameter,
      'frequency': frequency,
      'instructions': instructions,
    };
  }

  factory MonitoringActionOrder.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    return MonitoringActionOrder(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'] ?? '',
      planId: map['planId'] ?? '',
      diagnosisId: map['diagnosisId'],
      requestedBy: map['requestedBy'] ?? 'Clinician',
      createdAt: map['createdAt'] != null
          ? DateTime.parse(map['createdAt'])
          : DateTime.now(),
      updatedAt: map['updatedAt'] != null
          ? DateTime.parse(map['updatedAt'])
          : DateTime.now(),
      priority: ActionPriority.fromString(map['priority']),
      status: map['status'] ?? 'active',
      parameter: map['parameter'] ?? '',
      frequency: map['frequency'] ?? 'q4h',
      instructions: map['instructions'],
    );
  }
}

// 9. Nursing Instruction Action
class NursingInstructionActionOrder extends ClinicalAction {
  final String instruction;
  final String? notes;

  NursingInstructionActionOrder({
    required super.id,
    required super.patientId,
    required super.encounterId,
    required super.planId,
    super.diagnosisId,
    required super.requestedBy,
    required super.createdAt,
    required super.updatedAt,
    super.priority,
    super.status = 'ordered',
    required this.instruction,
    this.notes,
  }) : super(
         actionCategory: ActionCategory.nursingInstruction,
         title: instruction,
         description: notes,
       );

  @override
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'planId': planId,
      'diagnosisId': diagnosisId,
      'requestedBy': requestedBy,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'priority': priority.name,
      'status': status,
      'actionCategory': actionCategory.name,
      'instruction': instruction,
      'notes': notes,
    };
  }

  factory NursingInstructionActionOrder.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    return NursingInstructionActionOrder(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'] ?? '',
      planId: map['planId'] ?? '',
      diagnosisId: map['diagnosisId'],
      requestedBy: map['requestedBy'] ?? 'Clinician',
      createdAt: map['createdAt'] != null
          ? DateTime.parse(map['createdAt'])
          : DateTime.now(),
      updatedAt: map['updatedAt'] != null
          ? DateTime.parse(map['updatedAt'])
          : DateTime.now(),
      priority: ActionPriority.fromString(map['priority']),
      status: map['status'] ?? 'ordered',
      instruction: map['instruction'] ?? '',
      notes: map['notes'],
    );
  }
}

// 10. Follow-Up Order Action
class FollowUpActionOrder extends ClinicalAction {
  final String followUpTitle;
  final DateTime? targetDate;
  final String? reminderNotes;

  FollowUpActionOrder({
    required super.id,
    required super.patientId,
    required super.encounterId,
    required super.planId,
    super.diagnosisId,
    required super.requestedBy,
    required super.createdAt,
    required super.updatedAt,
    super.priority,
    super.status = 'ordered',
    required this.followUpTitle,
    this.targetDate,
    this.reminderNotes,
  }) : super(
         actionCategory: ActionCategory.followUp,
         title: followUpTitle,
         description: reminderNotes,
       );

  @override
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'planId': planId,
      'diagnosisId': diagnosisId,
      'requestedBy': requestedBy,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'priority': priority.name,
      'status': status,
      'actionCategory': actionCategory.name,
      'followUpTitle': followUpTitle,
      'targetDate': targetDate?.toIso8601String(),
      'reminderNotes': reminderNotes,
    };
  }

  factory FollowUpActionOrder.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    return FollowUpActionOrder(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'] ?? '',
      planId: map['planId'] ?? '',
      diagnosisId: map['diagnosisId'],
      requestedBy: map['requestedBy'] ?? 'Clinician',
      createdAt: map['createdAt'] != null
          ? DateTime.parse(map['createdAt'])
          : DateTime.now(),
      updatedAt: map['updatedAt'] != null
          ? DateTime.parse(map['updatedAt'])
          : DateTime.now(),
      priority: ActionPriority.fromString(map['priority']),
      status: map['status'] ?? 'ordered',
      followUpTitle: map['followUpTitle'] ?? map['title'] ?? 'Follow-up',
      targetDate: map['targetDate'] != null
          ? DateTime.parse(map['targetDate'])
          : null,
      reminderNotes: map['reminderNotes'],
    );
  }
}

// 11. Referral Action
class ReferralActionOrder extends ClinicalAction {
  final String targetFacility;
  final String targetDepartment;
  final String clinicalSummary;
  final String reason;

  ReferralActionOrder({
    required super.id,
    required super.patientId,
    required super.encounterId,
    required super.planId,
    super.diagnosisId,
    required super.requestedBy,
    required super.createdAt,
    required super.updatedAt,
    super.priority,
    super.status = 'ordered',
    required this.targetFacility,
    required this.targetDepartment,
    required this.clinicalSummary,
    required this.reason,
  }) : super(
         actionCategory: ActionCategory.referral,
         title: 'Referral: $targetFacility ($targetDepartment)',
         description: reason,
       );

  @override
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'planId': planId,
      'diagnosisId': diagnosisId,
      'requestedBy': requestedBy,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'priority': priority.name,
      'status': status,
      'actionCategory': actionCategory.name,
      'targetFacility': targetFacility,
      'targetDepartment': targetDepartment,
      'clinicalSummary': clinicalSummary,
      'reason': reason,
    };
  }

  factory ReferralActionOrder.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    return ReferralActionOrder(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'] ?? '',
      planId: map['planId'] ?? '',
      diagnosisId: map['diagnosisId'],
      requestedBy: map['requestedBy'] ?? 'Clinician',
      createdAt: map['createdAt'] != null
          ? DateTime.parse(map['createdAt'])
          : DateTime.now(),
      updatedAt: map['updatedAt'] != null
          ? DateTime.parse(map['updatedAt'])
          : DateTime.now(),
      priority: ActionPriority.fromString(map['priority']),
      status: map['status'] ?? 'ordered',
      targetFacility: map['targetFacility'] ?? '',
      targetDepartment: map['targetDepartment'] ?? '',
      clinicalSummary: map['clinicalSummary'] ?? '',
      reason: map['reason'] ?? '',
    );
  }
}

// 12. Disposition Action
class DispositionActionOrder extends ClinicalAction {
  final String
  dispositionType; // Admit, Transfer ICU, Transfer Ward, Discharge, Referral
  final String? destination;
  final String? dischargeInstructions;
  final String? conditionAtDisposition;

  DispositionActionOrder({
    required super.id,
    required super.patientId,
    required super.encounterId,
    required super.planId,
    super.diagnosisId,
    required super.requestedBy,
    required super.createdAt,
    required super.updatedAt,
    super.priority,
    super.status = 'ordered',
    required this.dispositionType,
    this.destination,
    this.dischargeInstructions,
    this.conditionAtDisposition,
  }) : super(
         actionCategory: ActionCategory.disposition,
         title:
             'Disposition: $dispositionType ${destination != null ? "($destination)" : ""}',
         description: dischargeInstructions ?? conditionAtDisposition,
       );

  @override
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'planId': planId,
      'diagnosisId': diagnosisId,
      'requestedBy': requestedBy,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'priority': priority.name,
      'status': status,
      'actionCategory': actionCategory.name,
      'dispositionType': dispositionType,
      'destination': destination,
      'dischargeInstructions': dischargeInstructions,
      'conditionAtDisposition': conditionAtDisposition,
    };
  }

  factory DispositionActionOrder.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    return DispositionActionOrder(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'] ?? '',
      planId: map['planId'] ?? '',
      diagnosisId: map['diagnosisId'],
      requestedBy: map['requestedBy'] ?? 'Clinician',
      createdAt: map['createdAt'] != null
          ? DateTime.parse(map['createdAt'])
          : DateTime.now(),
      updatedAt: map['updatedAt'] != null
          ? DateTime.parse(map['updatedAt'])
          : DateTime.now(),
      priority: ActionPriority.fromString(map['priority']),
      status: map['status'] ?? 'ordered',
      dispositionType: map['dispositionType'] ?? 'Admit',
      destination: map['destination'],
      dischargeInstructions: map['dischargeInstructions'],
      conditionAtDisposition: map['conditionAtDisposition'],
    );
  }
}

// Dynamic Action Parser helper function for map entries
ClinicalAction parseClinicalActionFromMap(
  Map<String, dynamic> map, {
  String? docId,
  String? categoryName,
}) {
  final cat = ActionCategory.fromString(categoryName ?? map['actionCategory']);
  switch (cat) {
    case ActionCategory.laboratory:
      return LabActionOrder.fromMap(map, docId: docId);
    case ActionCategory.radiology:
      return RadiologyActionOrder.fromMap(map, docId: docId);
    case ActionCategory.medication:
      return MedicationActionOrder.fromMap(map, docId: docId);
    case ActionCategory.procedure:
      return ProcedureActionOrder.fromMap(map, docId: docId);
    case ActionCategory.bedsideIntervention:
      return BedsideActionOrder.fromMap(map, docId: docId);
    case ActionCategory.consultation:
      return ConsultationActionOrder.fromMap(map, docId: docId);
    case ActionCategory.surgery:
      return SurgeryActionOrder.fromMap(map, docId: docId);
    case ActionCategory.monitoring:
      return MonitoringActionOrder.fromMap(map, docId: docId);
    case ActionCategory.nursingInstruction:
      return NursingInstructionActionOrder.fromMap(map, docId: docId);
    case ActionCategory.followUp:
      return FollowUpActionOrder.fromMap(map, docId: docId);
    case ActionCategory.referral:
      return ReferralActionOrder.fromMap(map, docId: docId);
    case ActionCategory.disposition:
      return DispositionActionOrder.fromMap(map, docId: docId);
  }
}
