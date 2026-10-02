import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import 'app_icon_tile.dart';

/// The app's form dialog: radius 16, padding 24, a header with an icon tile,
/// a title (18 bold) and a line under it, a close button, a body that
/// scrolls (with the header), and the actions at the bottom right.
///
/// This is the shell `edit_triage_dialog.dart` and some 35 other dialogs drew
/// by hand. For a plain yes/no question an `AlertDialog` is still right; the
/// theme gives it the same corners and title.
///
/// Nothing in it has a fixed height. The body scrolls inside the screen's
/// height, and the actions wrap onto a second line when large text no
/// longer fits them on one.
class AppDialog extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData? icon;

  /// The dialog's hue, for its icon tile. Defaults to the accent.
  final Color? color;
  final Widget child;
  final List<Widget> actions;

  /// The widest the dialog grows. One of `AppDimensions.dialog*`.
  final double maxWidth;

  /// Shows the close button. It pops the route with no result.
  final bool showClose;

  const AppDialog({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.icon,
    this.color,
    this.actions = const [],
    this.maxWidth = AppDimensions.dialogMedium,
    this.showClose = true,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Dialog(
      insetPadding: const EdgeInsets.all(AppSpacing.lg),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Padding(
          padding: AppInsets.dialog,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The header scrolls with the body: at a large text size on a
              // phone, a wrapped title alone can take half the screen, and
              // only the actions need to stay in reach.
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (icon != null) ...[
                            AppIconTile(
                              icon: icon!,
                              color: color,
                              size: AppIconTileSize.large,
                            ),
                            const SizedBox(width: AppSpacing.md),
                          ],
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(title, style: context.text.dialogTitle),
                                if (subtitle != null) ...[
                                  const SizedBox(height: AppSpacing.xxs),
                                  Text(
                                    subtitle!,
                                    style: context.text.bodySmall.copyWith(
                                      color: colors.textMuted,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (showClose)
                            IconButton(
                              tooltip: 'Close',
                              icon: const Icon(
                                Icons.close,
                                size: AppDimensions.iconLg,
                              ),
                              onPressed: () => Navigator.of(context).maybePop(),
                            ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.lgPlus),
                      child,
                    ],
                  ),
                ),
              ),
              if (actions.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.lgPlus),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: actions,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Shows an [AppDialog] and returns what it was popped with.
Future<T?> showAppDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) => showDialog<T>(
  context: context,
  barrierDismissible: barrierDismissible,
  builder: builder,
);
