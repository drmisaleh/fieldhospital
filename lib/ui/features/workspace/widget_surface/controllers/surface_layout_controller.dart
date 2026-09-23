import 'dart:async';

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

  /// Whether the clinician is rearranging the surface.
  ///
  /// On the controller rather than in the host widget's `State` on purpose: the
  /// encounter chart rebuilds on every vitals, orders and administrations tick,
  /// and edit mode must not be dropped mid-drag by an unrelated stream.
  final RxBool editMode = false.obs;

  /// Columns the surface last measured for itself.
  ///
  /// Editing is refused below eight. Spans authored at four columns would be
  /// written in quarters, silently flattening the arrangement the clinician made
  /// on a desktop — and a phone is not where a layout gets rearranged.
  final RxInt columnCount = kSurfaceColumns.obs;

  /// The last thing removed, for a single step of undo.
  ///
  /// One level, not a stack: nothing else in this app has an undo history, and
  /// inventing one here for a reversible cosmetic change would be scope creep.
  /// After edit mode closes, the gallery is how something comes back.
  final Rx<({int index, SurfacePlacement placement})?> lastRemoved =
      Rx<({int index, SurfacePlacement placement})?>(null);

  /// A placement to draw attention to, briefly, after it is added.
  ///
  /// A card appearing silently at the bottom of a long surface is a card the
  /// clinician does not find. Cleared on a timer rather than left on, because a
  /// permanent highlight stops meaning anything.
  final Rx<String?> highlightedPlacementKey = Rx<String?>(null);

  Timer? _highlightTimer;

  Worker? _userWatcher;

  AuthController? get _auth =>
      Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;

  SurfaceLayoutStore get _store => SurfaceLayoutStore.instance;

  String? get _roleId => _auth?.user.value?.role;

  /// Whether the arrangement may be changed right now.
  ///
  /// False while a read has failed or was ignored: there is a real saved layout
  /// on the server that this session cannot see, and writing would replace it.
  bool get canEdit =>
      loadError.value == null &&
      !sawNewerSchema.value &&
      columnCount.value >= 8;

  /// Why editing is unavailable, for a tooltip. Null when it is available.
  String? get editBlockedReason {
    if (loadError.value != null) {
      return 'Your saved arrangement could not be loaded, so changes cannot be '
          'saved yet';
    }
    if (sawNewerSchema.value) {
      return 'This was arranged by a newer version of the app';
    }
    if (columnCount.value < 8) {
      return 'Customise this view on a larger screen';
    }
    return null;
  }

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
    _highlightTimer?.cancel();
    super.onClose();
  }

  void _highlight(String placementKey) {
    _highlightTimer?.cancel();
    highlightedPlacementKey.value = placementKey;
    _highlightTimer = Timer(const Duration(milliseconds: 1600), () {
      _highlightTimer = null;
      if (!isClosed) highlightedPlacementKey.value = null;
    });
  }

  /// Widgets that could be added, for the gallery.
  ///
  /// Everything registered, including what is already placed — the gallery says
  /// which rather than hiding them, so a clinician looking for a card they think
  /// they lost is told it is already there.
  List<SurfaceWidgetMeta> get galleryCandidates => registry.metas;

  /// Whether [widgetId] is currently on the surface.
  bool isPlaced(String widgetId) =>
      layout.value.placements.any((p) => p.widgetId == widgetId);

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

  /// Records the columns the surface is rendering at.
  ///
  /// Called from a post-frame callback rather than during layout: it is observed,
  /// and setting an observable while the frame that measured it is still being
  /// built is what .agents/AGENTS.md forbids.
  void reportColumnCount(int columns) {
    if (columnCount.value == columns) return;
    columnCount.value = columns;
    // Leaving edit mode on when it is no longer permitted would leave drag
    // handles on a screen too narrow to use them.
    if (!canEdit) editMode.value = false;
  }

  void enterEdit() {
    // A no-op rather than an error: the button is disabled, and a caller that
    // slips through must not be able to start editing on top of a failed read.
    if (!canEdit) return;
    lastRemoved.value = null;
    editMode.value = true;
  }

  Future<void> exitEdit() async {
    editMode.value = false;
    lastRemoved.value = null;
    // Send now rather than waiting out the debounce: the clinician has finished,
    // and the next thing they do may be to close the chart.
    await _store.flush();
  }

  /// Moves the placement at [from] so it sits at [to].
  ///
  /// Insert, not swap — the same choice the workspace tab strip made. Swapping
  /// moves a card the clinician did not touch.
  void move(int from, int to) {
    if (!canEdit) return;
    final placements = List<SurfacePlacement>.from(layout.value.placements);
    if (from < 0 || from >= placements.length) return;
    if (to < 0 || to > placements.length) return;

    final moving = placements.removeAt(from);
    placements.insert(to > from ? to - 1 : to, moving);
    _commit(placements);
  }

  void setColSpan(int index, int span) {
    if (!canEdit) return;
    final placements = List<SurfacePlacement>.from(layout.value.placements);
    if (index < 0 || index >= placements.length) return;
    final meta = registry.metaById(placements[index].widgetId);
    if (meta == null) return;
    // A pinned widget owns its row; letting it be narrowed is how a neighbour
    // ends up beside an allergy band.
    if (meta.pinnedFirst) return;
    placements[index] = placements[index].copyWith(
      colSpan: meta.clampColSpan(span),
    );
    _commit(placements);
  }

  void setRowSpan(int index, int span) {
    if (!canEdit) return;
    final placements = List<SurfacePlacement>.from(layout.value.placements);
    if (index < 0 || index >= placements.length) return;
    final meta = registry.metaById(placements[index].widgetId);
    if (meta == null) return;
    placements[index] = placements[index].copyWith(
      rowSpan: meta.clampRowSpan(span),
    );
    _commit(placements);
  }

  /// Takes a widget off the surface.
  ///
  /// Refused for a widget marked non-removable, and asserted in debug — a caller
  /// offering that control at all is a bug worth failing loudly for, because the
  /// widgets in question are the ones carrying allergies and open orders.
  void remove(int index) {
    if (!canEdit) return;
    final placements = List<SurfacePlacement>.from(layout.value.placements);
    if (index < 0 || index >= placements.length) return;
    final placement = placements[index];
    final meta = registry.metaById(placement.widgetId);
    assert(
      meta == null || meta.removable,
      'refused to remove ${placement.widgetId}: it is marked non-removable, so '
      'nothing should have offered a control to remove it',
    );
    if (meta != null && !meta.removable) return;

    placements.removeAt(index);
    lastRemoved.value = (index: index, placement: placement);
    _commit(
      placements,
      removedIds: {...layout.value.removedIds, placement.widgetId},
    );
  }

  /// Puts the last removed widget back where it was, at the size it was.
  void undoRemove() {
    if (!canEdit) return;
    final last = lastRemoved.value;
    if (last == null) return;

    final placements = List<SurfacePlacement>.from(layout.value.placements);
    final at = last.index.clamp(0, placements.length);
    placements.insert(at, last.placement);
    lastRemoved.value = null;
    _commit(
      placements,
      removedIds: {...layout.value.removedIds}..remove(last.placement.widgetId),
    );
  }

  /// Adds [widgetId] to the end of the surface.
  ///
  /// At the end rather than back where it used to be: a remembered index means
  /// nothing after other cards have moved.
  void add(String widgetId) {
    if (!canEdit) return;
    final meta = registry.metaById(widgetId);
    if (meta == null) return;

    final placements = List<SurfacePlacement>.from(layout.value.placements);
    if (!meta.repeatable &&
        placements.any((p) => p.widgetId == widgetId)) {
      return;
    }
    final added = meta.defaultPlacement(
      instanceId: meta.repeatable
          ? DateTime.now().microsecondsSinceEpoch.toString()
          : null,
    );
    placements.add(added);
    lastRemoved.value = null;
    _highlight(added.placementKey);
    _commit(
      placements,
      removedIds: {...layout.value.removedIds}..remove(widgetId),
      // Adding something back means it has been seen, so it is never announced
      // as new later on.
      seenIds: {...layout.value.seenIds, widgetId},
    );
  }

  /// Forgets this user's arrangement so the role default applies again.
  ///
  /// Deletes the row rather than writing a copy of the default: a copy would
  /// freeze today's default, and the clinician would never receive a later
  /// improvement to it.
  Future<void> resetToRoleDefault() async {
    if (!canEdit) return;
    lastRemoved.value = null;
    await _store.reset(registry.surfaceKey);
    if (isClosed) return;
    _applyResolved(saved: null, write: false);
  }

  /// Publishes a changed arrangement and schedules one write for it.
  void _commit(
    List<SurfacePlacement> placements, {
    Set<String>? removedIds,
    Set<String>? seenIds,
  }) {
    final next = layout.value.copyWith(
      placements: List.unmodifiable(placements),
      removedIds: Set.unmodifiable(removedIds ?? layout.value.removedIds),
      seenIds: Set.unmodifiable(seenIds ?? layout.value.seenIds),
    );
    layout.value = next;
    usingRoleDefault.value = false;
    // Optimistic, then debounced: the arrangement on screen changes now, and a
    // burst of drags becomes one upsert.
    _store.write(next);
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
