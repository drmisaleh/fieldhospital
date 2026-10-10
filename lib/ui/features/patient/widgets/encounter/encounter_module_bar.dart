import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/clinical_module.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/patient.dart';
import '../../../../../data/models/presenting_complaint.dart';
import '../../../../design_system/design_system.dart';
import '../../controllers/patient_controller.dart';
import '../order_reason_dialog.dart';

/// The clinical modules on a chart, and the controls that change them.
///
/// One widget for the full chart, the OPD sheet and the ER board, so a module
/// is added, offered, taken off and put back the same way wherever the chart
/// is open.
///
/// A chart keeps the modules it was opened with (20261205200000). When its
/// service line's modules have moved on since - edited in Settings, or the
/// patient transferred to another team - the bar offers the change; it never
/// makes it by itself.
///
/// Tapping a module opens a menu rather than removing it. Taking one off
/// loses nothing - every note and vital stays - but a tab vanishing under a
/// stray tap is still something somebody has to notice and undo.
///
/// Reads only. Every write happens in a callback, never while this builds.
class EncounterModuleBar extends StatelessWidget {
  final ClinicalService encounter;
  final Patient patient;
  final bool canEdit;

  /// Laid out first, in the same Wrap: the care-team chip on the full chart.
  final List<Widget> leading;

  /// Opens a module's own page. Null where the page is already on screen,
  /// as a tab of the full chart is.
  final ValueChanged<ClinicalModule>? onOpen;

  const EncounterModuleBar({
    super.key,
    required this.encounter,
    required this.patient,
    required this.canEdit,
    this.leading = const [],
    this.onOpen,
  });

  /// What [patient] could still have attached to [encounter], given the
  /// [active] set: right for the service, open to the patient, and not
  /// already there.
  static List<ClinicalModule> addableModules(
    ClinicalService encounter,
    Patient patient,
    List<ClinicalModule> active,
  ) =>
      ClinicalModule.values
          .where((m) =>
              m.definition.isOffered &&
              m.definition.supportsService(encounter.type) &&
              m.definition.availableFor(patient) &&
              !active.contains(m))
          .toList();

  /// What [patient] could have attached only with a reason: right for the
  /// service, but not usually for them (a module limited by sex).
  static List<ClinicalModule> reasonedModules(
    ClinicalService encounter,
    Patient patient,
    List<ClinicalModule> active,
  ) =>
      ClinicalModule.values
          .where((m) =>
              m.definition.isOffered &&
              m.definition.supportsService(encounter.type) &&
              m.definition.allowsReasonFor(patient) &&
              !active.contains(m))
          .toList();

