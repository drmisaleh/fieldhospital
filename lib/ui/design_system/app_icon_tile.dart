import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';

/// How big an [AppIconTile] is, by where it sits.
enum AppIconTileSize {
  /// In a dense row or chip: padding 6, radius 6, icon 16.
  small(6, AppRadius.sm, AppDimensions.iconSm),

  /// Beside a section title: padding 8, radius 8, icon 18.
  medium(8, AppRadius.md, AppDimensions.iconMd),

  /// In a dialog's header: padding 10, radius 10, icon 22.
  large(10, AppRadius.lg, 22),

  /// In a page header: padding 10, radius 12, icon 24.
  page(10, AppRadius.xl, AppDimensions.iconXl);

  final double padding;
  final double radius;
  final double iconSize;
  const AppIconTileSize(this.padding, this.radius, this.iconSize);
}

/// An icon on its own hue at [AppOpacity.tint]: the badge beside a section
/// title, a page title, a dialog title or a stat.
class AppIconTile extends StatelessWidget {
  final IconData icon;

  /// The hue. Defaults to the accent.
  final Color? color;
  final AppIconTileSize size;
  final bool circle;

  const AppIconTile({
    super.key,
    required this.icon,
    this.color,
    this.size = AppIconTileSize.medium,
    this.circle = false,
  });

  @override
  Widget build(BuildContext context) {
    final hue = color ?? context.colors.accent;
    return Container(
      padding: EdgeInsets.all(size.padding),
      decoration: BoxDecoration(
        color: AppColors.tint(hue),
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circle ? null : BorderRadius.circular(size.radius),
      ),
      child: Icon(icon, size: size.iconSize, color: hue),
    );
  }
}
