// Read mode is the state almost every clinician will only ever see, so it has to
// look like a grid and nothing else: no handles, no frames, and no slot held open
// for a card that has nothing to show.
//
// A fake registry rather than the real Overview one, because these are claims
// about the grid, not about the encounter chart. The real registry is exercised
// by encounter_overview_surface_test.dart.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/surface_layout.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widget_surface/models/surface_widget.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widget_surface/widgets/surface_grid.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// What the fake surface hands its bodies.
class FakeArgs {
  final bool hasExtra;
  final double bodyHeight;
  const FakeArgs({this.hasExtra = true, this.bodyHeight = 10});
}

class FakeRegistry extends SurfaceRegistry<FakeArgs> {
  @override
  String get surfaceKey => 'fake';

  @override
  String get displayName => 'Fake';

  @override
  late final List<SurfaceWidget<FakeArgs>> widgets = [
    _box('alpha', 'Alpha'),
    _box('beta', 'Beta'),
    _box('gamma', 'Gamma'),
    SurfaceWidget<FakeArgs>(
      id: 'conditional',
      title: 'Conditional',
      subtitle: 'Only when there is something',
      icon: LucideIcons.eye,
      visibleWhen: (a) => a.hasExtra,
      build: (context, a) => const Text('Conditional'),
    ),
    // Stands in for `clinical_status`, which reflows internally. A grid that
    // measures its children cannot render this one on a shared row at all.
    SurfaceWidget<FakeArgs>(
      id: 'reflowing',
      title: 'Reflowing',
      subtitle: 'Lays itself out against the width it is given',
      icon: LucideIcons.columns3,
      build: (context, a) => LayoutBuilder(
        builder: (context, constraints) =>
            Text(constraints.maxWidth > 400 ? 'Wide' : 'Narrow'),
      ),
    ),
    SurfaceWidget<FakeArgs>(
      id: 'gated',
      title: 'Gated',
      subtitle: 'Needs a permission',
      icon: LucideIcons.lock,
      permission: 'some_permission',
      build: (context, a) => const Text('Gated'),
    ),
  ];

  static SurfaceWidget<FakeArgs> _box(String id, String label) =>
      SurfaceWidget<FakeArgs>(
        id: id,
        title: label,
        subtitle: 'A box called $label',
        icon: LucideIcons.square,
        build: (context, a) => SizedBox(
          height: a.bodyHeight,
          child: Text(label),
        ),
      );

  late final Map<String, SurfaceWidget<FakeArgs>> _byId = {
    for (final w in widgets) w.id: w,
  };

  @override
  SurfaceWidget<FakeArgs>? byId(String id) => _byId[id];

  @override
  Map<String, List<SurfacePlacement>> get roleDefaults => const {};

  @override
  List<SurfacePlacement> get universalDefault => const [];
}

SurfacePlacement _p(String id, {int col = 12, int row = 1}) =>
    SurfacePlacement(widgetId: id, colSpan: col, rowSpan: row);

