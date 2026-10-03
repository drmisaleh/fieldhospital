import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/medication_models.dart';
import '../../../../data/models/patient_allergy.dart';
import '../../../../data/services/allergy_conflict_engine.dart';
import '../../../design_system/design_system.dart';
import '../../workspace/widgets/patient_scope.dart';
import '../controllers/medication_controller.dart';
import '../controllers/patient_session_controller.dart';
import 'allergies/patient_allergy_panel.dart';

/// What the allergy record says about a drug as it stands, as soon as it is
/// picked or typed, in the medication and prescription forms. Submitting
/// still asks for a reason. Nothing when the drug is clear, or while the
/// chart's record is still loading.
class DrugAllergyBanner extends StatefulWidget {
  final String patientId;
  final String encounterId;
  final String medicationName;
  final String? genericName;
  final String? drugProductId;

  const DrugAllergyBanner({
    super.key,
    required this.patientId,
    required this.encounterId,
    required this.medicationName,
    this.genericName,
    this.drugProductId,
  });

  @override
  State<DrugAllergyBanner> createState() => _DrugAllergyBannerState();
}

class _DrugAllergyBannerState extends State<DrugAllergyBanner> {
  @override
  Widget build(BuildContext context) {
    final name = widget.medicationName.trim();
    // This patient's chart, by id: a form sits above the workspace with no
    // PatientScope over it, and the focused chart may be someone else's.
    MedicationController? meds;
    PatientSessionController? session;
    try {
      meds = PatientScope.medicationsFor(widget.patientId);
      session = PatientScope.sessionFor(widget.patientId);
    } catch (_) {
      // No session registry, as in a bare widget test.
    }
    if (name.isEmpty || meds == null) return const SizedBox.shrink();
    final now = DateTime.now();
    final conflicts = meds.allergyConflicts(MedicationOrder(
      id: '',
      patientId: widget.patientId,
      encounterId: widget.encounterId,
      planId: '',
      medicationId: name,
      medicationName: name,
      genericName: widget.genericName,
      drugProductId: widget.drugProductId,
      dose: '',
      unit: '',
      route: '',
      startAt: now,
      createdAt: now,
      updatedAt: now,
    ));
    final unknown = session != null &&
        session.allergiesLoaded.value &&
        session.allergyProfile.effectiveStatus == PatientAllergyStatus.unknown;
    if (conflicts.isEmpty && !unknown) return const SizedBox.shrink();

    final colors = context.colors;
    final color = switch (AllergyConflictEngine.worst(conflicts)) {
      AllergyConflictTier.hardStop => colors.danger,
      AllergyConflictTier.warning => colors.warning,
      _ => colors.textMuted,
    };
    final text = conflicts.isEmpty
        ? 'Allergy status not recorded for this patient. Ask before prescribing.'
        : conflicts
            .map((c) => '${c.tier.displayName}: ${c.substance}'
                '${c.reactions.isEmpty ? '' : ' (${c.reactions.map((r) => r.displayName.toLowerCase()).join(', ')})'}'
                '${c.unverified ? ', unverified' : ''}. ${c.explanation}')
            .join('\n');
    final patient = session?.selectedPatient.value;
    return Container(
      key: const Key('prescribe-allergy-banner'),
      margin: const EdgeInsets.only(top: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.smPlus),
      decoration: BoxDecoration(
        color: AppColors.tint(color),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.tintBorder(color)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                conflicts.isEmpty ? LucideIcons.circleHelp : LucideIcons.shieldAlert,
                size: AppDimensions.iconMd,
                color: color,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: Text(text, style: context.text.bodySmall.copyWith(color: color))),
            ],
          ),
          if (patient != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () async {
                  await showAllergyRecord(context, patient, encounterId: widget.encounterId);
                  if (mounted) setState(() {});
                },
                child: const Text('Allergy record'),
              ),
            ),
        ],
      ),
    );
  }
}
