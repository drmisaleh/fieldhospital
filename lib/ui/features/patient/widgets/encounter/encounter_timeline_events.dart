import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:get/get.dart';

import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/patient.dart';
import '../../../../../data/models/clinical_entry.dart';
import '../../../../../data/models/clinical_plan_model.dart';
import '../../../../../data/models/clinical_action_models.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../../../surgery/controllers/surgery_controller.dart';
import '../../../workspace/widgets/patient_scope.dart';
import '../../controllers/patient_controller.dart';
import '../../models/encounter_timeline_models.dart';

/// Everything that happened during an encounter, flattened into one list the
/// timeline can sort. The chart reads its events from here rather than from a
/// dozen collections, so a new kind of event shows up in one place.

/// The prefix a surgery's name carries in one place and not the other,
/// stripped before two names are compared.
///
/// Compiled once. It used to be built inside the comparison itself, which
/// runs per action per surgery - a few thousand regex compilations every
/// time the chart rebuilt.
final RegExp _surgeryNamePrefix = RegExp(
  r'^(surgery|surgical procedure|procedure):\s*',
  caseSensitive: false,
);

String _normalisedProcedureName(String raw) =>
    raw.replaceFirst(_surgeryNamePrefix, '').trim().toLowerCase();

List<EncounterEventItem> buildEncounterTimelineEvents(
  BuildContext context,
  ClinicalService encounter,
  Patient patient,
  SurgeryController surgeryCtrl,
  PatientController patientCtrl, [
  List<ClinicalAction>? actions,
  List<ClinicalPlan>? plans,
  List<MedicationAdministrationRecord>? administrations,
]) {
  final List<EncounterEventItem> events = [];
  final authCtrl = Get.find<AuthController>();

  // 1. Encounter Started
  final startVal = encounter.admissionDateTime ?? encounter.timestamp;
  events.add(
    EncounterEventItem(
      id: 'enc_start_${encounter.id}',
      date: startVal,
      type: TimelineEventType.encounterStarted,
      title: '${encounter.type.displayName} Started',
      subtitle: 'Encounter registered in system',
      // A name, never the raw id that created_by holds.
      authorName: authCtrl.getUserName(encounter.createdBy, fallback: 'Not recorded'),
    ),
  );

  // 2. Clinical Entries (Initial Assessment, Consultations, Progress Notes)
  final clinicalEntries = PatientScope.sessionOrFocused(context).selectedEncounterClinicalEntries;
  for (final entry in clinicalEntries) {
    if (entry.type == ClinicalEntryType.diagnosis) continue;
    TimelineEventType itemType = TimelineEventType.progressNote;
    if (entry.type == ClinicalEntryType.initialAssessment ||
        entry.type == ClinicalEntryType.fullHxEx) {
      itemType = TimelineEventType.initialAssessment;
    } else if (entry.type == ClinicalEntryType.consultation) {
      itemType = TimelineEventType.consultation;
    }
    events.add(
      EncounterEventItem(
        id: 'entry_${entry.id}',
        date: entry.createdAt,
        type: itemType,
        clinicalEntry: entry,
        title: entry.type.displayName,
        subtitle:
            entry.initialAssessment?.chiefComplaint ??
            entry.fullHxEx?.hpi ??
            entry.type.displayName,
        authorName: authCtrl.getUserName(entry.authorId),
      ),
    );
  }

  // 3. Vital Signs Logged
  final vitalsList = PatientScope.sessionOrFocused(context).selectedEncounterVitals;
  for (final v in vitalsList) {
    final bpStr = v.bloodPressure != null && v.bloodPressure!.isNotEmpty
        ? "BP: ${v.bloodPressure} mmHg | "
        : "";
    final hrStr = v.heartRate != null ? "HR: ${v.heartRate} bpm | " : "";
    final spo2Str = v.spo2 != null ? "SpO2: ${v.spo2}% | " : "";
    final tempStr = v.temperature != null ? "Temp: ${v.temperature}°C" : "";
    final subText = '$bpStr$hrStr$spo2Str$tempStr'.trim();
    events.add(
      EncounterEventItem(
        id: 'vit_${v.id}',
        date: v.timestamp,
        type: TimelineEventType.vitalSigns,
        vitals: v,
        title: 'Vital Signs Recorded',
        subtitle: subText.endsWith('|')
            ? subText.substring(0, subText.length - 1).trim()
            : subText,
        authorName: authCtrl.getUserName(v.createdBy),
      ),
    );
  }

  // 4. Encounter Diagnoses
  final diagEntries = PatientScope.sessionOrFocused(context).selectedEncounterClinicalEntries.where(
    (e) => e.type == ClinicalEntryType.diagnosis && e.diagnosis != null,
  );
  for (final entry in diagEntries) {
    final d = entry.diagnosis!;
    events.add(
      EncounterEventItem(
        id: 'diag_${entry.id}',
        date: entry.createdAt,
        type: TimelineEventType.diagnosis,
        title: 'Diagnosis: ${d.diagnosisName}',
        subtitle:
            'Status: ${d.status.displayName} | Priority: ${d.priority.displayName}${d.icd10Code != null ? " (${d.icd10Code})" : ""}',
        authorName: authCtrl.getUserName(entry.authorId),
      ),
    );
  }

  // 7. Lab Orders & Lab Results
  //
  // Materialised, not left as a lazy `where`: the dedup below asks it a
  // question per action, and a lazy filter answers each one by walking every
  // lab request in the hospital again.
  final labReqs = patientCtrl.allLabRequests
      .where((l) => l.encounterId == encounter.id)
      .toList();
  // One event per lab: its result once there is one (saying when it was
  // ordered), its order until then. A finished lab used to appear twice,
  // as two full cards of the same request.
  for (final lab in labReqs) {
    final resulted = lab.testResults.isNotEmpty || lab.status == 'completed';
    events.add(
      resulted
          ? EncounterEventItem(
              id: 'lab_res_${lab.id}',
              date: lab.completedAt ?? lab.timestamp,
              type: TimelineEventType.labResult,
              lab: lab,
              title: 'Lab Result Ready: ${lab.title}',
              subtitle:
                  '${lab.testResults.length} parameter(s) reported · ordered ${DateFormat('MMM d, HH:mm').format(lab.timestamp)}',
              statusText: lab.status,
            )
          : EncounterEventItem(
              id: 'lab_ord_${lab.id}',
              date: lab.timestamp,
              type: TimelineEventType.labOrdered,
              lab: lab,
              title: 'Lab Ordered: ${lab.title}',
              subtitle: 'Priority: ${lab.priority.displayName}',
              statusText: lab.status,
            ),
    );
  }

  // 8. Radiology Requests
  final radReqs = patientCtrl.allRadiologyRequests
      .where((r) => r.encounterId == encounter.id)
      .toList();
  for (final rad in radReqs) {
    events.add(
      EncounterEventItem(
        id: 'rad_${rad.id}',
        date: rad.timestamp,
        type: TimelineEventType.imaging,
        radiology: rad,
        title: 'Radiology Request: ${rad.title}',
        subtitle: 'Priority: ${rad.priority.displayName}',
        statusText: rad.status,
      ),
    );
  }

  // 9. Surgical Procedures
  // This encounter's surgeries, and the patient's unlinked ones that fall
  // inside this admission (from 12 h before it to its discharge). With no
  // upper bound, every later encounter's surgery showed up here too.
  final surgeries = surgeryCtrl.surgeries.where((s) {
    if (s.encounterId == encounter.id) return true;
    if (s.encounterId.isNotEmpty) return false;
    final admitted = encounter.admissionDateTime;
    if (s.patientId != patient.id ||
        encounter.type != ServiceType.admission ||
        admitted == null) {
      return false;
    }
    final at = s.scheduledDateTime;
    final out = encounter.dischargeDateTime;
    return at.isAfter(admitted.subtract(const Duration(hours: 12))) &&
        (out == null || !at.isAfter(out));
  }).toList();

  for (final surg in surgeries) {
    events.add(
      EncounterEventItem(
        id: 'surg_${surg.id}',
        // When it is scheduled, as the card shows it: a postponed case's
        // preferred date sorted it to the top of the list.
        date: surg.scheduledDateTime,
        type: TimelineEventType.procedure,
        surgery: surg,
        title: 'Surgical Procedure: ${surg.procedureName}',
        subtitle:
            'Surgeon: ${surg.operatingSurgeon ?? "N/A"} | OR: ${surg.operatingRoom ?? "Main OR"}',
        statusText: surg.status,
      ),
    );
  }

  // 10. Clinical Plans
  final activePlans = plans ?? const <ClinicalPlan>[];
  for (final plan in activePlans) {
    // Orders placed outside a plan are on the timeline as themselves; the
    // list that holds them is not a plan that was made.
    if (plan.isOrderList) continue;
    events.add(
      EncounterEventItem(
        id: 'plan_${plan.id}',
        date: plan.createdAt,
        type: TimelineEventType.plan,
        plan: plan,
        title: 'Clinical Plan: ${plan.title}',
        subtitle: plan.summary,
        authorName: authCtrl.getUserName(plan.createdById),
      ),
    );
  }

  // 11. Clinical Actions (Consults, Procedures, Interventions)
  //
  // An action that is already on the timeline as a surgery, a lab or an
  // imaging request must not appear a second time. What counts as "already
  // there" is the same id, or the same name once both sides are written the
  // same way.
  //
  // Asked as a set lookup rather than a scan per action: these were three
  // nested loops over hospital-wide lists, and the surgery one compiled two
  // regexes on every comparison.
  final surgeryIds = {for (final s in surgeries) s.id};
  final surgeryNames = {
    for (final s in surgeries) _normalisedProcedureName(s.procedureName),
  };
  final labIds = {for (final l in labReqs) l.id};
  final labTitles = {for (final l in labReqs) l.title.trim().toLowerCase()};
  final radIds = {for (final r in radReqs) r.id};
  final radTitles = {for (final r in radReqs) r.title.trim().toLowerCase()};

  final activeActions = actions ?? const <ClinicalAction>[];
  for (final act in activeActions) {
    if (act.actionCategory == ActionCategory.surgery ||
        act is SurgeryActionOrder) {
      final actName = _normalisedProcedureName(
        act is SurgeryActionOrder ? act.procedureName : act.title,
      );
      if (surgeryIds.contains(act.id) || surgeryNames.contains(actName)) {
        continue;
      }
    }
    if (act.actionCategory == ActionCategory.laboratory &&
        (labIds.contains(act.id) ||
            labTitles.contains(act.title.trim().toLowerCase()))) {
      continue;
    }
    if (act.actionCategory == ActionCategory.radiology &&
        (radIds.contains(act.id) ||
            radTitles.contains(act.title.trim().toLowerCase()))) {
      continue;
    }

    TimelineEventType actType = TimelineEventType.action;
    if (act.actionCategory == ActionCategory.consultation) {
      actType = TimelineEventType.consultation;
    } else if (act.actionCategory == ActionCategory.procedure ||
        act.actionCategory == ActionCategory.surgery) {
      actType = TimelineEventType.procedure;
    }
    events.add(
      EncounterEventItem(
        id: 'act_${act.id}',
        date: act.createdAt,
        type: actType,
        action: act,
        title: act.title,
        subtitle: act.description,
        authorName: authCtrl.getUserName(act.requestedById ?? act.requestedBy),
        statusText: act.status,
      ),
    );
  }

  // 12. Discharge Event
  if (encounter.dischargeDateTime != null) {
    events.add(
      EncounterEventItem(
        id: 'enc_disc_${encounter.id}',
        date: encounter.dischargeDateTime!,
        type: TimelineEventType.discharge,
        title: 'Encounter Discharged',
        subtitle:
            'Disposition: ${encounter.disposition?.displayName ?? "Completed"}',
        authorName: authCtrl.getUserName(encounter.dischargedById ?? encounter.createdBy),
      ),
    );
  }

  // 13. Medication Administration Log Events (eMAR)
  final activeAdmins =
      administrations ?? const <MedicationAdministrationRecord>[];
  for (final mar in activeAdmins) {
    events.add(
      EncounterEventItem(
        id: 'mar_${mar.id}',
        date: mar.administeredTime ?? mar.createdAt,
        type: TimelineEventType.medicationAdministered,
        medAdminLog: mar,
        title: marEventTitle(mar),
        subtitle: marEventSubtitle(mar),
        // Who recorded it, or nobody named: a dose is never put down to "Nurse".
        authorName: mar.administeredById != null && Get.isRegistered<AuthController>()
            ? Get.find<AuthController>().getUserName(mar.administeredById, fallback: 'Not recorded')
            : 'Not recorded',
        statusText: mar.status.displayName,
      ),
    );
  }

  // Deduplicate items by unique ID
  final seenIds = <String>{};
  final uniqueEvents = <EncounterEventItem>[];
  for (final ev in events) {
    if (seenIds.add(ev.id)) {
      uniqueEvents.add(ev);
    }
  }

  // Sort chronologically (newest first)
  uniqueEvents.sort((a, b) => b.date.compareTo(a.date));
  return uniqueEvents;
}

