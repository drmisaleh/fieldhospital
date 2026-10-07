import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Disk backing for `FormDraftStore`, so a half-written note survives more
/// than a tab switch.
///
/// The in-memory store already carries a draft across leaving a chart. What it
/// cannot survive is the process going away — a browser refresh, a crash, a
/// tablet running out of battery mid-observation. In a field hospital that is
/// the likelier way to lose the typing, so the draft is mirrored to disk.
///
/// Reads are synchronous by design. `FormDraftStore` restores a draft in its
/// constructor, before any form binds a controller, and an async read there
/// would race the form that is about to ask for it. Everything is therefore
/// loaded once into memory by [warmUp] at boot; stores read that, and writes
/// update it immediately and reach disk on a debounce.
///
/// ## What is persisted
///
/// Only JSON-encodable values. Text bound through `FormDraft.bindText` always
/// qualifies, and that is the bulk of what a clinician types. A value put
/// through `FormDraft.setValue` is persisted only if it survives [jsonEncode];
/// one that does not (a DateTime, a Set, a model object) stays in memory and
/// is lost to a restart, without a word. So a form that wants its draft back
/// after a restart writes JSON: `clinical_plan_form` keeps its staged orders
/// as their maps, its choices by name and its dates as ISO text.
///
/// ## Patient data on disk
///
/// A draft is clinical text about a named patient, held in plain
/// SharedPreferences. On a shared device that outlives the person who typed
/// it, so [clearAll] runs on sign-out and on a user switch. See
/// `docs/shared-device-auth-design.md`.
abstract class DraftPersistence {
  /// The instance stores use. Swapped in tests.
  static DraftPersistence instance = SharedPreferencesDraftPersistence();

  /// Load everything into memory. Call once, before `runApp`.
  Future<void> warmUp();

  /// This scope's drafts, as `{formId: {field: value}}`. Synchronous: callers
  /// restore during construction.
  Map<String, Map<String, Object?>> read(String scope);

  /// Replace this scope's drafts. Returns once the write is queued, not once
  /// it has landed.
  void write(String scope, Map<String, Map<String, Object?>> forms);

  /// Forget one scope — one patient's chart closing for good.
  void clear(String scope);

  /// Forget every scope. Sign-out, and switching to another user on a shared
  /// device.
  Future<void> clearAll();
}

/// [DraftPersistence] over SharedPreferences, which the app already depends on
/// for device settings and the login screen.
class SharedPreferencesDraftPersistence implements DraftPersistence {
  static const _prefix = 'formdraft.v1.';

  /// Long enough that a burst of typing is one write, short enough that a
  /// crash loses at most a phrase.
  static const _flushDelay = Duration(milliseconds: 400);

  final Map<String, Map<String, Map<String, Object?>>> _cache = {};
  final Set<String> _dirty = {};
  Timer? _flushTimer;
  SharedPreferences? _prefs;

  /// Whether [warmUp] reached the disk. Until it has there is nothing to write
  /// back to, so writes stay in memory and schedule no flush — which is also
  /// what a widget test needs, a pending timer being enough to fail one.
  bool _ready = false;

