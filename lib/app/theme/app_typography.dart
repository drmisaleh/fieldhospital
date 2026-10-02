import 'package:flutter/material.dart';

import 'app_colors.dart';

/// The app's text styles, by what the text is rather than how big it is.
///
/// The sizes are the ones the screens already used most: 12 (over a thousand
/// times), 11, 13, 10, 14, 16, 18 and 24 for page titles. Bold is the app's
/// emphasis weight; w600 is for labels and selected states.
///
/// These are shapes without a colour, for `const` contexts and for passing
/// to `copyWith`. In a build method prefer `context.text.sectionTitle`, which
/// is the same shape in the role's colour for the current brightness.
///
/// Font sizes are logical: the user's text-size setting scales every one of
/// them through `MediaQuery.textScalerOf`. Never multiply a size by hand.
abstract final class AppTypography {
  /// The largest heading, used on sign-in and splash screens.
  static const display = TextStyle(fontSize: 32, fontWeight: FontWeight.bold);

  /// A portal's or page's title: "Laboratory", "Pharmacy".
  static const pageTitle = TextStyle(fontSize: 24, fontWeight: FontWeight.bold);

  /// A page title below `AppBreakpoints.compact`.
  static const pageTitleCompact = TextStyle(
    fontSize: 20,
    fontWeight: FontWeight.bold,
  );

  /// The line under a page title.
  static const pageSubtitle = TextStyle(fontSize: 13);

  /// A dialog's title.
  static const dialogTitle = TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.bold,
  );

  /// A section of a page or card: "Vital signs", "Active orders".
  static const sectionTitle = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.bold,
  );

  /// The title of a card or list row: a patient's name, a test.
  static const cardTitle = TextStyle(fontSize: 14, fontWeight: FontWeight.bold);

  static const bodyLarge = TextStyle(fontSize: 16);

  /// Running text.
  static const body = TextStyle(fontSize: 14);

  /// Dense running text: a row's second line, a note preview.
  static const bodySmall = TextStyle(fontSize: 12);

  /// The name of a field or value: "Ordered by", a filter's label.
  static const label = TextStyle(fontSize: 12, fontWeight: FontWeight.w600);

  /// Who and when, counts, hints.
  static const caption = TextStyle(fontSize: 11);

  /// An uppercase group label: a sidebar section, "PENDING".
  static const overline = TextStyle(
    fontSize: 10,
    fontWeight: FontWeight.bold,
    letterSpacing: 0.5,
  );

  /// The text of a status pill or badge.
  static const badge = TextStyle(fontSize: 11, fontWeight: FontWeight.bold);

  /// The text of a button.
  static const button = TextStyle(fontSize: 14, fontWeight: FontWeight.w600);

  /// A table's column header.
  static const tableHeader = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.bold,
    letterSpacing: 0.5,
  );

  /// A table's cell.
  static const tableCell = TextStyle(fontSize: 13);

  /// A clinical value read at a glance: a result, a dose, a vital sign.
  static const clinicalValue = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.bold,
  );

  /// A headline figure on a stat card: a count, a total.
  static const statValue = TextStyle(fontSize: 24, fontWeight: FontWeight.bold);

  /// What qualifies a clinical value: units, the range, who recorded it.
  static const clinicalMeta = TextStyle(fontSize: 11);

  /// Under a field: a hint, or why the input is wrong.
  static const helper = TextStyle(fontSize: 12);
}

/// [AppTypography] in the colours of a brightness: `context.text.body`.
@immutable
class AppTextTheme {
  final AppColors colors;
  const AppTextTheme(this.colors);

  TextStyle get display =>
      AppTypography.display.copyWith(color: colors.textPrimary);
  TextStyle get pageTitle =>
      AppTypography.pageTitle.copyWith(color: colors.textPrimary);
  TextStyle get pageTitleCompact =>
      AppTypography.pageTitleCompact.copyWith(color: colors.textPrimary);
  TextStyle get pageSubtitle =>
      AppTypography.pageSubtitle.copyWith(color: colors.textMuted);
  TextStyle get dialogTitle =>
      AppTypography.dialogTitle.copyWith(color: colors.textPrimary);
  TextStyle get sectionTitle =>
      AppTypography.sectionTitle.copyWith(color: colors.textPrimary);
  TextStyle get cardTitle =>
      AppTypography.cardTitle.copyWith(color: colors.textPrimary);
  TextStyle get bodyLarge =>
      AppTypography.bodyLarge.copyWith(color: colors.textBody);
  TextStyle get body => AppTypography.body.copyWith(color: colors.textBody);
  TextStyle get bodySmall =>
      AppTypography.bodySmall.copyWith(color: colors.textSecondary);
  TextStyle get label => AppTypography.label.copyWith(color: colors.textMuted);
  TextStyle get caption =>
      AppTypography.caption.copyWith(color: colors.textMuted);
  TextStyle get overline =>
      AppTypography.overline.copyWith(color: colors.textMuted);
  TextStyle get button => AppTypography.button;
  TextStyle get tableHeader =>
      AppTypography.tableHeader.copyWith(color: colors.textMuted);
  TextStyle get tableCell =>
      AppTypography.tableCell.copyWith(color: colors.textBody);
  TextStyle get clinicalValue =>
      AppTypography.clinicalValue.copyWith(color: colors.textPrimary);
  TextStyle get statValue =>
      AppTypography.statValue.copyWith(color: colors.textPrimary);
  TextStyle get clinicalMeta =>
      AppTypography.clinicalMeta.copyWith(color: colors.textMuted);
  TextStyle get helper =>
      AppTypography.helper.copyWith(color: colors.textMuted);
  TextStyle get error =>
      AppTypography.helper.copyWith(color: colors.dangerStrong);

  /// The Material slots, so that widgets which read the theme directly
  /// (`ListTile`, `AlertDialog`, `DataTable`, a bare `Text`) match the
  /// semantic styles. The sizes the old theme set (32, 24, 18, 16, 14) are
  /// unchanged; the slots it left to Material keep Material's sizes.
  TextTheme get material => TextTheme(
    headlineLarge: display,
    headlineMedium: pageTitle,
    headlineSmall: pageTitleCompact,
    titleLarge: AppTypography.dialogTitle.copyWith(
      fontWeight: FontWeight.w600,
      color: colors.textPrimary,
    ),
    titleMedium: TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w500,
      color: colors.textPrimary,
    ),
    titleSmall: TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w500,
      color: colors.textPrimary,
    ),
    bodyLarge: bodyLarge,
    // What a bare Text gets.
    bodyMedium: AppTypography.body.copyWith(color: colors.textDefault),
    bodySmall: AppTypography.bodySmall.copyWith(color: colors.textMuted),
    labelLarge: AppTypography.body.copyWith(
      fontWeight: FontWeight.bold,
      color: colors.accent,
    ),
    labelMedium: TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w500,
      color: colors.textSecondary,
    ),
    labelSmall: TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w500,
      color: colors.textMuted,
    ),
  );
}