  /// Asks why [module] belongs on a chart it is not usually for; null when
  /// the clinician backs out.
  static Future<String?> askReason(
      BuildContext context, ClinicalModule module, Patient patient) {
    final def = module.definition;
    return showDialog<String>(
      context: context,
      builder: (_) => OrderReasonDialog(
        title: 'Add ${def.displayName}?',
        message: '${def.displayName} is not usually for this patient '
            '(${def.eligibilitySummary.toLowerCase()}; recorded as '
            '${patient.gender.displayName.toLowerCase()}). Say why it is '
            'needed: the reason is kept with the chart.',
        hint: 'e.g. Recorded sex differs from anatomy; pelvic mass on scan',
        confirmLabel: 'Add',
        keepLabel: 'Back',
        fieldKey: const Key('module-reason-field'),
        confirmKey: const Key('module-reason-confirm'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = Get.find<PatientController>();
    // An ER visit's presenting complaints suggest the modules they bring.
    return _ComplaintCodes(
        encounterId: encounter.id,
        live: canEdit && encounter.type == ServiceType.er,
        builder: (complaintCodes) => Obx(() {
      // Touched up front: a chart with a set of its own short-circuits both
      // reads below, and this must still rebuild when the lines arrive or a
      // suggestion is waved away.
      ctrl.serviceLines.length;
      ctrl.dismissedModuleSuggestions.length;

      final modules = ctrl.modulesFor(encounter, patient);
      final suggestions = canEdit
          ? ctrl.suggestedModulesFor(encounter, patient, complaintCodes: complaintCodes)
          : const <ClinicalModule>[];
      final addable = addableModules(encounter, patient, modules);
      final reasoned = reasonedModules(encounter, patient, modules);
      final showMenu = canEdit && (addable.isNotEmpty || reasoned.isNotEmpty);
      final line = ctrl.serviceLineById(encounter.serviceLineId);
      final update = canEdit &&
              line != null &&
              !ctrl.isLineModuleUpdateDismissed(encounter.id)
          ? ctrl.lineModuleUpdate(encounter, patient)
          : null;
      final hasUpdate = update != null &&
          (update.adds.isNotEmpty || update.drops.isNotEmpty);

      if (leading.isEmpty &&
          modules.isEmpty &&
          suggestions.isEmpty &&
          !hasUpdate &&
          !showMenu) {
        return const SizedBox.shrink();
      }

      return Wrap(
        spacing: AppSpacing.xsPlus,
        runSpacing: AppSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ...leading,
          for (final m in modules)
            _ModuleChip(
              module: m,
              reason: [
                sourceLabel(ctrl.moduleSourceOf(encounter, m)),
                encounter.moduleReasons[m.wire],
              ].nonNulls.join(': '),
              onOpen: onOpen == null ? null : () => onOpen!(m),
              onRemove: canEdit
                  ? () => ctrl.setEncounterModules(
                        encounter,
                        modules.where((other) => other != m).toList(),
                        patient: patient,
                      )
                  : null,
            ),
          for (final m in suggestions)
            _OfferChip(
              icon: m.definition.icon,
              color: m.definition.accent,
              label: 'Suggested: Add ${m.definition.displayName}',
              tooltip: m.definition.description,
              onAccept: () => ctrl.setEncounterModules(
                encounter,
                [...modules, m],
                source: ModuleSource.suggested,
                patient: patient,
              ),
              onDismiss: () => ctrl.dismissModuleSuggestion(encounter.id, m),
            ),
          if (hasUpdate && line != null)
            _OfferChip(
              key: const Key('line-module-update'),
              icon: LucideIcons.refreshCw,
              color: line.displayColor ?? context.colors.textMuted,
              label: lineUpdateLabel(line.name, update.adds, update.drops),
              tooltip: '${line.name} has changed its modules since this '
                  'chart was opened. Nothing recorded is lost.',
              onAccept: () => ctrl.applyLineModules(encounter, patient),
              onDismiss: () => ctrl.dismissLineModuleUpdate(encounter.id),
            ),
          if (showMenu)
            _AddModuleMenu(
              addable: addable,
              reasoned: reasoned,
              onAdd: (m) => ctrl.setEncounterModules(
                encounter,
                [...modules, m],
                patient: patient,
              ),
              onAddWithReason: (m) async {
                final why = await askReason(context, m, patient);
                if (why == null || why.isEmpty) return;
                await ctrl.setEncounterModules(
                  encounter,
                  [...modules, m],
                  patient: patient,
                  reason: why,
                );
              },
            ),
        ],
      );
    }));
  }

  /// Why a module is on the chart, in the words its menu shows.
  static String? sourceLabel(ModuleSource? source) => switch (source) {
        ModuleSource.line => 'From the service line',
        ModuleSource.record => 'From the patient record',
        ModuleSource.suggested => 'Added from a suggestion',
        ModuleSource.manual => 'Added on this chart',
        ModuleSource.complaint => 'Added for the presenting complaint',
        ModuleSource.removed || null => null,
      };

  /// The offer to bring a chart in line with its service line, e.g.
  /// "Orthopaedics: add Physiotherapy, take off Trauma".
  static String lineUpdateLabel(String lineName, List<ClinicalModule> adds,
      List<ClinicalModule> drops) {
    String names(List<ClinicalModule> ms) =>
        ms.map((m) => m.definition.displayName).join(', ');
    return '$lineName: ${[
      if (adds.isNotEmpty) 'add ${names(adds)}',
      if (drops.isNotEmpty) 'take off ${names(drops)}',
    ].join(', ')}';
  }
}

enum _ModuleAction { open, remove }

class _ModuleChip extends StatelessWidget {
  final ClinicalModule module;

  /// Why it is on the chart, shown at the top of its menu.
  final String? reason;
  final VoidCallback? onOpen;
  final VoidCallback? onRemove;

