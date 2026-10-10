import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'diagnosis_model.dart';
import '../../app/utils/app_datetime_utils.dart';

export 'diagnosis_model.dart' show DiagnosisPriority;

/// Where a note is in its lifecycle. Mirrors the `status` column and its check
/// constraint, added in 20260923200000.
///
/// The transitions are not the client's to make: `sign_clinical_note()`,
/// `cosign_clinical_note()` and `mark_note_entered_in_error()` are the only
/// things that move a note between these, and a trigger refuses any other
/// path. Treat every field on this side as read-only.
///
/// There is no `amended` state on purpose. An addendum is a separate note
/// pointing at its parent, and the parent stays `signed` — a status that
/// changed when a child was added would make the parent mutable again, which
/// is the thing being prevented.
enum ClinicalNoteStatus {
  draft,
  signed,
  enteredInError;

  static ClinicalNoteStatus fromString(Object? value) {
    switch (value?.toString()) {
      case 'signed':
        return ClinicalNoteStatus.signed;
      case 'entered_in_error':
        return ClinicalNoteStatus.enteredInError;
      default:
        return ClinicalNoteStatus.draft;
    }
  }

  /// The value the database holds.
  String get code {
    switch (this) {
      case ClinicalNoteStatus.draft:
        return 'draft';
      case ClinicalNoteStatus.signed:
        return 'signed';
      case ClinicalNoteStatus.enteredInError:
        return 'entered_in_error';
    }
  }

  String get displayName {
    switch (this) {
      case ClinicalNoteStatus.draft:
        return 'Draft';
      case ClinicalNoteStatus.signed:
        return 'Signed';
      case ClinicalNoteStatus.enteredInError:
        return 'Entered in error';
    }
  }

  /// A draft is the only thing anybody may edit, and only its own author.
  bool get isEditable => this == ClinicalNoteStatus.draft;

  /// Retracted notes are struck through on the chart and left out of clinical
  /// summaries. They are never deleted.
  bool get isRetracted => this == ClinicalNoteStatus.enteredInError;
}

/// The trauma assessment's code (20261231700000): a catalogue note type,
/// not one of the built-in shapes, whose structured body the app looks up
/// by this code. Never changes.
const String traumaAssessmentCode = 'traumaAssessment';

enum ClinicalEntryType {
  initialAssessment,
  fullHxEx,
  diagnosis,
  consultation,
  planOrders,
  clinicalProgress,
  nurseProgress,
  genericNote;

  String get displayName {
    switch (this) {
      case ClinicalEntryType.initialAssessment:
        return 'Initial Assessment';
      case ClinicalEntryType.fullHxEx:
        return 'Full Hx & Ex';
      case ClinicalEntryType.diagnosis:
        return 'Diagnosis';
      case ClinicalEntryType.consultation:
        return 'Consultation';
      case ClinicalEntryType.planOrders:
        return 'Plan / Orders';
      case ClinicalEntryType.clinicalProgress:
        return 'Clinical Progress Note';
      case ClinicalEntryType.nurseProgress:
        return 'Nurse Progress Note';
      case ClinicalEntryType.genericNote:
        return 'Generic Note';
    }
  }

  IconData get icon {
    switch (this) {
      case ClinicalEntryType.initialAssessment:
        return LucideIcons.stethoscope;
      case ClinicalEntryType.fullHxEx:
        return LucideIcons.clipboardCheck;
      case ClinicalEntryType.diagnosis:
        return LucideIcons.activity;
      case ClinicalEntryType.consultation:
        return LucideIcons.userCheck;
      case ClinicalEntryType.planOrders:
        return LucideIcons.clipboardList;
      case ClinicalEntryType.clinicalProgress:
        return LucideIcons.trendingUp;
      case ClinicalEntryType.nurseProgress:
        return LucideIcons.heartPulse;
      case ClinicalEntryType.genericNote:
        return LucideIcons.fileText;
    }
  }

  Color get color {
    switch (this) {
      case ClinicalEntryType.initialAssessment:
        return const Color(0xFF6366F1); // Indigo
      case ClinicalEntryType.fullHxEx:
        return const Color(0xFF2563EB); // Royal Blue
      case ClinicalEntryType.diagnosis:
        return const Color(0xFF8B5CF6); // Purple
      case ClinicalEntryType.consultation:
        return const Color(0xFF0284C7); // Sky Blue
      case ClinicalEntryType.planOrders:
        return const Color(0xFF0D9488); // Teal
      case ClinicalEntryType.clinicalProgress:
        return const Color(0xFF3B82F6); // Blue
      case ClinicalEntryType.nurseProgress:
        return const Color(0xFFEC4899); // Pink / Rose
      case ClinicalEntryType.genericNote:
        return const Color(0xFFF59E0B); // Amber
    }
  }

  /// The spellings [fromString] maps to the generic note. Kept beside it so
  /// a caller can tell a legacy alias from a code the catalogue added.
  static const Set<String> _genericAliases = {
    'genericnote',
    'generic_note',
    'generic note',
    'general note',
    'note',
  };

  /// Whether [code] names one of the eight built-in shapes, by its name or
  /// a spelling [fromString] accepts. A code that does not is a type the
  /// catalogue holds, which documents through the generic shape but is
  /// stored under its own code.
  static bool isKnownCode(String code) {
    final lower = code.toLowerCase();
    if (_genericAliases.contains(lower)) return true;
    if (ClinicalEntryType.values.any((e) => e.name.toLowerCase() == lower)) {
      return true;
    }
    return fromString(code) != ClinicalEntryType.genericNote;
  }

