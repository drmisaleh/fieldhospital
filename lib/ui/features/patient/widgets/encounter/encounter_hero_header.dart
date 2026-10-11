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
import '../../../workspace/controllers/tabs_controller.dart';
import '../../../workspace/widgets/workspace_back.dart';
import '../../controllers/patient_controller.dart';
import '../triage_audit_timeline.dart';
import 'care_status_strip.dart';
import 'encounter_module_bar.dart';
import 'consulting_teams.dart';
import '../order_history_sheet.dart';

/// The care team and the modules on this chart. It sits with the other
/// per-encounter chips because that is what it is - a fact about this visit,
/// edited by tapping it, like triage and allergies.
Widget _buildModuleBar(
  Patient patient,
  ClinicalService encounter, {
  required bool canEdit,
}) {
  return EncounterModuleBar(
    encounter: encounter,
    patient: patient,
    canEdit: canEdit,
    leading: [
      if (encounter.serviceLineId != null) CareTeamChip(encounter: encounter),
      ConsultingTeams(encounter: encounter),
    ],
  );
}

/// The patient banner at the top of a chart: who the patient is, what must
/// not be missed (allergies, code status and the rest of what is in force,
/// triage), and the visit (bed, the service's own badges, modules).
///
/// It is the page's first child rather than an AppBar title, so it grows
/// with its content and the user's text size instead of being squeezed into
/// a toolbar. Every line wraps; nothing is scrolled off the edge.
///
/// Narrow (below [AppBreakpoints.compact], at the user's text size) it
/// stacks: name, identity, safety, visit. The modules and consulting teams
/// fold into one chip there, opened in place.
class EncounterBanner extends StatefulWidget {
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

  /// Back, shown only when the tab has somewhere to go back to
  /// (`context.canGoBack`): a chart that is the first page of its tab has
  /// no arrow.
  final VoidCallback? onBack;

  /// At the end of the first line: the chart's own buttons.
  final List<Widget> trailing;

  const EncounterBanner({
    super.key,
    required this.patient,
    required this.encounter,
    required this.accentColor,
    required this.canEdit,
    required this.onOpenPatientProfile,
    this.actions = const [],
    this.statusBadges = const [],
    this.onBack,
    this.trailing = const [],
  });

  @override
  State<EncounterBanner> createState() => _EncounterBannerState();
}

class _EncounterBannerState extends State<EncounterBanner> {
  bool _modulesOpen = false;

  Patient get _patient => widget.patient;
  ClinicalService get _encounter => widget.encounter;

