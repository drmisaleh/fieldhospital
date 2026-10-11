import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';

import '../controllers/tabs_controller.dart';

/// The in-app back arrow, the same on every screen.
///
/// Portals open a chart by replacing the screen rather than stacking on it,
/// and a tab switch replaces the whole stack, so a plain pop almost never has
/// anywhere to go. Back is a tab's idea instead.
extension WorkspaceBack on BuildContext {
  /// Go back, in this order:
  ///
  /// 1. close a screen pushed on top within the tab (a form, say);
  /// 2. step back through the tab's own history;
  /// 3. return to the tab or section this tab was opened from - the ER
  ///    portal a chart was opened from, where it was left;
  /// 4. go to [fallback], the screen's own "up", when the tab came from a
  ///    link or a restart and so was opened from nothing.
  /// Whether [goBack] would go back rather than up to its fallback: a screen
  /// pushed within the tab, the tab's history, or what it was opened from.
  /// A chart that is the first page of its tab has none, and shows no arrow.
  ///
  /// Reactive to the tabs when read inside an Obx.
  bool get canGoBack {
    // The tabs first, so an Obx around this always reads them.
    final viaTabs = Get.isRegistered<TabsController>() &&
        Get.find<TabsController>().canGoBack;
    return viaTabs || (GoRouter.maybeOf(this)?.canPop() ?? false);
  }

  void goBack({required String fallback}) {
    if (canPop()) {
      pop();
      return;
    }
    if (Get.isRegistered<TabsController>() &&
        Get.find<TabsController>().back()) {
      return;
    }
    go(fallback);
  }
}
