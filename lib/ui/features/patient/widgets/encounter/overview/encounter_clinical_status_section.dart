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
import '../../../../../design_system/design_system.dart';
import '../../history/history_review_banner.dart';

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
  final colors = context.colors;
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

  final problems = _StatusColumn(
    title: 'Active Problems',
    icon: LucideIcons.stethoscope,
    color: colors.dangerStrong,
    items: activeProblems,
    emptyText: diagnosesLoaded ? 'No active diagnoses recorded' : 'Loading…',
    onTap: () => onGoToTab(EncounterTab.diagnoses),
  );
  final treatment = _StatusColumn(
    title: 'Active Treatment',
    icon: LucideIcons.pill,
    color: AppPalette.sky600,
    items: activeTreatments,
    emptyText: 'No active medications',
    onTap: () => onGoToTab(EncounterTab.medications),
  );
  final pending = _StatusColumn(
    title: 'Pending Action',
    icon: LucideIcons.clock,
    color: colors.warning,
    items: pendingActions,
    emptyText: 'No pending actions',
    onTap: () => onGoToTab(EncounterTab.orders),
  );

  return AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(
          icon: LucideIcons.activity,
          title: 'CURRENT CLINICAL STATUS',
          color: accentColor,
          tintTitle: false,
          trailing: encounter.triageLevel == null
              ? null
              : AppBadge(
                  label: 'TRIAGE: ${encounter.triageLevel!.shortName}',
                  color: encounter.triageLevel!.color,
                  outlined: true,
                ),
        ),
        _allergyPrompt(context, patient, encounter),
        // Sections of the history past their review interval, if any.
        HistoryReviewBanner(
          key: ValueKey('history-review-${patient.id}'),
          patient: patient,
          encounterId: encounter.id,
          readOnly: encounter.isClosed,
          margin: const EdgeInsets.only(top: AppSpacing.md),
        ),
        const SizedBox(height: AppSpacing.lg),
        // Content 3-Column Grid
        LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 768;
            return isWide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: problems),
                      const SizedBox(width: AppSpacing.lg),
                      Expanded(child: treatment),
                      const SizedBox(width: AppSpacing.lg),
                      Expanded(child: pending),
                    ],
                  )
                : Column(
                    children: [
                      problems,
                      const SizedBox(height: AppSpacing.md),
                      treatment,
                      const SizedBox(height: AppSpacing.md),
                      pending,
                    ],
                  );
          },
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
  final colors = context.colors;
  return Container(
    key: const Key('allergy-overview-prompt'),
    margin: const EdgeInsets.only(top: AppSpacing.md),
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.md,
      vertical: AppSpacing.sm,
    ),
    decoration: BoxDecoration(
      color: AppColors.tint(colors.warning),
      borderRadius: AppRadius.insetAll,
      border: Border.all(color: AppColors.tintBorder(colors.warning)),
    ),
    // The button drops under the message when they do not fit side by side.
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xs,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              LucideIcons.shieldAlert,
              size: AppDimensions.iconSm,
              color: colors.warningStrong,
            ),
            const SizedBox(width: AppSpacing.sm),
            Flexible(
              child: Text(
                message,
                style: context.text.bodySmall.copyWith(color: colors.textBody),
              ),
            ),
          ],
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

/// One of the three counts: what is open of a kind, the first four of them,
/// and a way into the tab that holds them all.
class _StatusColumn extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color color;
  final List<String> items;
  final String emptyText;
  final VoidCallback? onTap;

  const _StatusColumn({
    required this.title,
    required this.icon,
    required this.color,
    required this.items,
    required this.emptyText,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppCard(
      color: colors.inset,
      radius: AppRadius.inset,
      padding: AppInsets.cardDense,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: AppDimensions.iconXs, color: color),
              const SizedBox(width: AppSpacing.xsPlus),
              Expanded(
                child: Wrap(
                  spacing: AppSpacing.xsPlus,
                  runSpacing: AppSpacing.xxs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      title.toUpperCase(),
                      style: AppTypography.tableHeader.copyWith(color: color),
                    ),
                    if (items.isNotEmpty)
                      AppBadge(label: '${items.length}', color: color),
                  ],
                ),
              ),
              if (onTap != null)
                Icon(
                  LucideIcons.chevronRight,
                  size: AppDimensions.iconXs,
                  color: colors.textFaint,
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          if (items.isEmpty)
            Text(
              emptyText,
              style: context.text.bodySmall.copyWith(
                fontStyle: FontStyle.italic,
                color: colors.textMuted,
              ),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ...items.take(4).map((item) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '• ',
                          style: context.text.bodySmall.copyWith(
                            color: color,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        // A diagnosis or a drug and its dose: wrapped, never
                        // cut.
                        Expanded(
                          child: Text(
                            item,
                            style: AppTypography.label.copyWith(
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
                if (items.length > 4)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xxs),
                    child: Text(
                      '+ ${items.length - 4} more...',
                      style: AppTypography.badge.copyWith(color: color),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
