// Rearranging a surface. Three things are being pinned down:
//
//  1. A drop must not mutate layout state during a layout pass. That is not a
//     hypothetical — tab_strip.dart:216 records the crash that made
//     ReorderableListView unusable in this app, and the same trap is here.
//  2. The drag feedback must not contain the card's body. Feedback is built in
//     the Overlay, a subtree with no PatientScope, so a body rendered there
//     either throws or resolves to a different patient's session (§5.4).
//  3. A safety-critical card offers no way to move or remove it.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/surface_layout.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widget_surface/controllers/surface_layout_controller.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widget_surface/controllers/surface_layout_store.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widget_surface/models/surface_widget.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widget_surface/widgets/surface_grid.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// A body distinctive enough to find, so a test can prove it is *not* in the
/// drag overlay.
class FakeBody extends StatelessWidget {
  final String label;
  const FakeBody(this.label, {super.key});

  @override
  /// Text deliberately unlike the widget's title, so a test can tell a rendered
  /// body apart from a header or a drag chip that merely names it.
  Widget build(BuildContext context) =>
      SizedBox(height: 60, child: Text('body-$label'));
}

class _Registry extends SurfaceRegistry<void> {
  @override
  String get surfaceKey => 'reorder_surface';

  @override
  String get displayName => 'Reorder surface';

  @override
  late final List<SurfaceWidget<void>> widgets = [
    _w('pinned', title: 'Pinned', removable: false, pinnedFirst: true),
    _w('alpha', title: 'Alpha'),
    _w('beta', title: 'Beta'),
    _w('gamma', title: 'Gamma'),
    _w('keeper', title: 'Keeper', removable: false),
  ];

  @override
  SurfaceWidget<void>? byId(String id) =>
      widgets.where((w) => w.id == id).firstOrNull;

  @override
  Map<String, List<SurfacePlacement>> get roleDefaults => const {};

  @override
  List<SurfacePlacement> get universalDefault => const [
        SurfacePlacement(widgetId: 'pinned', colSpan: 12, rowSpan: 1),
        SurfacePlacement(widgetId: 'alpha', colSpan: 12, rowSpan: 1),
        SurfacePlacement(widgetId: 'beta', colSpan: 12, rowSpan: 1),
        SurfacePlacement(widgetId: 'gamma', colSpan: 12, rowSpan: 1),
        SurfacePlacement(widgetId: 'keeper', colSpan: 12, rowSpan: 1),
      ];
}

SurfaceWidget<void> _w(
  String id, {
  required String title,
  bool removable = true,
  bool pinnedFirst = false,
}) =>
    SurfaceWidget<void>(
      id: id,
      title: title,
      subtitle: title,
      icon: LucideIcons.square,
      removable: removable,
      pinnedFirst: pinnedFirst,
      build: (_, __) => FakeBody(title),
    );

class _Store implements SurfaceLayoutStore {
  final Map<String, SurfaceLayout> saved = {};
  final List<SurfaceLayout> writes = [];
  int flushes = 0;

  @override
  bool get hasPendingWrites => false;
  @override
  Future<void> flush() async => flushes++;
  @override
  void clearAll() {}
  @override
  Object? errorFor(String surfaceKey) => null;
  @override
  bool isPrimed(String surfaceKey) => true;
  @override
  Future<void> prime(String surfaceKey) async {}
  @override
  SurfaceLayout? read(String surfaceKey) => saved[surfaceKey];
  @override
  Future<void> reset(String surfaceKey) async => saved.remove(surfaceKey);
  @override
  void write(SurfaceLayout layout) {
    writes.add(layout);
    saved[layout.surfaceKey] = layout;
  }
}

