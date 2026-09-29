import 'package:flutter/material.dart';

class AppTheme {
  // Brand colors
  static const Color primaryLight = Color(0xFF1E293B); // Deep slate
  static const Color primaryDark = Color(0xFF0F172A);  // Darker slate
  
  static const Color accentTeal = Color(0xFF0D9488);   // Soft teal
  static const Color accentTealLight = Color(0xFF14B8A6);
  
  static const Color bgLight = Color(0xFFF8FAFC);      // Light gray background
  static const Color bgDark = Color(0xFF020617);       // Near black
  
  static const Color cardLight = Colors.white;
  static const Color cardDark = Color(0xFF1E293B);

  /// The app's accent for what can be pressed or is picked: filled buttons,
  /// a selected chip or date, a focused border, the icon beside a heading.
  /// The same in light and dark.
  ///
  /// A blue that means something - an order under way, a requisition
  /// approved, a triage level, a line on a chart - is one of a set of hues
  /// and keeps its own literal, so that changing the accent does not change
  /// what those colours say.
  static const Color action = Color(0xFF2563EB);

  /// The accent a shade lighter, where a screen was drawn with it: some
  /// forms, cards and filters, and the pharmacy's filter chips in dark mode,
  /// where it reads better on a dark card than [action] does. As with
  /// [action], the same blue meaning scheduled, admitted, male or low keeps
  /// its own literal.
  static const Color actionBright = Color(0xFF3B82F6);

  static ThemeData get lightTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      primaryColor: primaryLight,
      colorScheme: const ColorScheme.light(
        primary: primaryLight,
        secondary: accentTeal,
        tertiary: accentTealLight,
        surface: cardLight,
        error: Color(0xFFEF4444),
      ),
      scaffoldBackgroundColor: bgLight,
      extensions: const [AppSurfaces.light],
      cardTheme: CardThemeData(
        color: cardLight,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: bgLight,
        elevation: 0,
        centerTitle: false,
        iconTheme: IconThemeData(color: primaryLight),
        titleTextStyle: TextStyle(
          color: primaryLight,
          fontSize: 20,
          fontWeight: FontWeight.bold,
          fontFamily: 'system-ui',
        ),
      ),
      textTheme: const TextTheme(
        headlineLarge: TextStyle(color: primaryLight, fontWeight: FontWeight.bold, fontSize: 32),
        headlineMedium: TextStyle(color: primaryLight, fontWeight: FontWeight.bold, fontSize: 24),
        titleLarge: TextStyle(color: primaryLight, fontWeight: FontWeight.w600, fontSize: 18),
        bodyLarge: TextStyle(color: Color(0xFF334155), fontSize: 16),
        bodyMedium: TextStyle(color: Color(0xFF475569), fontSize: 14),
        labelLarge: TextStyle(color: accentTeal, fontWeight: FontWeight.bold),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFFF1F5F9),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: accentTeal, width: 2),
        ),
        labelStyle: const TextStyle(color: Color(0xFF64748B)),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primaryLight,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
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

  static ThemeData get darkTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      primaryColor: primaryDark,
      colorScheme: const ColorScheme.dark(
        primary: accentTeal,
        secondary: accentTealLight,
        surface: cardDark,
        error: Color(0xFFF87171),
      ),
      scaffoldBackgroundColor: bgDark,
      extensions: const [AppSurfaces.dark],
      cardTheme: CardThemeData(
        color: cardDark,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFF334155)),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: bgDark,
        elevation: 0,
        centerTitle: false,
        iconTheme: IconThemeData(color: Colors.white),
        titleTextStyle: TextStyle(
          color: Colors.white,
          fontSize: 20,
          fontWeight: FontWeight.bold,
          fontFamily: 'system-ui',
        ),
      ),
      textTheme: const TextTheme(
        headlineLarge: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 32),
        headlineMedium: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 24),
        titleLarge: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 18),
        bodyLarge: TextStyle(color: Color(0xFFE2E8F0), fontSize: 16),
        bodyMedium: TextStyle(color: Color(0xFF94A3B8), fontSize: 14),
        labelLarge: TextStyle(color: accentTealLight, fontWeight: FontWeight.bold),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFF0F172A),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF334155)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: accentTealLight, width: 2),
        ),
        labelStyle: const TextStyle(color: Color(0xFF94A3B8)),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: accentTeal,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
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

