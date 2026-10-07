import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../../app/routes/app_links.dart';
import '../../../../../../data/models/clinical_service.dart';
import '../../../../../../data/models/patient.dart';
import '../../../../../../data/models/clinical_plan_model.dart';
import '../../../../../../data/models/clinical_action_models.dart';
import '../../../../surgery/controllers/surgery_controller.dart';
import '../../../../../../data/models/clinical_entry.dart';
import '../../../../workspace/widgets/patient_scope.dart';
import '../../../../../../data/models/diagnosis_model.dart';
import '../../../controllers/diagnosis_controller.dart';
import '../../../controllers/patient_controller.dart';
import '../encounter_detail_shared.dart';
import '../../../../../../data/models/patient_allergy.dart';
import '../../allergies/patient_allergy_panel.dart';

/// How sick the patient is right now, in one band across the top of the
/// overview.
///
/// It counts what is open rather than listing it - so many diagnoses, so many
/// drugs, so many orders - and each count is a way into the tab that holds
/// them, which is why it needs [onGoToTab].

Widget buildEncounterClinicalStatusSection(
  BuildContext context,
  Patient patient,
  ClinicalService encounter,
  PatientController patientCtrl,
  bool canEdit, {
  required void Function(EncounterTab) onGoToTab,
  List<ClinicalAction> actions = const [],
  List<ClinicalPlan> plans = const [],
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final accentColor = encounterAccentColor(encounter);
  final surgeryCtrl = Get.find<SurgeryController>();

  // 1. Active Diagnoses / Problems
  final List<String> activeProblems = [];
  final Set<String> seenProblems = {};

  // This encounter's diagnoses only: one controller serves every chart, and
  // until it has this encounter's the list says "Loading" rather than "none".
  var diagnosesLoaded = !Get.isRegistered<DiagnosisController>();
  if (Get.isRegistered<DiagnosisController>()) {
    final dxCtrl = Get.find<DiagnosisController>();
    final held = dxCtrl.diagnosesOf(encounter.id);
    diagnosesLoaded = held != null;
    for (final d in held ?? const <DiagnosisModel>[]) {
      if (d.status != DiagnosisClinicalStatus.resolved &&
          d.status != DiagnosisClinicalStatus.cancelled &&
          d.status != DiagnosisClinicalStatus.ruledOut &&
          d.stage != DiagnosisStage.ruledOut) {
        final key = d.diagnosisName.trim().toLowerCase();
        if (seenProblems.add(key)) {
          final prefix =
              (d.isPrimary || d.priority == DiagnosisPriority.primary)
              ? '[Primary] '
              : '';
          final code = (d.icd10Code != null && d.icd10Code!.isNotEmpty)
              ? ' (${d.icd10Code})'
              : '';
          activeProblems.add('$prefix${d.diagnosisName}$code');
        }
      }
    }
  }

  // The patient's long-term problems belong on every chart they open: a
  // diabetic admitted with a fracture is still diabetic.
  if (Get.isRegistered<DiagnosisController>()) {
    final dxCtrl = Get.find<DiagnosisController>();
    if (dxCtrl.currentPatientId == encounter.patientId) {
      for (final d in dxCtrl.patientChronicProblems) {
        if (!DiagnosisController.isActive(d)) continue;
        final key = d.diagnosisName.trim().toLowerCase();
        if (seenProblems.add(key)) {
          final code = (d.icd10Code != null && d.icd10Code!.isNotEmpty)
              ? ' (${d.icd10Code})'
              : '';
          activeProblems.add('${d.diagnosisName}$code · long-term');
        }
      }
    }
  }

  for (final e in PatientScope.sessionOrFocused(
    context,
  ).selectedEncounterClinicalEntries) {
    if (e.type == ClinicalEntryType.diagnosis && e.diagnosis != null) {
      final d = e.diagnosis!;
      if (d.status != DiagnosisStatus.ruledOut) {
        final key = d.diagnosisName.trim().toLowerCase();
        if (seenProblems.add(key)) {
          final prefix = (d.priority == DiagnosisPriority.primary)
              ? '[Primary] '
              : '';
          final code = (d.icd10Code != null && d.icd10Code!.isNotEmpty)
              ? ' (${d.icd10Code})'
              : '';
          activeProblems.add('$prefix${d.diagnosisName}$code');
        }
      }
    }
  }

  // 2. Active Medication Orders / Treatments
  final List<String> activeTreatments = [];
  final Set<String> seenTreatments = {};

  final medCtrl = PatientScope.medicationsOf(context);
  for (final o in medCtrl.orders) {
    if (o.encounterId == encounter.id &&
        o.status == MedicationOrderStatus.active) {
      final key =
          '${o.medicationName.trim().toLowerCase()}_${o.dose}_${o.route}';
      if (seenTreatments.add(key)) {
        final freq = o.frequency.isNotEmpty ? ' • ${o.frequency}' : '';
        activeTreatments.add(
          '${o.medicationName} ${o.dose} ${o.unit} ${o.route}$freq',
        );
      }
    }
  }

  for (final a in actions) {
    if (a.encounterId == encounter.id &&
        (a.actionCategory == ActionCategory.medication ||
            a is MedicationActionOrder) &&
        !a.isCompleted &&
        a.status.toLowerCase() != 'cancelled') {
      if (a is MedicationActionOrder) {
        final drugName = a.medication;
        final key = '${drugName.trim().toLowerCase()}_${a.dose}_${a.route}';
        if (seenTreatments.add(key)) {
          final freq = a.frequency.isNotEmpty ? ' • ${a.frequency}' : '';
          activeTreatments.add('$drugName ${a.dose} ${a.route}$freq');
        }
      } else {
        final key = a.title.trim().toLowerCase();
        if (seenTreatments.add(key)) {
          activeTreatments.add(a.title);
        }
      }
    }
  }

  for (final e in PatientScope.sessionOrFocused(
    context,
  ).selectedEncounterClinicalEntries) {
    if (e.type == ClinicalEntryType.planOrders && e.planOrders != null) {
      for (final m in e.planOrders!.medications) {
        final key = '${m.drug.trim().toLowerCase()}_${m.dose}_${m.route}';
        if (seenTreatments.add(key)) {
          final freq = m.frequency.isNotEmpty ? ' • ${m.frequency}' : '';
          activeTreatments.add('${m.drug} ${m.dose} ${m.route}$freq');
        }
      }
    }
  }

  // 3. Pending Orders & Clinical Tasks
  final List<String> pendingActions = [];
  final Set<String> seenPending = {};

  for (final l in patientCtrl.allLabRequests) {
    if (l.encounterId == encounter.id &&
        (l.status == 'requested' || l.status == 'pending')) {
      final key = 'lab_${l.title.trim().toLowerCase()}';
      if (seenPending.add(key)) {
        pendingActions.add('Lab: ${l.title}');
      }
    }
  }

  for (final r in patientCtrl.allRadiologyRequests) {
    if (r.encounterId == encounter.id &&
        (r.status == 'requested' || r.status == 'pending')) {
      final key = 'rad_${r.title.trim().toLowerCase()}';
      if (seenPending.add(key)) {
        pendingActions.add('Rad: ${r.title}');
      }
    }
  }

  final Set<String> seenSurgeryIds = {};
  final Set<String> seenSurgeryNames = {};

  for (final s in surgeryCtrl.surgeries) {
    if (s.encounterId == encounter.id &&
        !s.isCompleted &&
        s.status.toLowerCase() != 'cancelled') {
      seenSurgeryIds.add(s.id);
      final normName = s.procedureName
          .replaceFirst(
            RegExp(
              r'^(surgery|surgical procedure|procedure):\s*',
              caseSensitive: false,
            ),
            '',
          )
          .trim()
          .toLowerCase();
      seenSurgeryNames.add(normName);
      final key = 'surgery_$normName';
      if (seenPending.add(key)) {
        pendingActions.add('Surgery: ${s.procedureName}');
      }
    }
  }

  for (final a in actions) {
    if (a.encounterId == encounter.id &&
        !a.isCompleted &&
        a.status.toLowerCase() != 'cancelled') {
      if (a.actionCategory == ActionCategory.surgery ||
          a is SurgeryActionOrder) {
        final rawTitle = a is SurgeryActionOrder ? a.procedureName : a.title;
        final normName = rawTitle
            .replaceFirst(
              RegExp(
                r'^(surgery|surgical procedure|procedure):\s*',
                caseSensitive: false,
              ),
              '',
            )
            .trim()
            .toLowerCase();
        if (seenSurgeryIds.contains(a.id) ||
            seenSurgeryNames.contains(normName)) {
          continue;
        }
        seenSurgeryIds.add(a.id);
        seenSurgeryNames.add(normName);
        final key = 'surgery_$normName';
        if (seenPending.add(key)) {
          pendingActions.add('Surgery: $rawTitle');
        }
        continue;
      }

      if (a.actionCategory == ActionCategory.laboratory) {
        final normName = a.title.trim().toLowerCase();
        if (patientCtrl.allLabRequests.any(
          (l) => l.id == a.id || l.title.trim().toLowerCase() == normName,
        )) {
          continue;
        }
      }

      if (a.actionCategory == ActionCategory.radiology) {
        final normName = a.title.trim().toLowerCase();
        if (patientCtrl.allRadiologyRequests.any(
          (r) => r.id == a.id || r.title.trim().toLowerCase() == normName,
        )) {
          continue;
        }
      }

      String prefix;
      switch (a.actionCategory) {
        case ActionCategory.laboratory:
          prefix = 'Lab';
          break;
        case ActionCategory.radiology:
          prefix = 'Rad';
          break;
        case ActionCategory.procedure:
          prefix = 'Proc';
          break;
        case ActionCategory.consultation:
          prefix = 'Consult';
          break;
        case ActionCategory.nursingInstruction:
        case ActionCategory.monitoring:
        case ActionCategory.bedsideIntervention:
          prefix = 'Care';
          break;
        default:
          prefix = 'Order';
      }
      final key = '${prefix.toLowerCase()}_${a.title.trim().toLowerCase()}';
      if (seenPending.add(key)) {
        pendingActions.add('$prefix: ${a.title}');
      }
    }
  }

  for (final e in PatientScope.sessionOrFocused(
    context,
  ).selectedEncounterClinicalEntries) {
    if (e.type == ClinicalEntryType.consultation && e.consultation != null) {
      final c = e.consultation!;
      if (c.status == ConsultationStatus.requested) {
        final key = 'consult_${c.specialty.trim().toLowerCase()}';
        if (seenPending.add(key)) {
          pendingActions.add('Consult: ${c.specialty}');
        }
      }
    }
  }

  return Container(
    decoration: BoxDecoration(
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(
        color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
      ),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
          blurRadius: 10,
          offset: const Offset(0, 2),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Header Bar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: accentColor.withValues(alpha: 0.08),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
            border: Border(
              bottom: BorderSide(color: accentColor.withValues(alpha: 0.2)),
            ),
          ),
          child: Row(
            children: [
              Icon(LucideIcons.activity, size: 18, color: accentColor),
              const SizedBox(width: 8),
              const Text(
                'CURRENT CLINICAL STATUS',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                ),
              ),
              const Spacer(),
              if (encounter.triageLevel != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: encounter.triageLevel!.color.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: encounter.triageLevel!.color.withValues(
                        alpha: 0.4,
                      ),
                    ),
                  ),
                  child: Text(
                    'TRIAGE: ${encounter.triageLevel!.shortName}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      color: encounter.triageLevel!.color,
                    ),
                  ),
                ),
            ],
          ),
        ),
        _allergyPrompt(context, patient, encounter),
        // Content 3-Column Grid
        Padding(
          padding: const EdgeInsets.all(16),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 768;
              return isWide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _buildStatusColumn(
                            context,
                            title: 'Active Problems',
                            icon: LucideIcons.stethoscope,
                            color: const Color(0xFFE11D48),
                            items: activeProblems,
                            emptyText: diagnosesLoaded
                                ? 'No active diagnoses recorded'
                                : 'Loading…',
                            onTap: () => onGoToTab(EncounterTab.diagnoses),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: _buildStatusColumn(
                            context,
                            title: 'Active Treatment',
                            icon: LucideIcons.pill,
                            color: const Color(0xFF0284C7),
                            items: activeTreatments,
                            emptyText: 'No active medications',
                            onTap: () => onGoToTab(EncounterTab.medications),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: _buildStatusColumn(
                            context,
                            title: 'Pending Action',
                            icon: LucideIcons.clock,
                            color: const Color(0xFFF59E0B),
                            items: pendingActions,
                            emptyText: 'No pending actions',
                            onTap: () => onGoToTab(EncounterTab.orders),
                          ),
                        ),
                      ],
                    )
                  : Column(
                      children: [
                        _buildStatusColumn(
                          context,
                          title: 'Active Problems',
                          icon: LucideIcons.stethoscope,
                          color: const Color(0xFFE11D48),
                          items: activeProblems,
                          emptyText: diagnosesLoaded
                              ? 'No active diagnoses recorded'
                              : 'Loading…',
                          onTap: () => onGoToTab(EncounterTab.diagnoses),
                        ),
                        const SizedBox(height: 12),
                        _buildStatusColumn(
                          context,
                          title: 'Active Treatment',
                          icon: LucideIcons.pill,
                          color: const Color(0xFF0284C7),
                          items: activeTreatments,
                          emptyText: 'No active medications',
                          onTap: () => onGoToTab(EncounterTab.medications),
                        ),
                        const SizedBox(height: 12),
                        _buildStatusColumn(
                          context,
                          title: 'Pending Action',
                          icon: LucideIcons.clock,
                          color: const Color(0xFFF59E0B),
                          items: pendingActions,
                          emptyText: 'No pending actions',
                          onTap: () => onGoToTab(EncounterTab.orders),
                        ),
                      ],
                    );
            },
          ),
        ),
      ],
    ),
  );
}

