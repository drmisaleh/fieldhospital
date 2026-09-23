import 'package:get/get.dart';

import '../../../auth/controllers/auth_controller.dart';
import '../models/surface_widget.dart';
import 'surface_layout_store.dart';

/// Fetches every registered surface's saved arrangement as soon as there is a
/// user to fetch one for, and forgets them all when that user changes.
///
/// Why eagerly: a surface renders its role default on the first frame and swaps
/// in the saved arrangement when the fetch lands. Priming at sign-in means the
/// cache is normally already warm by the time a chart is opened, so in practice
/// there is no swap and no reflow at all.
///
/// Why the clearing lives here rather than only in the sign-out path: a
/// shared-device badge switch adopts a new session directly, so the user changes
/// from A to B without ever passing through null. Watching the user itself is
/// the only thing that catches that. The *flush* still has to happen in the
/// sign-out and switch paths, before the credentials go — a watcher fires after
/// the change, which is too late to write under the outgoing clinician's token.
class SurfaceLayoutPrimer extends GetxService {
  Worker? _watcher;
  String? _primedFor;

  @override
  void onInit() {
    super.onInit();
    if (!Get.isRegistered<AuthController>()) return;
    final auth = Get.find<AuthController>();
    _watcher = ever(auth.user, (_) => _onUserChanged(auth));
    _onUserChanged(auth);
  }

  @override
  void onClose() {
    _watcher?.dispose();
    super.onClose();
  }

  void _onUserChanged(AuthController auth) {
    final uid = auth.user.value?.uid;
    if (uid == _primedFor) return;
    _primedFor = uid;

    // Unconditional: on a shared tablet the incoming clinician must not inherit
    // a cache entry, and on sign-out nothing should be left behind on the device.
    SurfaceLayoutStore.instance.clearAll();

    if (uid == null) return;
    for (final registry in SurfaceRegistries.all) {
      // Fire and forget. A failure is recorded on the store and surfaces as the
      // degraded notice when someone opens that screen; there is nothing useful
      // to say about it at sign-in.
      SurfaceLayoutStore.instance.prime(registry.surfaceKey);
    }
  }
}