  static ClinicalEntryType fromString(String str) {
    final lower = str.toLowerCase();
    if (lower == 'fullhxex' || lower == 'full_hx_ex' || lower == 'full hx & ex') {
      return ClinicalEntryType.fullHxEx;
    }
    if (lower == 'clinicalprogress' || lower == 'clinical_progress' || lower == 'clinical progress' || lower == 'clinical progress note') {
      return ClinicalEntryType.clinicalProgress;
    }
    if (lower == 'nurseprogress' || lower == 'nurse_progress' || lower == 'nurse progress' || lower == 'nurse progress note') {
      return ClinicalEntryType.nurseProgress;
    }
    if (lower == 'genericnote' || lower == 'generic_note' || lower == 'generic note' || lower == 'general note' || lower == 'note') {
      return ClinicalEntryType.genericNote;
    }
    return ClinicalEntryType.values.firstWhere(
      (e) => e.name.toLowerCase() == lower,
      // An unrecognised code is a note type this build has no payload class
      // for — one a facility added to clinical_note_types after this app was
      // shipped (20260923400000). It documents through the generic shape, a
      // title and a narrative, which is what such a note actually is.
      //
      // The fallback used to be initialAssessment. While type was a Postgres
      // enum nothing could reach it, but with a catalogue a facility extends,
      // it would have quietly relabelled every note of a new type as an
      // initial assessment — the wrong clinical claim, made silently, on a
      // record somebody signs.
      orElse: () => ClinicalEntryType.genericNote,
    );
  }
}

enum DiagnosisStatus {
  working,
  confirmed,
  ruledOut;

  String get displayName {
    switch (this) {
      case DiagnosisStatus.working:
        return 'Working Diagnosis';
      case DiagnosisStatus.confirmed:
        return 'Confirmed Diagnosis';
      case DiagnosisStatus.ruledOut:
        return 'Ruled Out';
    }
  }

  Color get color {
    switch (this) {
      case DiagnosisStatus.working:
        return const Color(0xFFF59E0B); // Amber
      case DiagnosisStatus.confirmed:
        return const Color(0xFF10B981); // Emerald Green
      case DiagnosisStatus.ruledOut:
        return const Color(0xFF64748B); // Slate Grey
    }
  }

  static DiagnosisStatus fromString(String str) {
    return DiagnosisStatus.values.firstWhere(
      (e) => e.name.toLowerCase() == str.toLowerCase(),
      orElse: () => DiagnosisStatus.working,
    );
  }
}

enum ConsultationStatus {
  requested,
  completed,
  closed;

  String get displayName {
    switch (this) {
      case ConsultationStatus.requested:
        return 'Requested';
      case ConsultationStatus.completed:
        return 'Completed';
      case ConsultationStatus.closed:
        return 'Closed';
    }
  }

  Color get color {
    switch (this) {
      case ConsultationStatus.requested:
        return const Color(0xFFF59E0B);
      case ConsultationStatus.completed:
        return const Color(0xFF10B981);
      case ConsultationStatus.closed:
        return const Color(0xFF64748B);
    }
  }

  static ConsultationStatus fromString(String str) {
    return ConsultationStatus.values.firstWhere(
      (e) => e.name.toLowerCase() == str.toLowerCase(),
      orElse: () => ConsultationStatus.requested,
    );
  }
}

// --- SUB-DATA MODELS ---

class PhysicalExamData {
  final String generalAppearance;
  final String? vitalsReference;
  final Map<String, String> systemExam; // e.g. {'Cardiovascular': 'Normal S1 S2', ...}

  PhysicalExamData({
    required this.generalAppearance,
    this.vitalsReference,
    this.systemExam = const {},
  });

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'generalAppearance': generalAppearance,
      'vitalsReference': vitalsReference,
      'systemExam': systemExam,
    };
    map.removeWhere((key, value) => value == null);
    return map;
  }

  factory PhysicalExamData.fromMap(Map<String, dynamic> map) {
    return PhysicalExamData(
      generalAppearance: map['generalAppearance'] ?? '',
      vitalsReference: map['vitalsReference'],
      systemExam: Map<String, String>.from(map['systemExam'] ?? {}),
    );
  }
}

class InitialAssessmentData {
  final String chiefComplaint;
  final String hpi;
  final String pastMedicalHistory;
  final String? allergies;
  final String? currentMedications;
  final PhysicalExamData physicalExam;
  final String? initialImpression;
  final String? differentialDiagnosis;

  InitialAssessmentData({
    required this.chiefComplaint,
    required this.hpi,
    required this.pastMedicalHistory,
    this.allergies,
    this.currentMedications,
    required this.physicalExam,
    this.initialImpression,
    this.differentialDiagnosis,
  });

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'chiefComplaint': chiefComplaint,
      'hpi': hpi,
      'pastMedicalHistory': pastMedicalHistory,
      'allergies': allergies,
      'currentMedications': currentMedications,
      'physicalExam': physicalExam.toMap(),
      'initialImpression': initialImpression,
      'differentialDiagnosis': differentialDiagnosis,
    };
    map.removeWhere((key, value) => value == null);
    return map;
  }

  factory InitialAssessmentData.fromMap(Map<String, dynamic> map) {
    return InitialAssessmentData(
      chiefComplaint: map['chiefComplaint'] ?? '',
      hpi: map['hpi'] ?? '',
      pastMedicalHistory: map['pastMedicalHistory'] ?? '',
      allergies: map['allergies'],
      currentMedications: map['currentMedications'],
      physicalExam: map['physicalExam'] != null
          ? PhysicalExamData.fromMap(Map<String, dynamic>.from(map['physicalExam']))
          : PhysicalExamData(generalAppearance: ''),
      initialImpression: map['initialImpression'],
      differentialDiagnosis: map['differentialDiagnosis'],
    );
  }
}

