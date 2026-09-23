// A saved arrangement is a closed list written by whatever build was installed
// at the time. Reconciliation is what makes it safe to read from a later one,
// and the rules it encodes are all judgement calls — so they are asserted here
// rather than left to be inferred from the implementation.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/surface_layout.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widget_surface/models/surface_reconciliation.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widget_surface/models/surface_widget.dart';

class _Registry extends SurfaceRegistry<void> {
  _Registry(this.widgets);

  @override
  final List<SurfaceWidget<void>> widgets;

  @override
  String get surfaceKey => 'test_surface';

  @override
  String get displayName => 'Test';

  @override
  SurfaceWidget<void>? byId(String id) =>
      widgets.where((w) => w.id == id).firstOrNull;

  @override
  Map<String, List<SurfacePlacement>> get roleDefaults => const {};

  @override
  List<SurfacePlacement> get universalDefault => const [];
}

SurfaceWidget<void> _w(
  String id, {
  bool removable = true,
  bool pinnedFirst = false,
  int defaultColSpan = 6,
}) =>
    SurfaceWidget<void>(
      id: id,
      title: id,
      subtitle: id,
      icon: const IconData(0),
      removable: removable,
      pinnedFirst: pinnedFirst,
      defaultColSpan: defaultColSpan,
      build: (_, __) => const SizedBox(),
    );

SurfacePlacement _p(String id, {int col = 6, int row = 1}) =>
    SurfacePlacement(widgetId: id, colSpan: col, rowSpan: row);

List<String> _ids(SurfaceReconciliation r) =>
    r.layout.placements.map((p) => p.widgetId).toList();

