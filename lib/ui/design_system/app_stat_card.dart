import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import 'app_card.dart';
import 'app_icon_tile.dart';

/// A metric: what is counted, the figure, and a line of context, with an
/// icon in the metric's hue. The dashboard's daily cards and the portals'
/// KPI tiles (about a dozen private copies) are this card.
///
/// The figure is never cut; the title may be, with an ellipsis, when the
/// card is narrowed.
class AppStatCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;
  final String? subtitle;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  /// One line: the icon, what is counted, and the figure, at about half the
  /// height. For a board's counts above its worklist, where four or seven
  /// full tiles pushed the patients below the fold.
  final bool compact;

  const AppStatCard({
    super.key,
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
    this.subtitle,
    this.onTap,
    this.padding = const EdgeInsets.all(AppSpacing.lgPlus),
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (compact) {
      return AppCard(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
        onTap: onTap,
        child: Row(
          children: [
            AppIconTile(icon: icon, color: color, circle: true, size: AppIconTileSize.small),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, style: context.text.bodySmall.copyWith(color: colors.textMuted)),
                  if (subtitle != null) Text(subtitle!, style: context.text.caption),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            // The figure sits at the end and is never cut: at large text a
            // duration ("2 h 05 min") wraps under itself rather than running
            // off the card.
            Flexible(
              flex: 2,
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Text(value, style: context.text.sectionTitle, textAlign: TextAlign.end),
              ),
            ),
          ],
        ),
      );
    }
    return AppCard(
      padding: padding,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  title,
                  overflow: TextOverflow.ellipsis,
                  maxLines: 2,
                  style: AppTypography.cardTitle.copyWith(
                    color: colors.textMuted,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              AppIconTile(
                icon: icon,
                color: color,
                circle: true,
                size: AppIconTileSize.medium,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(value, style: context.text.statValue),
              if (subtitle != null) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(subtitle!, style: context.text.caption),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