  /// Re-triage is triage_patient's, as the database has it, on a visit
  /// still open; editing the encounter is neither needed nor enough.
  bool get _mayTriage =>
      !_encounter.isClosed &&
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().can(AppPermissions.triagePatient);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Material(
      key: const Key('encounter-banner'),
      color: colors.card,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.border)),
        ),
        child: SafeArea(
          bottom: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compact =
                  constraints.maxWidth / AppDimensions.textFactor(context) <
                  AppBreakpoints.compact;
              // At most half the screen, so the chart below always shows;
              // past that (a small phone at a large text size) the banner
              // scrolls within itself, what must not be missed at its top.
              return ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height / 2,
                ),
                child: SingleChildScrollView(
                  padding: EdgeInsets.symmetric(
                    horizontal: compact ? AppSpacing.md : AppSpacing.lg,
                    vertical: AppSpacing.sm,
                  ),
                  child: compact ? _compact(context) : _wide(context),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  /// Two lines: the patient and the visit, then safety and the modules.
  Widget _wide(BuildContext context) {
    return Row(
      children: [
        _back(context),
        _avatar(context),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xxs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _name(context),
                  ..._identity(context),
                  ..._visit(context),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.xsPlus,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ..._safety(context),
                  _buildModuleBar(
                    _patient,
                    _encounter,
                    canEdit: widget.canEdit,
                  ),
                ],
              ),
            ],
          ),
        ),
        if (widget.trailing.isNotEmpty) ...[
          const SizedBox(width: AppSpacing.sm),
          ...widget.trailing,
        ],
      ],
    );
  }

  /// Stacked: name (with the chart's buttons), identity, safety, visit -
  /// each a wrapping line of its own, the modules folded into a chip.
  Widget _compact(BuildContext context) {
    Widget line(List<Widget> children) => Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Wrap(
        spacing: AppSpacing.xsPlus,
        runSpacing: AppSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: children,
      ),
    );

    // Up to two buttons share the name's line (the Chart button; profile
    // and edit); more, or any at a large text size, would squeeze the name,
    // so they take a line under it.
    final buttonsBesideName =
        widget.trailing.length <= 2 &&
        AppDimensions.textFactor(context) < 1.5;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            _back(context),
            _avatar(context),
            const SizedBox(width: AppSpacing.sm),
            Expanded(child: _name(context)),
            if (buttonsBesideName && widget.trailing.isNotEmpty) ...[
              const SizedBox(width: AppSpacing.sm),
              ...widget.trailing,
            ],
          ],
        ),
        if (!buttonsBesideName) line(widget.trailing),
        line(_identity(context)),
        line(_safety(context)),
        line([..._visit(context), _modulesToggle(context)]),
        if (_modulesOpen)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: _buildModuleBar(
              _patient,
              _encounter,
              canEdit: widget.canEdit,
            ),
          ),
      ],
    );
  }

  Widget _back(BuildContext context) {
    final onBack = widget.onBack;
    if (onBack == null) return const SizedBox.shrink();
    Widget arrow(bool show) => show
        ? Padding(
            padding: const EdgeInsets.only(right: AppSpacing.xs),
            child: IconButton(
              key: const Key('encounter-banner-back'),
              icon: const Icon(LucideIcons.arrowLeft),
              tooltip: 'Back',
              visualDensity: VisualDensity.compact,
              onPressed: onBack,
            ),
          )
        : const SizedBox.shrink();
    // The tabs are reactive; without them (a test) the router alone says.
    if (!Get.isRegistered<TabsController>()) return arrow(context.canGoBack);
    return Obx(() => arrow(context.canGoBack));
  }

  Widget _avatar(BuildContext context) {
    final name = _patient.name.trim();
    final initials = name.isNotEmpty
        ? name
              .split(RegExp(r'\s+'))
              .map((e) => e[0])
              .take(2)
              .join()
              .toUpperCase()
        : 'P';
    return GestureDetector(
      onTap: widget.onOpenPatientProfile,
      child: Tooltip(
        message: 'View Patient Profile',
        child: CircleAvatar(
          radius: 15,
          backgroundColor: widget.accentColor,
          child: Text(
            initials,
            style: AppTypography.badge.copyWith(
              color: context.colors.onAccent,
            ),
          ),
        ),
      ),
    );
  }

  /// The name in full: it says who this is, so it wraps rather than being
  /// cut short.
  Widget _name(BuildContext context) => MouseRegion(
    cursor: SystemMouseCursors.click,
    child: GestureDetector(
      onTap: widget.onOpenPatientProfile,
      child: Text(_patient.name, style: context.text.cardTitle),
    ),
  );

  /// Sex and age, then the record numbers.
  List<Widget> _identity(BuildContext context) {
    final colors = context.colors;
    final meta = context.text.caption.copyWith(fontWeight: FontWeight.w600);
    return [
      Text(
        '${_patient.gender.name.capitalizeFirst} • ${_patient.ageString}',
        style: context.text.caption.copyWith(color: colors.textSecondary),
      ),
      Text(_patient.mrnLabel, style: meta.copyWith(color: colors.textSecondary)),
      if (_encounter.visitId != null && _encounter.visitId!.isNotEmpty)
        Text(
          'Visit: ${_encounter.visitId}',
          style: meta.copyWith(color: widget.accentColor),
        ),
    ];
  }

  /// What must not be missed, first wherever the banner is read: the
  /// allergies, what is in force on the patient's care, and triage.
  List<Widget> _safety(BuildContext context) {
    final colors = context.colors;
    final triage = _encounter.triageLevel;
    return [
      AllergyBannerChip(
        patient: _patient,
        onTap: () => showEditAllergiesDialog(
          context,
          _patient,
          encounter: _encounter,
        ),
      ),
      CareStatusStrip(
        actions: widget.actions,
        onOpen: (order) => OrderHistorySheet.show(context, order),
      ),
      if (triage != null)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              key: const Key('hero-triage-badge'),
              onTap: _mayTriage
                  ? () => showEditTriageDialog(context, _encounter)
                  : null,
              child: AppBadge(
                label: triage.shortName,
                icon: triage.icon,
                color: triage.color,
                outlined: true,
              ),
            ),
            Tooltip(
              message: 'View Triage Audit Trail',
              child: InkWell(
                borderRadius: AppRadius.badgeAll,
                onTap: () => showTriageAuditHistorySheet(
                  context,
                  encounterId: _encounter.id,
                  encounter: _encounter,
                  casualtyTag: _encounter.casualtyTag,
                  patientName: _patient.name,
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
          ],
        )
      else if (_encounter.type == ServiceType.er && _encounter.isOpen)
        // An untriaged ER visit is triaged from here too.
        GestureDetector(
          key: const Key('hero-triage-now'),
          onTap: _mayTriage
              ? () => showEditTriageDialog(context, _encounter)
              : null,
          child: AppBadge(
            label: 'Not triaged',
            icon: LucideIcons.circleHelp,
            color: colors.warning,
            outlined: true,
          ),
        ),
    ];
  }

  /// The visit: discharged (an open visit says nothing - it is the normal
  /// state), the bed, and what the service adds.
  List<Widget> _visit(BuildContext context) {
    final colors = context.colors;
    final bed = _encounter.bedNumber?.trim();
    return [
      if (_encounter.dischargeDateTime != null)
        AppBadge(
          key: const Key('banner-discharged'),
          label: 'DISCHARGED',
          color: colors.textMuted,
          outlined: true,
          uppercase: true,
        ),
      if (bed != null && bed.isNotEmpty)
        AppBadge(
          label: bed,
          icon: LucideIcons.bed,
          color: colors.textSecondary,
          outlined: true,
        ),
      ...widget.statusBadges,
    ];
  }

  /// On a narrow banner, the modules and consulting teams as one chip -
  /// the first module and how many more - opening the bar in place.
  Widget _modulesToggle(BuildContext context) {
    final colors = context.colors;
    final ctrl = Get.find<PatientController>();
    return Obx(() {
      // Touched so the chip follows the lines' modules as they load.
      ctrl.serviceLines.length;
      final modules = ctrl.modulesFor(_encounter, _patient);
      final label = modules.isEmpty
          ? 'Modules & teams'
          : modules.length == 1
          ? modules.first.definition.displayName
          : '${modules.first.definition.displayName} +${modules.length - 1}';
      return Tooltip(
        message: _modulesOpen
            ? 'Hide the modules and consulting teams'
            : 'Show the modules and consulting teams',
        child: InkWell(
          key: const Key('banner-modules-toggle'),
          borderRadius: AppRadius.badgeAll,
          onTap: () => setState(() => _modulesOpen = !_modulesOpen),
          child: AppBadge(
            label: label,
            icon: _modulesOpen
                ? LucideIcons.chevronUp
                : LucideIcons.chevronDown,
            color: colors.accent,
            outlined: true,
          ),
        ),
      );
    });
  }
}
