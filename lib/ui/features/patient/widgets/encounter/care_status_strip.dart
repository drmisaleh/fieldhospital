import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/care_order_kind.dart';
import '../../../../../data/models/clinical_action_models.dart';
import '../../../../design_system/design_system.dart';

/// What is in force on how this patient is cared for, beside their allergies
/// in the chart's header: the code status always - "Code status not
/// recorded" until one is ordered, rather than a resuscitation decision
/// nobody made - then isolation, diet, precautions, restraint, weight-bearing
/// and devices in place.
///
/// Read from [actions], the encounter's orders the chart already streams;
/// it keeps no stream of its own.
class CareStatusStrip extends StatelessWidget {
  final List<ClinicalAction> actions;

  /// Opens the order a chip stands for; its history says who ordered it.
  final ValueChanged<NursingInstructionActionOrder>? onOpen;

  /// Short labels, for a ward list rather than a chart header.
  final bool compact;

  /// The kinds to show, when not all of them: a ward list shows code status
  /// and isolation.
  final Set<CareOrderKind>? kinds;

  const CareStatusStrip({
    super.key,
    required this.actions,
    this.onOpen,
    this.compact = false,
    this.kinds,
  });

  bool _shows(CareOrderKind kind) => kinds?.contains(kind) ?? kind.inHeader;

  static IconData _icon(CareOrderKind kind) => switch (kind) {
        CareOrderKind.codeStatus => LucideIcons.heartPulse,
        CareOrderKind.isolation => LucideIcons.biohazard,
        CareOrderKind.precaution => LucideIcons.triangleAlert,
        CareOrderKind.restraint => LucideIcons.lock,
        CareOrderKind.diet => LucideIcons.utensils,
        CareOrderKind.activity => LucideIcons.footprints,
        CareOrderKind.weightBearing => LucideIcons.footprints,
        CareOrderKind.oxygen => LucideIcons.wind,
        CareOrderKind.device => LucideIcons.bandage,
      };

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final red = colors.dangerStrong;
    final amber = colors.warningStrong;
    final green = colors.successStrong;
    final slate = colors.textSecondary;
    final care = CareInForce.of(actions);
    final code = care.codeStatus;

    Widget chip({
      required Key key,
      required String label,
      required IconData icon,
      required Color color,
      bool filled = false,
      String? tooltip,
      NursingInstructionActionOrder? order,
    }) {
      // A warning code status (DNR) is filled, so it reads before anything
      // else in the header; the rest are outlined badges in their hue.
      final Widget body = filled
          ? Container(
              key: key,
              padding: AppInsets.badge,
              decoration: BoxDecoration(
                color: color,
                borderRadius: AppRadius.badgeAll,
                border: Border.all(color: color),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // The icon size AppBadge draws with.
                  Icon(icon, size: 12, color: colors.onAccent),
                  const SizedBox(width: AppSpacing.xs),
                  Flexible(
                    child: Text(
                      label,
                      style: AppTypography.badge.copyWith(
                        color: colors.onAccent,
                      ),
                    ),
                  ),
                ],
              ),
            )
          : AppBadge(
              key: key,
              label: label,
              icon: icon,
              color: color,
              outlined: true,
            );
      final open = onOpen;
      return Tooltip(
        message: tooltip ?? label,
        child: order == null || open == null
            ? body
            : InkWell(
                borderRadius: AppRadius.badgeAll,
                onTap: () => open(order),
                child: body,
              ),
      );
    }

    final chips = <Widget>[
      if (!_shows(CareOrderKind.codeStatus))
        ...const []
      else if (code == null)
        chip(
          key: const Key('care-chip-codeStatus'),
          label: compact ? 'Code ?' : 'Code status not recorded',
          icon: LucideIcons.circleHelp,
          color: amber,
        )
      else
        () {
          final spec = code.careSpec!;
          return chip(
            key: const Key('care-chip-codeStatus'),
            label: spec.headerLabel,
            icon: _icon(CareOrderKind.codeStatus),
            color: spec.isWarning ? red : green,
            filled: spec.isWarning,
            tooltip: code.title,
            order: code,
          );
        }(),
    ];

    // The rest by kind: one chip each, several orders of a kind - two
    // precautions, a limb each - joined into it.
    for (final kind in CareOrderKind.values) {
      if (kind == CareOrderKind.codeStatus || !_shows(kind)) continue;
      final orders = care.of(kind);
      if (orders.isEmpty) continue;
      final specs = [for (final o in orders) o.careSpec!];
      final warning = specs.any((s) => s.isWarning);
      chips.add(chip(
        key: Key('care-chip-${kind.wire}'),
        label: specs.map((s) => s.headerLabel).join(' · '),
        icon: kind == CareOrderKind.diet && specs.any((s) => s.choice == 'npo')
            ? LucideIcons.utensilsCrossed
            : _icon(kind),
        color: warning ? red : (kind == CareOrderKind.precaution ? amber : slate),
        tooltip: orders.map((o) => o.title).join('\n'),
        order: orders.length == 1 ? orders.single : null,
      ));
    }

    // Wraps rather than runs off a narrow header or ward card.
    return Wrap(
      spacing: AppSpacing.xsPlus,
      runSpacing: AppSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: chips,
    );
  }
}
