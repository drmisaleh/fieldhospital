import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../design_system/design_system.dart';

/// What the pharmacy has supplied for [order], beside its name on the
/// medication chart (docs/pharmacy-portal-design.md §5): how long it lasts,
/// or that it has run out. Nothing when the pharmacy has supplied nothing,
/// since many drugs come from ward stock.
class MedicationSupplyBadge extends StatelessWidget {
  final MedicationOrder order;

  /// The time to judge the supply at; now when null.
  final DateTime? now;

  const MedicationSupplyBadge({super.key, required this.order, this.now});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final supply = order.supply;
    if (supply == null || !order.isLive) return const SizedBox.shrink();
    final until = supply.suppliedUntil;
    final tooltip = [
      '${supply.quantityLabel} issued to the ward',
      if (supply.lastDispensedAt != null)
        'last on ${DateFormat('d MMM HH:mm').format(supply.lastDispensedAt!)}',
    ].join(', ');
    switch (supply.stateAt(now ?? DateTime.now())) {
      case SupplyState.none:
        return const SizedBox.shrink();
      case SupplyState.ok:
        return _chip(
          until == null
              ? 'Supplied'
              : 'Supply to ${DateFormat('d MMM').format(until)}',
          colors.textSecondary,
          tooltip,
        );
      case SupplyState.endingSoon:
        return _chip(
          'Supply ends ${DateFormat('HH:mm').format(until!)}',
          AppPalette.amber700,
          tooltip,
        );
      case SupplyState.ranOut:
        return _chip('Supply ran out', colors.dangerStrong, tooltip);
    }
  }

  Widget _chip(String label, Color color, String tooltip) => Tooltip(
    message: tooltip,
    child: Padding(
      key: ValueKey('supply-badge-${order.id}'),
      padding: const EdgeInsets.only(left: AppSpacing.xsPlus),
      // AppBadge's tint and border, drawn denser: it shares a narrow fixed
      // chart row with the drug's name and the other badges.
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs,
          vertical: AppSpacing.xxs,
        ),
        decoration: BoxDecoration(
          color: AppColors.tint(color, alpha: AppOpacity.tintStrong),
          borderRadius: AppRadius.badgeAll,
          border: Border.all(color: AppColors.tintBorder(color)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.package, size: 10, color: color),
            const SizedBox(width: AppSpacing.xxs),
            Text(
              label,
              style: AppTypography.overline.copyWith(
                color: color,
                letterSpacing: 0,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
