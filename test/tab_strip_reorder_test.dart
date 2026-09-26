import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/controllers/tabs_controller.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widgets/tab_strip.dart';

/// The strip reorders with plain Draggable/DragTarget chips rather than a
/// ReorderableListView. The reorderable built its items during layout and
/// mutated the list from inside that pass, which threw
/// "A _RenderLayoutBuilder was mutated in _RenderLayoutBuilder.performLayout"
/// on every drag. These widgets never take over layout.
void main() {
  late TabsController tabs;

  setUp(() {
    tabs = Get.put(
      TabsController(
        rememberTabs: false,
        navigate: (_) {},
        notify: (_, _) {},
        focusSession: (_) {},
        releaseSession: (_) {},
        hasUnsavedWork: (_) => false,
      ),
    );
  });

  tearDown(Get.reset);

  Future<void> pumpStrip(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 300));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Column(children: [TabStrip()])),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('dropping a tab onto another moves it there', (tester) async {
    for (final p in ['p1', 'p2', 'p3']) {
      tabs.syncLocation('/patients/$p');
    }
    await pumpStrip(tester);

    final moved = tabs.tabs.first.id;
    final target = tabs.tabs.last.id;
    final from = tester.getCenter(find.byKey(ValueKey(moved)));
    final to = tester.getCenter(find.byKey(ValueKey(target)));

    final gesture = await tester.startGesture(from);
    // No long-press pause: holding first would trigger pin-on-long-press and
    // claim the gesture, exactly as it does for a real user.
    // Step the pointer across: the drop indicator shifts layout as it appears,
    // so a single jump can land past the target.
    for (var i = 1; i <= 6; i++) {
      await gesture.moveTo(Offset.lerp(from, to, i / 6)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(tabs.tabs.last.id, moved, reason: 'dropped onto the last slot');
    expect(tabs.tabs, hasLength(3), reason: 'reordering must not lose a tab');
    expect(
      tabs.tabs.map((t) => t.id).toSet(),
      hasLength(3),
      reason: 'nor duplicate one',
    );
  });

  testWidgets('a tab dropped on itself changes nothing', (tester) async {
    tabs.syncLocation('/patients/p1');
    tabs.syncLocation('/patients/p2');
    await pumpStrip(tester);
    final before = tabs.tabs.map((t) => t.id).toList();

    final spot = tester.getCenter(find.byKey(ValueKey(before.first)));
    final gesture = await tester.startGesture(spot);
    await gesture.moveTo(spot + const Offset(4, 0));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(tabs.tabs.map((t) => t.id), before);
  });

  testWidgets('the strip persists with no chips until a record is open', (
    tester,
  ) async {
    await pumpStrip(tester);

    // The bar itself stays on screen even with nothing open - it carries the
    // notification bell, which must not disappear on a route where no chart
    // happens to be open. Only the chart chips are absent.
    expect(find.byType(TabStrip), findsOneWidget);
    expect(find.byType(Draggable<String>), findsNothing);
  });

  testWidgets('an open chart renders one closable chip', (tester) async {
    tabs.syncLocation('/patients/p1');
    await pumpStrip(tester);

    expect(find.byType(Draggable<String>), findsOneWidget);
    // Titled 'Patient' here: no PatientController is registered to name it.
    expect(find.text('Patient'), findsOneWidget);
    expect(find.byTooltip('Close Patient'), findsOneWidget);
  });

  testWidgets('closing a chip from the strip removes the tab', (tester) async {
    tabs.syncLocation('/patients/p1');
    tabs.syncLocation('/patients/p2');
    await pumpStrip(tester);

    await tester.tap(find.byTooltip('Close Patient').first);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(tabs.tabs, hasLength(1));
  });

  test(
    'opening a tab autocollapses the sidebar when DashboardController is present',
    () {
      Get.put<AuthService>(MockAuthService());
      Get.put<DatabaseService>(MockDatabaseService());
      final dash = Get.put(DashboardController());
      dash.isSidebarCollapsed.value = false;

      tabs.syncLocation('/patients/p1');
      expect(dash.isSidebarCollapsed.value, isTrue);
    },
  );
}
