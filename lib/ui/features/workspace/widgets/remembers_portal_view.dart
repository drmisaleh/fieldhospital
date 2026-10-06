import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';

import '../controllers/tabs_controller.dart';
import '../models/portal_tab_memory.dart';
import '../models/workspace_portal.dart';

/// For a portal screen's State: the search text and scroll positions its tab
/// keeps while the clinician is elsewhere.
///
/// Switching tabs re-navigates, so the portal's State is rebuilt from scratch
/// each time it comes back to the front. Its filters come back from the URL;
/// this brings back the rest. See [PortalTabMemory].
mixin RemembersPortalView<T extends StatefulWidget> on State<T> {
  PortalTabMemory? _memory;
  final Map<String, ScrollController> _scrolls = {};

  /// This portal tab's memory. Resolved from the route, so read it from
  /// didChangeDependencies or build, never initState. Outside a portal
  /// route (a widget test, say) it is a fresh memory nobody else sees.
  PortalTabMemory get portalMemory => _memory ??= _resolve();

  PortalTabMemory _resolve() {
    String? location;
    try {
      location = GoRouterState.of(context).uri.toString();
    } catch (_) {
      // Not under a route.
    }
    final key = location == null ? null : WorkspacePortal.keyFor(location);
    if (key == null || !Get.isRegistered<TabsController>()) {
      return PortalTabMemory();
    }
    return Get.find<TabsController>().portalMemory(key);
  }

  /// A scroll controller that starts where this tab's scrollable [id] was
  /// left and keeps the place as it moves. One per scrollable; disposed with
  /// the State.
  ///
  /// A portal's rows often arrive over a stream a frame or two after it
  /// opens, and until they do the list is too short to reach where it was
  /// left: the position is clamped short of it. That is not the clinician
  /// moving, so it is not recorded; the place is taken up once the list is
  /// long enough, or dropped the moment the clinician scrolls.
  ScrollController rememberedScroll(String id) =>
      _scrolls.putIfAbsent(id, () {
        final memory = portalMemory;
        final remembered = memory.offset(id);
        final controller = ScrollController(initialScrollOffset: remembered);
        var restoring = remembered > 0;

        void settle(Duration _) {
          if (!mounted || !restoring) return;
          if (controller.positions.length == 1 &&
              controller.position.maxScrollExtent >= remembered) {
            restoring = false;
            if ((controller.offset - remembered).abs() > 1) {
              controller.jumpTo(remembered);
            }
            return;
          }
          // Waits for the next frame something else asks for; scheduling
          // this callback does not itself ask for one.
          WidgetsBinding.instance.addPostFrameCallback(settle);
        }

        if (restoring) WidgetsBinding.instance.addPostFrameCallback(settle);
        controller.addListener(() {
          if (controller.positions.length != 1) return;
          final position = controller.position;
          if (restoring) {
            if (position.userScrollDirection == ScrollDirection.idle) return;
            restoring = false;
          }
          memory.setOffset(id, position.pixels);
        });
        return controller;
      });

  @override
  void dispose() {
    for (final controller in _scrolls.values) {
      controller.dispose();
    }
    super.dispose();
  }
}
