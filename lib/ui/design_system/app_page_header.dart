import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import 'app_icon_tile.dart';

/// The top of a portal or page: an icon tile, the title, a line under it,
/// and the page's actions.
///
/// This is the header the Laboratory, OPD, ER and MCI portals already drew
/// (tile padding 10, radius 12, icon 24; title 24 bold; subtitle 13 muted).
/// Below [AppBreakpoints.compact] - which large text reaches sooner - the
/// title drops to 20 and the actions move under it at full width, instead
/// of squeezing the title.
class AppPageHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData? icon;

  /// The page's hue, for the icon tile. Defaults to the accent.
  final Color? color;

  /// Buttons and pickers for the whole page, most important last.
  final List<Widget> actions;

  /// Something to show beside the title, such as a scope pill.
  final Widget? titleTrailing;

  const AppPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.color,
    this.actions = const [],
    this.titleTrailing,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // The width a header needs grows with the text in it.
        final compact =
            constraints.maxWidth / AppDimensions.textFactor(context) <
            AppBreakpoints.compact;
        final heading = Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (icon != null) ...[
              AppIconTile(
                icon: icon!,
                color: color,
                size: AppIconTileSize.page,
              ),
              const SizedBox(width: AppSpacing.mdPlus),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        title,
                        style: compact
                            ? context.text.pageTitleCompact
                            : context.text.pageTitle,
                      ),
                      ?titleTrailing,
                    ],
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: AppSpacing.xxs),
                    Text(subtitle!, style: context.text.pageSubtitle),
                  ],
                ],
              ),
            ),
          ],
        );
        if (actions.isEmpty) return heading;
        final actionRow = Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          alignment: compact ? WrapAlignment.start : WrapAlignment.end,
          children: actions,
        );
        if (compact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              heading,
              const SizedBox(height: AppSpacing.md),
              actionRow,
            ],
          );
        }
        // The actions keep to the right edge, taking at most half the row;
        // as a Flexible beside the Expanded title they were given half each
        // and sat in the middle of the page.
        return Row(
          children: [
            Expanded(child: heading),
            const SizedBox(width: AppSpacing.lg),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: constraints.maxWidth / 2),
              child: actionRow,
            ),
          ],
        );
      },
    );
  }
}
