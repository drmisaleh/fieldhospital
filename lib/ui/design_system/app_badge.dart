import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';

/// A status pill: a short label in its hue on the hue at
/// [AppOpacity.tintStrong]. Radius 6, padding 8 x 2, 11 bold - the shape
/// some 180 hand-drawn pills already shared.
///
/// The hue says what the status means (`colors.success`, a flag's colour, a
/// category's), so a badge is always given one; [AppBadge.neutral] is for a
/// label that means nothing in particular.
class AppBadge extends StatelessWidget {
  final String label;
  final Color color;
  final IconData? icon;

  /// Adds a border in the hue at [AppOpacity.tintBorder], for a badge that
  /// has to stand out on a tinted card.
  final bool outlined;

  /// Draws the label in capitals with letter spacing, as group labels do
  /// ("PENDING", "STAT").
  final bool uppercase;

  const AppBadge({
    super.key,
    required this.label,
    required this.color,
    this.icon,
    this.outlined = false,
    this.uppercase = false,
  });

  /// A badge in the muted text colour, for a label without a status.
  static Widget neutral(BuildContext context, String label, {IconData? icon}) =>
      AppBadge(label: label, color: context.colors.textMuted, icon: icon);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: AppInsets.badge,
      decoration: BoxDecoration(
        color: AppColors.tint(color, alpha: AppOpacity.tintStrong),
        borderRadius: AppRadius.badgeAll,
        border: outlined
            ? Border.all(color: AppColors.tintBorder(color))
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: AppSpacing.xs),
          ],
          Flexible(
            child: Text(
              uppercase ? label.toUpperCase() : label,
              style: AppTypography.badge.copyWith(
                color: color,
                letterSpacing: uppercase ? 0.5 : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
