import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_plan_model.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/fluid_calculators.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/services/auth_service.dart';
import '../../../../data/services/database_service.dart';
import 'allergy_plan_gate.dart';
import 'unified_medication_form_dialog.dart';

/// Opens the fluid form on [draft] and places what the prescriber confirms
/// as a STAT plan of its own, [planTitle]. A massive transfusion pack comes
/// back as one order per component. True when anything was placed.
///
/// The ER and MCI shortcuts go through here rather than writing an order
/// themselves, so blood reaches the blood bank as a blood order, a bolus
/// reaches the fluid balance, and the form's checks - consent, the reason
/// for uncrossmatched blood, the burn's time - stand in front of each.
Future<bool> placeStatFluidOrder(
  BuildContext context, {
  required Patient patient,
  required ClinicalService encounter,
  required FluidOrderDraft draft,
  required String planTitle,
  bool isErEncounter = true,
}) async {
  final orders = <MedicationOrder>[];
  await showDialog<void>(
    context: context,
    builder: (_) => UnifiedMedicationFormDialog(
      patientId: patient.id,
      encounterId: encounter.id,
      planId: '',
      isErEncounter: isErEncounter,
      mode: UnifiedMedicationFormMode.plan,
      initialFluidDraft: draft,
      onSubmit: (order, {changes, adjustmentReason}) => orders.add(order),
    ),
  );
  if (orders.isEmpty || !context.mounted) return false;

  final auth = Get.isRegistered<AuthService>() ? Get.find<AuthService>() : null;
  final userId = auth?.currentUser?.uid;
  final now = DateTime.now();
  final plan = ClinicalPlan(
    id: '',
    patientId: patient.id,
    encounterId: encounter.id,
    title: planTitle,
    planType: PlanType.initialManagement,
    summary: orders.map((o) => o.instructions ?? o.medicationName).join(' '),
    createdById: userId,
    createdAt: now,
    updatedAt: now,
    status: PlanStatus.active,
  );
  final saved = await submitClinicalPlanWithAllergyGate(
    context,
    db: Get.find<DatabaseService>(),
    plan: plan,
    actions: [
      for (final order in orders)
        MedicationActionOrder.fromMedicationOrder(
          order.copyWith(priority: ActionPriority.stat),
          requestedById: userId,
        ),
    ],
  );
  return saved != null;
}