// --- DIALOGS ---

// --- ENCOUNTER DIAGNOSES SECTION METHODS ---

List<EncounterDiagnosisDisplayItem> buildEncounterDiagnosisItems(
  BuildContext context,
  ClinicalService encounter,
  PatientController patientCtrl,
) {
  final List<EncounterDiagnosisDisplayItem> items = [];
  final authCtrl = Get.find<AuthController>();

  final Set<String> seenEntryIds = {};
  final List<ClinicalEntry> entries = [];

  for (final e in PatientScope.sessionOrFocused(context).selectedEncounterClinicalEntries) {
    seenEntryIds.add(e.id);
    entries.add(e);
  }

  for (final entry in entries) {
    if (entry.type == ClinicalEntryType.diagnosis &&
        entry.diagnosis != null) {
      final d = entry.diagnosis!;
      items.add(
        EncounterDiagnosisDisplayItem(
          id: entry.id,
          diagnosisName: d.diagnosisName,
          icd10Code: d.icd10Code,
          status: d.status,
          priority: d.priority,
          notes: d.notes,
          addedAt: entry.createdAt,
          authorId: entry.authorId,
          authorName: authCtrl.getUserName(entry.authorId),
          authorRole: entry.authorRole,
          sourceEntryId: entry.id,
          sourceEntryType: entry.type,
          sourceEntry: entry,
        ),
      );
    }
  }

  return items;
}