class FullHxExData {
  final String chiefComplaint;
  final String hpi; // free-text fallback / generated narrative
  final String pastMedicalHistory;
  final String? familySocialHistory;
  final String? allergies;
  final String? currentMedications;

  // --- ROS structured data (existing) ---
  final String? rosNarrative;
  final Map<String, dynamic>? rosStructuredData;

  // --- Structured HPI (new) ---
  final Map<String, dynamic>? hpiStructuredData;

  // --- Physical Exam structured data (new) ---
  final Map<String, dynamic>? physicalExamStructuredData;
  final String? physicalExamNarrative;
  final PhysicalExamData physicalExam; // backward-compat text map

  // --- Clinical Impression (new) ---
  final String? clinicalImpression;
  final String? differentialDiagnosis;
  final String? assessmentAndPlan;

  // Top-level diagnosis entry IDs created during the Hx & Ex impression step
  final List<String> linkedDiagnosisIds;

  FullHxExData({
    required this.chiefComplaint,
    required this.hpi,
    required this.pastMedicalHistory,
    this.familySocialHistory,
    this.allergies,
    this.currentMedications,
    this.rosNarrative,
    this.rosStructuredData,
    this.hpiStructuredData,
    this.physicalExamStructuredData,
    this.physicalExamNarrative,
    required this.physicalExam,
    this.clinicalImpression,
    this.differentialDiagnosis,
    this.assessmentAndPlan,
    this.linkedDiagnosisIds = const [],
  });

  FullHxExData copyWith({
    String? chiefComplaint,
    String? hpi,
    String? pastMedicalHistory,
    String? familySocialHistory,
    String? allergies,
    String? currentMedications,
    String? rosNarrative,
    Map<String, dynamic>? rosStructuredData,
    Map<String, dynamic>? hpiStructuredData,
    Map<String, dynamic>? physicalExamStructuredData,
    String? physicalExamNarrative,
    PhysicalExamData? physicalExam,
    String? clinicalImpression,
    String? differentialDiagnosis,
    String? assessmentAndPlan,
    List<String>? linkedDiagnosisIds,
  }) {
    return FullHxExData(
      chiefComplaint: chiefComplaint ?? this.chiefComplaint,
      hpi: hpi ?? this.hpi,
      pastMedicalHistory: pastMedicalHistory ?? this.pastMedicalHistory,
      familySocialHistory: familySocialHistory ?? this.familySocialHistory,
      allergies: allergies ?? this.allergies,
      currentMedications: currentMedications ?? this.currentMedications,
      rosNarrative: rosNarrative ?? this.rosNarrative,
      rosStructuredData: rosStructuredData ?? this.rosStructuredData,
      hpiStructuredData: hpiStructuredData ?? this.hpiStructuredData,
      physicalExamStructuredData:
          physicalExamStructuredData ?? this.physicalExamStructuredData,
      physicalExamNarrative:
          physicalExamNarrative ?? this.physicalExamNarrative,
      physicalExam: physicalExam ?? this.physicalExam,
      clinicalImpression: clinicalImpression ?? this.clinicalImpression,
      differentialDiagnosis:
          differentialDiagnosis ?? this.differentialDiagnosis,
      assessmentAndPlan: assessmentAndPlan ?? this.assessmentAndPlan,
      linkedDiagnosisIds: linkedDiagnosisIds ?? this.linkedDiagnosisIds,
    );
  }

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'chiefComplaint': chiefComplaint,
      'hpi': hpi,
      'pastMedicalHistory': pastMedicalHistory,
      'familySocialHistory': familySocialHistory,
      'allergies': allergies,
      'currentMedications': currentMedications,
      'rosNarrative': rosNarrative,
      'rosStructuredData': rosStructuredData,
      'hpiStructuredData': hpiStructuredData,
      'physicalExamStructuredData': physicalExamStructuredData,
      'physicalExamNarrative': physicalExamNarrative,
      'physicalExam': physicalExam.toMap(),
      'clinicalImpression': clinicalImpression,
      'differentialDiagnosis': differentialDiagnosis,
      'assessmentAndPlan': assessmentAndPlan,
      'linkedDiagnosisIds': linkedDiagnosisIds,
    };
    map.removeWhere((key, value) => value == null);
    return map;
  }

  factory FullHxExData.fromMap(Map<String, dynamic> map) {
    return FullHxExData(
      chiefComplaint: map['chiefComplaint'] ?? '',
      hpi: map['hpi'] ?? '',
      pastMedicalHistory: map['pastMedicalHistory'] ?? '',
      familySocialHistory: map['familySocialHistory'],
      allergies: map['allergies'],
      currentMedications: map['currentMedications'],
      rosNarrative: map['rosNarrative'],
      rosStructuredData: map['rosStructuredData'] != null
          ? Map<String, dynamic>.from(map['rosStructuredData'])
          : null,
      hpiStructuredData: map['hpiStructuredData'] != null
          ? Map<String, dynamic>.from(map['hpiStructuredData'])
          : null,
      physicalExamStructuredData: map['physicalExamStructuredData'] != null
          ? Map<String, dynamic>.from(map['physicalExamStructuredData'])
          : null,
      physicalExamNarrative: map['physicalExamNarrative'],
      physicalExam: map['physicalExam'] != null
          ? PhysicalExamData.fromMap(Map<String, dynamic>.from(map['physicalExam']))
          : PhysicalExamData(generalAppearance: ''),
      clinicalImpression: map['clinicalImpression'],
      differentialDiagnosis: map['differentialDiagnosis'],
      assessmentAndPlan: map['assessmentAndPlan'],
      linkedDiagnosisIds:
          List<String>.from(map['linkedDiagnosisIds'] ?? []),
    );
  }
}

