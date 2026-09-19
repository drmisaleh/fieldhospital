import 'package:flutter/material.dart';

/// Ergonomic constants and high-contrast color tokens designed specifically
/// for outdoor daylight glare and gloved-hand interaction in disaster tents.
class MciTheme {
  MciTheme._();

  /// Minimum touch target dimension according to austere ergonomics specifications (64x64 dp).
  static const double minTouchTarget = 64.0;

  /// Generous spacing to prevent accidental taps while wearing surgical/thick gloves.
  static const double touchSpacing = 12.0;

  // Ultra-High-Contrast Emergency Triage Palette
  static const Color triageRed = Color(0xFFD32F2F);
  static const Color onTriageRed = Colors.white;

  static const Color triageYellow = Color(0xFFFFB300);
  static const Color onTriageYellow = Colors.black;

  static const Color triageGreen = Color(0xFF2E7D32);
  static const Color onTriageGreen = Colors.white;

  static const Color triageBlack = Color(0xFF1E1E1E);
  static const Color onTriageBlack = Colors.white;

  static const Color triageBlue = Color(0xFF1565C0);
  static const Color onTriageBlue = Colors.white;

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
