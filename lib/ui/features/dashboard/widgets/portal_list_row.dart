import 'package:flutter/material.dart';

import '../../../design_system/design_system.dart';

/// One patient in a caseload portal's list (Physiotherapy, MHPSS, Pathways):
/// an icon in the portal's hue, who, why, when, and an action at the end.
///
/// The three portals each drew this by hand - a Material `Card` and
/// `ListTile` with their own colours, radii and 11px text - so they looked
/// alike but not like the rest of the app, and the copies drifted. This is
/// the one row, on the design system.
class PortalListRow extends StatelessWidget {
  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;

  /// A line of when and by whom. Shown in the danger hue when [warn].
  final String? meta;

  /// Something overdue or at risk: a red border and meta line.
  final bool warn;

  /// A short label beside the title, such as a risk level.
  final String? badge;
  final Color? badgeColor;

  /// Pills under the subtitle.
  final List<Widget> chips;

  /// A figure at the end, with what it counts under it ("12", "days waiting").
  final String? figure;
  final String? figureLabel;
  final Color? figureColor;

  final Widget? trailing;
  final VoidCallback onTap;

  const PortalListRow({
    super.key,
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.meta,
    this.warn = false,
    this.badge,
    this.badgeColor,
    this.chips = const [],
    this.figure,
    this.figureLabel,
    this.figureColor,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: AppCard(
        onTap: onTap,
        borderColor: warn ? AppColors.tintBorder(colors.danger) : null,
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppIconTile(icon: icon, color: accent, size: AppIconTileSize.medium),
            const SizedBox(width: AppSpacing.md),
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
                      Text(title, style: context.text.cardTitle),
                      if (badge != null) AppBadge(label: badge!, color: badgeColor ?? accent),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(subtitle, style: context.text.bodySmall),
                  if (meta != null)
                    Text(
                      meta!,
                      style: context.text.caption.copyWith(color: warn ? colors.danger : null),
                    ),
                  if (chips.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(spacing: AppSpacing.xs, runSpacing: AppSpacing.xs, children: chips),
                  ],
                ],
              ),
            ),
            if (figure != null) ...[
              const SizedBox(width: AppSpacing.md),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(figure!, style: context.text.sectionTitle.copyWith(color: figureColor)),
                  if (figureLabel != null) Text(figureLabel!, style: context.text.caption),
                ],
              ),
            ],
            if (trailing != null) ...[
              const SizedBox(width: AppSpacing.sm),
              trailing!,
            ],
          ],
        ),
      ),
    );
  }
}

/// A caseload portal's counts: compact tiles two to a row on a narrow
/// screen, four across otherwise. Each tile grows with its text, where the
/// grid they replaced fixed the height from the width.
class PortalCounts extends StatelessWidget {
  final List<Widget> tiles;

  const PortalCounts({super.key, required this.tiles});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final perRow = constraints.maxWidth / AppDimensions.textFactor(context) >= 700 ? 4 : 2;
          final width = (constraints.maxWidth - AppSpacing.sm * (perRow - 1)) / perRow;
          return Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [for (final t in tiles) SizedBox(width: width, child: t)],
          );
        },
      );
}