class DiagnosisData {
  final String diagnosisName;
  final String? icd10Code;
  final DiagnosisStatus status;
  final DiagnosisPriority priority;
  final String? notes;

  DiagnosisData({
    required this.diagnosisName,
    this.icd10Code,
    required this.status,
    required this.priority,
    this.notes,
  });

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'diagnosisName': diagnosisName,
      'icd10Code': icd10Code,
      'status': status.name,
      'priority': priority.name,
      'notes': notes,
    };
    map.removeWhere((key, value) => value == null);
    return map;
  }

  factory DiagnosisData.fromMap(Map<String, dynamic> map) {
    return DiagnosisData(
      diagnosisName: map['diagnosisName'] ?? '',
      icd10Code: map['icd10Code'],
      status: DiagnosisStatus.fromString(map['status'] ?? 'working'),
      priority: DiagnosisPriority.fromString(map['priority'] ?? 'primary'),
      notes: map['notes'],
    );
  }
}

class ConsultationData {
  final String specialty;
  final String consultantName;
  final String? consultantId;
  final String reasonForConsultation;
  final String? assessment;
  final String? recommendations;
  final bool followUpRequired;
  final String? followUpDetails;
  final ConsultationStatus status;

  ConsultationData({
    required this.specialty,
    required this.consultantName,
    this.consultantId,
    required this.reasonForConsultation,
    this.assessment,
    this.recommendations,
    this.followUpRequired = false,
    this.followUpDetails,
    required this.status,
  });

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'specialty': specialty,
      'consultantName': consultantName,
      'consultantId': consultantId,
      'reasonForConsultation': reasonForConsultation,
      'assessment': assessment,
      'recommendations': recommendations,
      'followUpRequired': followUpRequired,
      'followUpDetails': followUpDetails,
      'status': status.name,
    };
    map.removeWhere((key, value) => value == null);
    return map;
  }

  factory ConsultationData.fromMap(Map<String, dynamic> map) {
    return ConsultationData(
      specialty: map['specialty'] ?? '',
      consultantName: map['consultantName'] ?? '',
      consultantId: map['consultantId'],
      reasonForConsultation: map['reasonForConsultation'] ?? '',
      assessment: map['assessment'],
      recommendations: map['recommendations'],
      followUpRequired: map['followUpRequired'] ?? false,
      followUpDetails: map['followUpDetails'],
      status: ConsultationStatus.fromString(map['status'] ?? 'requested'),
    );
  }
}

class MedicationOrderItem {
  final String drug;
  final String dose;
  final String route;
  final String frequency;
  final String duration;

  MedicationOrderItem({
    required this.drug,
    required this.dose,
    required this.route,
    required this.frequency,
    required this.duration,
  });

  Map<String, dynamic> toMap() {
    return {
      'drug': drug,
      'dose': dose,
      'route': route,
      'frequency': frequency,
      'duration': duration,
    };
  }

  factory MedicationOrderItem.fromMap(Map<String, dynamic> map) {
    return MedicationOrderItem(
      drug: map['drug'] ?? '',
      dose: map['dose'] ?? '',
      route: map['route'] ?? '',
      frequency: map['frequency'] ?? '',
      duration: map['duration'] ?? '',
    );
  }
}

class InvestigationOrdersData {
  final List<String> labOrders;
  final List<String> imagingOrders;
  final List<String> otherInvestigations;

  InvestigationOrdersData({
    this.labOrders = const [],
    this.imagingOrders = const [],
    this.otherInvestigations = const [],
  });

  Map<String, dynamic> toMap() {
    return {
      'labOrders': labOrders,
      'imagingOrders': imagingOrders,
      'otherInvestigations': otherInvestigations,
    };
  }

  factory InvestigationOrdersData.fromMap(Map<String, dynamic> map) {
    return InvestigationOrdersData(
      labOrders: List<String>.from(map['labOrders'] ?? []),
      imagingOrders: List<String>.from(map['imagingOrders'] ?? []),
      otherInvestigations: List<String>.from(map['otherInvestigations'] ?? []),
    );
  }
}

class ProcedureOrdersData {
  final List<String> bedsideProcedures;
  final List<String> surgicalProcedures;

  ProcedureOrdersData({
    this.bedsideProcedures = const [],
    this.surgicalProcedures = const [],
  });

  Map<String, dynamic> toMap() {
    return {
      'bedsideProcedures': bedsideProcedures,
      'surgicalProcedures': surgicalProcedures,
    };
  }

  factory ProcedureOrdersData.fromMap(Map<String, dynamic> map) {
    return ProcedureOrdersData(
      bedsideProcedures: List<String>.from(map['bedsideProcedures'] ?? []),
      surgicalProcedures: List<String>.from(map['surgicalProcedures'] ?? []),
    );
  }
}

class PlanOrdersData {
  final List<MedicationOrderItem> medications;
  final InvestigationOrdersData investigations;
  final ProcedureOrdersData procedures;
  final String? nursingInstructions;
  final String? followUpPlan;
  final String? admissionDispositionPlan;

