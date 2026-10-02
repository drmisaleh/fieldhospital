import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';

/// Which button to use, and the styles the theme cannot infer.
///
/// - The page's or dialog's main action: `FilledButton` (teal, from the
///   theme). One per view.
/// - A second action beside it: `OutlinedButton`.
/// - Cancel, and actions inside a card's row: `TextButton`.
/// - Deleting, discontinuing, rejecting: `FilledButton` with
///   [AppButtonStyles.destructive].
///
/// No button has a fixed height or width: the theme gives a 40px minimum and
/// the label decides the rest, so a label at 200% text still fits.
abstract final class AppButtonStyles {
  /// A destructive action: the strong danger red, white label.
  static ButtonStyle destructive(BuildContext context) =>
      FilledButton.styleFrom(
        backgroundColor: context.colors.dangerStrong,
        foregroundColor: Colors.white,
      );

  /// A filled button in another hue, where the hue means something (a
  /// triage level's action, a category's).
  static ButtonStyle filledIn(Color hue, {Color foreground = Colors.white}) =>
      FilledButton.styleFrom(backgroundColor: hue, foregroundColor: foreground);

  /// A button in a dense row (a card's footer, a toolbar): less padding,
  /// compact density. Still at least 40px high on touch.
  static ButtonStyle dense() => const ButtonStyle(
    padding: WidgetStatePropertyAll(AppInsets.buttonDense),
    visualDensity: VisualDensity.compact,
  );
}
