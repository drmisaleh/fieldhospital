import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../../../../data/models/lab_models.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/patient_allergy.dart';
import '../../../../data/models/vital_entry.dart';
import '../../../../data/services/database_service.dart';
import '../../../../data/services/smart_tools/smart_link_resolver.dart';
import '../../auth/controllers/auth_controller.dart';
import '../controllers/patient_controller.dart';

/// The live patient context behind `@VITALS@`, `@LABS_TABLE@` and the other
/// tokens, for any widget that hosts a composer.
///
/// Vitals are already in memory on the patient controller; results are not,
/// so they are subscribed to here rather than fetched when the menu is
/// opened — a clinician picking the token should not wait on a round trip,
/// and on a field link might not get one. The host calls [build] on each
/// frame it needs the context and [onChanged] tells it a rebuild is due.
class ComposerSmartLinkSource {
  ComposerSmartLinkSource({
    required DatabaseService db,
    required this.patientId,
    required VoidCallback onChanged,
  }) {
    _labs = db
        .getLabResultsForPatientStream(patientId)
        .listen(
          (results) {
            _recentLabs = results;
            onChanged();
          },
          onError: (_) {
            // A note is still writable without its results. The token says
            // there are none rather than the host failing to open.
          },
        );
    _allergyRows = db
        .getPatientAllergiesStream(patientId)
        .listen(
          (rows) {
            _allergies = rows;
            onChanged();
          },
          onError: (_) {
            // Without the rows @ALLERGIES@ falls back to the summary text on
            // the patient, which says as much as the rows do.
          },
        );
  }

  final String patientId;
  StreamSubscription<List<LabResult>>? _labs;
  List<LabResult> _recentLabs = const [];
  StreamSubscription<List<PatientAllergy>>? _allergyRows;
  List<PatientAllergy>? _allergies;

  SmartLinkContext build() {
    Patient? patient;
    VitalEntry? vitals;
    String? clinicianName;
    var recentVitals = const <VitalEntry>[];

    if (Get.isRegistered<PatientController>()) {
      final patientCtrl = Get.find<PatientController>();
      patient = patientCtrl.patientsById[patientId];
      try {
        recentVitals = patientCtrl.allVitals
            .where((v) => v.patientId == patientId)
            .toList();
        vitals = recentVitals.firstOrNull;
      } catch (_) {}
    }

    if (Get.isRegistered<AuthController>()) {
      clinicianName = Get.find<AuthController>().user.value?.name;
    }

    final allergies = _allergies;
    return SmartLinkContext(
      patient: patient,
      latestVitals: vitals,
      recentVitals: recentVitals,
      recentLabs: _recentLabs,
      allergyProfile: patient == null || allergies == null
          ? null
          : PatientAllergyProfile(
              status: patient.allergyStatus,
              highRisk: patient.allergyHighRisk,
              reviewedAt: patient.allergyReviewedAt,
              reviewedByName: patient.allergyReviewedByName,
              entries: allergies,
            ),
      clinicianName: clinicianName,
    );
  }

  void dispose() {
    _labs?.cancel();
    _labs = null;
    _allergyRows?.cancel();
    _allergyRows = null;
  }
}
