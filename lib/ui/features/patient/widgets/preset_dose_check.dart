import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/preset_dose_guard.dart';
import '../../common/widgets/app_toast.dart';
import '../../workspace/widgets/patient_scope.dart';
import '../controllers/patient_controller.dart';
import '../views/clinical_plan_form_view.dart';

/// Whether [patient] may be given [drug]'s fixed adult dose from a one-tap
/// preset. When not, says why and opens the order form on medication, to be
/// prescribed by weight or otherwise: nothing is placed.
bool presetDoseAllowed(
  BuildContext context, {
  required Patient patient,
  required ClinicalService encounter,
  required String drug,
  Set<PresetCaution> cautions = const {},
}) {
  final refusal = adultPresetRefusal(
    patient: patient,
    now: DateTime.now(),
    weightKg: _latestWeightKg(patient.id),
    pregnant: Get.isRegistered<PatientController>() &&
        Get.find<PatientController>().hasCurrentPregnancy(patient.id),
    cautions: cautions,
  );
  if (refusal == null) return true;
  AppToast.warning(
    'Prescribe $drug on the form',
    'The preset was not placed: $refusal.',
    duration: const Duration(seconds: 5),
  );
  ClinicalPlanFormView.openOrders(
    context,
    encounterId: encounter.id,
    encounter: encounter,
    patient: patient,
    section: ActionCategory.medication,
  );
  return false;
}

/// The latest weight on the chart, when one is open for [patientId].
double? _latestWeightKg(String patientId) {
  try {
    final measured = PatientScope.sessionFor(patientId)
        .selectedPatientAnthropometrics
        .where((m) => m.weight != null)
        .toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return measured.isEmpty ? null : measured.first.weight;
  } catch (_) {
    // No chart open for this patient: no weight to go on, age still checked.
    return null;
  }
}
