import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/patient.dart';
import '../../../../../data/models/clinical_module.dart';
import '../../../../widgets/edit_allergies_dialog.dart';
import '../../../../widgets/edit_triage_dialog.dart';
import '../../../dashboard/widgets/care_unit_config_panels.dart';
import '../../controllers/patient_controller.dart';
import '../triage_audit_timeline.dart';

/// The banner pinned above the tabs: who the patient is, how sick they are,
/// and which modules this chart is running.
///
/// It stays on screen while the tabs change underneath, so everything a
/// clinician needs to recognise the patient is here and nowhere else.
class EncounterHeroHeader extends StatelessWidget {
  final Patient patient;
  final ClinicalService encounter;
  final Color accentColor;
  final bool canEdit;

  /// Leaves the chart for the patient's profile. The chart supplies it
  /// because it knows which encounter to hand back on the way in.
  final VoidCallback onOpenPatientProfile;

  const EncounterHeroHeader({
    super.key,
    required this.patient,
    required this.encounter,
    required this.accentColor,
    required this.canEdit,
    required this.onOpenPatientProfile,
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

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          return Row(
            children: [
              // Patient Initials Avatar
              GestureDetector(
                onTap: () =>
                    onOpenPatientProfile(),
                child: CircleAvatar(
                  radius: 16,
                  backgroundColor: accentColor,
                  child: Text(
                    initials,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              // Patient Primary Details
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: GestureDetector(
                            onTap: () => onOpenPatientProfile(),
                            child: Text(
                              patient.name,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${patient.gender.name.capitalizeFirst} • ${patient.ageString}',
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark ? Colors.grey[400] : Colors.grey[600],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: isDischarged
                                ? const Color(
                                    0xFF64748B,
                                  ).withValues(alpha: 0.12)
                                : const Color(
                                    0xFF10B981,
                                  ).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isDischarged
                                  ? const Color(
                                      0xFF64748B,
                                    ).withValues(alpha: 0.3)
                                  : const Color(
                                      0xFF10B981,
                                    ).withValues(alpha: 0.4),
                            ),
                          ),
                          child: Text(
                            isDischarged ? 'DISCHARGED' : 'ACTIVE VISIT',
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              color: isDischarged
                                  ? const Color(0xFF64748B)
                                  : const Color(0xFF10B981),
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'MRN: ${patient.id.length > 8 ? patient.id.substring(0, 8).toUpperCase() : patient.id}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: isDark ? Colors.grey[400] : Colors.grey[600],
                          ),
                        ),
                        if (encounter.icrcId != null &&
                            encounter.icrcId!.isNotEmpty)
                          Text(
                            '• ICRC: ${encounter.icrcId}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: accentColor,
                            ),
                          ),
                        if (encounter.triageLevel != null) ...[
                          GestureDetector(
                            onTap: () =>
                                showEditTriageDialog(context, encounter),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: encounter.triageLevel!.color.withValues(
                                  alpha: 0.15,
                                ),
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: encounter.triageLevel!.color
                                      .withValues(alpha: 0.3),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    encounter.triageLevel!.icon,
                                    size: 10,
                                    color: encounter.triageLevel!.color,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    encounter.triageLevel!.shortName,
                                    style: TextStyle(
                                      fontSize: 10,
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
                                  size: 13,
                                  color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                                ),
                              ),
                            ),
                          ),
                        ],
                        GestureDetector(
                          onTap: () => showEditAllergiesDialog(
                            context,
                            patient,
                            encounter: encounter,
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: patient.hasKnownAllergies
                                  ? const Color(
                                      0xFFEF4444,
                                    ).withValues(alpha: 0.15)
                                  : (isDark
                                        ? const Color(0xFF334155)
                                        : const Color(0xFFF1F5F9)),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: patient.hasKnownAllergies
                                    ? const Color(
                                        0xFFEF4444,
                                      ).withValues(alpha: 0.3)
                                    : (isDark
                                          ? const Color(0xFF475569)
                                          : const Color(0xFFCBD5E1)),
                              ),
                            ),
                            child: Text(
                              'Allergies: ${patient.allergiesDisplay}',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: patient.hasKnownAllergies
                                    ? const Color(0xFFEF4444)
                                    : (isDark
                                          ? Colors.grey[300]
                                          : const Color(0xFF475569)),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    _buildModuleBar(context, patient, encounter,
                        canEdit: canEdit, isDark: isDark),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// --- HERO HEADER BANNER ---
/// The care team, the modules on this chart, and the controls that change
/// them. It sits with the other per-encounter chips because that is what it
/// is - a fact about this visit, edited by tapping it, like triage and
/// allergies above.
///
/// Reads only. Every write happens in a callback below, never while this is
/// building.
Widget _buildModuleBar(
  BuildContext context,
  Patient patient,
  ClinicalService encounter, {
  required bool canEdit,
  required bool isDark,
  EdgeInsets padding = const EdgeInsets.only(top: 3),
}) {
  final ctrl = Get.find<PatientController>();
  final modules = ctrl.modulesFor(encounter, patient);
  final suggestions =
      canEdit ? ctrl.suggestedModulesFor(encounter, patient) : const <ClinicalModule>[];
  final addable = ClinicalModule.values
      .where((m) =>
          m.definition.supportsService(encounter.type) &&
          m.definition.availableFor(patient) &&
          !modules.contains(m))
      .toList();

  final hasTeam = encounter.serviceLineId != null;
  if (!hasTeam && modules.isEmpty && suggestions.isEmpty && !canEdit) {
    return const SizedBox.shrink();
  }

  return Padding(
    padding: padding,
    child: Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (hasTeam) CareTeamChip(encounter: encounter),
        for (final m in modules)
          _moduleChip(
            context,
            module: m,
            isDark: isDark,
            onRemove: canEdit
                ? () => ctrl.setEncounterModules(
                      encounter,
                      modules.where((other) => other != m).toList(),
                    )
                : null,
          ),
        for (final m in suggestions)
          _suggestionChip(
            context,
            module: m,
            isDark: isDark,
            onAccept: () =>
                ctrl.setEncounterModules(encounter, [...modules, m]),
            onDismiss: () =>
                ctrl.dismissModuleSuggestion(encounter.id, m),
          ),
        if (canEdit && (addable.isNotEmpty || encounter.modules != null))
          _addModuleButton(
            context,
            isDark: isDark,
            addable: addable,
            canReset: encounter.modules != null,
            onAdd: (m) => ctrl.setEncounterModules(encounter, [...modules, m]),
            onReset: () => ctrl.setEncounterModules(encounter, null),
          ),
      ],
    ),
  );
}

Widget _moduleChip(
  BuildContext context, {
  required ClinicalModule module,
  required bool isDark,
  VoidCallback? onRemove,
}) {
  final def = module.definition;
  final chip = Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: def.accent.withValues(alpha: isDark ? 0.22 : 0.12),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: def.accent.withValues(alpha: 0.5), width: 0.8),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(def.icon, size: 11, color: def.accent),
        const SizedBox(width: 4),
        Text(
          def.displayName,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.bold,
            color: def.accent,
          ),
        ),
        if (onRemove != null) ...[
          const SizedBox(width: 4),
          Icon(LucideIcons.x, size: 10, color: def.accent.withValues(alpha: 0.8)),
        ],
      ],
    ),
  );
  if (onRemove == null) {
    return Tooltip(message: def.description, child: chip);
  }
  return Tooltip(
    message: '${def.description}\nRemove from this chart',
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onRemove,
      child: chip,
    ),
  );
}

