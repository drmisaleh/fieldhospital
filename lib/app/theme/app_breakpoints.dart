/// Width thresholds shared by layouts that reflow.
///
/// [phone] and [tablet] were introduced with the customisable widget surfaces
/// (docs/customisable-widget-surfaces-design.md §3.6) for "how many columns
/// fit". The rest are the thresholds the screens already used most, named:
/// 640 (14 layouts), 768 (the shell), 900 and 960. New layouts pick one of
/// these rather than a number of their own.
///
/// Measure the width you were given (`LayoutBuilder`), not the screen: a
/// portal sits inside the shell, beside a 265px sidebar.
abstract final class AppBreakpoints {
  /// Below this a page header stacks its actions under the title, toolbars
  /// wrap, and page padding drops from 24 to 16.
  static const double compact = 640.0;

  /// Below this (screen width) the workspace sidebar becomes a drawer.
  static const double navigation = 768.0;

  /// Below this, one card per row is all that fits comfortably.
  ///
  /// 850 rather than a rounder number because it is where the encounter
  /// Overview already stacked its side-by-side pair
  /// (`encounter_overview_tab.dart`, before it became a surface). Keeping the
  /// same threshold is what lets that tab move onto this grid without a single
  /// window width rendering differently than it did.
  static const double phone = 850.0;

  /// Below this a form keeps one column; at or above it, two.
  static const double twoColumn = 900.0;

  /// Below this an encounter's two panes stack; at or above it they sit
  /// side by side (7 : 5).
  static const double split = 960.0;

  /// Below this, a two-up layout works but a three-up one does not.
  ///
  /// 1000 rather than a larger figure because a surface measures the width it
  /// was actually given — inside a page's max-width cap, inside the shell with
  /// its sidebar — not the width of the screen.
  static const double tablet = 1000.0;

  /// Columns available to a 12-column surface at [width].
  ///
  /// The counts divide into 12 so that a span authored on a desktop scales onto
  /// a column boundary on a narrower screen rather than landing between two.
  static int columnsFor(double width) {
    if (width < phone) return 4;
    if (width < tablet) return 8;
    return 12;
  }

  static bool isCompact(double width) => width < compact;
}
