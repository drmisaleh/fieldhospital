import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/discharge_encounter_dialog.dart';

/// The ER visit's way out, docked under the canvas.
///
/// It offered Admit, Emergency OR, Transfer, Discharge home and Deceased
/// as buttons that wrote the disposition and discharge time straight onto
/// the encounter. The database records a discharge only by carrying out a
/// disposition order (execute_encounter_discharge), so every one of them
/// was refused - and said "Disposition Updated" all the same. Now it ends
/// the visit the one way there is: it carries out the open disposition
/// order, or opens the plan form on Disposition / Referral to order it
/// first (DischargeEncounterDialog.begin).
class ErFastDispositionBar extends StatelessWidget {
  final ClinicalService encounter;
  final Patient patient;
  final bool canEdit;

  const ErFastDispositionBar({
    super.key,
    required this.encounter,
    required this.patient,
    this.canEdit = true,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final auth = Get.find<AuthController>();
    // Whoever execute_encounter_discharge accepts: a plan writer, a nurse
    // carrying out care plans, or whoever closes encounters.
    final mayEnd = encounter.isOpen &&
        (auth.can(AppPermissions.createClinicalPlan) ||
            auth.can(AppPermissions.nursingCarePlans) ||
            auth.can(AppPermissions.closeEncounter));
    final current = encounter.disposition;

    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
      child: Wrap(
        spacing: AppSpacing.md,
        runSpacing: AppSpacing.sm,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(LucideIcons.doorOpen, size: AppDimensions.iconSm, color: colors.accent),
              Text('Disposition', style: context.text.cardTitle),
              if (current != null) AppBadge(label: current.displayName, color: colors.accent),
              Text(
                encounter.isOpen
                    ? 'The visit ends by carrying out its disposition order.'
                    : 'This visit has ended.',
                style: context.text.caption,
              ),
            ],
          ),
          if (mayEnd)
            FilledButton.icon(
              key: const Key('er-end-visit'),
              onPressed: () => DischargeEncounterDialog.begin(
                context,
                encounter: encounter,
                patient: patient,
              ),
              icon: const Icon(LucideIcons.doorOpen, size: AppDimensions.iconSm),
              label: const Text('Order or carry out the disposition'),
            ),
        ],
      ),
    );
  }
}
