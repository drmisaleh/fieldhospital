import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/app_permissions.dart';
import '../../../../../data/models/clinical_action_models.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/patient.dart';
import '../../../../design_system/design_system.dart';
import '../../../../widgets/edit_allergies_dialog.dart';
import '../../../../widgets/allergy_banner_chip.dart';
import '../../../../widgets/edit_triage_dialog.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../../../dashboard/widgets/care_unit_config_panels.dart';
import '../triage_audit_timeline.dart';
import 'care_status_strip.dart';
import 'encounter_module_bar.dart';
import 'consulting_teams.dart';
import '../order_history_sheet.dart';

// --- HERO HEADER BANNER ---
/// The care team and the modules on this chart. It sits with the other
/// per-encounter chips because that is what it is - a fact about this visit,
/// edited by tapping it, like triage and allergies above.
Widget _buildModuleBar(
  Patient patient,
  ClinicalService encounter, {
  required bool canEdit,
  EdgeInsets padding = const EdgeInsets.only(top: AppSpacing.xxs),
}) {
  return Padding(
    padding: padding,
    child: EncounterModuleBar(
      encounter: encounter,
      patient: patient,
      canEdit: canEdit,
      leading: [
        if (encounter.serviceLineId != null) CareTeamChip(encounter: encounter),
        ConsultingTeams(encounter: encounter),
      ],
    ),
  );
}

/// Compact unified clinical header designed for the AppBar title.
/// Merges demographics, triage status, allergies, bed, and modules into a
/// dense two-line presentation to save vertical screen space.
class EncounterAppBarTitle extends StatelessWidget {
  final Patient patient;
  final ClinicalService encounter;
  final Color accentColor;
  final bool canEdit;
  final VoidCallback onOpenPatientProfile;

  /// The encounter's orders, as the chart streams them, for what is in force
  /// on the patient's care: code status, isolation, diet (CareStatusStrip).
  final List<ClinicalAction> actions;

  /// What the service adds beside the patient's status: an ER visit's time
  /// in the ER and its mass-casualty tag.
  final List<Widget> statusBadges;

  const EncounterAppBarTitle({
    super.key,
    required this.patient,
    required this.encounter,
    required this.accentColor,
    required this.canEdit,
    required this.onOpenPatientProfile,
    this.actions = const [],
    this.statusBadges = const [],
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
    final isDischarged = encounter.dischargeDateTime != null;
    final meta = context.text.caption.copyWith(fontWeight: FontWeight.w600);

    final initials = patient.name.trim().isNotEmpty
        ? patient.name
              .trim()
              .split(' ')
              .map((e) => e[0])
              .take(2)
              .join()
              .toUpperCase()
        : 'P';

    return Row(
      children: [
        // Patient Initials Avatar
        GestureDetector(
          onTap: onOpenPatientProfile,
          child: Tooltip(
            message: 'View Patient Profile',
            child: CircleAvatar(
              radius: 15,
              backgroundColor: accentColor,
              child: Text(
                initials,
                style: AppTypography.badge.copyWith(color: colors.onAccent),
              ),
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        // Patient Primary Details (2 compact rows)
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Row 1: Name, then Age • Sex, Status, Bed. Both halves give
              // way: the name ellipsises (the profile, a tap away, has it
              // whole), and the rest wraps onto a second line.
              Row(
                children: [
                  Flexible(
                    flex: 3,
                    child: GestureDetector(
                      onTap: onOpenPatientProfile,
                      child: Text(
                        patient.name,
                        style: context.text.cardTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xsPlus),
                  Flexible(
                    flex: 2,
                    child: Wrap(
                      spacing: AppSpacing.xsPlus,
                      runSpacing: AppSpacing.xxs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '${patient.gender.name.capitalizeFirst} • ${patient.ageString}',
                          style: context.text.caption.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                        AppBadge(
                          label: isDischarged ? 'DISCHARGED' : 'ACTIVE',
                          color: isDischarged
                              ? colors.textMuted
                              : colors.success,
                          outlined: true,
                          uppercase: true,
                        ),
                        if (encounter.bedNumber != null &&
                            encounter.bedNumber!.trim().isNotEmpty)
                          AppBadge(
                            label: encounter.bedNumber!,
                            icon: LucideIcons.bed,
                            color: colors.textSecondary,
                            outlined: true,
                          ),
                        ...statusBadges,
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xxs),
              // Row 2: allergies and what is in force on the patient's care
              // (code status, isolation, diet) first, where the row starts,
              // so a narrow screen never scrolls them out of sight; then MRN,
              // ICRC ID, triage and modules.
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    AllergyBannerChip(
                      patient: patient,
                      onTap: () => showEditAllergiesDialog(context, patient, encounter: encounter),
                    ),
                    const SizedBox(width: AppSpacing.xsPlus),
                    CareStatusStrip(
                      actions: actions,
                      onOpen: (order) => OrderHistorySheet.show(context, order),
                    ),
                    const SizedBox(width: AppSpacing.xsPlus),
                    Text(
                      patient.mrnLabel,
                      style: meta.copyWith(color: colors.textSecondary),
                    ),
                    if (encounter.icrcId != null &&
                        encounter.icrcId!.isNotEmpty) ...[
                      const SizedBox(width: AppSpacing.xsPlus),
                      Text(
                        '• ICRC: ${encounter.icrcId}',
                        style: meta.copyWith(color: accentColor),
                      ),
                    ],
                    if (encounter.triageLevel != null) ...[
                      const SizedBox(width: AppSpacing.xsPlus),
                      GestureDetector(
                        key: const Key('hero-triage-badge'),
                        onTap: _mayTriage
                            ? () => showEditTriageDialog(context, encounter)
                            : null,
                        child: AppBadge(
                          label: encounter.triageLevel!.shortName,
                          icon: encounter.triageLevel!.icon,
                          color: encounter.triageLevel!.color,
                          outlined: true,
                        ),
                      ),
                      Tooltip(
                        message: 'View Triage Audit Trail',
                        child: InkWell(
                          borderRadius: AppRadius.badgeAll,
                          onTap: () => showTriageAuditHistorySheet(
                            context,
                            encounterId: encounter.id,
                            encounter: encounter,
                            casualtyTag: encounter.casualtyTag,
                            patientName: patient.name,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.xxs,
                            ),
                            child: Icon(
                              LucideIcons.history,
                              size: AppDimensions.iconXs,
                              color: colors.textMuted,
                            ),
                          ),
                        ),
                      ),
                    ] else if (encounter.type == ServiceType.er &&
                        encounter.isOpen) ...[
                      // An untriaged ER visit is triaged from here too: the
                      // badge used to appear only once a level was set.
                      const SizedBox(width: AppSpacing.xsPlus),
                      GestureDetector(
                        key: const Key('hero-triage-now'),
                        onTap: _mayTriage
                            ? () => showEditTriageDialog(context, encounter)
                            : null,
                        child: AppBadge(
                          label: 'Not triaged',
                          icon: LucideIcons.circleHelp,
                          color: colors.warning,
                          outlined: true,
                        ),
                      ),
                    ],
                    const SizedBox(width: AppSpacing.xsPlus),
                    _buildModuleBar(
                      patient,
                      encounter,
                      canEdit: canEdit,
                      padding: EdgeInsets.zero,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
