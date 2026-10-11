import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../data/models/allergen_catalog.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_plan_model.dart';
import '../../../../data/models/patient_allergy.dart';
import '../../../../data/services/allergy_conflict_engine.dart';
import '../../../../data/services/database_service.dart';
import '../../workspace/widgets/patient_scope.dart';
import '../controllers/medication_controller.dart';
import '../controllers/patient_controller.dart';
import '../../../design_system/design_system.dart';
import 'allergies/patient_allergy_panel.dart';
import 'allergies_not_recorded_dialog.dart';
import 'allergy_override_dialog.dart';
import 'blood_group_order_check.dart';
import '../../radiology/widgets/imaging_study_picker.dart';

/// Saves a clinical plan after checking every new or changed drug in it
/// against the patient's allergy record (docs/allergy-design.md). Returns
/// the plan's id, or null when the clinician chose not to go ahead -
/// nothing is saved then.
///
/// The plan-shaped paths - the clinical plan form, ER STAT orders, burns,
/// OPD quick orders, MCI orders - all save through create_clinical_plan
/// and never went through the medication controller's check. This is that
/// check for them: one dialog for the whole plan, and each conflicting drug
/// carries the reason onto its order. The server checks again; if it
/// refuses what the client let through (a record changed meanwhile), this
/// asks once more with what the server found.
///
/// With [intoExistingPlan], [actions] are added to [plan], which already
/// exists (add_to_clinical_plan), and are checked the same way; so are orders
/// placed outside any plan ([placeOrdersWithAllergyGate]).
Future<String?> submitClinicalPlanWithAllergyGate(
  BuildContext context, {
  required DatabaseService db,
  required ClinicalPlan plan,
  required List<ClinicalAction> actions,
  bool intoExistingPlan = false,
  String? requestId,
}) =>
    _withAllergyGate(
      context,
      db: db,
      patientId: plan.patientId,
      actions: actions,
      save: (items) => intoExistingPlan
          ? db.addToClinicalPlan(plan: plan, actions: items)
          : db.createClinicalPlanWithActions(plan: plan, actions: items, requestId: requestId),
    );

/// Places [actions] on the encounter outside any plan (place_orders), after
/// the same allergy check. Returns the id of the encounter's list of such
/// orders, or null when the clinician chose not to go ahead.
Future<String?> placeOrdersWithAllergyGate(
  BuildContext context, {
  required DatabaseService db,
  required String patientId,
  required String encounterId,
  required List<ClinicalAction> actions,
}) =>
    _withAllergyGate(
      context,
      db: db,
      patientId: patientId,
      actions: actions,
      save: (items) => db.placeOrders(
        patientId: patientId,
        encounterId: encounterId,
        actions: items,
      ),
    );

Future<String?> _withAllergyGate(
  BuildContext context, {
  required DatabaseService db,
  required String patientId,
  required List<ClinicalAction> actions,
  required Future<String> Function(List<ClinicalAction>) save,
}) async {
  // An imaging order written by modality is placed as the catalog study it
  // names (attachImagingStudies).
  actions = attachImagingStudies(actions);
  // A grouping for a patient whose group is on record: asked, not refused.
  if (!await confirmGroupingActions(context, patientId: patientId, actions: actions)) {
    return null;
  }
  if (!context.mounted) return null;
  bool checked(ClinicalAction a) =>
      a is MedicationActionOrder && (a.planKind == 'start' || a.planKind == 'adjust');
  if (!actions.any(checked)) {
    return save(actions);
  }

  final allergies = await _allergiesFor(db, patientId);

  // Nothing to compare a drug with: nobody has asked. Ask now, before the
  // order, rather than let it pass as if the patient had said "none".
  String? notAskedReason;
  final patient = Get.isRegistered<PatientController>()
      ? Get.find<PatientController>().patients.firstWhereOrNull((p) => p.id == patientId)
      : null;
  if (allergies.isEmpty && patient != null && patient.allergyStatus == PatientAllergyStatus.unknown) {
    if (!context.mounted) return null;
    final choice = await AllergiesNotRecordedDialog.show(
      context,
      patientName: patient.name,
      drugs: [for (final a in actions) if (checked(a)) (a as MedicationActionOrder).medication],
    );
    switch (choice) {
      case null:
        return null;
      case OpenAllergyRecord():
        if (context.mounted) await showAllergyRecord(context, patient);
        // Placed again once the record is written, and checked against it.
        return null;
      case RecordNkda():
        try {
          await db.setPatientAllergyStatus(patientId, PatientAllergyStatus.nkda);
        } catch (e) {
          AppToast.error('NKDA not recorded', '$e');
          return null;
        }
      case GiveWithoutAsking(:final reason):
        // On the order's instructions, where the nurse giving it reads it:
        // the server keeps an override reason only for a conflict.
        notAskedReason = 'Allergies not asked before ordering: $reason';
    }
  }
  final catalog =
      Get.isRegistered<PatientController>() ? Get.find<PatientController>().allergyCatalog : AllergyCatalog.seeded;
  final conflictsAt = <int, List<AllergyConflict>>{};
  for (final (i, a) in actions.indexed) {
    if (!checked(a)) continue;
    final order = (a as MedicationActionOrder).toMedicationOrder();
    final conflicts = AllergyConflictEngine.check(
      catalog: catalog,
      allergies: allergies,
      drug: MedicationController.drugOf(order),
    );
    if (AllergyOverrideDialog.needsAsking(conflicts)) conflictsAt[i] = conflicts;
  }

  var toSave = [
    for (final a in actions)
      notAskedReason != null && checked(a) ? (a as MedicationActionOrder).withInstructionNote(notAskedReason) : a,
  ];
  if (conflictsAt.isNotEmpty) {
    if (!context.mounted) return null;
    final reason = await AllergyOverrideDialog.show(
      context,
      drugs: [
        for (final e in conflictsAt.entries)
          DrugConflicts((actions[e.key] as MedicationActionOrder).medication, e.value),
      ],
      administering: false,
    );
    if (reason == null) return null;
    toSave = [
      for (final (i, a) in actions.indexed)
        conflictsAt.containsKey(i) ? (a as MedicationActionOrder).withAllergyOverride(reason) : a,
    ];
  }

  try {
    return await save(toSave);
  } on AllergyConflictException catch (e) {
    // The server found what the client did not: ask once, with its list.
    if (!e.fromServer || !context.mounted) rethrow;
    final reason = await AllergyOverrideDialog.show(
      context,
      drugs: [DrugConflicts(e.medicationName, e.conflicts)],
      administering: false,
    );
    if (reason == null) return null;
    return save([
      for (final a in toSave)
        a is MedicationActionOrder && checked(a) ? a.withAllergyOverride(reason) : a,
    ]);
  }
}

/// The chart's copy of the record when it has one, else the database's.
Future<List<PatientAllergy>> _allergiesFor(DatabaseService db, String patientId) async {
  try {
    final session = PatientScope.sessionFor(patientId);
    if (session.allergiesLoaded.value) return session.allergies.toList();
  } catch (_) {
    // No chart open for this patient: ask the database.
  }
  return db.getPatientAllergiesOnce(patientId);
}