/// A dose's line on the timeline, by what happened to it. Every record used
/// to read "Administered", so a held or refused dose looked given.
String marEventTitle(MedicationAdministrationRecord mar) {
  final drug = mar.medicationName ?? 'Medication';
  return switch (mar.status) {
    AdministrationStatus.given => '$drug given',
    AdministrationStatus.delayed => '$drug given late',
    AdministrationStatus.held => '$drug held',
    AdministrationStatus.refused => '$drug refused',
    AdministrationStatus.missed => '$drug missed',
    AdministrationStatus.notAvailable => '$drug not available',
    AdministrationStatus.scheduled => '$drug due',
    AdministrationStatus.enteredInError => '$drug entered in error',
  };
}

/// The dose and route as recorded; a missing route is not filled in.
String marEventSubtitle(MedicationAdministrationRecord mar) {
  final dose = [mar.doseGiven, mar.administeredDoseUnit]
      .whereType<String>()
      .where((s) => s.trim().isNotEmpty)
      .join(' ');
  return [
    if (dose.isNotEmpty) 'Dose: $dose',
    'Route: ${(mar.routeUsed ?? '').trim().isEmpty ? 'not recorded' : mar.routeUsed}',
    'Status: ${mar.status.displayName}',
  ].join(' | ');
}
