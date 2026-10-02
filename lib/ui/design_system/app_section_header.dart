import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import 'app_icon_tile.dart';

/// The title of a section of a card or page: an icon tile, a bold title in
/// the section's hue, an optional line under it, and an optional trailing
/// control (a count, an "Add" button).
///
/// The title wraps rather than pushing the trailing control off the edge, so
/// the header survives a long title at a large text size.
class AppSectionHeader extends StatelessWidget {
  final String title;
  final IconData? icon;

  /// The section's hue, for the icon and (by default) the title. Defaults to
  /// the accent.
  final Color? color;

  /// Draws the title in [color] (the encounter chart's style) rather than in
  /// the primary text colour.
  final bool tintTitle;
  final String? subtitle;
  final Widget? trailing;

  const AppSectionHeader({
    super.key,
    required this.title,
    this.icon,
    this.color,
    this.tintTitle = true,
    this.subtitle,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final hue = color ?? context.colors.accent;
    final titleStyle = context.text.sectionTitle.copyWith(
      color: tintTitle ? hue : null,
    );
    return Row(
      children: [
        if (icon != null) ...[
          AppIconTile(icon: icon!, color: hue),
          const SizedBox(width: AppSpacing.smPlus),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: titleStyle),
              if (subtitle != null) ...[
                const SizedBox(height: AppSpacing.xxs),
                Text(subtitle!, style: context.text.caption),
              ],
            ],
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: AppSpacing.sm),
          trailing!,
        ],
      ],
    );
  }
}