/// An offer, not a decision: tapping it attaches, the cross says never mind.
/// Either way it is gone for this chart for the rest of the session.
Widget _suggestionChip(
  BuildContext context, {
  required ClinicalModule module,
  required bool isDark,
  required VoidCallback onAccept,
  required VoidCallback onDismiss,
}) {
  final def = module.definition;
  final muted = isDark ? Colors.grey[400]! : const Color(0xFF64748B);
  return Tooltip(
    message: def.description,
    child: Container(
      padding: const EdgeInsets.only(left: 6, right: 2, top: 1, bottom: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: def.accent.withValues(alpha: 0.4),
          width: 0.8,
          style: BorderStyle.solid,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: onAccept,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(def.icon, size: 11, color: def.accent),
                const SizedBox(width: 4),
                Text(
                  'Suggested: Add ${def.displayName}',
                  style: TextStyle(fontSize: 10, color: muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 2),
          InkWell(
            onTap: onDismiss,
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: Icon(LucideIcons.x, size: 10, color: muted),
            ),
          ),
        ],
      ),
    ),
  );
}

Widget _addModuleButton(
  BuildContext context, {
  required bool isDark,
  required List<ClinicalModule> addable,
  required bool canReset,
  required ValueChanged<ClinicalModule> onAdd,
  required VoidCallback onReset,
}) {
  const resetSentinel = 'reset-to-service-line';
  final muted = isDark ? Colors.grey[400]! : const Color(0xFF64748B);
  return PopupMenuButton<String>(
    tooltip: 'Add a clinical module to this chart',
    position: PopupMenuPosition.under,
    onSelected: (value) {
      if (value == resetSentinel) {
        onReset();
        return;
      }
      final module = ClinicalModule.fromWire(value);
      if (module != null) onAdd(module);
    },
    itemBuilder: (context) => [
      for (final m in addable)
        PopupMenuItem<String>(
          value: m.wire,
          child: Row(
            children: [
              Icon(m.definition.icon, size: 15, color: m.definition.accent),
              const SizedBox(width: 10),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(m.definition.displayName,
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w600)),
                    Text(
                      m.definition.description,
                      style: const TextStyle(fontSize: 11, color: Colors.grey),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      if (canReset) ...[
        if (addable.isNotEmpty) const PopupMenuDivider(),
        const PopupMenuItem<String>(
          value: resetSentinel,
          child: Row(
            children: [
              Icon(LucideIcons.rotateCcw, size: 15, color: Colors.grey),
              SizedBox(width: 10),
              Flexible(
                child: Text(
                  'Follow the service line again',
                  style: TextStyle(fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      ],
    ],
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1),
          width: 0.8,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(LucideIcons.plus, size: 11, color: muted),
          const SizedBox(width: 4),
          Text('Module', style: TextStyle(fontSize: 10, color: muted)),
        ],
      ),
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

  const EncounterAppBarTitle({
    super.key,
    required this.patient,
    required this.encounter,
    required this.accentColor,
    required this.canEdit,
    required this.onOpenPatientProfile,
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
            message: 'View Patient Profile & Timeline',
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
              // Row 2: MRN, ICRC ID, Triage, Allergies, Modules
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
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
                    GestureDetector(
                      onTap: () => showEditAllergiesDialog(
                        context,
                        patient,
                        encounter: encounter,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: patient.hasKnownAllergies
                              ? const Color(0xFFEF4444).withValues(alpha: 0.15)
                              : (isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFF1F5F9)),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: patient.hasKnownAllergies
                                ? const Color(0xFFEF4444).withValues(alpha: 0.3)
                                : (isDark
                                    ? const Color(0xFF475569)
                                    : const Color(0xFFCBD5E1)),
                          ),
                        ),
                        child: Text(
                          'Allergies: ${patient.allergiesDisplay}',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.bold,
                            color: patient.hasKnownAllergies
                                ? const Color(0xFFEF4444)
                                : (isDark
                                    ? Colors.grey[300]
                                    : const Color(0xFF475569)),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    _buildModuleBar(
                      context,
                      patient,
                      encounter,
                      canEdit: canEdit,
                      isDark: isDark,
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