void main() {
  late FakeRegistry registry;

  setUp(() => registry = FakeRegistry());

  Future<void> pump(
    WidgetTester tester,
    List<SurfacePlacement> placements, {
    Size size = const Size(1200, 800),
    FakeArgs args = const FakeArgs(),
    bool permitAll = true,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SurfaceGrid<FakeArgs>(
          registry: registry,
          args: args,
          placements: placements,
          isPermitted: (_) => permitAll,
        ),
      ),
    ));
  }

  testWidgets('two half-width cards share a row', (tester) async {
    await pump(tester, [_p('alpha', col: 6), _p('beta', col: 6)]);

    final a = tester.getTopLeft(find.text('Alpha'));
    final b = tester.getTopLeft(find.text('Beta'));

    expect(a.dy, b.dy, reason: 'a shared row means a shared top edge');
    expect(a.dx, lessThan(b.dx));
  });

  testWidgets('the same pair stacks on a narrow screen', (tester) async {
    await pump(
      tester,
      [_p('alpha', col: 6), _p('beta', col: 6)],
      size: const Size(600, 800),
    );

    final a = tester.getTopLeft(find.text('Alpha'));
    final b = tester.getTopLeft(find.text('Beta'));

    expect(a.dx, b.dx);
    expect(a.dy, lessThan(b.dy));
  });

  testWidgets('a wide card is wider than a narrow one on the same row',
      (tester) async {
    await pump(tester, [_p('alpha', col: 8), _p('beta', col: 4)]);

    final wide = tester.getSize(find.byKey(const ValueKey('surface_card_alpha')));
    final narrow = tester.getSize(find.byKey(const ValueKey('surface_card_beta')));

    expect(wide.width, greaterThan(narrow.width));
  });

  testWidgets('read mode shows no editing affordances', (tester) async {
    await pump(tester, [_p('alpha'), _p('beta')]);

    expect(find.byType(Draggable<String>), findsNothing);
    expect(find.byIcon(LucideIcons.gripHorizontal), findsNothing);
    expect(find.byIcon(LucideIcons.x), findsNothing);
  });

  testWidgets('read mode does not draw widget titles over the bodies',
      (tester) async {
    // The bodies carry their own headers. A second title per card would be
    // noise, and it is the most obvious way a refactor like this leaks.
    await pump(tester, [_p('conditional')]);

    expect(find.text('Conditional'), findsOneWidget,
        reason: 'the body renders; only one match means no title above it');
  });

  testWidgets('a widget with nothing to show gets no slot', (tester) async {
    await pump(
      tester,
      [_p('alpha', col: 6), _p('conditional', col: 6)],
      args: const FakeArgs(hasExtra: false),
    );

    expect(find.text('Conditional'), findsNothing);
    // And the space is reclaimed rather than left as a hole.
    final alpha = tester.getSize(find.byKey(const ValueKey('surface_card_alpha')));
    expect(alpha.width, greaterThan(500));
  });

  testWidgets('a widget the user may not see is absent', (tester) async {
    await pump(tester, [_p('alpha'), _p('gated')], permitAll: false);

    expect(find.text('Gated'), findsNothing);
  });

  testWidgets('a placement naming an unknown widget is skipped', (tester) async {
    // A retired widget id in a saved layout must cost that card, not the screen.
    await pump(tester, [_p('alpha'), _p('retired_last_release')]);

    expect(find.text('Alpha'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rowSpan is a minimum height, not a clamp', (tester) async {
    await pump(tester, [_p('alpha', row: 2)]);

    final card = tester.getSize(find.byKey(const ValueKey('surface_card_alpha')));

    expect(card.height, greaterThanOrEqualTo(2 * kSurfaceRowUnit));
  });

  testWidgets('content taller than its rowSpan grows the card', (tester) async {
    await pump(
      tester,
      [_p('alpha', row: 1)],
      args: const FakeArgs(bodyHeight: 300),
    );

    final card = tester.getSize(find.byKey(const ValueKey('surface_card_alpha')));

    expect(card.height, 300,
        reason: 'nothing may be clipped just because a span was set low');
  });

  testWidgets('a widget that lays itself out renders on a row it shares',
      (tester) async {
    // The regression guard for the grid's first design, which squared rows up
    // with IntrinsicHeight. That measures children, and a LayoutBuilder refuses
    // to be measured — so a clinician putting this card beside another one
    // crashed the screen. Which cards share a row is their choice, at runtime.
    await pump(tester, [_p('reflowing', col: 6), _p('alpha', col: 6)]);

    expect(tester.takeException(), isNull);
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.textContaining(RegExp('Wide|Narrow')), findsOneWidget);
  });

  testWidgets('a reflowing widget is told the width its span bought it',
      (tester) async {
    await pump(tester, [_p('reflowing', col: 12)]);
    expect(find.text('Wide'), findsOneWidget);

    await pump(tester, [_p('reflowing', col: 3), _p('alpha', col: 9)]);
    expect(find.text('Narrow'), findsOneWidget,
        reason: 'a narrower span must reach the body as a narrower constraint');
  });

  testWidgets('an empty arrangement renders nothing and does not throw',
      (tester) async {
    await pump(tester, const []);

    expect(tester.takeException(), isNull);
  });
}
