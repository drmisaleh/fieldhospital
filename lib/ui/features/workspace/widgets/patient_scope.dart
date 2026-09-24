import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../../patient/controllers/patient_session_controller.dart';
import '../../patient/controllers/patient_session_registry.dart';
import '../../patient/controllers/medication_controller.dart';

/// Marks the subtree that belongs to one patient's chart, and hands widgets in
/// it that chart's [PatientSessionController].
///
/// This is the migration target for the `selected*` call sites still reading
/// the shims on `PatientController` — see docs/patient-tabs-design.md §4
/// Stage 4. The difference matters beyond tidiness: a shim resolves to
/// *whichever chart is focused*, whereas `PatientScope.of` resolves to the
/// chart the widget actually sits inside. Once background charts stay mounted,
/// only the latter is safe.
class PatientScope extends InheritedWidget {
  final String patientId;

  const PatientScope({
    super.key,
    required this.patientId,
    required super.child,
  });

  /// The session for the chart this widget belongs to.
  /// Falls back to the focused chart session when outside an explicit PatientScope
  /// (e.g. inside dialogs, modals, or during route transitions).
  static PatientSessionController of(BuildContext context) {
    final session = maybeOf(context);
    if (session != null) return session;
    if (Get.isRegistered<PatientSessionRegistry>()) {
      return Get.find<PatientSessionRegistry>().current;
    }
    throw FlutterError(
      'PatientScope.of() was called outside a patient chart and no PatientSessionRegistry is registered.',
    );
  }

  /// As [of], but null when the widget is not inside a chart — for screens
  /// reachable both from a chart and from a portal.
  static PatientSessionController? maybeOf(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<PatientScope>();
    if (scope == null) return null;
    return Get.find<PatientSessionRegistry>().session(scope.patientId);
  }

  /// The chart this widget sits in, falling back to the focused chart.
  ///
  /// For screens that can legitimately render before their patient is known —
  /// an encounter route names only an encounter, and the encounter list that
  /// resolves it to a patient may still be loading. The fallback is the
  /// registry's current session, which is the detached one when nothing is
  /// focused; that still serves encounter-scoped streams, so the screen shows
  /// its data either way. Prefer [of] anywhere the patient is known up front.
  static PatientSessionController sessionOrFocused(BuildContext context) =>
      maybeOf(context) ?? Get.find<PatientSessionRegistry>().current;

  /// The session for [patientId], resolved without touching the widget tree.
  ///
  /// For dialogs: `showDialog` defaults to the root navigator, which sits
  /// *above* the workspace shell, so a dialog's context has no PatientScope
  /// ancestor and [of] would fail there. Dialogs already receive the patient
  /// they are about, so they resolve their chart by id instead.
  static PatientSessionController sessionFor(String patientId) =>
      Get.find<PatientSessionRegistry>().session(patientId);

  /// This chart's medications.
  ///
  /// Resolved the same way the rest of the chart is, so the drug chart on
  /// screen belongs to the patient the widget is under. A single global
  /// controller meant the second chart opened rebound it and the first then
  /// showed the wrong patient's medications.
  static MedicationController medicationsOf(BuildContext context) =>
      sessionOrFocused(context).medications;

  /// Medications for [patientId], for dialogs with no scope above them.
  static MedicationController medicationsFor(String patientId) =>
      sessionFor(patientId).medications;

  /// The patient this subtree belongs to, without resolving a session.
  static String? patientIdOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PatientScope>()?.patientId;

  @override
  bool updateShouldNotify(PatientScope oldWidget) =>
      oldWidget.patientId != patientId;
}