  const _ModuleChip({
    required this.module,
    this.reason,
    this.onOpen,
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final def = module.definition;
    final badge = AppBadge(
      label: def.displayName,
      color: def.accent,
      icon: def.icon,
      outlined: true,
    );
    if (onOpen == null && onRemove == null) {
      return Tooltip(message: def.description, child: badge);
    }
    return PopupMenuButton<_ModuleAction>(
      tooltip: def.description,
      position: PopupMenuPosition.under,
      onSelected: (action) {
        switch (action) {
          case _ModuleAction.open:
            onOpen?.call();
          case _ModuleAction.remove:
            onRemove?.call();
        }
      },
      itemBuilder: (context) => [
        if (reason != null && reason!.isNotEmpty)
          PopupMenuItem(
            enabled: false,
            child: _MenuRow(icon: LucideIcons.info, title: reason!),
          ),
        if (onOpen != null)
          PopupMenuItem(
            value: _ModuleAction.open,
            child: _MenuRow(
              icon: LucideIcons.externalLink,
              title: 'Open ${def.displayName}',
            ),
          ),
        if (onRemove != null)
          const PopupMenuItem(
            value: _ModuleAction.remove,
            child: _MenuRow(
              icon: LucideIcons.x,
              title: 'Take off this chart',
              subtitle: 'Hides the tab; nothing recorded is lost',
            ),
          ),
      ],
      child: badge,
    );
  }
}

/// An offer, not a decision: a suggested module, or the service line's
/// changed modules. Tapping it accepts, the cross says not now. Either way it
/// is gone for this chart for the rest of the session.
class _OfferChip extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final String tooltip;
  final VoidCallback onAccept;
  final VoidCallback onDismiss;

