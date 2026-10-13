import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../data/models/clinical_service.dart';

/// Ergonomic constants and high-contrast color tokens designed specifically
/// for outdoor daylight glare and gloved-hand interaction in disaster tents.
class MciTheme {
  MciTheme._();

  /// Minimum touch target dimension according to austere ergonomics specifications (64x64 dp).
  static const double minTouchTarget = 64.0;

  /// Generous spacing to prevent accidental taps while wearing surgical/thick gloves.
  static const double touchSpacing = 12.0;

  // The triage hues are the ER's (`ErTriageLevel.color`): a casualty tagged
  // RED in the incident is the same red on the ER board and in the chart.
  // MCI used to draw its own Material set, so one level showed in two reds.
  // The "on" colours are chosen for contrast against these shades.
  static const Color triageRed = AppPalette.red500;
  static const Color onTriageRed = Colors.white;

  static const Color triageYellow = AppPalette.amber500;
  static const Color onTriageYellow = Colors.black;

  static const Color triageGreen = AppPalette.emerald500;
  static const Color onTriageGreen = Colors.black;

  static const Color triageBlack = AppPalette.slate700;
  static const Color onTriageBlack = Colors.white;

  static const Color triageBlue = AppPalette.blue600;
  static const Color onTriageBlue = Colors.white;

  /// Not yet triaged.
  static const Color untriaged = AppPalette.slate500;

  /// The fill for a casualty at [level].
  static Color colorFor(ErTriageLevel? level) => switch (level) {
        ErTriageLevel.immediate => triageRed,
        ErTriageLevel.urgent => triageYellow,
        ErTriageLevel.nonUrgent => triageGreen,
        ErTriageLevel.expectant => triageBlue,
        ErTriageLevel.deceased => triageBlack,
        null => untriaged,
      };

  /// Text and icons drawn on [colorFor] the same level.
  static Color onColorFor(ErTriageLevel? level) => switch (level) {
        ErTriageLevel.immediate => onTriageRed,
        ErTriageLevel.urgent => onTriageYellow,
        ErTriageLevel.nonUrgent => onTriageGreen,
        ErTriageLevel.expectant => onTriageBlue,
        ErTriageLevel.deceased => onTriageBlack,
        null => Colors.white,
      };

  // Background and Surface for high visibility
  static const Color darkSurface = Color(0xFF121212);
  static const Color darkCard = Color(0xFF1E1E1E);
  static const Color highContrastBorder = Color(0xFF424242);

  /// Standard ButtonStyle enforcing minimum 64dp touch target height
  static ButtonStyle largeButtonStyle({
    required Color backgroundColor,
    required Color foregroundColor,
    double minHeight = minTouchTarget,
    BorderSide? side,
  }) {
    return ElevatedButton.styleFrom(
      backgroundColor: backgroundColor,
      foregroundColor: foregroundColor,
      minimumSize: Size(minTouchTarget, minHeight),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      elevation: 3,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: side ?? BorderSide.none,
      ),
      textStyle: const TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.5,
      ),
    );
  }
}
