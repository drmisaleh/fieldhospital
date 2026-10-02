import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/controllers/tabs_controller.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widgets/tab_strip.dart';

/// The chart-tab strip is on every screen. At every text size it grows
/// around its titles instead of clipping them, and is unchanged at 100%.
void main() {
  setUp(() {
    final tabs = Get.put(
      TabsController(
        rememberTabs: false,
        navigate: (_) {},
        notify: (_, _) {},
        focusSession: (_) {},
        releaseSession: (_) {},
        hasUnsavedWork: (_) => false,
      ),
    );
    for (final p in ['p1', 'p2', 'p3']) {
      tabs.syncLocation('/patients/$p');
    }
  });

  tearDown(Get.reset);

  for (final scale in [1.0, 1.25, 1.5, 1.75, 2.0]) {
    testWidgets('the strip fits its titles at ${(scale * 100).round()}% text', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: const Scaffold(body: Column(children: [TabStrip(showCommandPalette: false)])),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final height = tester.getSize(find.byType(TabStrip)).height;
      if (scale == 1.0) {
        expect(height, 40, reason: 'unchanged at 100%');
      } else {
        expect(height, greaterThan(40));
      }
    });
  }
}