void main() {
  group('a widget added in a later release', () {
    final registry = _Registry([_w('a'), _w('b'), _w('c')]);
    final roleDefault = [_p('a'), _p('b'), _p('c')];

    test('is appended and reported once', () {
      final saved = SurfaceLayout(
        surfaceKey: 'test_surface',
        placements: [_p('a'), _p('b')],
        seenIds: const {'a', 'b'},
      );

      final r = reconcileSurfaceLayout(
          registry: registry, roleDefault: roleDefault, saved: saved);

      expect(_ids(r), ['a', 'b', 'c']);
      expect(r.newWidgetIds, ['c']);
      expect(r.changed, isTrue, reason: 'the ledger needs saving');
    });

    test('is not announced a second time', () {
      final saved = SurfaceLayout(
        surfaceKey: 'test_surface',
        placements: [_p('a'), _p('b')],
        // Already reconciled against 'c' once, and the user chose not to keep it
        // — or simply has not placed it. Either way it is not news.
        seenIds: const {'a', 'b', 'c'},
      );

      final r = reconcileSurfaceLayout(
          registry: registry, roleDefault: roleDefault, saved: saved);

      expect(_ids(r), ['a', 'b']);
      expect(r.newWidgetIds, isEmpty);
    });

    test('is never re-added once deliberately removed', () {
      final saved = SurfaceLayout(
        surfaceKey: 'test_surface',
        placements: [_p('a'), _p('b')],
        removedIds: const {'c'},
        seenIds: const {'a', 'b', 'c'},
      );

      final r = reconcileSurfaceLayout(
          registry: registry, roleDefault: roleDefault, saved: saved);

      expect(_ids(r), ['a', 'b']);
      expect(r.layout.removedIds, contains('c'),
          reason: 'a removal must stick across releases, not be helpfully undone');
    });

    test('a first-ever load announces nothing', () {
      // Everything is new to a user with no saved row, and telling them so about
      // the whole surface would be noise.
      final r = reconcileSurfaceLayout(
          registry: registry, roleDefault: roleDefault, saved: null);

      expect(_ids(r), ['a', 'b', 'c']);
      expect(r.newWidgetIds, isEmpty);
      expect(r.changed, isFalse,
          reason: 'nothing has been arranged yet, so there is nothing to save');
      expect(r.layout.seenIds, {'a', 'b', 'c'});
    });
  });

  test('a placement naming a retired widget is dropped', () {
    final registry = _Registry([_w('a')]);
    final saved = SurfaceLayout(
      surfaceKey: 'test_surface',
      placements: [_p('a'), _p('gone_last_release')],
      seenIds: const {'a', 'gone_last_release'},
    );

    final r = reconcileSurfaceLayout(
        registry: registry, roleDefault: [_p('a')], saved: saved);

    expect(_ids(r), ['a']);
    expect(r.changed, isTrue);
  });

  group('a widget that must never be absent', () {
    final registry = _Registry([_w('keeper', removable: false), _w('b')]);

    test('is put back when a saved layout lacks it', () {
      final saved = SurfaceLayout(
        surfaceKey: 'test_surface',
        placements: [_p('b')],
        seenIds: const {'keeper', 'b'},
      );

      final r = reconcileSurfaceLayout(
          registry: registry, roleDefault: [_p('keeper'), _p('b')], saved: saved);

      expect(_ids(r), ['keeper', 'b']);
      expect(r.changed, isTrue);
    });

    test('is put back even when it was recorded as removed', () {
      // Reachable by a hand-edited row or an older build. The point is that
      // none of those routes can produce a chart without it.
      final saved = SurfaceLayout(
        surfaceKey: 'test_surface',
        placements: [_p('b')],
        removedIds: const {'keeper'},
        seenIds: const {'keeper', 'b'},
      );

      final r = reconcileSurfaceLayout(
          registry: registry, roleDefault: [_p('keeper'), _p('b')], saved: saved);

      expect(_ids(r), contains('keeper'));
      expect(r.layout.removedIds, isNot(contains('keeper')));
    });
  });

  group('the pinned widget', () {
    final registry = _Registry([
      _w('pinned', removable: false, pinnedFirst: true, defaultColSpan: 12),
      _w('b'),
      _w('c'),
    ]);
    final roleDefault = [_p('pinned', col: 12), _p('b'), _p('c')];

    test('is moved back to the top when a layout has it lower down', () {
      final saved = SurfaceLayout(
        surfaceKey: 'test_surface',
        placements: [_p('b'), _p('c'), _p('pinned', col: 12)],
        seenIds: const {'pinned', 'b', 'c'},
      );

      final r = reconcileSurfaceLayout(
          registry: registry, roleDefault: roleDefault, saved: saved);

      expect(_ids(r).first, 'pinned');
      expect(r.changed, isTrue);
    });

    test('is widened back to the full row', () {
      // Position alone is not enough: a half-width allergy band beside another
      // card is still half-hidden.
      final saved = SurfaceLayout(
        surfaceKey: 'test_surface',
        placements: [_p('pinned', col: 4), _p('b')],
        seenIds: const {'pinned', 'b', 'c'},
      );

      final r = reconcileSurfaceLayout(
          registry: registry, roleDefault: roleDefault, saved: saved);

      expect(r.layout.placements.first.colSpan, kSurfaceColumns);
      expect(r.changed, isTrue);
    });

    test('is left alone when it is already where it belongs', () {
      final saved = SurfaceLayout(
        surfaceKey: 'test_surface',
        placements: [_p('pinned', col: 12), _p('b'), _p('c')],
        seenIds: const {'pinned', 'b', 'c'},
      );

      final r = reconcileSurfaceLayout(
          registry: registry, roleDefault: roleDefault, saved: saved);

      expect(r.changed, isFalse, reason: 'no gratuitous write on every load');
    });
  });

  test('a row from a newer build is rendered as the default and not rewritten',
      () {
    final registry = _Registry([_w('a'), _w('b')]);
    final saved = SurfaceLayout(
      surfaceKey: 'test_surface',
      placements: [_p('b')],
      schemaVersion: SurfaceLayout.currentSchemaVersion + 98,
    );

    final r = reconcileSurfaceLayout(
      registry: registry,
      roleDefault: [_p('a'), _p('b')],
      saved: saved,
    );

    expect(r.ignoredNewerSchema, isTrue);
    expect(_ids(r), ['a', 'b'], reason: 'the role default, not the unknown row');
    expect(r.changed, isFalse,
        reason: 'an older build must not overwrite a newer arrangement on a '
            'shared tablet part-way through a rollout');
  });

  test('reconciling twice in a row is stable', () {
    final registry = _Registry([_w('a'), _w('b'), _w('c')]);
    final roleDefault = [_p('a'), _p('b'), _p('c')];

    final first = reconcileSurfaceLayout(
        registry: registry, roleDefault: roleDefault, saved: null);
    final second = reconcileSurfaceLayout(
        registry: registry, roleDefault: roleDefault, saved: first.layout);

    expect(_ids(second), _ids(first));
    expect(second.newWidgetIds, isEmpty);
    expect(second.changed, isFalse);
  });
}
