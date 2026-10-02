import 'package:flutter/widgets.dart';

/// The app's spacing steps. Gaps and padding were already on this rhythm:
/// 8, 12 and 16 account for most of the 7,000 `SizedBox` and `EdgeInsets`
/// values in `lib/`, with 4, 6, 10, 14, 20 and 24 next. Use a step, not a new
/// number; if none fits, the layout is usually asking for a different step
/// rather than a value in between.
abstract final class AppSpacing {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 48;

  // The half steps the screens use between the main ones: a chip's inner
  // gap, an icon's distance from its label, a dense card's padding.
  static const double xsPlus = 6;
  static const double smPlus = 10;
  static const double mdPlus = 14;
  static const double lgPlus = 20;

  /// Around a page's content. [pageCompact] below `AppBreakpoints.compact`.
  static const double page = xl;
  static const double pageCompact = lg;

  /// Inside a card.
  static const double card = lg;

  /// Inside a dialog.
  static const double dialog = xl;

  /// Between a page header and what follows, and between sections.
  static const double section = xl;

  /// Between the fields of a form.
  static const double field = md;
}

/// The paddings that recur, as `EdgeInsets`.
abstract final class AppInsets {
  static const card = EdgeInsets.all(AppSpacing.card);
  static const cardDense = EdgeInsets.all(AppSpacing.md);
  static const dialog = EdgeInsets.all(AppSpacing.dialog);
  static const page = EdgeInsets.all(AppSpacing.page);
  static const pageCompact = EdgeInsets.all(AppSpacing.pageCompact);

  /// A status pill.
  static const badge = EdgeInsets.symmetric(
    horizontal: AppSpacing.sm,
    vertical: AppSpacing.xxs,
  );

  /// A text field's content when a screen sets one.
  static const field = EdgeInsets.symmetric(
    horizontal: AppSpacing.md,
    vertical: AppSpacing.smPlus,
  );

  /// A button: the padding most `styleFrom` calls already passed.
  static const button = EdgeInsets.symmetric(
    horizontal: AppSpacing.lg,
    vertical: AppSpacing.smPlus,
  );
  static const buttonDense = EdgeInsets.symmetric(
    horizontal: AppSpacing.md,
    vertical: AppSpacing.sm,
  );

  /// The page padding for [width]: 24, or 16 on a phone.
  static EdgeInsets pageFor(double width) => width < 640 ? pageCompact : page;
}
