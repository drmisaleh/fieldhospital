import 'package:flutter/foundation.dart';
import '../../app/utils/app_datetime_utils.dart';

enum AnatomicalRegion {
  headNeck('head_neck', 'Head & Neck'),
  thorax('thorax', 'Chest / Thorax'),
  abdomen('abdomen', 'Abdomen'),
  pelvis('pelvis', 'Pelvis'),
  upperExtremityLeft('upper_extremity_left', 'Left Upper Extremity'),
  upperExtremityRight('upper_extremity_right', 'Right Upper Extremity'),
  lowerExtremityLeft('lower_extremity_left', 'Left Lower Extremity'),
  lowerExtremityRight('lower_extremity_right', 'Right Lower Extremity'),
  spine('spine', 'Spine / Back'),
  perineum('perineum', 'Perineum / Genitourinary'),
  softTissue('soft_tissue', 'Soft Tissue / Multiple Sites');

  final String value;
  final String label;

  const AnatomicalRegion(this.value, this.label);

  static AnatomicalRegion fromString(String? val) {
    if (val == null) return AnatomicalRegion.abdomen;
    final clean = val.trim().toLowerCase().replaceAll('-', '_').replaceAll(' ', '_');
    return AnatomicalRegion.values.firstWhere(
      (e) => e.value == clean || e.name.toLowerCase() == clean,
      orElse: () => AnatomicalRegion.abdomen,
    );
  }
}

enum Laterality {
  na('na', 'N/A / Midline'),
  left('left', 'Left'),
  right('right', 'Right'),
  bilateral('bilateral', 'Bilateral');

  final String value;
  final String label;

  const Laterality(this.value, this.label);

  static Laterality fromString(String? val) {
    if (val == null) return Laterality.na;
    final clean = val.trim().toLowerCase();
    return Laterality.values.firstWhere(
      (e) => e.value == clean || e.name.toLowerCase() == clean,
      orElse: () => Laterality.na,
    );
  }
}

@immutable
class SurgicalProcedure {
  final String id;
  final String surgeryId;
  final String patientId;
  final String encounterId;

  final String procedureName;
  final AnatomicalRegion anatomicalRegion;
  final Laterality laterality;
  final String? specialty;
  final bool isPrimary;

  final String? surgeonId;
  final String? surgeonName;
  final String? assistantId;
  final String? assistantName;

  final DateTime? startTime;
  final DateTime? endTime;
  final String? findings;
  final String? procedureDescription;
  final String? surgicalTechnique;
  final String? implantsOrHardware;

  // Operative Notes & Clinical Documentation
  final String? preOpDiagnosis;
  final String? postOpDiagnosis;
  final String? patientPosition;
  final String? surgicalNotes;
  final String? postOpPlan;
  final int? estimatedBloodLossMl;

  final String createdBy;
  final String? createdById;
  final DateTime createdAt;
  final DateTime updatedAt;

  const SurgicalProcedure({
    required this.id,
    required this.surgeryId,
    required this.patientId,
    required this.encounterId,
    required this.procedureName,
    this.anatomicalRegion = AnatomicalRegion.abdomen,
    this.laterality = Laterality.na,
    this.specialty,
    this.isPrimary = false,
    this.surgeonId,
    this.surgeonName,
    this.assistantId,
    this.assistantName,
    this.startTime,
    this.endTime,
    this.findings,
    this.procedureDescription,
    this.surgicalTechnique,
    this.implantsOrHardware,
    this.preOpDiagnosis,
    this.postOpDiagnosis,
    this.patientPosition,
    this.surgicalNotes,
    this.postOpPlan,
    this.estimatedBloodLossMl,
    required this.createdBy,
    this.createdById,
    required this.createdAt,
    required this.updatedAt,
  });

  String get effectiveSurgeon => surgeonName?.trim().isNotEmpty == true ? surgeonName! : 'Unassigned';

