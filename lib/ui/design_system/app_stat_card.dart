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

  const AppStatCard({
    super.key,
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
    this.subtitle,
    this.onTap,
    this.padding = const EdgeInsets.all(AppSpacing.lgPlus),
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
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
