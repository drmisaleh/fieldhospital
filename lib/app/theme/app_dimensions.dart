import 'package:flutter/widgets.dart';

/// Sizes that recur. Every height here is a minimum: text can grow at the
/// user's text size, so a box that holds text takes `minHeight`, not
/// `height`. See docs/design_system.md, "Text size".
abstract final class AppDimensions {
  // Icons.
  static const double iconXs = 14;
  static const double iconSm = 16;
  static const double iconMd = 18;
  static const double iconLg = 20;
  static const double iconXl = 24;

  /// The icon of an empty state.
  static const double iconHero = 48;

  /// The smallest a pressable thing should be. Material's 48 is the target
  /// for touch; dense desktop controls go to 40.
  static const double minTouchTarget = 48;
  static const double minControlHeight = 40;

  /// A button's minimum height.
  static const double buttonMinHeight = 40;

  /// A text field's or search field's minimum height.
  static const double inputMinHeight = 40;

  /// The workspace sidebar.
  static const double sidebarWidth = 265;
  static const double sidebarCollapsedWidth = 80;
  static const double drawerWidth = 285;

  /// The chart-tab strip and segmented tab bars, at 100% text.
  static const double tabStripMinHeight = 40;
  static const double tabBarMinHeight = 42;

  /// The drawing area of a signature pad. Fixed: a signature's room does
  /// not grow with the text size, and the exported image keeps its shape.
  static const double signaturePadHeight = 160;

  // Dialog widths: the values the dialogs already used most.
  static const double dialogSmall = 420;
  static const double dialogMedium = 480;
  static const double dialogLarge = 640;
  static const double dialogXLarge = 820;

  // Content widths.
  static const double formMaxWidth = 860;
  static const double readingMaxWidth = 1100;
  static const double contentMaxWidth = 1400;

  /// [logical] grown with the user's text size.
  ///
  /// For the few boxes whose size has to be fixed for layout reasons - a
  /// grid's `mainAxisExtent`, a table whose rows and pinned column must line
  /// up, a painter's row - but which hold text. Everything else should take
  /// a minimum and let the text push it.
  ///
  /// The factor is the one body text gets, so a non-linear platform scaler
  /// (Android 14 grows small text more than large) still grows the box as
  /// much as the text inside it.
  static double scaled(BuildContext context, double logical) =>
      logical * textFactor(context);

  /// [logical] - a height designed around [lines] lines of [fontSize] text,
  /// such as a 40px tab strip around a 12pt label - plus exactly the height
  /// that text gains at the user's text size. Unchanged at 100%.
  ///
  /// Prefer a `minHeight` and no height at all; this is for the bars whose
  /// height a parent needs to know (a `PreferredSize`, a pinned header).
  static double forText(
    BuildContext context,
    double logical, {
    double fontSize = _body,
    int lines = 1,
  }) {
    final grown = MediaQuery.textScalerOf(context).scale(fontSize) - fontSize;
    return logical + (grown > 0 ? grown * _lineHeight * lines : 0);
  }

  /// A line of text is about this many times its font size tall.
  static const double _lineHeight = 1.3;

  /// How much the user's text size grows body text: 1.0 at 100%.
  static double textFactor(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(_body) / _body;

  static const double _body = 14;
}
