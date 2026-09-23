import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../../../../../data/models/surface_layout.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../models/surface_reconciliation.dart';
import '../models/surface_widget.dart';
import 'surface_layout_store.dart';

/// Owns one surface's arrangement for the signed-in user.
///
/// Deliberately free of the surface's argument type: it holds
/// [SurfaceRegistryMeta], so nothing about resolving, reconciling or saving a
/// layout needs to know what a given surface hands its widget bodies.
///
/// One per surface, `Get.put(..., tag: surfaceKey)`, created by the widget that
/// hosts the surface rather than in `initial_binding` — surfaces come and go, and
/// only the store is app-wide.
///
/// Two rules from .agents/AGENTS.md are load-bearing here and are why the methods
/// are shaped as they are:
///
///  - No mutating method may be called from inside an `Obx` builder. Reconciling
///    on load therefore happens in [onInit] and in a post-frame callback, never
///    while building.
///  - Nothing here touches the host page's streams, so the surface's own `Obx`
///    rebuilds independently of a vitals or orders tick.
class SurfaceLayoutController extends GetxController {
  final SurfaceRegistryMeta registry;

  SurfaceLayoutController(this.registry);

  /// The arrangement to render. Never null, and never empty on a surface with
  /// any default — a screen must not be blank while a fetch is in flight.
  final Rx<SurfaceLayout> layout = SurfaceLayout.empty('').obs;

  /// True while showing a default rather than something the user saved. Drives
  /// the notice when it is true *because* the fetch failed.
  final RxBool usingRoleDefault = true.obs;

  /// Why the saved arrangement could not be read.
  ///
  /// While this is set, editing is refused. That is the important part: an edit
  /// applied on top of a failed read would upsert over the arrangement the user
  /// actually has and destroy it.
  final Rx<Object?> loadError = Rx<Object?>(null);

  /// Widgets appended by reconciliation this session, for a one-time notice.
  final RxList<String> newWidgetIds = <String>[].obs;

  /// Set when a saved row came from a newer build and was ignored. Editing is
  /// refused for this too, for the same reason.
  final RxBool sawNewerSchema = false.obs;

  Worker? _userWatcher;

  AuthController? get _auth =>
      Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;

  SurfaceLayoutStore get _store => SurfaceLayoutStore.instance;

  String? get _roleId => _auth?.user.value?.role;

  /// Whether the arrangement may be changed right now.
  ///
  /// False while a read has failed or was ignored: there is a real saved layout
  /// on the server that this session cannot see, and writing would replace it.
  bool get canEdit => loadError.value == null && !sawNewerSchema.value;

  /// The default this user would get with nothing saved.
  List<SurfacePlacement> get roleDefault => registry.defaultFor(_roleId);

  @override
  void onInit() {
    super.onInit();
    // Render something complete and correct immediately, from the role default.
    // A surface must never show a spinner where its content used to be.
    _applyResolved(saved: null);
    _adoptStoreState();

    if (!_store.isPrimed(registry.surfaceKey)) {
      // Fetch, then swap in a post-frame callback rather than from a builder.
      _store.prime(registry.surfaceKey).then((_) {
        if (isClosed) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (isClosed) return;
          _adoptStoreState();
        });
      });
    }

    // On a shared tablet a badge switch swaps the user without ever passing
    // through null, so watching here is not redundant with the sign-out path:
    // it is the only thing that catches A -> B while a chart is open.
    final auth = _auth;
    if (auth != null) {
      _userWatcher = ever(auth.user, (_) => onUserChanged());
    }
  }

  @override
  void onClose() {
    _userWatcher?.dispose();
    super.onClose();
  }

  /// Re-resolves for whoever is signed in now.
  void onUserChanged() {
    newWidgetIds.clear();
    sawNewerSchema.value = false;
    loadError.value = null;
    _applyResolved(saved: null);
    if (_store.isPrimed(registry.surfaceKey)) {
      _adoptStoreState();
    } else {
      _store.prime(registry.surfaceKey).then((_) {
        if (isClosed) return;
        _adoptStoreState();
      });
    }
  }

  /// Retries a failed read.
  Future<void> retry() async {
    loadError.value = null;
    await _store.prime(registry.surfaceKey);
    if (isClosed) return;
    _adoptStoreState();
  }

  void dismissNewWidgetNotice() {
    if (newWidgetIds.isEmpty) return;
    newWidgetIds.clear();
    // The ledger was already written by reconciliation; this only closes the
    // notice, so there is nothing further to save.
  }

  /// Reads whatever the store currently holds and reconciles it.
  void _adoptStoreState() {
    final key = registry.surfaceKey;
    final error = _store.errorFor(key);
    if (error != null) {
      loadError.value = error;
      usingRoleDefault.value = true;
      _applyResolved(saved: null, write: false);
      return;
    }
    if (!_store.isPrimed(key)) return;
    loadError.value = null;
    _applyResolved(saved: _store.read(key));
  }

  /// Resolves, reconciles and publishes an arrangement.
  void _applyResolved({required SurfaceLayout? saved, bool write = true}) {
    final result = reconcileSurfaceLayout(
      registry: registry,
      roleDefault: roleDefault,
      saved: saved,
    );

    layout.value = result.layout;
    usingRoleDefault.value = saved == null || result.ignoredNewerSchema;
    sawNewerSchema.value = result.ignoredNewerSchema;
    if (result.newWidgetIds.isNotEmpty) {
      newWidgetIds.assignAll(result.newWidgetIds);
    }

    // Only write back a change to something the user actually saved, and never
    // over a row this build could not read.
    if (write && result.changed && !result.ignoredNewerSchema && canEdit) {
      _store.write(result.layout);
    }
  }
}
