// Resizing. The property under test is when the controller hears about it, not
// what the card ends up looking like: the preview lives in the handle's own
// State and the controller is called exactly once, on release.
//
// That is what keeps a resize from mutating layout state during a layout pass —
// the failure tab_strip.dart:216 documents — and it is also why the card does not
// jump out from under the finger halfway through a drag.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/surface_layout.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widget_surface/controllers/surface_layout_controller.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widget_surface/controllers/surface_layout_store.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widget_surface/models/surface_widget.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widget_surface/widgets/surface_grid.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class _Registry extends SurfaceRegistry<void> {
  @override
  String get surfaceKey => 'resize_surface';

  @override
  String get displayName => 'Resize surface';

  @override
  late final List<SurfaceWidget<void>> widgets = [
    SurfaceWidget<void>(
      id: 'pinned',
      title: 'Pinned',
      subtitle: 'Pinned',
      icon: LucideIcons.square,
      removable: false,
      pinnedFirst: true,
      build: (_, __) => const SizedBox(height: 40),
    ),
    SurfaceWidget<void>(
      id: 'wide',
      title: 'Wide',
      subtitle: 'Wide',
      icon: LucideIcons.square,
      minColSpan: 4,
      maxColSpan: 10,
      minRowSpan: 2,
      maxRowSpan: 6,
      build: (_, __) => const SizedBox(height: 40),
    ),
  ];

  @override
  SurfaceWidget<void>? byId(String id) =>
      widgets.where((w) => w.id == id).firstOrNull;

  @override
  Map<String, List<SurfacePlacement>> get roleDefaults => const {};

  @override
  List<SurfacePlacement> get universalDefault => const [
        SurfacePlacement(widgetId: 'pinned', colSpan: 12, rowSpan: 1),
        SurfacePlacement(widgetId: 'wide', colSpan: 8, rowSpan: 3),
      ];
}

/// Counts calls, so "exactly once, on release" can be asserted rather than
/// inferred from the end state.
class _SpyController extends SurfaceLayoutController {
  _SpyController(super.registry);

  final List<int> colSpanCalls = [];
  final List<int> rowSpanCalls = [];

  @override
  void setColSpan(int index, int span) {
    colSpanCalls.add(span);
    super.setColSpan(index, span);
  }

  @override
  void setRowSpan(int index, int span) {
    rowSpanCalls.add(span);
    super.setRowSpan(index, span);
  }
}

class _Store implements SurfaceLayoutStore {
  final List<SurfaceLayout> writes = [];
  @override
  bool get hasPendingWrites => false;
  @override
  Future<void> flush() async {}
  @override
  void clearAll() {}
  @override
  Object? errorFor(String surfaceKey) => null;
  @override
  bool isPrimed(String surfaceKey) => true;
  @override
  Future<void> prime(String surfaceKey) async {}
  @override
  SurfaceLayout? read(String surfaceKey) => null;
  @override
  Future<void> reset(String surfaceKey) async {}
  @override
  void write(SurfaceLayout layout) => writes.add(layout);
}

/// One column at the surface width these tests use: (1212 - 16 gutters * 11) / 12.
const double columnWidth = (1212 - 16 * 11) / 12;

