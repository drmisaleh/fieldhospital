import 'package:flutter/material.dart';

/// Chips' colours.
abstract final class AppChip {
  /// What a chip is filled with, picked or not: give it to a chip's `color`
  /// in place of `selectedColor` and `backgroundColor`.
  ///
  /// With those two, a Material 3 chip fades from the scheme's own selected
  /// colour to the chip's, so every pick flashed another colour first; a
  /// `color` is drawn at once. A chip given a `color` drops its own hover, so
  /// the theme's hover is laid over the fill here. A disabled chip, or a
  /// null fill, keeps the chip's default.
  static WidgetStateProperty<Color?> fill(
    BuildContext context, {
    Color? selected,
    Color? unselected,
  }) {
    final hover = Theme.of(context).hoverColor;
    return WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.disabled)) return null;
      final fill = states.contains(WidgetState.selected) ? selected : unselected;
      if (!states.contains(WidgetState.hovered)) return fill;
      return fill == null ? hover : Color.alphaBlend(hover, fill);
    });
  }
}
