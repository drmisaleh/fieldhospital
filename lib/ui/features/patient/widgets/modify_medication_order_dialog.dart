import 'package:flutter/material.dart';
import '../../../../data/models/medication_models.dart';
import 'unified_medication_form_dialog.dart';

class ModifyMedicationOrderDialog extends StatelessWidget {
  final MedicationOrder originalOrder;
  final Function({
    required MedicationOrder newOrder,
    required DateTime effectiveDate,
  }) onModified;

  const ModifyMedicationOrderDialog({
    super.key,
    required this.originalOrder,
    required this.onModified,
  });

  @override
  Widget build(BuildContext context) {
    return UnifiedMedicationFormDialog(
      patientId: originalOrder.patientId,
      encounterId: originalOrder.encounterId,
      planId: originalOrder.planId,
      diagnosisId: originalOrder.diagnosisId,
      mode: UnifiedMedicationFormMode.adjust,
      originalOrder: originalOrder,
      onSubmit: (newOrder, {changes, adjustmentReason}) {
        onModified(
          newOrder: newOrder,
          effectiveDate: newOrder.effectiveDate ?? DateTime.now(),
        );
      },
    );
  }
}