void main() {
  late _Store store;
  late _Registry registry;
  late _SpyController controller;
  final real = SurfaceLayoutStore.instance;

  setUp(() {
    Get.reset();
    store = _Store();
    SurfaceLayoutStore.instance = store;
    registry = _Registry();
    controller = Get.put<SurfaceLayoutController>(
      _SpyController(registry),
      tag: registry.surfaceKey,
    ) as _SpyController;
  });

  tearDown(() {
    SurfaceLayoutStore.instance = real;
    Get.reset();
  });

  SurfacePlacement placementFor(String id) => controller.layout.value.placements
      .firstWhere((p) => p.widgetId == id);


  /// Drags a handle by [by], having first moved far enough to get past the
  /// gesture recognizer's touch slop.
  ///
  /// That first hop matters: the movement a recognizer swallows before it accepts
  /// a drag is never reported as a delta, so a test that simply moves "two
  /// columns" actually asks for slightly less than two and lands on whichever
  /// side of the rounding the step size happens to fall. Consuming the slop
  /// first makes [by] mean exactly [by].
  Future<void> dragHandle(
    WidgetTester tester,
    Key handleKey,
    Offset by, {
    bool release = true,
    Future<void> Function()? midDrag,
  }) async {
    final from = tester.getCenter(find.byKey(handleKey));
    final slop = by.dx.abs() > by.dy.abs()
        ? Offset(by.dx.sign * 24, 0)
        : Offset(0, by.dy.sign * 24);

    final gesture = await tester.startGesture(from);
    await gesture.moveTo(from + slop);
    await tester.pump(const Duration(milliseconds: 16));

    final target = from + slop + by;
    for (var i = 1; i <= 6; i++) {
      await gesture.moveTo(Offset.lerp(from + slop, target, i / 6)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    if (midDrag != null) await midDrag();
    if (release) {
      await gesture.up();
      await tester.pumpAndSettle();
    }
  }

  Future<void> pump(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1212, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Obx(() => SurfaceGrid<void>(
                registry: registry,
                args: null,
                controller: controller,
                placements: controller.layout.value.placements,
              )),
        ),
      ),
    ));
    await tester.pump();
  }

  testWidgets('nothing reaches the controller until the pointer is released',
      (tester) async {
    controller.enterEdit();
    await pump(tester);

    await dragHandle(
      tester,
      const ValueKey('surface_width_wide'),
      const Offset(-columnWidth * 2, 0),
      midDrag: () async {
        expect(controller.colSpanCalls, isEmpty,
            reason: 'a mid-drag commit would repack the surface under the '
                'finger, and would mutate layout state during a layout pass');
      },
    );

    expect(controller.colSpanCalls, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('dragging two columns in narrows the card by two columns',
      (tester) async {
    controller.enterEdit();
    await pump(tester);
    expect(placementFor('wide').colSpan, 8);

    await dragHandle(tester, const ValueKey('surface_width_wide'),
        const Offset(-columnWidth * 2, 0));

    expect(placementFor('wide').colSpan, 6);
    expect(store.writes, isNotEmpty, reason: 'and it is saved');
  });

  testWidgets('dragging past the minimum stops at the minimum', (tester) async {
    // The minimum is not decoration: below four columns this card's own contents
    // would be laid out in a space they do not fit.
    controller.enterEdit();
    await pump(tester);

    await dragHandle(tester, const ValueKey('surface_width_wide'),
        const Offset(-columnWidth * 20, 0));

    expect(placementFor('wide').colSpan, 4);
    expect(controller.colSpanCalls.single, 4,
        reason: 'clamped before it reaches the controller, not after');
  });

  testWidgets('dragging past the maximum stops at the maximum', (tester) async {
    controller.enterEdit();
    await pump(tester);

    await dragHandle(tester, const ValueKey('surface_width_wide'),
        const Offset(columnWidth * 20, 0));

    expect(placementFor('wide').colSpan, 10);
  });

  testWidgets('releasing without moving is not an edit', (tester) async {
    // Otherwise brushing a handle would save a layout and, worse, would count as
    // the user having arranged something.
    controller.enterEdit();
    await pump(tester);

    final handle =
        tester.getCenter(find.byKey(const ValueKey('surface_width_wide')));
    final gesture = await tester.startGesture(handle);
    await gesture.moveTo(handle + const Offset(2, 0));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(controller.colSpanCalls, isEmpty);
    expect(store.writes, isEmpty);
  });

  testWidgets('a card can be made taller', (tester) async {
    controller.enterEdit();
    await pump(tester);
    expect(placementFor('wide').rowSpan, 3);

    await dragHandle(tester, const ValueKey('surface_height_wide'),
        const Offset(0, kSurfaceRowUnit * 2));

    expect(placementFor('wide').rowSpan, 5);
    expect(controller.rowSpanCalls, hasLength(1));
  });

  testWidgets('the pinned card has no width handle, but does have a height one',
      (tester) async {
    // It owns its whole row, so its width is not on offer — a narrowed allergy
    // band is one with something else beside it. How much of it is shown at a
    // glance is a fair thing to want more of.
    controller.enterEdit();
    await pump(tester);

    expect(find.byKey(const ValueKey('surface_width_pinned')), findsNothing);
    expect(find.byKey(const ValueKey('surface_height_pinned')), findsOneWidget);
  });

  testWidgets('read mode shows no handles at all', (tester) async {
    await pump(tester);

    expect(find.byKey(const ValueKey('surface_width_wide')), findsNothing);
    expect(find.byKey(const ValueKey('surface_height_wide')), findsNothing);
  });

  testWidgets('a part-filled row offers its spare space as a drop target',
      (tester) async {
    controller.enterEdit();
    await pump(tester);

    // 'wide' is 8 of 12, so its row has four columns spare.
    expect(find.text('Space'), findsOneWidget);
  });

  testWidgets('read mode leaves the spare space empty', (tester) async {
    await pump(tester);

    expect(find.text('Space'), findsNothing);
  });
}