/// The neutral colours of the chart's screens, in light and dark: cards and
/// their borders, the insets inside them, and text that sits back. The
/// Orders & Plan screens carried these as literals, a pair per use
/// (`isDark ? Color(0xFF1E293B) : Colors.white`); these are the same values,
/// named once.
///
/// Colours that mean something - an order's category, its priority, where it
/// stands, a result's flag - are not surfaces, and stay with what they mean.
@immutable
class AppSurfaces extends ThemeExtension<AppSurfaces> {
  /// A card's background.
  final Color card;

  /// A card's border, and the track behind a progress bar.
  final Color border;

  /// A line between rows inside a card.
  final Color divider;

  /// A box set into a card, such as a plan's narrative.
  final Color inset;

  /// Text in an [inset].
  final Color insetText;

  /// Text that sits back: who and when, empty states.
  final Color mutedText;

  /// Text between the two: a count, an order's "Ordered ... by".
  final Color secondaryText;

  /// A large icon in an empty state.
  final Color faintIcon;

  const AppSurfaces({
    required this.card,
    required this.border,
    required this.divider,
    required this.inset,
    required this.insetText,
    required this.mutedText,
    required this.secondaryText,
    required this.faintIcon,
  });

  static const light = AppSurfaces(
    card: AppTheme.cardLight,
    border: Color(0xFFE2E8F0),
    divider: Color(0xFFF1F5F9),
    inset: AppTheme.bgLight,
    insetText: Color(0xFF334155),
    mutedText: Color(0xFF757575),
    secondaryText: Color(0xFF616161),
    faintIcon: Color(0xFFBDBDBD),
  );

  static const dark = AppSurfaces(
    card: AppTheme.cardDark,
    border: Color(0xFF334155),
    divider: Color(0xFF334155),
    inset: AppTheme.primaryDark,
    insetText: Color(0xFFE0E0E0),
    mutedText: Color(0xFFBDBDBD),
    secondaryText: Color(0xFFE0E0E0),
    faintIcon: Color(0xFF757575),
  );

  /// The surfaces of [context]'s theme; the light or dark set by its
  /// brightness when the theme does not carry them (a bare MaterialApp).
  static AppSurfaces of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<AppSurfaces>() ??
        (theme.brightness == Brightness.dark ? dark : light);
  }

  @override
  AppSurfaces copyWith({
    Color? card,
    Color? border,
    Color? divider,
    Color? inset,
    Color? insetText,
    Color? mutedText,
    Color? secondaryText,
    Color? faintIcon,
  }) =>
      AppSurfaces(
        card: card ?? this.card,
        border: border ?? this.border,
        divider: divider ?? this.divider,
        inset: inset ?? this.inset,
        insetText: insetText ?? this.insetText,
        mutedText: mutedText ?? this.mutedText,
        secondaryText: secondaryText ?? this.secondaryText,
        faintIcon: faintIcon ?? this.faintIcon,
      );

  @override
  AppSurfaces lerp(AppSurfaces? other, double t) {
    if (other == null) return this;
    return AppSurfaces(
      card: Color.lerp(card, other.card, t)!,
      border: Color.lerp(border, other.border, t)!,
      divider: Color.lerp(divider, other.divider, t)!,
      inset: Color.lerp(inset, other.inset, t)!,
      insetText: Color.lerp(insetText, other.insetText, t)!,
      mutedText: Color.lerp(mutedText, other.mutedText, t)!,
      secondaryText: Color.lerp(secondaryText, other.secondaryText, t)!,
      faintIcon: Color.lerp(faintIcon, other.faintIcon, t)!,
    );
  }
}
