import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_radii.dart';
import 'app_typography.dart';

export 'app_breakpoints.dart';
export 'app_colors.dart';
export 'app_dimensions.dart';
export 'app_radii.dart';
export 'app_shadows.dart';
export 'app_spacing.dart';
export 'app_text_scale.dart';
export 'app_typography.dart';

/// The app's two themes, built from the design tokens (`AppColors`,
/// `AppTypography`, `AppRadius`, ...). See docs/design_system.md.
///
/// Material widgets left to themselves - a bare `Divider`, an `AlertDialog`,
/// a `TabBar`, an `OutlinedButton` - come out in the app's language from
/// here, so a screen only styles what is particular to it.
class AppTheme {
  // The first names of the brand colours. Kept for the code that uses them;
  // new code reads `context.colors` or `AppPalette`.
  static const Color primaryLight = AppPalette.slate800;
  static const Color primaryDark = AppPalette.slate900;
  static const Color accentTeal = AppPalette.teal600;
  static const Color accentTealLight = AppPalette.teal500;
  static const Color bgLight = AppPalette.slate50;
  static const Color bgDark = AppPalette.slate950;
  static const Color cardLight = Colors.white;
  static const Color cardDark = AppPalette.slate800;

  /// The accent as a constant, for code that has no `BuildContext` or needs
  /// a `const`: teal, the colour `colors.accent` is in light mode.
  ///
  /// This was blue (2563EB) while the app had two accents; the teal that most
  /// screens, the sidebar and the focused borders already used is now the
  /// one. A blue that means something - an order under way, a triage level,
  /// a line on a chart - keeps its own literal (test/action_colour_test.dart),
  /// so it did not move. Prefer `context.colors.accent`, which is the lighter
  /// teal in dark mode.
  static const Color action = AppPalette.teal600;

  /// The accent a shade lighter, where a screen was drawn with it (filter
  /// chips on a dark card): `colors.accent` in dark mode.
  static const Color actionBright = AppPalette.teal500;

  static ThemeData get lightTheme => _build(AppColors.light, Brightness.light);
  static ThemeData get darkTheme => _build(AppColors.dark, Brightness.dark);

