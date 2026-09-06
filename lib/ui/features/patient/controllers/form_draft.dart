import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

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
class FormDraftStore {
  final Map<String, Map<String, Object?>> _byForm = {};

  /// Whether any form in this chart holds unsaved input. Drives the tab's
  /// unsaved-work marker and protects the chart from being evicted.
  final RxBool hasUnsavedDrafts = false.obs;

  /// Handle for one form. [formId] must identify the form *and* what it is
  /// editing — `'vitals:$encounterId'`, not `'vitals'` — so two encounters in
  /// one chart do not share a draft.
  FormDraft form(String formId) => FormDraft._(this, formId);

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
    _recompute();
  }

  /// Drop one form's draft — call after a successful save.
  void discard(String formId) {
    if (_byForm.remove(formId) != null) _recompute();
  }

  void discardAll() {
    if (_byForm.isEmpty) return;
    _byForm.clear();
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