  PlanOrdersData({
    this.medications = const [],
    required this.investigations,
    required this.procedures,
    this.nursingInstructions,
    this.followUpPlan,
    this.admissionDispositionPlan,
  });

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'medications': medications.map((m) => m.toMap()).toList(),
      'investigations': investigations.toMap(),
      'procedures': procedures.toMap(),
      'nursingInstructions': nursingInstructions,
      'followUpPlan': followUpPlan,
      'admissionDispositionPlan': admissionDispositionPlan,
    };
    map.removeWhere((key, value) => value == null);
    return map;
  }

  factory PlanOrdersData.fromMap(Map<String, dynamic> map) {
    return PlanOrdersData(
      medications: (map['medications'] as List? ?? [])
          .map((m) => MedicationOrderItem.fromMap(Map<String, dynamic>.from(m)))
          .toList(),
      investigations: map['investigations'] != null
          ? InvestigationOrdersData.fromMap(Map<String, dynamic>.from(map['investigations']))
          : InvestigationOrdersData(),
      procedures: map['procedures'] != null
          ? ProcedureOrdersData.fromMap(Map<String, dynamic>.from(map['procedures']))
          : ProcedureOrdersData(),
      nursingInstructions: map['nursingInstructions'],
      followUpPlan: map['followUpPlan'],
      admissionDispositionPlan: map['admissionDispositionPlan'],
    );
  }
}

class ClinicalProgressNoteData {
  final String subjective;
  final String objective;
  final String assessment;
  final String plan;
  final String? patientCondition; // e.g. Improving, Stable, Guarded, Critical, Deteriorating

  ClinicalProgressNoteData({
    required this.subjective,
    required this.objective,
    required this.assessment,
    required this.plan,
    this.patientCondition,
  });

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'subjective': subjective,
      'objective': objective,
      'assessment': assessment,
      'plan': plan,
      'patientCondition': patientCondition,
    };
    map.removeWhere((key, value) => value == null);
    return map;
  }

  factory ClinicalProgressNoteData.fromMap(Map<String, dynamic> map) {
    return ClinicalProgressNoteData(
      subjective: map['subjective'] ?? '',
      objective: map['objective'] ?? '',
      assessment: map['assessment'] ?? '',
      plan: map['plan'] ?? '',
      patientCondition: map['patientCondition'],
    );
  }
}

class NurseProgressNoteData {
  final String shift; // e.g. Morning Shift, Evening Shift, Night Shift
  final String nursingAssessment;
  final String interventions;
  final String? vitalSignsSummary;
  final String nursingPlanHandover;
  final String? patientCondition; // e.g. Stable, Satisfactory, Unstable, Critical

  NurseProgressNoteData({
    required this.shift,
    required this.nursingAssessment,
    required this.interventions,
    this.vitalSignsSummary,
    required this.nursingPlanHandover,
    this.patientCondition,
  });

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'shift': shift,
      'nursingAssessment': nursingAssessment,
      'interventions': interventions,
      'vitalSignsSummary': vitalSignsSummary,
      'nursingPlanHandover': nursingPlanHandover,
      'patientCondition': patientCondition,
    };
    map.removeWhere((key, value) => value == null);
    return map;
  }

  factory NurseProgressNoteData.fromMap(Map<String, dynamic> map) {
    return NurseProgressNoteData(
      shift: map['shift'] ?? 'Morning Shift',
      nursingAssessment: map['nursingAssessment'] ?? '',
      interventions: map['interventions'] ?? '',
      vitalSignsSummary: map['vitalSignsSummary'],
      nursingPlanHandover: map['nursingPlanHandover'] ?? '',
      patientCondition: map['patientCondition'],
    );
  }
}

class GenericNoteData {
  final String title;
  final String content;
  final List<String> attachments;
  final String? category;

  GenericNoteData({
    required this.title,
    required this.content,
    this.attachments = const [],
    this.category,
  });

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'title': title,
      'content': content,
      'attachments': attachments,
      'category': category,
    };
    map.removeWhere((key, value) => value == null);
    return map;
  }

  factory GenericNoteData.fromMap(Map<String, dynamic> map) {
    return GenericNoteData(
      title: map['title'] ?? 'Clinical Note',
      content: map['content'] ?? '',
      attachments: List<String>.from(map['attachments'] ?? []),
      category: map['category'],
    );
  }
}

// --- MAIN CLINICAL ENTRY MODEL ---

class ClinicalEntry {
  final String id;
  final String encounterId;
  final String patientId;
  final ClinicalEntryType type;

  /// The catalogue code the row carries, which is [type]'s name for the
  /// eight built-in shapes and something else for a type a facility added
  /// to `clinical_note_types`. Such a note documents through the generic
  /// shape — [type] is [ClinicalEntryType.genericNote] — but is stored,
  /// listed and governed under its own code. Losing it would relabel a
  /// transfer note as a plain note on the next save.
  final String typeCode;

  // Author details
  final String authorId;
  final String authorName;
  final String authorRole;
  final String? authorDepartment;

  // Timestamps & Audit Versioning
  final DateTime createdAt;
  final DateTime? updatedAt;
  final int version;
  final String? previousVersionId;

  // --- Lifecycle, all server-owned -----------------------------------------
  // Read from the row; never written back. sign_clinical_note() and its two
  // siblings are the only writers, and guard_clinical_entry_write() raises on
  // any other path — so a client that sent these would at best be ignored and
  // at worst be refused.
  final ClinicalNoteStatus status;
  final String? authorProfileId;
  final String? signedBy;
  final String? signedById;
  final DateTime? signedAt;
  final String? cosignedBy;
  final String? cosignedById;
  final DateTime? cosignedAt;
  final String? errorReason;

  /// Set on an addendum, naming the signed note it appends to. The parent is
  /// never modified by its addenda.
  final String? parentNoteId;

  /// Why this addendum was written. Null on a note that is not one.
  final String? addendumReason;

  /// The note this was copied forward from, if it was.
  final String? createdFromId;

