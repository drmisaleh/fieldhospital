import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';

/// Every InkWell paints the theme's hoverColor over what it hovers. In light
/// mode it was an opaque slate 50, so a selected chip, a tinted pill or a
/// coloured row went near-white under the pointer - white text on white.
void main() {
  for (final (name, theme) in [
    ('light', AppTheme.lightTheme),
    ('dark', AppTheme.darkTheme),
  ]) {
    test('the $name hover is translucent: a coloured fill shows through it', () {
      final hover = theme.hoverColor;
      expect(hover.a, greaterThan(0), reason: 'a hover still shows');
      expect(hover.a, lessThanOrEqualTo(0.1));

      // An amber selected chip stays amber under the pointer.
      const amber = Color(0xFFD97706);
      final shown = Color.alphaBlend(hover, amber);
      expect((shown.r - amber.r).abs(), lessThan(0.05));
      expect((shown.g - amber.g).abs(), lessThan(0.05));
      expect((shown.b - amber.b).abs(), lessThan(0.05));
    });
  }
}
