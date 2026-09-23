import '../../../../../data/models/surface_layout.dart';

/// One row of a packed surface: the cards on it, and the columns left over.
class SurfaceRow {
  final List<SurfacePlacement> placements;

  /// Columns this row does not use. In edit mode the gap is a drop target
  /// meaning "put it here, on this row"; in read mode it is simply empty.
  final int slack;

  const SurfaceRow(this.placements, this.slack);

  @override
  String toString() => 'SurfaceRow(${placements.length} cards, slack $slack)';
}

/// The width [stored] twelfths is worth when only [columns] are available.
///
/// Spans are authored against twelve columns, so they are **scaled** onto a
/// narrower grid rather than clamped to it. Clamping was the first attempt and
/// it was wrong in a way that showed: two cards authored at six columns each
/// would both clamp to six of eight, fail to fit on one row, and then each sit
/// alone on a row at three quarters of the width, with dead space beside it.
/// Scaling turns them into four of eight, which is the same half-and-half the
/// clinician arranged.
///
/// At phone width every card is full width, whatever it was authored at. Two
/// cards sharing a 400-pixel row is not a smaller version of a desktop layout,
/// it is an unreadable one.
int effectiveColSpan(int stored, int columns) {
  final width = columns < 1 ? 1 : columns;
  if (width <= 4) return width;
  final scaled = (stored * width / kSurfaceColumns).round();
  return scaled.clamp(1, width);
}

/// Groups [placements] into rows that fit [columns] wide.
///
/// Greedy and **order-preserving**: each placement goes on the current row if it
/// fits, otherwise it starts a new one. No bin-packing and no gap-filling — a
/// later card is never pulled forward to fill a hole, because the order the
/// clinician arranged is the order they expect to read.
///
/// Spans are scaled into the available columns here rather than in the stored
/// layout — see [effectiveColSpan] — so a desktop arrangement opened on a phone
/// reflows without being rewritten, and comes back intact.
///
/// Pure, so it can run in `build` without the hazard that comes from computing
/// layout during layout — see docs/customisable-widget-surfaces-design.md §3.5.
List<SurfaceRow> packRows(List<SurfacePlacement> placements, int columns) {
  final width = columns < 1 ? 1 : columns;
  final rows = <SurfaceRow>[];

  var current = <SurfacePlacement>[];
  var used = 0;

  void closeRow() {
    if (current.isEmpty) return;
    rows.add(SurfaceRow(List.unmodifiable(current), width - used));
    current = <SurfacePlacement>[];
    used = 0;
  }

  for (final placement in placements) {
    final span = effectiveColSpan(placement.colSpan, width);
    if (used + span > width) closeRow();
    current.add(placement.copyWith(colSpan: span));
    used += span;
  }
  closeRow();

  return List.unmodifiable(rows);
}
