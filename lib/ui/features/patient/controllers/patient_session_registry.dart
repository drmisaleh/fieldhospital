import 'package:get/get.dart';

import 'patient_session_controller.dart';

/// Owns one [PatientSessionController] per open chart.
///
/// Exists to break what would otherwise be a dependency cycle: `TabsController`
/// decides which chart is focused, and [PatientController] needs to know which
/// session its legacy `selected*` shims should read. Both talk to this registry
/// instead of to each other. See `docs/patient-tabs-design.md` §3.4.
class PatientSessionRegistry extends GetxService {
  static const String _detachedTag = '__detached_patient_session__';

  /// Patient whose chart is focused, or null on a dashboard or portal screen.
  final RxnString currentPatientId = RxnString();

  /// Session for the focused chart, or a permanently empty one when no chart
  /// is focused.
  ///
  /// The empty fallback matters: a screen that reads `selected*` while no chart
  /// is open must see nothing, never the last patient looked at. Showing a
  /// stale patient is the failure mode this whole design exists to prevent.
  PatientSessionController get current {
    final id = currentPatientId.value;
    return id == null ? detached : session(id);
  }

  PatientSessionController get detached {
    if (!Get.isRegistered<PatientSessionController>(tag: _detachedTag)) {
      Get.put(
        PatientSessionController.detached(),
        tag: _detachedTag,
        permanent: true,
      );
    }
    return Get.find<PatientSessionController>(tag: _detachedTag);
  }

  /// The session for [patientId], creating and starting it if needed.
  PatientSessionController session(String patientId) {
    if (Get.isRegistered<PatientSessionController>(tag: patientId)) {
      return Get.find<PatientSessionController>(tag: patientId);
    }
    return Get.put(
      PatientSessionController(patientId: patientId),
      tag: patientId,
    );
  }

  bool has(String patientId) =>
      Get.isRegistered<PatientSessionController>(tag: patientId);

  /// Point the legacy shims at [patientId]. Null means no chart is focused.
  void focus(String? patientId) {
    if (currentPatientId.value == patientId) return;
    currentPatientId.value = patientId;
  }

  /// Dispose the session for [patientId], cancelling its Supabase streams.
  /// Called when a tab closes — without it, every chart ever opened would keep
  /// its subscriptions for the life of the session.
  void release(String patientId) {
    if (currentPatientId.value == patientId) currentPatientId.value = null;
    if (Get.isRegistered<PatientSessionController>(tag: patientId)) {
      Get.delete<PatientSessionController>(tag: patientId, force: true);
    }
  }
}
