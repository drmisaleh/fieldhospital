import 'package:flutter/material.dart';

/// The raw colours the app is drawn with: the Tailwind slate neutrals, the
/// teal accent and the status hues. These are the literals that were already
/// spread through `lib/` (334155 alone appeared 535 times), named once.
///
/// Screens should not reach for these directly. Use the role in [AppColors]
/// (`context.colors.border`, not `AppPalette.slate200`), so that a change of
/// shade happens in one place. The palette is for the theme, for meaning
/// hues that have no role (a chart line, a category), and for const contexts.
abstract final class AppPalette {
  // Slate neutrals.
  static const slate50 = Color(0xFFF8FAFC);
  static const slate100 = Color(0xFFF1F5F9);
  static const slate200 = Color(0xFFE2E8F0);
  static const slate300 = Color(0xFFCBD5E1);
  static const slate400 = Color(0xFF94A3B8);
  static const slate500 = Color(0xFF64748B);
  static const slate600 = Color(0xFF475569);
  static const slate700 = Color(0xFF334155);
  static const slate800 = Color(0xFF1E293B);
  static const slate900 = Color(0xFF0F172A);
  static const slate950 = Color(0xFF020617);

  /// The tab strip's dark background, a step below [slate950].
  static const ink = Color(0xFF090E17);

  // The accent.
  static const teal600 = Color(0xFF0D9488);
  static const teal500 = Color(0xFF14B8A6);
  static const teal700 = Color(0xFF0F766E);

  // Status hues: the foreground (500) and the stronger shade (600) used for
  // text on a light card, filled buttons and destructive actions.
  static const emerald500 = Color(0xFF10B981);
  static const emerald600 = Color(0xFF059669);
  static const emerald700 = Color(0xFF047857);
  static const amber500 = Color(0xFFF59E0B);
  static const amber600 = Color(0xFFD97706);
  static const amber700 = Color(0xFFB45309);
  static const red500 = Color(0xFFEF4444);
  static const red600 = Color(0xFFDC2626);
  static const red400 = Color(0xFFF87171);
  static const blue500 = Color(0xFF3B82F6);

  /// The old accent, kept as the hue of an order under way
  /// (`ActionStanding.ongoing`). Not an accent: use [teal600] for that.
  static const blue600 = Color(0xFF2563EB);
  static const blue700 = Color(0xFF1D4ED8);
  static const sky600 = Color(0xFF0284C7);

  // Category hues: they tell kinds apart and say nothing about state.
  static const violet500 = Color(0xFF8B5CF6);
  static const violet600 = Color(0xFF7C3AED);
  static const indigo500 = Color(0xFF6366F1);
  static const orange500 = Color(0xFFF97316);
  static const orange600 = Color(0xFFEA580C);
  static const pink500 = Color(0xFFEC4899);
  static const cyan600 = Color(0xFF0891B2);
}

/// The alphas the app tints with. A status pill is its hue at [tint] behind
/// the hue itself; a tinted box's border is the hue at [tintBorder].
abstract final class AppOpacity {
  /// Behind an icon in a tile, a selected row, a section header's icon.
  static const double tint = 0.12;

  /// Behind a status pill's text, which needs a little more weight.
  static const double tintStrong = 0.15;

  /// The border of a tinted box or pill.
  static const double tintBorder = 0.3;

  /// The border of a selected item.
  static const double selectedBorder = 0.35;
}

/// What each colour is for, in light and dark.
///
/// Read it with `context.colors` (or `AppColors.of(context)`). A widget asks
/// for `colors.border`, never `isDark ? Color(0xFF334155) : Color(0xFFE2E8F0)`:
/// the pair is the token.
///
/// Status roles ([success], [warning], [danger], [info]) are the same hue in
/// both modes today; they live here so that a dark-mode shade can be given
/// later without touching a screen. Clinical meaning hues that are not
/// statuses - a lab flag, a triage level, an allergy tier - keep their own
/// definitions next to what they mean (`LabResultFlag.color`, `MciTheme`).
@immutable
class AppColors extends ThemeExtension<AppColors> {
  /// Behind everything: the scaffold.
  final Color background;

  /// A card's, panel's or dialog's background.
  final Color card;

  /// A box set into a card: a plan's narrative, a read-only summary.
  final Color inset;

  /// A filled control on a card: a search field, an unselected chip, a
  /// segmented control's track.
  final Color fill;

  /// A card's border, and the track behind a progress bar.
  final Color border;

  /// A border that has to read as a control: an input, an unselected chip.
  final Color borderStrong;

  /// A line between rows inside a card.
  final Color divider;

  /// Headings and the value a reader came for.
  final Color textPrimary;

  /// Running text, and text in an [inset].
  final Color textBody;

  /// Text that supports the primary text: a count, "Ordered ... by".
  final Color textSecondary;

  /// Text that sits back: who and when, subtitles, labels, empty states.
  final Color textMuted;

  /// What a `Text` with no style of its own is drawn in (the theme's
  /// bodyMedium): [textSecondary] in light, [textMuted] in dark, as before.
  final Color textDefault;

