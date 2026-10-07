import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../design_system/design_system.dart';

/// The pharmacy's check of [order], beside its name on the medication chart
/// (docs/pharmacy-portal-design.md §5). A badge, not a gate: an unverified or
/// queried order can still be given, and the chart says so. Nothing for an
/// order that needs no check.
class MedicationVerificationBadge extends StatelessWidget {
  final MedicationOrder order;

  const MedicationVerificationBadge({super.key, required this.order});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final by = order.verifiedBy ?? 'the pharmacy';
    final at = order.verifiedAt == null
        ? ''
        : ', ${DateFormat('d MMM HH:mm').format(order.verifiedAt!)}';
    switch (order.verificationStatus) {
      case VerificationStatus.notRequired:
        return const SizedBox.shrink();
      case VerificationStatus.pending:
        return _chip(
          'Unverified',
          LucideIcons.clock,
          AppPalette.amber700,
          'Not yet checked by the pharmacy. It can still be given.',
        );
      case VerificationStatus.queried:
        return _chip(
          'Pharmacy query',
          LucideIcons.messageSquare,
          colors.dangerStrong,
          'Queried by $by$at: ${order.verificationNote ?? 'speak to the pharmacist'}',
        );
      case VerificationStatus.verified:
        return _chip(
          'Verified',
          LucideIcons.check,
          AppPalette.emerald700,
          'Checked by $by$at${order.verificationNote == null ? '' : ': ${order.verificationNote}'}',
        );
    }
  }

  Widget _chip(String label, IconData icon, Color color, String tooltip) =>
      Tooltip(
        message: tooltip,
        child: Padding(
          key: ValueKey('verification-badge-${order.id}'),
          padding: const EdgeInsets.only(left: AppSpacing.xsPlus),
          // AppBadge's tint and border, drawn denser: it shares a narrow
          // fixed chart row with the drug's name and the other badges.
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
                Icon(icon, size: 10, color: color),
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
