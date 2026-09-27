import 'package:flutter/material.dart';
import '../../data/models/clinical_service.dart';
import '../../data/models/patient.dart';
import '../features/patient/widgets/allergies/patient_allergy_panel.dart';

/// Opens [patient]'s allergy record. Kept under its old name for the places
/// that already call it; it used to rewrite the free-text allergy line, and
/// now opens the structured record (docs/allergy-design.md), where each
/// allergy is its own entry with a reaction, a severity and a history.
void showEditAllergiesDialog(
  BuildContext context,
  Patient patient, {
  ClinicalService? encounter,
}) {
  showAllergyRecord(context, patient, encounterId: encounter?.id);
}