  static ThemeData _build(AppColors c, Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final text = AppTextTheme(c);
    final scheme =
        (isDark ? const ColorScheme.dark() : const ColorScheme.light())
            .copyWith(
              primary: c.accent,
              onPrimary: c.onAccent,
              secondary: c.accent,
              onSecondary: c.onAccent,
              // A selected chip, segment or tonal button. Left out, copyWith
              // kept the base scheme's bright teal (03DAC6): every chip
              // faded in from it when picked.
              secondaryContainer: c.selected,
              onSecondaryContainer: c.textPrimary,
              tertiary: AppPalette.teal500,
              surface: c.card,
              onSurface: c.textPrimary,
              onSurfaceVariant: c.textSecondary,
              outline: c.borderStrong,
              outlineVariant: c.border,
              error: isDark ? AppPalette.red400 : AppPalette.red500,
              onError: Colors.white,
              surfaceTint: Colors.transparent,
              shadow: Colors.black,
            );
    const buttonShape = RoundedRectangleBorder(
      borderRadius: AppRadius.buttonAll,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      primaryColor: isDark ? AppPalette.slate900 : AppPalette.slate800,
      colorScheme: scheme,
      scaffoldBackgroundColor: c.background,
      canvasColor: c.card,
      dividerColor: c.border,
      hoverColor: c.hover,
      extensions: [c],
      textTheme: text.material,
      appBarTheme: AppBarTheme(
        backgroundColor: c.background,
        foregroundColor: c.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        iconTheme: IconThemeData(
          color: isDark ? Colors.white : AppPalette.slate800,
        ),
        titleTextStyle: TextStyle(
          color: isDark ? Colors.white : AppPalette.slate800,
          fontSize: 20,
          fontWeight: FontWeight.bold,
          fontFamily: 'system-ui',
        ),
      ),
      cardTheme: CardThemeData(
        color: c.card,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.cardAll,
          side: BorderSide(color: c.border),
        ),
      ),
      dividerTheme: DividerThemeData(color: c.border, space: 1, thickness: 1),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.fill,
        border: const OutlineInputBorder(
          borderRadius: AppRadius.inputAll,
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AppRadius.inputAll,
          borderSide: BorderSide(color: c.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppRadius.inputAll,
          borderSide: BorderSide(color: c.accent, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: AppRadius.inputAll,
          borderSide: BorderSide(color: scheme.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: AppRadius.inputAll,
          borderSide: BorderSide(color: scheme.error, width: 2),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: AppRadius.inputAll,
          borderSide: BorderSide(color: c.border.withValues(alpha: 0.5)),
        ),
        labelStyle: TextStyle(color: c.textMuted),
        hintStyle: TextStyle(color: c.textFaint),
        helperStyle: AppTypography.helper.copyWith(color: c.textMuted),
        errorStyle: AppTypography.helper.copyWith(color: scheme.error),
        // Multi-line helper and error text wraps instead of being cut, which
        // matters at large text sizes.
        helperMaxLines: 3,
        errorMaxLines: 3,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: c.accent,
          foregroundColor: c.onAccent,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          shape: const RoundedRectangleBorder(borderRadius: AppRadius.inputAll),
          textStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(shape: buttonShape),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: buttonShape,
          side: BorderSide(color: c.borderStrong),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(shape: buttonShape),
      ),
      chipTheme: ChipThemeData(
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.buttonAll),
        side: BorderSide(color: c.borderStrong),
        selectedColor: c.selected,
        checkmarkColor: c.accent,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.card,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.dialogAll),
        titleTextStyle: text.dialogTitle,
        contentTextStyle: AppTypography.body.copyWith(color: c.textDefault),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.card,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.dialog),
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: c.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.buttonAll,
          side: BorderSide(color: c.border),
        ),
        textStyle: AppTypography.body.copyWith(color: c.textBody),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(c.card),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: AppRadius.buttonAll,
              side: BorderSide(color: c.border),
            ),
          ),
        ),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: c.accent,
        unselectedLabelColor: c.textMuted,
        indicatorColor: c.accent,
        dividerColor: c.border,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: isDark ? AppPalette.slate700 : AppPalette.slate800,
          borderRadius: AppRadius.badgeAll,
        ),
        textStyle: AppTypography.bodySmall.copyWith(color: Colors.white),
      ),
      dataTableTheme: DataTableThemeData(
        // Rows grow with their text instead of clipping at 48.
        dataRowMinHeight: 48,
        dataRowMaxHeight: double.infinity,
        headingTextStyle: AppTypography.label.copyWith(color: c.textSecondary),
        dataTextStyle: AppTypography.tableCell.copyWith(color: c.textBody),
        dividerThickness: 1,
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: c.accent,
        selectionColor: c.accent.withValues(alpha: 0.25),
        selectionHandleColor: c.accent,
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: c.accent,
        foregroundColor: c.onAccent,
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: NoTransitionsBuilder(),
          TargetPlatform.iOS: NoTransitionsBuilder(),
          TargetPlatform.macOS: NoTransitionsBuilder(),
          TargetPlatform.windows: NoTransitionsBuilder(),
          TargetPlatform.linux: NoTransitionsBuilder(),
          TargetPlatform.fuchsia: NoTransitionsBuilder(),
        },
      ),
    );
  }
}

class NoTransitionsBuilder extends PageTransitionsBuilder {
  const NoTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return child;
  }
}

/// `context.colors.border`, `context.text.sectionTitle`.
extension AppThemeContext on BuildContext {
  AppColors get colors => AppColors.of(this);
  AppTextTheme get text => AppTextTheme(AppColors.of(this));
}
