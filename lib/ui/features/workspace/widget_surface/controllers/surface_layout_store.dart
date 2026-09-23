import 'dart:async';

import 'package:get/get.dart';

import '../../../../../data/models/surface_layout.dart';
import '../../../../../data/repositories/surface_layout_repository.dart';

/// Holds each surface's saved arrangement, and writes changes back without
/// making the caller wait.
///
/// Shaped after `DraftPersistence`
/// (lib/ui/features/patient/controllers/draft_persistence.dart): an abstract
/// class with a swappable [instance], a **synchronous** [read] over an in-memory
/// cache, and a debounced flush. The synchronous read is the important part — a
/// surface must be able to render on its first frame without awaiting anything.
///
/// Unlike drafts there is no `warmUp()` before `runApp`, because a fetch needs an
/// authenticated user and a surface key. [prime] takes its place, called for
/// every registered surface once the user is known.
abstract class SurfaceLayoutStore {
  /// Swapped in tests. Production code never assigns this.
  static SurfaceLayoutStore instance = RemoteSurfaceLayoutStore();

  /// Fetches [surfaceKey] into the cache. Safe to call repeatedly; a fetch
  /// already in flight is joined rather than duplicated.
  Future<void> prime(String surfaceKey);

  /// Whether [prime] has completed for [surfaceKey], successfully or not.
  bool isPrimed(String surfaceKey);

  /// The cached arrangement, or null for "not primed" **or** "no saved row".
  /// Callers distinguish those with [isPrimed].
  SurfaceLayout? read(String surfaceKey);

  /// Why the fetch failed, if it did. A surface with an error must not be
  /// edited: writing on top of a failed read would overwrite the real thing.
  Object? errorFor(String surfaceKey);

  /// Records [layout] immediately and schedules one write for it.
  void write(SurfaceLayout layout);

  /// Forgets the saved arrangement so the role default applies again.
  Future<void> reset(String surfaceKey);

  /// Whether anything is waiting to be written.
  ///
  /// Exists so that sign-out and badge-switch can skip [flush] entirely when
  /// there is nothing to send. Those paths are timed against a lock screen and a
  /// session swap, and an await that always costs a turn of the event loop —
  /// even one that resolves immediately — delays them for no reason.
  bool get hasPendingWrites;

  /// Sends any pending write now. Called when edit mode closes, and before the
  /// credentials go on sign-out.
  Future<void> flush();

  /// Drops everything cached. Called on user switch: on a shared tablet the
  /// next clinician must not inherit this one's arrangement.
  void clearAll();
}

/// The real store, over [SurfaceLayoutRepository].
class RemoteSurfaceLayoutStore implements SurfaceLayoutStore {
  /// Long enough that dragging a card through three positions is one write,
  /// short enough that closing the chart straight after an edit still saves.
  /// The same 400ms `SharedPreferencesDraftPersistence` settled on.
  static const Duration flushDelay = Duration(milliseconds: 400);

  final Map<String, SurfaceLayout> _cache = {};
  final Set<String> _primed = {};
  final Map<String, Object> _errors = {};
  final Map<String, Future<void>> _inFlight = {};

  final Map<String, SurfaceLayout> _pending = {};
  Timer? _flushTimer;
  Future<void> _writing = Future.value();

  SurfaceLayoutRepository? get _repo =>
      Get.isRegistered<SurfaceLayoutRepository>()
          ? Get.find<SurfaceLayoutRepository>()
          : null;

  @override
  bool get hasPendingWrites => _pending.isNotEmpty || _flushTimer != null;

  @override
  bool isPrimed(String surfaceKey) => _primed.contains(surfaceKey);

  @override
  SurfaceLayout? read(String surfaceKey) => _cache[surfaceKey];

  @override
  Object? errorFor(String surfaceKey) => _errors[surfaceKey];

  @override
  Future<void> prime(String surfaceKey) {
    final existing = _inFlight[surfaceKey];
    if (existing != null) return existing;

    final future = _fetch(surfaceKey);
    _inFlight[surfaceKey] = future;
    return future;
  }

  Future<void> _fetch(String surfaceKey) async {
    try {
      final repo = _repo;
      if (repo == null) {
        // No repository registered is a wiring problem, not a user-facing one,
        // and it must not read as "this clinician has no saved layout".
        _errors[surfaceKey] = StateError(
            'SurfaceLayoutRepository is not registered; cannot load a layout');
        return;
      }
      final loaded = await repo.get(surfaceKey);
      _errors.remove(surfaceKey);
      if (loaded != null) {
        _cache[surfaceKey] = loaded;
      } else {
        // Absent on the server means absent here, so a reset elsewhere is not
        // masked by a stale cache entry.
        _cache.remove(surfaceKey);
      }
    } catch (e) {
      _errors[surfaceKey] = e;
    } finally {
      _primed.add(surfaceKey);
      _inFlight.remove(surfaceKey);
    }
  }

  @override
  void write(SurfaceLayout layout) {
    // Optimistic: the cache is updated before the network is touched, so a
    // synchronous read straight after a drag sees the new arrangement.
    _cache[layout.surfaceKey] = layout;
    _primed.add(layout.surfaceKey);
    _errors.remove(layout.surfaceKey);
    _pending[layout.surfaceKey] = layout;

    _flushTimer?.cancel();
    _flushTimer = Timer(flushDelay, () {
      _flushTimer = null;
      _writing = _drain();
    });
  }

  Future<void> _drain() async {
    final repo = _repo;
    if (repo == null) return;
    // Drained by surface rather than one call per mutation: a burst of edits to
    // one surface collapses into a single upsert of its final state.
    final batch = Map<String, SurfaceLayout>.from(_pending);
    _pending.clear();
    for (final layout in batch.values) {
      try {
        await repo.save(layout);
      } catch (e) {
        _errors[layout.surfaceKey] = e;
      }
    }
  }

  @override
  Future<void> reset(String surfaceKey) async {
    // Drop the queued write first, or it would recreate the row we are deleting.
    _pending.remove(surfaceKey);
    _cache.remove(surfaceKey);
    _errors.remove(surfaceKey);
    await _repo?.reset(surfaceKey);
  }

  @override
  Future<void> flush() async {
    _flushTimer?.cancel();
    _flushTimer = null;
    await _writing;
    if (_pending.isNotEmpty) await _drain();
  }

  @override
  void clearAll() {
    _flushTimer?.cancel();
    _flushTimer = null;
    _pending.clear();
    _cache.clear();
    _primed.clear();
    _errors.clear();
    _inFlight.clear();
  }
}
