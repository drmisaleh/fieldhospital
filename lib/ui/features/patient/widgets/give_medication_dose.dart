import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/fluid_mar.dart';
import '../../../../data/models/medication_models.dart';
import '../../../../data/models/transfusion.dart';
import '../controllers/medication_controller.dart';
import 'administer_medication_dialog.dart';
import 'allergy_override_dialog.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

/// The STAT and one-off orders in [projection] whose dose is still to be
/// given: none charted as given, by record or by slot.
///
/// A bolus and a transfusion are left out: each is run and charted as
/// fluid, not given as a dose. One rule for the medication chart's STAT
/// section and the ER board's "Give now", so the two never disagree about
/// what is still owed.
List<MedicationOrder> pendingStatDoses(
  MedicationController controller,
  MedicationChartProjection projection,
) => projection.statOrders.where((o) {
  if (BolusProgress.isBolusOrder(o) || TransfusionProgress.isTransfusionOrder(o)) {
    return false;
  }
  final givenByRecord = controller.administrations.any(
    (m) => m.medicationOrderId == o.id && m.status.countsAsAdministered,
  );
  final givenBySlot = controller.occurrences.any(
    (occ) =>
        occ.medicationOrderId == o.id &&
        occ.status == DoseOccurrenceStatus.administered,
  );
  return !givenByRecord && !givenBySlot;
}).toList();

/// Charts a dose of [order]: the administer dialog, then the record, with
/// every guard the medication chart applies - the hold, the allergy record,
/// the PRN limits - each asking for its reason before it is overridden.
///
/// One path for every place a dose is given from: the medication chart's
/// cells and its STAT "Give now", and the ER board's STAT orders. [slot] is
/// the scheduled dose being charted; none for a STAT or one-off dose.
///
/// Whether the viewer may give medication is the caller's to check first:
/// the dialog is not opened for someone the database would refuse.
Future<void> giveMedicationDose(
  BuildContext context, {
  required MedicationController controller,
  required MedicationOrder order,
  MedicationChartSlot? slot,
  required String patientId,
  required String encounterId,
}) => showDialog<void>(
  // Typed clinical input is not lost to a tap outside.
  barrierDismissible: false,
  context: context,
  builder: (ctx) => AdministerMedicationDialog(
    order: order,
    slot: slot,
    onDocumented:
        ({
          required status,
          required doseGiven,
          required routeUsed,
          String? administeredBy,
          administeredById,
          witnessId,
          witnessAttestationId,
          injectionSite,
          prnReason,
          preDoseAssessment,
          holdParameterReason,
          earlyReason,
          actualTime,
          reasonNotGiven,
          notes,
          bool overrideHold = false,
          String? overrideReason,
        }) => recordDoseWithGuards(
          context,
          controller: controller,
          patientId: patientId,
          encounterId: encounterId,
          order: order,
          slot: slot,
          status: status,
          doseGiven: doseGiven,
          routeUsed: routeUsed,
          administeredById: administeredById,
          witnessId: witnessId,
          witnessAttestationId: witnessAttestationId,
          injectionSite: injectionSite,
          prnReason: prnReason,
          preDoseAssessment: preDoseAssessment,
          holdParameterReason: holdParameterReason,
          earlyReason: earlyReason,
          actualTime: actualTime,
          reasonNotGiven: reasonNotGiven,
          notes: notes,
          overrideHold: overrideHold,
          overrideReason: overrideReason,
        ),
  ),
);