  /// Text that barely needs reading: placeholders, a dash for "none".
  final Color textFaint;

  /// Text of a control that cannot be used right now.
  final Color textDisabled;

  /// A large icon in an empty state.
  final Color iconFaint;

  /// What can be pressed or is picked: filled buttons, a selected chip or
  /// tab, a focused border, the icon beside a heading.
  final Color accent;

  /// Text and icons on [accent].
  final Color onAccent;

  /// Behind a selected row or item.
  final Color selected;

  /// Laid over whatever is under the pointer (the theme's hoverColor), so
  /// it is translucent in both modes and never hides what it covers.
  final Color hover;

  final Color success;
  final Color successStrong;
  final Color warning;
  final Color warningStrong;
  final Color danger;
  final Color dangerStrong;
  final Color info;
  final Color infoStrong;

  /// The card shadow, where a card has one.
  final Color shadow;

  /// The workspace sidebar, which is dark in both modes.
  final Color navBackground;
  final Color navAccent;

  /// The chart-tab strip along the top of the workspace.
  final Color tabStrip;
  final Color tabStripBorder;

  const AppColors({
    required this.background,
    required this.card,
    required this.inset,
    required this.fill,
    required this.border,
    required this.borderStrong,
    required this.divider,
    required this.textPrimary,
    required this.textBody,
    required this.textSecondary,
    required this.textMuted,
    required this.textDefault,
    required this.textFaint,
    required this.textDisabled,
    required this.iconFaint,
    required this.accent,
    required this.onAccent,
    required this.selected,
    required this.hover,
    required this.success,
    required this.successStrong,
    required this.warning,
    required this.warningStrong,
    required this.danger,
    required this.dangerStrong,
    required this.info,
    required this.infoStrong,
    required this.shadow,
    required this.navBackground,
    required this.navAccent,
    required this.tabStrip,
    required this.tabStripBorder,
  });

  static const light = AppColors(
    background: AppPalette.slate50,
    card: Colors.white,
    inset: AppPalette.slate50,
    fill: AppPalette.slate100,
    border: AppPalette.slate200,
    borderStrong: AppPalette.slate300,
    divider: AppPalette.slate100,
    textPrimary: AppPalette.slate900,
    textBody: AppPalette.slate700,
    textSecondary: AppPalette.slate600,
    textMuted: AppPalette.slate500,
    textDefault: AppPalette.slate600,
    textFaint: AppPalette.slate400,
    textDisabled: AppPalette.slate400,
    iconFaint: AppPalette.slate300,
    accent: AppPalette.teal600,
    onAccent: Colors.white,
    selected: Color(0x1F0D9488), // teal600 at AppOpacity.tint
    // Translucent, as dark's is: every InkWell paints it over what it is
    // hovering, and an opaque slate 50 hid a selected chip's or a tinted
    // pill's colour (white text on near-white). Over a white card it reads
    // as slate 50 did.
    hover: Color(0x0A0F172A), // slate900 at 0.04
    success: AppPalette.emerald500,
    successStrong: AppPalette.emerald600,
    warning: AppPalette.amber500,
    warningStrong: AppPalette.amber600,
    danger: AppPalette.red500,
    dangerStrong: AppPalette.red600,
    info: AppPalette.blue500,
    infoStrong: AppPalette.blue700,
    shadow: Color(0x0A000000), // black at 0.04
    navBackground: AppPalette.slate800,
    navAccent: AppPalette.teal500,
    tabStrip: AppPalette.slate100,
    tabStripBorder: AppPalette.slate300,
  );

  static const dark = AppColors(
    background: AppPalette.slate950,
    card: AppPalette.slate800,
    inset: AppPalette.slate900,
    fill: AppPalette.slate900,
    border: AppPalette.slate700,
    borderStrong: AppPalette.slate700,
    divider: AppPalette.slate700,
    textPrimary: Colors.white,
    textBody: AppPalette.slate200,
    textSecondary: AppPalette.slate300,
    textMuted: AppPalette.slate400,
    textDefault: AppPalette.slate400,
    textFaint: AppPalette.slate500,
    textDisabled: AppPalette.slate600,
    iconFaint: AppPalette.slate600,
    // The lighter teal: 0D9488 is under 4:1 on a dark card.
    accent: AppPalette.teal500,
    onAccent: Colors.white,
    selected: Color(0x3314B8A6), // teal500 at 0.2
    hover: Color(0x0DFFFFFF), // white at 0.05
    success: AppPalette.emerald500,
    successStrong: AppPalette.emerald600,
    warning: AppPalette.amber500,
    warningStrong: AppPalette.amber600,
    danger: AppPalette.red500,
    dangerStrong: AppPalette.red600,
    info: AppPalette.blue500,
    infoStrong: AppPalette.blue700,
    shadow: Color(0x33000000), // black at 0.2
    navBackground: AppPalette.slate900,
    navAccent: AppPalette.teal500,
    tabStrip: AppPalette.ink,
    tabStripBorder: AppPalette.slate800,
  );