  /// Per-section narrative provenance, keyed by payload field.
  ///
  /// Held here rather than inside [payload] because the payload is serialised
  /// by whichever of the eight typed classes matches [type], and each of those
  /// emits its own known keys and drops the rest — provenance stored beside
  /// `hpi` would be read once and lost on the next save. It is also not
  /// payload: the payload is what was documented, this is how the text was
  /// produced.
  ///
  /// A section absent from this map reads as `NarrativeOrigin.unknown`, which
  /// the composer treats as untouchable.
  final Map<String, dynamic> narrativeProvenance;

  bool get isAddendum => parentNoteId != null;

  // Specific Payloads (one is present depending on type)
  final InitialAssessmentData? initialAssessment;
  final FullHxExData? fullHxEx;
  final DiagnosisData? diagnosis;
  final ConsultationData? consultation;
  final PlanOrdersData? planOrders;
  final ClinicalProgressNoteData? clinicalProgress;
  final NurseProgressNoteData? nurseProgress;
  final GenericNoteData? _genericNote;

  /// The sections of a note whose type the catalogue holds but the app has
  /// no bespoke shape for: section key to text, as the type's template
  /// lists them. Empty on every built-in type.
  final Map<String, dynamic> freePayload;

  /// The note as the clinician wrote it: one markdown document whose
  /// headings are its sections. When present it is the stored truth — the
  /// named fields are derived from it on save and the composer opens it
  /// verbatim. Null on a note written before documents were kept, whose
  /// fields are then composed into one.
  ///
  /// Kept inside the payload JSON under `document`, so the version trail
  /// and the row adapter carry it with no change of their own.
  final String? document;

  /// The generic-shaped payload. For a catalogue-only type it is derived
  /// from [freePayload] — a title if the template has one, and the sections
  /// as headed markdown — so every reader of a generic note goes on
  /// working without knowing the shape changed. It is never stored for
  /// such a note; [toMap] writes [freePayload] under the code instead.
  GenericNoteData? get genericNote {
    if (!hasCatalogueOnlyType) return _genericNote;
    final title = freePayload['title'];
    return GenericNoteData(
      title: title is String ? title : '',
      content: freeText,
    );
  }

  /// [freePayload]'s prose, each non-empty section under a markdown heading
  /// made from its key. What a catalogue-only note reads as anywhere the
  /// chart shows a body rather than sections.
  String get freeText => [
    for (final entry in freePayload.entries)
      if (entry.key != 'title' &&
          entry.value is String &&
          (entry.value as String).trim().isNotEmpty)
        '## ${titleFromKey(entry.key)}\n${(entry.value as String).trim()}',
  ].join('\n\n');

  /// `reasonForTransfer` as `Reason For Transfer`.
  static String titleFromKey(String key) {
    final spaced = key.replaceAllMapped(
      RegExp(r'(?<=[a-z0-9])([A-Z])'),
      (m) => ' ${m[1]}',
    );
    return spaced.isEmpty ? key : spaced[0].toUpperCase() + spaced.substring(1);
  }

  /// Whether this is a visit's assessment: the initial assessment, or the
  /// trauma assessment an injured patient has instead. One per ER visit.
  bool get isVisitAssessment =>
      type == ClinicalEntryType.initialAssessment ||
      typeCode == traumaAssessmentCode;

  String get entryTitle {
    if (type == ClinicalEntryType.genericNote &&
        genericNote != null &&
        genericNote!.title.trim().isNotEmpty) {
      return genericNote!.title;
    }
    return type.displayName;
  }

  ClinicalEntry({
    required this.id,
    required this.encounterId,
    required this.patientId,
    required this.type,
    String? typeCode,
    required this.authorId,
    required this.authorName,
    required this.authorRole,
    this.authorDepartment,
    required this.createdAt,
    this.updatedAt,
    this.version = 1,
    this.previousVersionId,
    this.status = ClinicalNoteStatus.draft,
    this.authorProfileId,
    this.signedBy,
    this.signedById,
    this.signedAt,
    this.cosignedBy,
    this.cosignedById,
    this.cosignedAt,
    this.errorReason,
    this.parentNoteId,
    this.addendumReason,
    this.createdFromId,
    this.narrativeProvenance = const {},
    this.initialAssessment,
    this.fullHxEx,
    this.diagnosis,
    this.consultation,
    this.planOrders,
    this.clinicalProgress,
    this.nurseProgress,
    GenericNoteData? genericNote,
    Map<String, dynamic>? freePayload,
    this.document,
  }) : typeCode = typeCode ?? type.name,
       // Callers name it genericNote; the field is private so the derived
       // getter can stand in front of it.
       // ignore: prefer_initializing_formals
       _genericNote = genericNote,
       freePayload = freePayload ?? const {};

  /// Whether this note's type is one the catalogue holds but the app has no
  /// bespoke shape for.
  bool get hasCatalogueOnlyType => typeCode != type.name;