void main() {
  late _Store store;
  late _Registry registry;
  late SurfaceLayoutController controller;
  final real = SurfaceLayoutStore.instance;

  setUp(() {
    Get.reset();
    store = _Store();
    SurfaceLayoutStore.instance = store;
    registry = _Registry();
    controller = Get.put(SurfaceLayoutController(registry),
        tag: registry.surfaceKey);
  });

  tearDown(() {
    SurfaceLayoutStore.instance = real;
    Get.reset();
  });

  List<String> ids() =>
      controller.layout.value.placements.map((p) => p.widgetId).toList();

  Future<void> pump(WidgetTester tester,
      {Size size = const Size(1200, 1800)}) async {
    await tester.binding.setSurfaceSize(size);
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

  /// The gesture idiom from test/tab_strip_reorder_test.dart:46 — no long-press
  /// pause, stepped moves, then a settle.
  Future<void> dragOnto(WidgetTester tester, String from, String onto) async {
    final start = tester.getCenter(find.descendant(
      of: find.byKey(ValueKey('surface_card_$from')),
      matching: find.byIcon(LucideIcons.gripHorizontal),
    ));
    final end = tester.getCenter(find.byKey(ValueKey('surface_card_$onto')));

    final gesture = await tester.startGesture(start);
    for (var i = 1; i <= 6; i++) {
      await gesture.moveTo(Offset.lerp(start, end, i / 6)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
  }

  testWidgets('a card dropped on another takes its place', (tester) async {
    controller.enterEdit();
    await pump(tester);
    expect(ids(), ['pinned', 'alpha', 'beta', 'gamma', 'keeper']);

    await dragOnto(tester, 'gamma', 'alpha');

    expect(tester.takeException(), isNull,
        reason: 'a drop must not mutate layout state during a layout pass');
    expect(ids(), ['pinned', 'gamma', 'alpha', 'beta', 'keeper']);
  });

  testWidgets('reordering neither loses a card nor duplicates one',
      (tester) async {
    controller.enterEdit();
    await pump(tester);
    final before = ids();

    await dragOnto(tester, 'keeper', 'beta');

    expect(ids().length, before.length, reason: 'reordering must not lose a card');
    expect(ids().toSet().length, ids().length, reason: 'nor duplicate one');
    expect(ids().toSet(), before.toSet());
  });

  testWidgets('a reorder is saved', (tester) async {
    controller.enterEdit();
    await pump(tester);

    await dragOnto(tester, 'gamma', 'alpha');

    expect(store.writes, isNotEmpty);
    expect(store.writes.last.placements.map((p) => p.widgetId),
        ['pinned', 'gamma', 'alpha', 'beta', 'keeper']);
  });

  testWidgets('the drag chip does not contain the card body', (tester) async {
    // The §5.4 guard. A body in the Overlay has no PatientScope ancestor, so on
    // the real encounter surface it would fail or resolve to the wrong patient.
    controller.enterEdit();
    await pump(tester);
    final atRest = tester.widgetList(find.byType(FakeBody)).length;

    final start = tester.getCenter(find.descendant(
      of: find.byKey(const ValueKey('surface_card_alpha')),
      matching: find.byIcon(LucideIcons.gripHorizontal),
    ));
    final gesture = await tester.startGesture(start);
    await gesture.moveTo(start + const Offset(0, 120));
    await tester.pump(const Duration(milliseconds: 16));

    // The dragged card stays in the grid, dimmed, so the count is unchanged. A
    // body rendered into the feedback would make it one higher.
    expect(find.byType(FakeBody), findsNWidgets(atRest),
        reason: 'the overlay must carry a label, never a rendered body');
    // And the chip that is following the pointer carries the title instead.
    expect(find.text('Alpha'), findsNWidgets(2),
        reason: 'one in the card header, one in the drag chip');

    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('the pinned card offers no way to move or remove it',
      (tester) async {
    controller.enterEdit();
    await pump(tester);

    final pinned = find.byKey(const ValueKey('surface_card_pinned'));
    expect(
      find.descendant(of: pinned, matching: find.byIcon(LucideIcons.gripHorizontal)),
      findsNothing,
      reason: 'an allergy band that can be dragged below three cards is one that '
          'can be hidden',
    );
    expect(find.byKey(const ValueKey('surface_remove_pinned')), findsNothing);
    expect(find.descendant(of: pinned, matching: find.byIcon(LucideIcons.lock)),
        findsOneWidget);
  });

  testWidgets('a non-removable card can be moved but not removed',
      (tester) async {
    controller.enterEdit();
    await pump(tester);

    final keeper = find.byKey(const ValueKey('surface_card_keeper'));
    expect(
        find.descendant(
            of: keeper, matching: find.byIcon(LucideIcons.gripHorizontal)),
        findsOneWidget,
        reason: 'it may sit anywhere, it just may not be absent');
    expect(find.byKey(const ValueKey('surface_remove_keeper')), findsNothing);
  });

  testWidgets('removing a card takes it off, and undo puts it back where it was',
      (tester) async {
    controller.enterEdit();
    await pump(tester);

    await tester.tap(find.byKey(const ValueKey('surface_remove_beta')));
    await tester.pumpAndSettle();
    expect(ids(), ['pinned', 'alpha', 'gamma', 'keeper']);
    expect(controller.layout.value.removedIds, contains('beta'));

    controller.undoRemove();
    await tester.pumpAndSettle();
    expect(ids(), ['pinned', 'alpha', 'beta', 'gamma', 'keeper'],
        reason: 'back at its own index, not appended to the end');
    expect(controller.layout.value.removedIds, isNot(contains('beta')));
  });

  group('edit mode reaches the cards', () {
    // The bug this group exists for: the grid read editMode inside _buildCard,
    // while the only Obx in the tree was the caller's, which tracked just
    // layout.value. So toggling edit mode subscribed nothing and rebuilt nothing
    // — the frames appeared only after something else changed the layout, or
    // after a tab switch tore the subtree down and rebuilt it.
    //
    // Each of these toggles edit mode and NOTHING else, and pumps without
    // rebuilding the widget, which is what makes them fail against that bug.

    testWidgets('entering edit mode adds the frames without any other change',
        (tester) async {
      await pump(tester);
      expect(find.byIcon(LucideIcons.gripHorizontal), findsNothing);

      controller.enterEdit();
      await tester.pump();

      expect(find.byIcon(LucideIcons.gripHorizontal), findsWidgets,
          reason: 'the drag handles must appear on the same frame, not after a '
              'tab switch');
      expect(find.byType(Draggable<String>), findsWidgets);
    });

    testWidgets('leaving edit mode takes the frames away again',
        (tester) async {
      controller.enterEdit();
      await pump(tester);
      expect(find.byIcon(LucideIcons.gripHorizontal), findsWidgets);

      await controller.exitEdit();
      await tester.pump();

      expect(find.byIcon(LucideIcons.gripHorizontal), findsNothing,
          reason: 'Done must clear the chrome immediately too — the bug was '
              'symmetrical');
      expect(find.byType(Draggable<String>), findsNothing);
      expect(find.byKey(const ValueKey('surface_remove_beta')), findsNothing);
    });

    testWidgets('the remove controls come and go with edit mode',
        (tester) async {
      await pump(tester);
      expect(find.byKey(const ValueKey('surface_remove_beta')), findsNothing);

      controller.enterEdit();
      await tester.pump();
      expect(find.byKey(const ValueKey('surface_remove_beta')), findsOneWidget);
    });

    testWidgets('toggling twice leaves no chrome behind', (tester) async {
      await pump(tester);

      controller.enterEdit();
      await tester.pump();
      await controller.exitEdit();
      await tester.pump();
      controller.enterEdit();
      await tester.pump();

      expect(find.byType(Draggable<String>), findsNWidgets(4),
          reason: 'four movable cards: the pinned one is never draggable');
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('read mode adds no frames, handles or remove controls',
      (tester) async {
    await pump(tester);

    expect(find.byType(Draggable<String>), findsNothing);
    expect(find.byIcon(LucideIcons.gripHorizontal), findsNothing);
    expect(find.byKey(const ValueKey('surface_remove_beta')), findsNothing);
    expect(find.byType(FakeBody), findsNWidgets(5),
        reason: 'the content itself is unchanged by edit mode being off');
  });

  testWidgets('bodies do not respond to taps while being rearranged',
      (tester) async {
    // Otherwise tapping a chip inside a card navigates away mid-rearrange.
    controller.enterEdit();
    await pump(tester);

    expect(find.byType(IgnorePointer), findsWidgets);
  });

  testWidgets('editing is refused on a screen too narrow to arrange anything',
      (tester) async {
    controller.enterEdit();
    await pump(tester, size: const Size(1200, 1800));
    expect(controller.editMode.value, isTrue);

    await pump(tester, size: const Size(420, 1800));
    await tester.pumpAndSettle();

    expect(controller.columnCount.value, 4);
    expect(controller.canEdit, isFalse);
    expect(controller.editMode.value, isFalse,
        reason: 'spans written in quarters would flatten the desktop '
            'arrangement, so a phone is not where a layout is rearranged');
    expect(controller.editBlockedReason, contains('larger screen'));
  });

  test('a mutation is refused outright while a read has failed', () {
    // Belt to the UI\'s braces: the controls are hidden, and the methods refuse
    // as well, because a write here would replace a layout this session could
    // not read.
    controller.loadError.value = StateError('network down');
    final before = ids();

    controller.move(1, 3);
    controller.remove(2);
    controller.setColSpan(1, 6);

    expect(ids(), before);
    expect(store.writes, isEmpty);
  });
}