  /// The colours of [context]'s theme; the light or dark set by its
  /// brightness when the theme does not carry them (a bare MaterialApp in a
  /// test).
  static AppColors of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<AppColors>() ??
        (theme.brightness == Brightness.dark ? dark : light);
  }

  /// [hue] as the background of a pill, tile or tinted box.
  static Color tint(Color hue, {double alpha = AppOpacity.tint}) =>
      hue.withValues(alpha: alpha);

  /// [hue] as the border of a tinted box.
  static Color tintBorder(Color hue) =>
      hue.withValues(alpha: AppOpacity.tintBorder);

  // The names these roles had as `AppSurfaces`, kept so code written against
  // that class reads unchanged. New code uses the role names above.

  /// Legacy name for [textBody].
  Color get insetText => textBody;

  /// Legacy name for [textMuted].
  Color get mutedText => textMuted;

  /// Legacy name for [textSecondary].
  Color get secondaryText => textSecondary;

  /// Legacy name for [iconFaint].
  Color get faintIcon => iconFaint;

  @override
  AppColors copyWith({
    Color? background,
    Color? card,
    Color? inset,
    Color? fill,
    Color? border,
    Color? borderStrong,
    Color? divider,
    Color? textPrimary,
    Color? textBody,
    Color? textSecondary,
    Color? textMuted,
    Color? textDefault,
    Color? textFaint,
    Color? textDisabled,
    Color? iconFaint,
    Color? accent,
    Color? onAccent,
    Color? selected,
    Color? hover,
    Color? success,
    Color? successStrong,
    Color? warning,
    Color? warningStrong,
    Color? danger,
    Color? dangerStrong,
    Color? info,
    Color? infoStrong,
    Color? shadow,
    Color? navBackground,
    Color? navAccent,
    Color? tabStrip,
    Color? tabStripBorder,
  }) => AppColors(
    background: background ?? this.background,
    card: card ?? this.card,
    inset: inset ?? this.inset,
    fill: fill ?? this.fill,
    border: border ?? this.border,
    borderStrong: borderStrong ?? this.borderStrong,
    divider: divider ?? this.divider,
    textPrimary: textPrimary ?? this.textPrimary,
    textBody: textBody ?? this.textBody,
    textSecondary: textSecondary ?? this.textSecondary,
    textMuted: textMuted ?? this.textMuted,
    textDefault: textDefault ?? this.textDefault,
    textFaint: textFaint ?? this.textFaint,
    textDisabled: textDisabled ?? this.textDisabled,
    iconFaint: iconFaint ?? this.iconFaint,
    accent: accent ?? this.accent,
    onAccent: onAccent ?? this.onAccent,
    selected: selected ?? this.selected,
    hover: hover ?? this.hover,
    success: success ?? this.success,
    successStrong: successStrong ?? this.successStrong,
    warning: warning ?? this.warning,
    warningStrong: warningStrong ?? this.warningStrong,
    danger: danger ?? this.danger,
    dangerStrong: dangerStrong ?? this.dangerStrong,
    info: info ?? this.info,
    infoStrong: infoStrong ?? this.infoStrong,
    shadow: shadow ?? this.shadow,
    navBackground: navBackground ?? this.navBackground,
    navAccent: navAccent ?? this.navAccent,
    tabStrip: tabStrip ?? this.tabStrip,
    tabStripBorder: tabStripBorder ?? this.tabStripBorder,
  );

  @override
  AppColors lerp(AppColors? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColors(
      background: l(background, other.background),
      card: l(card, other.card),
      inset: l(inset, other.inset),
      fill: l(fill, other.fill),
      border: l(border, other.border),
      borderStrong: l(borderStrong, other.borderStrong),
      divider: l(divider, other.divider),
      textPrimary: l(textPrimary, other.textPrimary),
      textBody: l(textBody, other.textBody),
      textSecondary: l(textSecondary, other.textSecondary),
      textMuted: l(textMuted, other.textMuted),
      textDefault: l(textDefault, other.textDefault),
      textFaint: l(textFaint, other.textFaint),
      textDisabled: l(textDisabled, other.textDisabled),
      iconFaint: l(iconFaint, other.iconFaint),
      accent: l(accent, other.accent),
      onAccent: l(onAccent, other.onAccent),
      selected: l(selected, other.selected),
      hover: l(hover, other.hover),
      success: l(success, other.success),
      successStrong: l(successStrong, other.successStrong),
      warning: l(warning, other.warning),
      warningStrong: l(warningStrong, other.warningStrong),
      danger: l(danger, other.danger),
      dangerStrong: l(dangerStrong, other.dangerStrong),
      info: l(info, other.info),
      infoStrong: l(infoStrong, other.infoStrong),
      shadow: l(shadow, other.shadow),
      navBackground: l(navBackground, other.navBackground),
      navAccent: l(navAccent, other.navAccent),
      tabStrip: l(tabStrip, other.tabStrip),
      tabStripBorder: l(tabStripBorder, other.tabStripBorder),
    );
  }
}

/// The neutral surfaces under their first name. [AppColors] grew out of this
/// class and keeps its field names (`card`, `border`, `divider`, `inset`,
/// `insetText`, `mutedText`, `secondaryText`, `faintIcon`).
typedef AppSurfaces = AppColors;
