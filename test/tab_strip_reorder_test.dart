import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/controllers/tabs_controller.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widgets/tab_strip.dart';

/// Dragging a tab mutates the tab list from inside the strip's own layout.
/// Doing that under a LayoutBuilder ancestor re-dirties it mid-layout and
/// throws "A RenderLayoutBuilder was mutated in
/// RenderLayoutBuilder.performLayout" — which is why the workspace shell
/// derives its breakpoint from MediaQuery instead.
void main() {
  late TabsController tabs;

  setUp(() {
    tabs = Get.put(
      TabsController(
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
        home: Scaffold(
          body: Column(children: [TabStrip()]),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('dragging a tab reorders it without throwing', (tester) async {
    tabs.syncLocation('/patients/p1');
    tabs.syncLocation('/patients/p2');
    tabs.syncLocation('/patients/p3');
    await pumpStrip(tester);

    final first = tabs.tabs.first.id;
    await tester.drag(find.byKey(ValueKey(first)), const Offset(320, 0));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      tabs.tabs.first.id,
      isNot(first),
      reason: 'the dragged tab moved out of first place',
    );
    expect(tabs.tabs.map((t) => t.id), contains(first));
    expect(tabs.tabs, hasLength(3), reason: 'reordering must not lose a tab');
  });

  testWidgets('the strip renders nothing until a record is open', (tester) async {
    await pumpStrip(tester);

    expect(find.byType(ReorderableListView), findsNothing);
  });

  testWidgets('an open chart renders one closable chip', (tester) async {
    tabs.syncLocation('/patients/p1');
    await pumpStrip(tester);

    expect(find.byType(ReorderableListView), findsOneWidget);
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
}