  ClinicalEntry copyWith({
    String? id,
    String? encounterId,
    String? patientId,
    ClinicalEntryType? type,
    String? typeCode,
    String? authorId,
    String? authorName,
    String? authorRole,
    String? authorDepartment,
    DateTime? createdAt,
    DateTime? updatedAt,
    int? version,
    String? previousVersionId,
    ClinicalNoteStatus? status,
    String? authorProfileId,
    String? signedBy,
    String? signedById,
    DateTime? signedAt,
    String? cosignedBy,
    String? cosignedById,
    DateTime? cosignedAt,
    String? errorReason,
    String? parentNoteId,
    String? addendumReason,
    String? createdFromId,
    Map<String, dynamic>? narrativeProvenance,
    InitialAssessmentData? initialAssessment,
    FullHxExData? fullHxEx,
    DiagnosisData? diagnosis,
    ConsultationData? consultation,
    PlanOrdersData? planOrders,
    ClinicalProgressNoteData? clinicalProgress,
    NurseProgressNoteData? nurseProgress,
    GenericNoteData? genericNote,
    Map<String, dynamic>? freePayload,
    String? document,
  }) {
    return ClinicalEntry(
      id: id ?? this.id,
      encounterId: encounterId ?? this.encounterId,
      patientId: patientId ?? this.patientId,
      type: type ?? this.type,
      // A new type is a new code unless the caller says otherwise; keeping
      // the old code under a different shape would misfile the note.
      typeCode:
          typeCode ??
          (type != null && type != this.type ? type.name : this.typeCode),
      authorId: authorId ?? this.authorId,
      authorName: authorName ?? this.authorName,
      authorRole: authorRole ?? this.authorRole,
      authorDepartment: authorDepartment ?? this.authorDepartment,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      version: version ?? this.version,
      previousVersionId: previousVersionId ?? this.previousVersionId,
      status: status ?? this.status,
      authorProfileId: authorProfileId ?? this.authorProfileId,
      signedBy: signedBy ?? this.signedBy,
      signedById: signedById ?? this.signedById,
      signedAt: signedAt ?? this.signedAt,
      cosignedBy: cosignedBy ?? this.cosignedBy,
      cosignedById: cosignedById ?? this.cosignedById,
      cosignedAt: cosignedAt ?? this.cosignedAt,
      errorReason: errorReason ?? this.errorReason,
      parentNoteId: parentNoteId ?? this.parentNoteId,
      addendumReason: addendumReason ?? this.addendumReason,
      createdFromId: createdFromId ?? this.createdFromId,
      narrativeProvenance: narrativeProvenance ?? this.narrativeProvenance,
      initialAssessment: initialAssessment ?? this.initialAssessment,
      fullHxEx: fullHxEx ?? this.fullHxEx,
      diagnosis: diagnosis ?? this.diagnosis,
      consultation: consultation ?? this.consultation,
      planOrders: planOrders ?? this.planOrders,
      clinicalProgress: clinicalProgress ?? this.clinicalProgress,
      nurseProgress: nurseProgress ?? this.nurseProgress,
      genericNote: genericNote ?? _genericNote,
      freePayload: freePayload ?? this.freePayload,
      document: document ?? this.document,
    );
  }

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'id': id,
      'encounterId': encounterId,
      'patientId': patientId,
      'type': typeCode,
      'authorId': authorId,
      'authorName': authorName,
      'authorRole': authorRole,
      'authorDepartment': authorDepartment,
      'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      'updatedAt': AppDateTimeUtils.toUtcIso(updatedAt),
      'version': version,
      'previousVersionId': previousVersionId,
      'status': status.code,
      'authorProfileId': authorProfileId,
      'signedBy': signedBy,
      'signedById': signedById,
      'signedAt': AppDateTimeUtils.toUtcIso(signedAt),
      'cosignedBy': cosignedBy,
      'cosignedById': cosignedById,
      'cosignedAt': AppDateTimeUtils.toUtcIso(cosignedAt),
      'errorReason': errorReason,
      'parentNoteId': parentNoteId,
      'addendumReason': addendumReason,
      'createdFromId': createdFromId,
      'narrativeProvenance': narrativeProvenance,
      'initialAssessment': initialAssessment?.toMap(),
      'fullHxEx': fullHxEx?.toMap(),
      'diagnosis': diagnosis?.toMap(),
      'consultation': consultation?.toMap(),
      'planOrders': planOrders?.toMap(),
      'clinicalProgress': clinicalProgress?.toMap(),
      'nurseProgress': nurseProgress?.toMap(),
      // A catalogue-only type is stored under its own code, never as a
      // generic note: the row adapter keys the payload by the type column.
      if (hasCatalogueOnlyType)
        typeCode: Map<String, dynamic>.from(freePayload)
      else
        'genericNote': _genericNote?.toMap(),
    };
    map.removeWhere((key, value) => value == null);
    // The document rides inside the payload object, beside the fields
    // derived from it.
    if (document != null && map[typeCode] is Map) {
      map[typeCode] = {
        ...Map<String, dynamic>.from(map[typeCode] as Map),
        'document': document,
      };
    }
    return map;
  }

  factory ClinicalEntry.fromMap(Map<String, dynamic> map, {String? docId}) {
    final rawType = map['type']?.toString();
    final type = ClinicalEntryType.fromString(rawType ?? 'initialAssessment');
    // A code the app knows — a type's name or one of the spellings
    // fromString accepts — is a built-in shape. Anything else is a type the
    // catalogue holds, whose payload sits under its own code: the row
    // adapter keys it by the type column. A note of such a type written
    // before it had a free payload sits under the generic key instead.
    final catalogueOnly =
        rawType != null &&
        rawType.isNotEmpty &&
        !ClinicalEntryType.isKnownCode(rawType);
    final free = catalogueOnly
        ? (map[rawType] ?? map['genericNote'])
        : null;
    final payloadObject = rawType == null ? null : map[rawType];
    final document = payloadObject is Map && payloadObject['document'] is String
        ? payloadObject['document'] as String
        : null;
    return ClinicalEntry(
      id: docId ?? map['id'] ?? '',
      encounterId: map['encounterId'] ?? '',
      patientId: map['patientId'] ?? '',
      type: type,
      typeCode: catalogueOnly ? rawType : type.name,
      document: document,
      freePayload: free is Map
          ? (Map<String, dynamic>.from(free)..remove('document'))
          : null,
      authorId: map['authorId'] ?? '',
      authorName: map['authorName'] ?? 'Unknown Provider',
      authorRole: map['authorRole'] ?? 'Doctor',
      authorDepartment: map['authorDepartment'],
      createdAt: AppDateTimeUtils.parseToLocalRequired(map['createdAt']),
      updatedAt: AppDateTimeUtils.parseToLocal(map['updatedAt']),
      version: map['version'] ?? 1,
      previousVersionId: map['previousVersionId'],
      status: ClinicalNoteStatus.fromString(map['status']),
      authorProfileId: map['authorProfileId'],
      signedBy: map['signedBy'],
      signedById: map['signedById'],
      signedAt: AppDateTimeUtils.parseToLocal(map['signedAt']),
      cosignedBy: map['cosignedBy'],
      cosignedById: map['cosignedById'],
      cosignedAt: AppDateTimeUtils.parseToLocal(map['cosignedAt']),
      errorReason: map['errorReason'],
      parentNoteId: map['parentNoteId'],
      addendumReason: map['addendumReason'],
      createdFromId: map['createdFromId'],
      narrativeProvenance: map['narrativeProvenance'] is Map
          ? Map<String, dynamic>.from(map['narrativeProvenance'] as Map)
          : const {},
      initialAssessment: map['initialAssessment'] != null
          ? InitialAssessmentData.fromMap(Map<String, dynamic>.from(map['initialAssessment']))
          : null,
      fullHxEx: map['fullHxEx'] != null
          ? FullHxExData.fromMap(Map<String, dynamic>.from(map['fullHxEx']))
          : null,
      diagnosis: map['diagnosis'] != null
          ? DiagnosisData.fromMap(Map<String, dynamic>.from(map['diagnosis']))
          : null,
      consultation: map['consultation'] != null
          ? ConsultationData.fromMap(Map<String, dynamic>.from(map['consultation']))
          : null,
      planOrders: map['planOrders'] != null
          ? PlanOrdersData.fromMap(Map<String, dynamic>.from(map['planOrders']))
          : null,
      clinicalProgress: map['clinicalProgress'] != null
          ? ClinicalProgressNoteData.fromMap(Map<String, dynamic>.from(map['clinicalProgress']))
          : null,
      nurseProgress: map['nurseProgress'] != null
          ? NurseProgressNoteData.fromMap(Map<String, dynamic>.from(map['nurseProgress']))
          : null,
      genericNote: !catalogueOnly && map['genericNote'] is Map
          ? GenericNoteData.fromMap(
              Map<String, dynamic>.from(map['genericNote'] as Map),
            )
          : null,
    );
  }

  /// This note's payload as stored: the one typed payload object, untagged.
  ///
  /// The row keeps exactly this under `payload`, because `type` already names
  /// which of the eight it is. Callers that need to read or filter a note's
  /// content without switching on all eight fields use this.
  Map<String, dynamic> get payload {
    if (hasCatalogueOnlyType) return Map<String, dynamic>.from(freePayload);
    final full = toMap();
    final value = full[type.name];
    // The fields only: the document is the note's text, not one of them.
    return value is Map
        ? (Map<String, dynamic>.from(value)..remove('document'))
        : <String, dynamic>{};
  }

  /// Rebuilds a note from a stored payload and its type.
  ///
  /// Both `clinical_entries.payload` and `clinical_note_versions.payload` hold
  /// the one payload object on its own, untagged, because the row's `type`
  /// already names which of the eight it is — and a type's `.name` is exactly
  /// the key [fromMap] expects that payload under. That identity is what lets
  /// a version row, which stores no more than a type and a payload, come back
  /// as a whole note.
  ///
  /// [identity] supplies what a payload cannot carry: the encounter, the
  /// patient and the authorship recorded on the note itself. [occurredAt] and
  /// [version] belong to the version being rebuilt, not to the live note.
  factory ClinicalEntry.fromTypedPayload({
    required ClinicalEntryType type,
    required Object? payload,
    required ClinicalEntry identity,
    required int version,
    required DateTime occurredAt,
    String? authorName,
    String? typeCode,
  }) {
    return ClinicalEntry.fromMap({
      'id': identity.id,
      'encounterId': identity.encounterId,
      'patientId': identity.patientId,
      'type': typeCode ?? type.name,
      'authorId': identity.authorId,
      'authorName': authorName ?? identity.authorName,
      'authorRole': identity.authorRole,
      'authorDepartment': identity.authorDepartment,
      'createdAt': occurredAt.toIso8601String(),
      'updatedAt': occurredAt.toIso8601String(),
      'version': version,
      if (payload is Map)
        (typeCode ?? type.name): Map<String, dynamic>.from(payload),
    }, docId: identity.id);
  }
}

/// A signed note whose type needs a second signature and has none yet: one
/// row of clinical_notes_awaiting_cosign, the cosign queue.
class NoteAwaitingCosign {
  final String id;
  final String encounterId;
  final String patientId;
  final String typeName;
  final String authorName;
  final String? signedBy;
  final String? signedById;
  final DateTime signedAt;

  const NoteAwaitingCosign({
    required this.id,
    required this.encounterId,
    required this.patientId,
    required this.typeName,
    required this.authorName,
    this.signedBy,
    this.signedById,
    required this.signedAt,
  });

  factory NoteAwaitingCosign.fromRow(Map<String, dynamic> row) => NoteAwaitingCosign(
        id: row['id'].toString(),
        encounterId: row['encounter_id'].toString(),
        patientId: row['patient_id'].toString(),
        typeName: (row['type_name'] ?? row['type'] ?? 'Note').toString(),
        authorName: (row['author_name'] ?? '').toString(),
        signedBy: row['signed_by']?.toString(),
        signedById: row['signed_by_id']?.toString(),
        signedAt: AppDateTimeUtils.parseToLocal(row['signed_at']) ??
            AppDateTimeUtils.parseToLocal(row['created_at']) ??
            DateTime.now(),
      );
}
