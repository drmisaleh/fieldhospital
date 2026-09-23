// Packing decides which cards share a row. It is pure and separate from the
// grid widget for one reason: the grid calls it during build, and a layout
// algorithm that runs inside a layout pass is what crashed the tab strip's
// first attempt at reordering (tab_strip.dart:216).
//
// The invariant these tests exist to hold is order preservation. A packer that
// pulled a later card forward to fill a gap would look tidier and would move
// the clinician's arrangement out from under them.

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/surface_layout.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widget_surface/models/surface_grid_packing.dart';

SurfacePlacement _p(String id, int colSpan) =>
    SurfacePlacement(widgetId: id, colSpan: colSpan, rowSpan: 1);

List<List<String>> _ids(List<SurfaceRow> rows) =>
    rows.map((r) => r.placements.map((p) => p.widgetId).toList()).toList();

void main() {
  test('full-width cards each get their own row', () {
    final rows = packRows([_p('a', 12), _p('b', 12), _p('c', 12)], 12);

    expect(_ids(rows), [['a'], ['b'], ['c']]);
    expect(rows.every((r) => r.slack == 0), isTrue);
  });

  test('two halves share one row', () {
    final rows = packRows([_p('a', 6), _p('b', 6)], 12);

    expect(_ids(rows), [['a', 'b']]);
    expect(rows.single.slack, 0);
  });

  test('a card that does not fit starts a new row, keeping order', () {
    final rows = packRows([_p('a', 8), _p('b', 6)], 12);

    expect(_ids(rows), [['a'], ['b']],
        reason: 'b must not be pulled onto a row it does not fit');
  });

  test('a later narrow card is never pulled forward to fill a gap', () {
    // 'c' would fit beside 'a', which is exactly why this must not happen: the
    // clinician put 'b' second.
    final rows = packRows([_p('a', 8), _p('b', 8), _p('c', 4)], 12);

    expect(_ids(rows), [['a'], ['b', 'c']]);
  });

  test('row slack is the unused columns', () {
    final rows = packRows([_p('a', 8), _p('b', 3)], 12);

    expect(_ids(rows), [['a', 'b']]);
    expect(rows.single.slack, 1);
  });

  test('a full-width span stays full width on a narrower grid', () {
    final rows = packRows([_p('a', 12), _p('b', 12)], 8);

    expect(_ids(rows), [['a'], ['b']]);
    expect(rows.first.placements.single.colSpan, 8,
        reason: 'a card that filled the row must still fill it');
  });

  test('a half-and-half pair stays half-and-half on a narrower grid', () {
    // The reason spans are scaled rather than clamped. Clamped, these two would
    // both stay at 6 of 8, fail to share a row, and each end up alone at three
    // quarters of the width with dead space beside it.
    final rows = packRows([_p('a', 6), _p('b', 6)], 8);

    expect(_ids(rows), [['a', 'b']]);
    expect(rows.single.placements.map((p) => p.colSpan), [4, 4]);
    expect(rows.single.slack, 0, reason: 'no dead space beside a stacked card');
  });

  test('a desktop pair stacks full width at phone size', () {
    // Two cards sharing a 400-pixel row is not a smaller version of the desktop
    // layout, so at four columns everything is full width whatever was authored.
    final rows = packRows([_p('a', 6), _p('b', 6)], 4);

    expect(_ids(rows), [['a'], ['b']]);
    expect(rows.every((r) => r.placements.single.colSpan == 4), isTrue);
    expect(rows.every((r) => r.slack == 0), isTrue);
  });

  test('a narrow card is not scaled out of existence', () {
    final rows = packRows([_p('sliver', 1), _p('rest', 11)], 8);

    expect(rows.single.placements.first.colSpan, 1,
        reason: 'rounding to zero would make the card disappear');
  });

  test('spans outside the grid are brought back into it', () {
    final rows = packRows([_p('zero', 0), _p('huge', 99)], 12);

    expect(rows.first.placements.single.colSpan, 1);
    expect(rows.last.placements.single.colSpan, 12);
  });

  test('a nonsensical column count does not divide by zero', () {
    final rows = packRows([_p('a', 6)], 0);

    expect(_ids(rows), [['a']]);
    expect(rows.single.placements.single.colSpan, 1);
  });

  test('scaling a span is reversible in the sense that matters', () {
    // Nothing is written back, so the stored span is untouched and a card that
    // was half the desktop row is half of it again next time.
    const stored = SurfacePlacement(widgetId: 'a', colSpan: 6, rowSpan: 1);

    expect(effectiveColSpan(stored.colSpan, 8), 4);
    expect(effectiveColSpan(stored.colSpan, 12), 6);
    expect(stored.colSpan, 6);
  });

  test('nothing placed packs to nothing', () {
    expect(packRows(const [], 12), isEmpty);
  });
}
