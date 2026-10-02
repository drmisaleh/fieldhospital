import 'package:flutter/widgets.dart';

/// Corner radii. 8, 10, 12, 6 and 16 are the values the screens used, in
/// that order of frequency; each has a job below.
abstract final class AppRadius {
  static const double xs = 4;
  static const double sm = 6;
  static const double md = 8;
  static const double lg = 10;
  static const double xl = 12;
  static const double xxl = 16;
  static const double pill = 999;

  /// A status pill or badge.
  static const double badge = sm;

  /// A button, a chip, a small icon tile, a segmented control's thumb.
  static const double button = md;

  /// A text field (the theme's input borders).
  static const double input = xl;

  /// A box set into a card, a page header's icon tile.
  static const double inset = xl;

  /// A card or panel.
  static const double card = xxl;

  /// A dialog.
  static const double dialog = xxl;

  static const badgeAll = BorderRadius.all(Radius.circular(badge));
  static const buttonAll = BorderRadius.all(Radius.circular(button));
  static const inputAll = BorderRadius.all(Radius.circular(input));
  static const insetAll = BorderRadius.all(Radius.circular(inset));
  static const cardAll = BorderRadius.all(Radius.circular(card));
  static const dialogAll = BorderRadius.all(Radius.circular(dialog));
}