  @override
  Future<void> warmUp() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _prefs = prefs;
      _ready = true;
      for (final key in prefs.getKeys()) {
        if (!key.startsWith(_prefix)) continue;
        final raw = prefs.getString(key);
        if (raw == null) continue;
        final decoded = _decode(raw);
        if (decoded != null) _cache[key.substring(_prefix.length)] = decoded;
      }
    } catch (e) {
      // A draft store that cannot reach disk still works in memory, which is
      // what the app did before this existed. Losing drafts on a crash is
      // worth strictly less than refusing to start.
      debugPrint('Draft persistence unavailable, drafts stay in memory: $e');
    }
  }

  Map<String, Map<String, Object?>>? _decode(String raw) {
    try {
      final json = jsonDecode(raw);
      if (json is! Map) return null;
      final out = <String, Map<String, Object?>>{};
      for (final entry in json.entries) {
        final fields = entry.value;
        if (fields is! Map) continue;
        out[entry.key as String] = {
          for (final f in fields.entries) f.key as String: f.value as Object?,
        };
      }
      return out;
    } catch (_) {
      // Corrupt, or written by an older shape: drop it rather than fail a boot.
      return null;
    }
  }

  @override
  Map<String, Map<String, Object?>> read(String scope) {
    final forms = _cache[scope];
    if (forms == null) return {};
    return {
      for (final e in forms.entries) e.key: Map<String, Object?>.of(e.value),
    };
  }

  @override
  void write(String scope, Map<String, Map<String, Object?>> forms) {
    final safe = jsonSafeForms(forms);
    if (safe.isEmpty) {
      _cache.remove(scope);
    } else {
      _cache[scope] = safe;
    }
    _dirty.add(scope);
    _scheduleFlush();
  }

  @override
  void clear(String scope) {
    _cache.remove(scope);
    _dirty.add(scope);
    _scheduleFlush();
  }

  @override
  Future<void> clearAll() async {
    _flushTimer?.cancel();
    _flushTimer = null;
    _cache.clear();
    _dirty.clear();
    if (!_ready) return;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      for (final key in prefs.getKeys().toList()) {
        if (key.startsWith(_prefix)) await prefs.remove(key);
      }
    } catch (e) {
      debugPrint('Could not clear persisted drafts: $e');
    }
  }

  void _scheduleFlush() {
    if (!_ready) return;
    _flushTimer?.cancel();
    _flushTimer = Timer(_flushDelay, () => unawaited(flush()));
  }

  /// Write pending scopes out now. Exposed for tests and for a deliberate
  /// flush before the app is torn down.
  Future<void> flush() async {
    if (_dirty.isEmpty) return;
    final scopes = _dirty.toList();
    _dirty.clear();
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      _prefs = prefs;
      for (final scope in scopes) {
        final key = '$_prefix$scope';
        final forms = _cache[scope];
        if (forms == null || forms.isEmpty) {
          await prefs.remove(key);
        } else {
          await prefs.setString(key, jsonEncode(forms));
        }
      }
    } catch (e) {
      debugPrint('Could not persist drafts: $e');
    }
  }

  /// [forms] with every value that will not round-trip through JSON dropped,
  /// and any form left with no fields dropped with it.
  static Map<String, Map<String, Object?>> jsonSafeForms(
    Map<String, Map<String, Object?>> forms,
  ) {
    final safe = <String, Map<String, Object?>>{};
    for (final form in forms.entries) {
      final fields = <String, Object?>{};
      for (final field in form.value.entries) {
        if (isJsonSafe(field.value)) fields[field.key] = field.value;
      }
      if (fields.isNotEmpty) safe[form.key] = fields;
    }
    return safe;
  }

  /// Whether [value] round-trips through JSON. Anything else stays in memory.
  static bool isJsonSafe(Object? value) {
    if (value == null || value is String || value is num || value is bool) {
      return true;
    }
    if (value is List) return value.every(isJsonSafe);
    if (value is Map) {
      return value.keys.every((k) => k is String) &&
          value.values.every(isJsonSafe);
    }
    return false;
  }
}

/// [DraftPersistence] for tests: the same semantics, without the disk.
class InMemoryDraftPersistence implements DraftPersistence {
  final Map<String, Map<String, Map<String, Object?>>> store = {};

  @override
  Future<void> warmUp() async {}

  @override
  Map<String, Map<String, Object?>> read(String scope) {
    final forms = store[scope];
    if (forms == null) return {};
    return {
      for (final e in forms.entries) e.key: Map<String, Object?>.of(e.value),
    };
  }

  @override
  void write(String scope, Map<String, Map<String, Object?>> forms) {
    final safe = SharedPreferencesDraftPersistence.jsonSafeForms(forms);
    if (safe.isEmpty) {
      store.remove(scope);
    } else {
      store[scope] = safe;
    }
  }

  @override
  void clear(String scope) => store.remove(scope);

  @override
  Future<void> clearAll() async => store.clear();
}
