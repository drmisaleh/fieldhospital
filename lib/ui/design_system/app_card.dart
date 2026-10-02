import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';

/// The app's card: a bordered panel on the page, radius 16, padding 16.
///
/// This is the `Container(decoration: BoxDecoration(color: isDark ? 1E293B :
/// white, borderRadius: 16, border: isDark ? 334155 : E2E8F0))` that some 200
/// places drew by hand. Domain cards (a patient, an order, a request) are an
/// [AppCard] with their own content; they do not redraw the shell.
///
/// The card never fixes its height: content, including text at the user's
/// text size, decides it.
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  /// Adds the card shadow, for a card that floats over others (a dashboard
  /// tile). Most cards are flat.
  final bool elevated;

  /// A different background or border, for a card that carries a state
  /// (a tinted critical-result card). Defaults to the card colours.
  final Color? color;
  final Color? borderColor;
  final double radius;

  /// Makes the whole card pressable, with the ink clipped to its corners.
  final VoidCallback? onTap;

  const AppCard({
    super.key,
    required this.child,
    this.padding = AppInsets.card,
    this.elevated = false,
    this.color,
    this.borderColor,
    this.radius = AppRadius.card,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final shape = BorderRadius.circular(radius);
    final body = Padding(padding: padding, child: child);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color ?? colors.card,
        borderRadius: shape,
        border: Border.all(color: borderColor ?? colors.border),
        boxShadow: elevated ? AppShadows.card(colors) : null,
      ),
      child: onTap == null
          ? body
          : Material(
              type: MaterialType.transparency,
              child: InkWell(onTap: onTap, borderRadius: shape, child: body),
            ),
    );
  }
}

/// A box set into a card: a narrative, a read-only summary, a group of
/// fields. Radius 12, the inset colour, the card border.
class AppInset extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool bordered;

  const AppInset({
    super.key,
    required this.child,
    this.padding = AppInsets.cardDense,
    this.bordered = true,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.inset,
        borderRadius: AppRadius.insetAll,
        border: bordered ? Border.all(color: colors.border) : null,
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}
