import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/clinical_entry.dart';
import '../../../../data/models/clinical_plan_model.dart';
import '../../../../data/models/clinical_action_models.dart';

enum TimelineEventType {
  encounterStarted,
  initialAssessment,
  vitalSigns,
  diagnosis,
  medicationOrdered,
  medicationAdministered,
  labOrdered,
  labResult,
  imaging,
  consultation,
  procedure,
  progressNote,
  plan,
  discharge,
  // legacy fallbacks
  lab,
  radiology,
  surgery,
  clinicalEntry,
  action,
}

class EncounterEventItem {
  final String id;
  final DateTime date;
  final TimelineEventType type;
  final String? title;
  final String? subtitle;
  final String? authorName;
  final String? statusText;
  final LabActionOrder? lab;
  final RadiologyActionOrder? radiology;
  final SurgeryActionOrder? surgery;
  final ClinicalEntry? clinicalEntry;
  final ClinicalAction? action;
  final ClinicalPlan? plan;
  final MedicationOrder? medOrder;
  final MedicationAdministrationRecord? medAdminLog;
  final VitalEntry? vitals;
  final EncounterDiagnosisDisplayItem? diagnosisItem;

  EncounterEventItem({
    required this.id,
    required this.date,
    required this.type,
    this.title,
    this.subtitle,
    this.authorName,
    this.statusText,
    this.lab,
    this.radiology,
    this.surgery,
    this.clinicalEntry,
    this.action,
    this.plan,
    this.medOrder,
    this.medAdminLog,
    this.vitals,
    this.diagnosisItem,
  });
}

class EncounterDiagnosisDisplayItem {
  final String id;
  final String diagnosisName;
  final String? icd10Code;
  final DiagnosisStatus status;
  final DiagnosisPriority priority;
  final String? notes;
  final DateTime addedAt;
  final String authorId; // Staff ID
  final String authorName;
  final String? authorRole;
  final String? sourceEntryId;
  final ClinicalEntryType? sourceEntryType;
  final ClinicalEntry? sourceEntry;

  EncounterDiagnosisDisplayItem({
    required this.id,
    required this.diagnosisName,
    this.icd10Code,
    required this.status,
    required this.priority,
    this.notes,
    required this.addedAt,
    required this.authorId,
    required this.authorName,
    this.authorRole,
    this.sourceEntryId,
    this.sourceEntryType,
    this.sourceEntry,
  });
}