  const _OfferChip({
    super.key,
    required this.icon,
    required this.color,
    required this.label,
    required this.tooltip,
    required this.onAccept,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final muted = context.colors.textMuted;
    return Container(
      decoration: BoxDecoration(
        borderRadius: AppRadius.badgeAll,
        border: Border.all(color: AppColors.tintBorder(color)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Tooltip(
              message: tooltip,
              child: InkWell(
                borderRadius: AppRadius.badgeAll,
                onTap: onAccept,
                child: Padding(
                  padding: AppInsets.badge,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: AppDimensions.iconXs, color: color),
                      const SizedBox(width: AppSpacing.xs),
                      Flexible(
                        child: Text(
                          label,
                          style: AppTypography.badge.copyWith(color: muted),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Tooltip(
            message: 'Not now',
            child: InkWell(
              borderRadius: AppRadius.badgeAll,
              onTap: onDismiss,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xs),
                child: Icon(LucideIcons.x,
                    size: AppDimensions.iconXs, color: muted),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AddModuleMenu extends StatelessWidget {
  final List<ClinicalModule> addable;

  /// Listed apart, under their own heading: each asks for a reason.
  final List<ClinicalModule> reasoned;
  final ValueChanged<ClinicalModule> onAdd;
  final ValueChanged<ClinicalModule> onAddWithReason;

  const _AddModuleMenu({
    required this.addable,
    required this.reasoned,
    required this.onAdd,
    required this.onAddWithReason,
  });

  @override
  Widget build(BuildContext context) {
    // A module goes by its wire value.
    return PopupMenuButton<String>(
      tooltip: 'Add a clinical module to this chart',
      position: PopupMenuPosition.under,
      onSelected: (value) {
        final m = ClinicalModule.fromWire(value);
        if (m == null) return;
        reasoned.contains(m) ? onAddWithReason(m) : onAdd(m);
      },
      itemBuilder: (context) => [
        for (final m in addable)
          PopupMenuItem<String>(
            value: m.wire,
            child: _MenuRow(
              icon: m.definition.icon,
              iconColor: m.definition.accent,
              title: m.definition.displayName,
              subtitle: m.definition.description,
            ),
          ),
        if (reasoned.isNotEmpty) ...[
          if (addable.isNotEmpty) const PopupMenuDivider(),
          PopupMenuItem<String>(
            enabled: false,
            child: Text('Not usually for this patient',
                style: context.text.caption),
          ),
          for (final m in reasoned)
            PopupMenuItem<String>(
              value: m.wire,
              child: _MenuRow(
                icon: m.definition.icon,
                iconColor: m.definition.accent,
                title: m.definition.displayName,
                subtitle: '${m.definition.eligibilitySummary} - '
                    'asks for a reason',
              ),
            ),
        ],
      ],
      child: AppBadge(
        label: 'Module',
        color: context.colors.textMuted,
        icon: LucideIcons.plus,
        outlined: true,
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final String title;
  final String? subtitle;

  const _MenuRow({
    required this.icon,
    required this.title,
    this.iconColor,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(
          icon,
          size: AppDimensions.iconSm,
          color: iconColor ?? context.colors.textMuted,
        ),
        const SizedBox(width: AppSpacing.smPlus),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: context.text.cardTitle),
              if (subtitle != null)
                Text(subtitle!, style: context.text.caption),
            ],
          ),
        ),
      ],
    );
  }
}

/// Shown above a chart opened on a module's tab that the chart does not
/// carry: a portal row, a pathway card or an old link. Without it the chart
/// quietly opened on Overview, and nobody could tell why the page they asked
/// for was not there.
///
/// Says why, and when the module could be on this chart and the reader may
/// change it, offers to put it there - which brings the tab, and the chart
/// moves to it.
class ModuleNotOnChartBanner extends StatelessWidget {
  final ClinicalModule module;
  final ClinicalService encounter;
  final Patient patient;
  final bool canEdit;
  final VoidCallback onAdd;
  final VoidCallback onDismiss;

  const ModuleNotOnChartBanner({
    super.key,
    required this.module,
    required this.encounter,
    required this.patient,
    required this.canEdit,
    required this.onAdd,
    required this.onDismiss,
  });

  static String _visits(ServiceType type) => switch (type) {
        ServiceType.er => 'ER visits',
        ServiceType.opd => 'outpatient visits',
        ServiceType.admission => 'admissions',
      };

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final def = module.definition;
    final fitsService = def.supportsService(encounter.type);
    final fitsPatient = def.availableFor(patient);
    final canAdd = canEdit && def.isOffered && fitsService && fitsPatient;

    final String message;
    if (!def.isKnown) {
      message = 'There is no "${module.wire}" module at this facility.';
    } else if (!def.isActive) {
      message = '${def.displayName} is switched off at this facility.';
    } else if (!fitsService) {
      final where = def.supportedServices.map(_visits).join(' and ');
      message = '${def.displayName} is not used on '
          '${_visits(encounter.type)}, only on $where. '
          "Its record is on the patient's chart for one of those.";
    } else if (!fitsPatient) {
      message = def.allowsReasonFor(patient) && canEdit
          ? '${def.displayName} is not usually for this patient '
              '(${def.eligibilitySummary.toLowerCase()}). It can still be '
              'added from + Module, with a reason.'
          : '${def.displayName} is not available for this patient '
              '(${def.eligibilitySummary.toLowerCase()}).';
    } else if (canEdit) {
      message = '${def.displayName} is not on this chart yet.';
    } else {
      message = '${def.displayName} is not on this chart. '
          'A clinician who can edit the chart can add it.';
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: AppColors.tint(def.accent),
        border: Border(
          bottom: BorderSide(color: AppColors.tintBorder(def.accent)),
        ),
      ),
      child: Wrap(
        spacing: AppSpacing.md,
        runSpacing: AppSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(def.icon, size: AppDimensions.iconSm, color: def.accent),
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                child: Text(
                  message,
                  key: const ValueKey('module-not-on-chart-message'),
                  style: context.text.bodySmall
                      .copyWith(color: colors.textBody),
                ),
              ),
            ],
          ),
          if (canAdd)
            FilledButton.icon(
              key: const ValueKey('module-not-on-chart-add'),
              style: AppButtonStyles.dense(),
              onPressed: onAdd,
              icon: const Icon(LucideIcons.plus, size: AppDimensions.iconXs),
              label: Text('Add ${def.displayName}'),
            ),
          TextButton(
            key: const ValueKey('module-not-on-chart-dismiss'),
            onPressed: onDismiss,
            child: const Text('Dismiss'),
          ),
        ],
      ),
    );
  }
}

/// Hands [builder] the codes of an ER visit's presenting complaints, live,
/// or none when [live] is false. The stream is kept in the State, never made
/// in build.
class _ComplaintCodes extends StatefulWidget {
  final String encounterId;
  final bool live;
  final Widget Function(List<String> codes) builder;

  const _ComplaintCodes({
    required this.encounterId,
    required this.live,
    required this.builder,
  });

  @override
  State<_ComplaintCodes> createState() => _ComplaintCodesState();
}

class _ComplaintCodesState extends State<_ComplaintCodes> {
  Stream<List<EncounterComplaint>>? _stream;

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void didUpdateWidget(covariant _ComplaintCodes oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.encounterId != widget.encounterId || oldWidget.live != widget.live) _open();
  }

  void _open() {
    _stream = widget.live && Get.isRegistered<PatientController>()
        ? Get.find<PatientController>().encounterComplaintsOf(widget.encounterId)
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final stream = _stream;
    if (stream == null) return widget.builder(const []);
    return StreamBuilder<List<EncounterComplaint>>(
      stream: stream,
      builder: (context, snap) => widget.builder([
        for (final c in snap.data ?? const <EncounterComplaint>[])
          if (c.code != null) c.code!,
      ]),
    );
  }
}
