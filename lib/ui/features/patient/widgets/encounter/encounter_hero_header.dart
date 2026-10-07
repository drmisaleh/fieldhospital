import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/clinical_action_models.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/patient.dart';
import '../../../../design_system/design_system.dart';
import '../../../../widgets/edit_allergies_dialog.dart';
import '../../../../widgets/allergy_banner_chip.dart';
import '../../../../widgets/edit_triage_dialog.dart';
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

  const EncounterAppBarTitle({
    super.key,
    required this.patient,
    required this.encounter,
    required this.accentColor,
    required this.canEdit,
    required this.onOpenPatientProfile,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isDischarged = encounter.dischargeDateTime != null;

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
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        // Patient Primary Details (2 compact rows)
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Row 1: Name, Age • Sex, Status, Bed
              Row(
                children: [
                  Flexible(
                    child: GestureDetector(
                      onTap: onOpenPatientProfile,
                      child: Text(
                        patient.name,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.bold,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${patient.gender.name.capitalizeFirst} • ${patient.ageString}',
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark ? Colors.grey[400] : Colors.grey[600],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: isDischarged
                          ? const Color(0xFF64748B).withValues(alpha: 0.12)
                          : const Color(0xFF10B981).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isDischarged
                            ? const Color(0xFF64748B).withValues(alpha: 0.3)
                            : const Color(0xFF10B981).withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(
                      isDischarged ? 'DISCHARGED' : 'ACTIVE',
                      style: TextStyle(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w800,
                        color: isDischarged
                            ? const Color(0xFF64748B)
                            : const Color(0xFF10B981),
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                  if (encounter.bedNumber != null &&
                      encounter.bedNumber!.trim().isNotEmpty) ...[
                    const SizedBox(width: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: isDark
                              ? const Color(0xFF475569)
                              : const Color(0xFFCBD5E1),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            LucideIcons.bed,
                            size: 9,
                            color: isDark
                                ? Colors.grey[300]
                                : const Color(0xFF475569),
                          ),
                          const SizedBox(width: 3),
                          Text(
                            encounter.bedNumber!,
                            style: TextStyle(
                              fontSize: 8.5,
                              fontWeight: FontWeight.w700,
                              color: isDark
                                  ? Colors.grey[300]
                                  : const Color(0xFF475569),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 2),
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
                    const SizedBox(width: 6),
                    CareStatusStrip(
                      actions: actions,
                      onOpen: (order) => OrderHistorySheet.show(context, order),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'MRN: ${patient.id.length > 8 ? patient.id.substring(0, 8).toUpperCase() : patient.id}',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.grey[400] : Colors.grey[600],
                      ),
                    ),
                    if (encounter.icrcId != null &&
                        encounter.icrcId!.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Text(
                        '• ICRC: ${encounter.icrcId}',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: accentColor,
                        ),
                      ),
                    ],
                    if (encounter.triageLevel != null) ...[
                      const SizedBox(width: 6),
                      GestureDetector(
                        onTap: () => showEditTriageDialog(context, encounter),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: encounter.triageLevel!.color.withValues(
                              alpha: 0.15,
                            ),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: encounter.triageLevel!.color.withValues(
                                alpha: 0.3,
                              ),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                encounter.triageLevel!.icon,
                                size: 9,
                                color: encounter.triageLevel!.color,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                encounter.triageLevel!.shortName,
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w900,
                                  color: encounter.triageLevel!.color,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Tooltip(
                        message: 'View Triage Audit Trail',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(4),
                          onTap: () => showTriageAuditHistorySheet(
                            context,
                            encounterId: encounter.id,
                            encounter: encounter,
                            casualtyTag: encounter.casualtyTag,
                            patientName: patient.name,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: Icon(
                              LucideIcons.history,
                              size: 11,
                              color: isDark
                                  ? Colors.grey.shade400
                                  : Colors.grey.shade600,
                            ),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(width: 6),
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

