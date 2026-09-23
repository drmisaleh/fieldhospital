/// Width thresholds shared by layouts that reflow.
///
/// Introduced with the customisable widget surfaces
/// (docs/customisable-widget-surfaces-design.md §3.6), which needs one agreed
/// answer to "how many columns fit" rather than another magic number.
///
/// 700 and 1000 were picked because both already appear among the breakpoints
/// scattered through `lib/`, so this adds no new value to the set. The rest of
/// those numbers have not been migrated here yet; that is a separate job, and
/// this file is deliberately not presented as if it already governs them.
abstract class AppBreakpoints {
  /// Below this, one card per row is all that fits comfortably.
  ///
  /// 850 rather than a rounder number because it is where the encounter
  /// Overview already stacked its side-by-side pair
  /// (`encounter_overview_tab.dart`, before it became a surface). Keeping the
  /// same threshold is what lets that tab move onto this grid without a single
  /// window width rendering differently than it did.
  static const double phone = 850.0;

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
}
