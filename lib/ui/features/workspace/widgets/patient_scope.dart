import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../../patient/controllers/patient_session_controller.dart';
import '../../patient/controllers/patient_session_registry.dart';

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
  /// Throws in debug if the widget is not inside a chart.
  static PatientSessionController of(BuildContext context) {
    final session = maybeOf(context);
    assert(
      session != null,
      'PatientScope.of() was called outside a patient chart. Wrap the subtree '
      'in a PatientScope, or use maybeOf() if it can legitimately render '
      'without a patient.',
    );
    return session!;
  }

  /// As [of], but null when the widget is not inside a chart — for screens
  /// reachable both from a chart and from a portal.
  static PatientSessionController? maybeOf(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<PatientScope>();
    if (scope == null) return null;
    return Get.find<PatientSessionRegistry>().session(scope.patientId);
  }

  /// The patient this subtree belongs to, without resolving a session.
  static String? patientIdOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PatientScope>()?.patientId;

  @override
  bool updateShouldNotify(PatientScope oldWidget) =>
      oldWidget.patientId != patientId;
}