  Duration? get duration {
    if (startTime != null && endTime != null) {
      return endTime!.difference(startTime!);
    }
    return null;
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'surgery_id': surgeryId,
      'patient_id': patientId,
      'encounter_id': encounterId,
      'procedure_name': procedureName,
      'anatomical_region': anatomicalRegion.value,
      'laterality': laterality.value,
      'specialty': specialty,
      'is_primary': isPrimary,
      'surgeon_id': surgeonId,
      'surgeon_name': surgeonName,
      'assistant_id': assistantId,
      'assistant_name': assistantName,
      'start_time': AppDateTimeUtils.toUtcIso(startTime),
      'end_time': AppDateTimeUtils.toUtcIso(endTime),
      'findings': findings,
      'procedure_description': procedureDescription,
      'surgical_technique': surgicalTechnique,
      'implants_or_hardware': implantsOrHardware,
      'pre_op_diagnosis': preOpDiagnosis,
      'post_op_diagnosis': postOpDiagnosis,
      'patient_position': patientPosition,
      'surgical_notes': surgicalNotes,
      'post_op_plan': postOpPlan,
      'estimated_blood_loss_ml': estimatedBloodLossMl,
      'created_by': createdBy,
      'created_by_id': createdById,
      'created_at': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      'updated_at': AppDateTimeUtils.toUtcIsoRequired(updatedAt),
    };
  }

  factory SurgicalProcedure.fromMap(Map<String, dynamic> map) {
    return SurgicalProcedure(
      id: map['id']?.toString() ?? '',
      surgeryId: map['surgery_id']?.toString() ?? map['surgeryId']?.toString() ?? '',
      patientId: map['patient_id']?.toString() ?? map['patientId']?.toString() ?? '',
      encounterId: map['encounter_id']?.toString() ?? map['encounterId']?.toString() ?? '',
      procedureName: map['procedure_name']?.toString() ?? map['procedureName']?.toString() ?? '',
      anatomicalRegion: AnatomicalRegion.fromString(map['anatomical_region']?.toString() ?? map['anatomicalRegion']?.toString()),
      laterality: Laterality.fromString(map['laterality']?.toString()),
      specialty: map['specialty']?.toString(),
      isPrimary: map['is_primary'] == true || map['isPrimary'] == true,
      surgeonId: map['surgeon_id']?.toString() ?? map['surgeonId']?.toString(),
      surgeonName: map['surgeon_name']?.toString() ?? map['surgeonName']?.toString(),
      assistantId: map['assistant_id']?.toString() ?? map['assistantId']?.toString(),
      assistantName: map['assistant_name']?.toString() ?? map['assistantName']?.toString(),
      startTime: AppDateTimeUtils.parseToLocal(map['start_time'] ?? map['startTime']),
      endTime: AppDateTimeUtils.parseToLocal(map['end_time'] ?? map['endTime']),
      findings: map['findings']?.toString(),
      procedureDescription: map['procedure_description']?.toString() ?? map['procedureDescription']?.toString(),
      surgicalTechnique: map['surgical_technique']?.toString() ?? map['surgicalTechnique']?.toString(),
      implantsOrHardware: map['implants_or_hardware']?.toString() ?? map['implantsOrHardware']?.toString(),
      preOpDiagnosis: map['pre_op_diagnosis']?.toString() ?? map['preOpDiagnosis']?.toString(),
      postOpDiagnosis: map['post_op_diagnosis']?.toString() ?? map['postOpDiagnosis']?.toString(),
      patientPosition: map['patient_position']?.toString() ?? map['patientPosition']?.toString(),
      surgicalNotes: map['surgical_notes']?.toString() ?? map['surgicalNotes']?.toString(),
      postOpPlan: map['post_op_plan']?.toString() ?? map['postOpPlan']?.toString(),
      estimatedBloodLossMl: map['estimated_blood_loss_ml'] is int
          ? map['estimated_blood_loss_ml'] as int
          : int.tryParse(map['estimated_blood_loss_ml']?.toString() ?? ''),
      createdBy: map['created_by']?.toString() ?? map['createdBy']?.toString() ?? 'System',
      createdById: map['created_by_id']?.toString() ?? map['createdById']?.toString(),
      createdAt: AppDateTimeUtils.parseToLocalRequired(map['created_at'] ?? map['createdAt']),
      updatedAt: AppDateTimeUtils.parseToLocalRequired(map['updated_at'] ?? map['updatedAt']),
    );
  }

  SurgicalProcedure copyWith({
    String? id,
    String? surgeryId,
    String? patientId,
    String? encounterId,
    String? procedureName,
    AnatomicalRegion? anatomicalRegion,
    Laterality? laterality,
    String? specialty,
    bool? isPrimary,
    String? surgeonId,
    String? surgeonName,
    String? assistantId,
    String? assistantName,
    DateTime? startTime,
    DateTime? endTime,
    String? findings,
    String? procedureDescription,
    String? surgicalTechnique,
    String? implantsOrHardware,
    String? preOpDiagnosis,
    String? postOpDiagnosis,
    String? patientPosition,
    String? surgicalNotes,
    String? postOpPlan,
    int? estimatedBloodLossMl,
    String? createdBy,
    String? createdById,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return SurgicalProcedure(
      id: id ?? this.id,
      surgeryId: surgeryId ?? this.surgeryId,
      patientId: patientId ?? this.patientId,
      encounterId: encounterId ?? this.encounterId,
      procedureName: procedureName ?? this.procedureName,
      anatomicalRegion: anatomicalRegion ?? this.anatomicalRegion,
      laterality: laterality ?? this.laterality,
      specialty: specialty ?? this.specialty,
      isPrimary: isPrimary ?? this.isPrimary,
      surgeonId: surgeonId ?? this.surgeonId,
      surgeonName: surgeonName ?? this.surgeonName,
      assistantId: assistantId ?? this.assistantId,
      assistantName: assistantName ?? this.assistantName,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      findings: findings ?? this.findings,
      procedureDescription: procedureDescription ?? this.procedureDescription,
      surgicalTechnique: surgicalTechnique ?? this.surgicalTechnique,
      implantsOrHardware: implantsOrHardware ?? this.implantsOrHardware,
      preOpDiagnosis: preOpDiagnosis ?? this.preOpDiagnosis,
      postOpDiagnosis: postOpDiagnosis ?? this.postOpDiagnosis,
      patientPosition: patientPosition ?? this.patientPosition,
      surgicalNotes: surgicalNotes ?? this.surgicalNotes,
      postOpPlan: postOpPlan ?? this.postOpPlan,
      estimatedBloodLossMl: estimatedBloodLossMl ?? this.estimatedBloodLossMl,
      createdBy: createdBy ?? this.createdBy,
      createdById: createdById ?? this.createdById,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
