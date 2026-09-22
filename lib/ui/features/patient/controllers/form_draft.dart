import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import 'draft_persistence.dart';

/// In-progress form input belonging to one open chart.
///
/// Charts are not kept mounted — go_router renders one at a time, which is what
/// keeps `GoRouterState` honest about which patient an action targets. The
/// cost is that leaving a chart disposes its form widgets. This store is what
/// survives that: a clinician called away mid-note comes back to the text they
/// had typed. See `docs/patient-tabs-design.md` §3.8.
///
/// Lives on [PatientSessionController], so drafts are per patient and are
/// discarded with the chart when its tab closes.
///
/// Given a [scope] a draft also outlives the process — a browser refresh, a
/// crash, a flat battery — through [DraftPersistence]. Without one the store
/// is memory-only, which is what a transient or test store wants. Only
/// JSON-encodable values reach disk; see [DraftPersistence] for why, and for
/// why the lot is cleared on sign-out.
class FormDraftStore {
  /// Whose drafts these are on disk — the patient id, since the store is per
  /// chart. Null keeps everything in memory.
  final String? scope;

  final DraftPersistence _persistence;

  final Map<String, Map<String, Object?>> _byForm = {};

  /// Whether any form in this chart holds unsaved input. Drives the tab's
  /// unsaved-work marker and protects the chart from being evicted.
  final RxBool hasUnsavedDrafts = false.obs;

  FormDraftStore({this.scope, DraftPersistence? persistence})
      : _persistence = persistence ?? DraftPersistence.instance {
    _restore();
  }

  /// Handle for one form. [formId] must identify the form *and* what it is
  /// editing — `'vitals:$encounterId'`, not `'vitals'` — so two encounters in
  /// one chart do not share a draft.
  FormDraft form(String formId) => FormDraft._(this, formId);

  /// Pull back what the last run left behind. Synchronous, and done before any
  /// form can bind, so a restored draft is indistinguishable from one typed a
  /// moment ago — `bindText`'s "a loaded record wins" rule still decides.
  void _restore() {
    final s = scope;
    if (s == null) return;
    final stored = _persistence.read(s);
    if (stored.isEmpty) return;
    _byForm.addAll(stored);
    _recompute();
  }

  void _persist() {
    final s = scope;
    if (s != null) _persistence.write(s, _byForm);
  }

  Object? _read(String formId, String field) => _byForm[formId]?[field];

  void _write(String formId, String field, Object? value) {
    final isEmpty = value == null || (value is String && value.trim().isEmpty);
    final fields = _byForm[formId];
    if (isEmpty) {
      if (fields == null || !fields.containsKey(field)) return;
      fields.remove(field);
      if (fields.isEmpty) _byForm.remove(formId);
    } else {
      if (fields != null && fields[field] == value) return;
      (_byForm[formId] ??= {})[field] = value;
    }
    _persist();
    _recompute();
  }

  /// Drop one form's draft — call after a successful save.
  void discard(String formId) {
    if (_byForm.remove(formId) != null) {
      _persist();
      _recompute();
    }
  }

  void discardAll() {
    if (_byForm.isEmpty) return;
    _byForm.clear();
    final s = scope;
    if (s != null) _persistence.clear(s);
    _recompute();
  }

  bool isEmptyFor(String formId) => (_byForm[formId] ?? const {}).isEmpty;

  /// Forms currently holding input, for diagnostics and close prompts.
  Iterable<String> get pendingForms => _byForm.keys;

  void _recompute() {
    final pending = _byForm.isNotEmpty;
    if (hasUnsavedDrafts.value != pending) hasUnsavedDrafts.value = pending;
  }
}

/// A single form's slice of [FormDraftStore].
class FormDraft {
  final FormDraftStore _store;
  final String _formId;

  FormDraft._(this._store, this._formId);

  /// Restore [controller] from the draft and keep the draft in step with it.
  ///
  /// Call once, from `initState` — binding during `build` would attach a fresh
  /// listener on every frame. An existing value in [controller] wins, so
  /// loading a saved record is never overwritten by a stale draft.
  void bindText(String field, TextEditingController controller) {
    final saved = _store._read(_formId, field);
    if (saved is String && saved.isNotEmpty && controller.text.isEmpty) {
      controller.text = saved;
    }
    controller.addListener(() => _store._write(_formId, field, controller.text));
  }

  /// Read back a non-text field (a dropdown selection, a date).
  T? value<T>(String field) {
    final v = _store._read(_formId, field);
    return v is T ? v : null;
  }

  void setValue(String field, Object? value) =>
      _store._write(_formId, field, value);

  /// Drop this form's draft. Call on a successful save, so the chart stops
  /// reporting unsaved work.
  void discard() => _store.discard(_formId);

  bool get isEmpty => _store.isEmptyFor(_formId);
}
