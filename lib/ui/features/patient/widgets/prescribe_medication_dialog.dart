import 'package:flutter/material.dart';
import '../../../../data/models/medication_models.dart';
import 'unified_medication_form_dialog.dart';

class PrescribeMedicationDialog extends StatelessWidget {
  final String patientId;
  final String encounterId;
  final String planId;
  final String? diagnosisId;
  final double? patientWeightKg;
  final bool isErEncounter;
  final Function(MedicationOrder) onPrescribed;

  const PrescribeMedicationDialog({
    super.key,
    required this.patientId,
    required this.encounterId,
    required this.planId,
    this.diagnosisId,
    this.patientWeightKg,
    this.isErEncounter = false,
    required this.onPrescribed,
  });

  @override
  Widget build(BuildContext context) {
    return UnifiedMedicationFormDialog(
      patientId: patientId,
      encounterId: encounterId,
      planId: planId,
      diagnosisId: diagnosisId,
      patientWeightKg: patientWeightKg,
      isErEncounter: isErEncounter,
      mode: UnifiedMedicationFormMode.start,
      onSubmit: (order, {changes, adjustmentReason}) {
        onPrescribed(order);
      },
    );
  }
}