/// Records an administration, re-checked server-side against live PRN
/// safety limits (interval / dose-count / cumulative-amount) inside
/// [MedicationController.recordAdministration]. If that check blocks the
/// dose, prompts the clinician for a mandatory override reason and — only
/// if one is given — resubmits with the override, which is written to the
/// audit trail. Declining the override means the dose is NOT recorded.
/// True once the dose is charted; false when it was not, having said why.
Future<bool> recordDoseWithGuards(
  BuildContext context, {
  required MedicationController controller,
  required String patientId,
  required String encounterId,
  required MedicationOrder order,
  MedicationChartSlot? slot,
  required AdministrationStatus status,
  required String doseGiven,
  required String routeUsed,
  String? administeredById,
  String? witnessId,
  String? witnessAttestationId,
  String? injectionSite,
  String? prnReason,
  String? preDoseAssessment,
  String? holdParameterReason,
  String? earlyReason,
  DateTime? actualTime,
  String? reasonNotGiven,
  String? notes,
  bool overridePrnLimit = false,
  bool overrideHold = false,
  String? overrideReason,
  String? prnOverrideReason,
  bool overrideAllergy = false,
  String? overrideAllergyReason,
}) async {
  try {
    await controller.recordAdministration(
      medicationOrderId: order.id,
      doseOccurrenceId: slot?.occurrence.id,
      patientId: patientId,
      encounterId: encounterId,
      scheduledTime: slot?.scheduledTime,
      administeredTime: actualTime,
      administeredById: administeredById,
      witnessId: witnessId,
      witnessAttestationId: witnessAttestationId,
      injectionSite: injectionSite,
      prnReason: prnReason,
      preDoseAssessment: preDoseAssessment,
      holdParameterReason: holdParameterReason,
      earlyReason: earlyReason,
      doseGiven: doseGiven,
      administeredDoseUnit: order.unit,
      routeUsed: routeUsed,
      status: status,
      reasonNotGiven: reasonNotGiven,
      notes: notes,
      overridePrnLimit: overridePrnLimit,
      overrideHold: overrideHold,
      overrideReason: overrideReason,
      prnOverrideReason: prnOverrideReason,
      overrideAllergy: overrideAllergy,
      overrideAllergyReason: overrideAllergyReason,
    );
    AppToast.snackbar(
      'Administration Recorded',
      '${order.medicationName} marked as ${status.displayName}.',
      backgroundColor: context.colors.successStrong,
      colorText: Colors.white,
      icon: const Icon(LucideIcons.checkCircle2, color: Colors.white),
    );
    return true;
  } on PrnLimitExceededException catch (e) {
    if (!context.mounted) return false;
    final reason = await _promptPrnOverrideReason(context, e.reason);
    if (reason == null || reason.trim().isEmpty) {
      AppToast.snackbar(
        'Not Recorded',
        'PRN dose was NOT recorded: ${e.reason}',
        backgroundColor: context.colors.danger,
        colorText: Colors.white,
        icon: const Icon(LucideIcons.shieldAlert, color: Colors.white),
      );
      return false;
    }
    return recordDoseWithGuards(
      context,
      controller: controller,
      patientId: patientId,
      encounterId: encounterId,
      order: order,
      slot: slot,
      status: status,
      doseGiven: doseGiven,
      routeUsed: routeUsed,
      administeredById: administeredById,
      witnessId: witnessId,
      witnessAttestationId: witnessAttestationId,
      injectionSite: injectionSite,
      prnReason: prnReason,
      preDoseAssessment: preDoseAssessment,
      holdParameterReason: holdParameterReason,
      earlyReason: earlyReason,
      actualTime: actualTime,
      reasonNotGiven: reasonNotGiven,
      notes: notes,
      overridePrnLimit: true,
      overrideHold: overrideHold,
      // The hold reason stays the hold's; the PRN reason is its own.
      overrideReason: overrideReason,
      prnOverrideReason: reason,
      overrideAllergy: overrideAllergy,
      overrideAllergyReason: overrideAllergyReason,
    );
  } on AllergyConflictException catch (e) {
    if (!context.mounted) return false;
    final reason = await AllergyOverrideDialog.show(
      context,
      drugs: [DrugConflicts(e.medicationName, e.conflicts)],
      administering: true,
      prescriberReason: e.prescriberReason,
    );
    // Cancelled; or, for a conflict nobody has accepted yet, no reason.
    if (reason == null ||
        (reason.trim().isEmpty && !e.acknowledgedByPrescriber)) {
      AppToast.snackbar(
        'Not Recorded',
        'Dose was NOT given: ${e.message}',
        backgroundColor: context.colors.danger,
        colorText: Colors.white,
        icon: const Icon(LucideIcons.shieldAlert, color: Colors.white),
      );
      return false;
    }
    return recordDoseWithGuards(
      context,
      controller: controller,
      patientId: patientId,
      encounterId: encounterId,
      order: order,
      slot: slot,
      status: status,
      doseGiven: doseGiven,
      routeUsed: routeUsed,
      administeredById: administeredById,
      witnessId: witnessId,
      witnessAttestationId: witnessAttestationId,
      injectionSite: injectionSite,
      prnReason: prnReason,
      preDoseAssessment: preDoseAssessment,
      holdParameterReason: holdParameterReason,
      earlyReason: earlyReason,
      actualTime: actualTime,
      reasonNotGiven: reasonNotGiven,
      notes: notes,
      overridePrnLimit: overridePrnLimit,
      overrideHold: overrideHold,
      overrideReason: overrideReason,
      prnOverrideReason: prnOverrideReason,
      overrideAllergy: true,
      overrideAllergyReason: reason,
    );
  } on DuplicateAdministrationException catch (e) {
    if (!context.mounted) return false;
    AppToast.snackbar(
      'Already Charted',
      e.message,
      backgroundColor: context.colors.warning,
      colorText: Colors.white,
      icon: const Icon(LucideIcons.info, color: Colors.white),
    );
  } on MedicationOnHoldException catch (e) {
    if (!context.mounted) return false;
    AppToast.snackbar(
      'Medication On Hold',
      e.message,
      backgroundColor: context.colors.warning,
      colorText: Colors.white,
      icon: const Icon(LucideIcons.circlePause, color: Colors.white),
    );
  } on DoseChartingRefused catch (e) {
    // The database's refusal: a closed order, a time not yet come.
    if (!context.mounted) return false;
    AppToast.snackbar(
      'Not Recorded',
      e.message,
      backgroundColor: context.colors.danger,
      colorText: Colors.white,
      icon: const Icon(LucideIcons.shieldAlert, color: Colors.white),
    );
  } catch (e) {
    // Anything else - the network, a permission - is said too, and the
    // dialog stays open with what was typed: it used to close as if saved.
    if (!context.mounted) return false;
    AppToast.snackbar(
      'Not Recorded',
      e is StateError ? e.message : (e is ArgumentError ? '${e.message}' : '$e'),
      backgroundColor: context.colors.danger,
      colorText: Colors.white,
      icon: const Icon(LucideIcons.shieldAlert, color: Colors.white),
    );
  }
  return false;
}

Future<String?> _promptPrnOverrideReason(
  BuildContext context,
  String blockReason,
) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(LucideIcons.shieldAlert, color: context.colors.danger),
          const SizedBox(width: AppSpacing.sm),
          const Expanded(child: Text('PRN Safety Limit Reached')),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(blockReason),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Overriding requires a clinical justification. This will be recorded to the audit trail.',
            style: context.text.helper,
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: controller,
            autofocus: true,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Override Reason *',
              hintText:
                  'e.g. Physician verbally ordered dose despite interval, patient in severe pain',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(null),
          child: const Text('Cancel — Do Not Administer'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: context.colors.danger,
            foregroundColor: Colors.white,
          ),
          onPressed: () {
            if (controller.text.trim().isEmpty) return;
            Navigator.of(ctx).pop(controller.text.trim());
          },
          child: const Text('Override & Record'),
        ),
      ],
    ),
  );
}
