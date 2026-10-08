import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/app_permissions.dart';
import '../../../../../data/models/clinical_module.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/er_board.dart';
import '../../../../../data/models/patient.dart';
import '../../../../design_system/design_system.dart';
import '../../../../widgets/allergy_banner_chip.dart';
import '../../../../widgets/edit_allergies_dialog.dart';
import '../../../../widgets/edit_triage_dialog.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../encounter/consulting_teams.dart';
import '../encounter/encounter_module_bar.dart';

/// Where an ER visit stands, at the top of its board: the triage level, how
/// long the patient has been in the ER, a mass-casualty tag, the allergy
/// record, the consulting teams and the clinical modules.
///
/// In a Wrap, as the clinic sheet's visit header is, so none of it has to
/// fit an app bar: it used to share one Row with the patient's name and ran
/// off the screen on a tablet, and at any larger text size.
class ErVisitHeader extends StatelessWidget {
  final ClinicalService encounter;
  final Patient patient;

  /// Whether the visit may be changed by this viewer (open, and
  /// edit_encounter): the allergy record and the modules.
  final bool canEdit;

  /// When the time in the ER is measured to: the board's minute clock.
  final DateTime now;

  /// Opens a module's page beside the board.
  final ValueChanged<ClinicalModule> onOpenModule;

  const ErVisitHeader({
    super.key,
    required this.encounter,
    required this.patient,
    required this.canEdit,
    required this.now,
    required this.onOpenModule,
  });

  /// Re-triage is triage_patient's, as the database has it, on a visit
  /// still open; editing the encounter is neither needed nor enough.
  bool get _mayTriage =>
      !encounter.isClosed &&
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().can(AppPermissions.triagePatient);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final triage = encounter.triageLevel;
    final stay = ErBoard.stay(encounter, now);
    // ErBoard's bands, as the board's cards show them.
    final stayColor = switch (ErBoard.stayBand(stay)) {
      ErStayBand.overLimit => colors.danger,
      ErStayBand.long => colors.warning,
      ErStayBand.short => colors.success,
    };
    final tag = encounter.casualtyTag?.trim();

    final triageBadge = AppBadge(
      key: const Key('er-triage-badge'),
      // A triage level's hue means the level, wherever it is shown.
      label: triage?.displayName ?? 'Untriaged',
      color: triage?.color ?? colors.textMuted,
      icon: triage?.icon ?? LucideIcons.circleDot,
    );

    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (_mayTriage)
          Tooltip(
            message: triage == null ? 'Triage' : 'Re-triage',
            child: InkWell(
              onTap: () => showEditTriageDialog(context, encounter),
              borderRadius: BorderRadius.circular(AppRadius.badge),
              child: triageBadge,
            ),
          )
        else
          triageBadge,
        AppBadge(
          key: const Key('er-stay-badge'),
          label: 'In ER ${ErBoard.formatStay(stay)}',
          color: stayColor,
          icon: LucideIcons.clock,
        ),
        if (tag != null && tag.isNotEmpty)
          AppBadge(
            key: const Key('er-casualty-tag'),
            label: 'Tag $tag',
            color: colors.dangerStrong,
            icon: LucideIcons.tag,
          ),
        // Before anything is given: the allergy record, tapped to review it,
        // as on the clinic sheet and the full chart.
        AllergyBannerChip(
          key: const Key('er-allergy-chip'),
          patient: patient,
          onTap: canEdit
              ? () => showEditAllergiesDialog(
                  context,
                  patient,
                  encounter: encounter,
                )
              : null,
        ),
        EncounterModuleBar(
          encounter: encounter,
          patient: patient,
          canEdit: canEdit,
          leading: [ConsultingTeams(encounter: encounter)],
          onOpen: onOpenModule,
        ),
      ],
    );
  }
}