/// Asks for the allergy history when nobody has taken it, or when entries
/// imported from the old free text are still waiting to be checked. Nothing
/// otherwise: the header chip already says what is known.
Widget _allergyPrompt(
  BuildContext context,
  Patient patient,
  ClinicalService encounter,
) {
  final session = PatientScope.sessionOrFocused(context);
  final profile = session.patientId == patient.id
      ? session.allergyProfile
      : PatientAllergyProfile(
          status: patient.allergyStatus,
          highRisk: patient.allergyHighRisk,
        );
  final String message;
  if (profile.effectiveStatus == PatientAllergyStatus.unknown) {
    message =
        'Allergy status not recorded. Ask the patient, or a relative, before prescribing.';
  } else if (profile.toReconcileCount > 0) {
    final n = profile.toReconcileCount;
    message =
        '$n allergy entr${n == 1 ? 'y' : 'ies'} imported from the old free-text record '
        '${n == 1 ? 'needs' : 'need'} checking with the patient.';
  } else {
    return const SizedBox.shrink();
  }
  return Container(
    key: const Key('allergy-overview-prompt'),
    margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      color: const Color(0xFFFEF3C7),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: const Color(0xFFF59E0B)),
    ),
    child: Row(
      children: [
        const Icon(LucideIcons.shieldAlert, size: 16, color: Color(0xFFB45309)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            message,
            style: const TextStyle(fontSize: 12, color: Color(0xFF78350F)),
          ),
        ),
        TextButton(
          onPressed: () =>
              showAllergyRecord(context, patient, encounterId: encounter.id),
          child: const Text('Open allergy record'),
        ),
      ],
    ),
  );
}

Widget _buildStatusColumn(
  BuildContext context, {
  required String title,
  required IconData icon,
  required Color color,
  required List<String> items,
  required String emptyText,
  VoidCallback? onTap,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;

  return Material(
    color: Colors.transparent,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 14, color: color),
                const SizedBox(width: 6),
                Text(
                  title.toUpperCase(),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: color,
                    letterSpacing: 0.4,
                  ),
                ),
                if (items.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${items.length}',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: color,
                      ),
                    ),
                  ),
                ],
                const Spacer(),
                if (onTap != null)
                  Icon(
                    LucideIcons.chevronRight,
                    size: 13,
                    color: isDark ? Colors.grey[600] : Colors.grey[400],
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (items.isEmpty)
              Text(
                emptyText,
                style: TextStyle(
                  fontSize: 12,
                  fontStyle: FontStyle.italic,
                  color: isDark ? Colors.grey[500] : Colors.grey[600],
                ),
              )
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ...items.take(4).map((item) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '• ',
                            style: TextStyle(
                              color: color,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              item,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                  if (items.length > 4)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        '+ ${items.length - 4} more...',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: color,
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    ),
  );
}
