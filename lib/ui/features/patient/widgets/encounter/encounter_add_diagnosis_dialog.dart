import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/patient.dart';
import '../../../../../data/models/user_profile.dart';
import '../../../../../data/models/clinical_entry.dart';
import '../../../common/widgets/app_toast.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../../controllers/patient_controller.dart';
import '../../models/encounter_timeline_models.dart';

/// Records a diagnosis against the encounter, or edits one already recorded.
///
/// Not wired to a button on the chart today - diagnoses are entered through
/// DiagnosisManagementWidget on the Diagnoses tab. Kept because it is the
/// only single-dialog path for adding one.

void showEncounterAddDiagnosisDialog(
  BuildContext context,
  Patient patient,
  ClinicalService encounter,
  AuthController authCtrl,
  PatientController patientCtrl, {
  EncounterDiagnosisDisplayItem? existingItem,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final nameCtrl = TextEditingController(
    text: existingItem?.diagnosisName ?? '',
  );
  final icdCtrl = TextEditingController(text: existingItem?.icd10Code ?? '');
  final notesCtrl = TextEditingController(text: existingItem?.notes ?? '');

  DiagnosisStatus selectedStatus =
      existingItem?.status ?? DiagnosisStatus.working;
  DiagnosisPriority selectedPriority =
      existingItem?.priority ?? DiagnosisPriority.primary;

  final currentUser = authCtrl.user.value;
  final staffId = currentUser?.uid ?? 'STAFF-001';
  final authorName = currentUser?.name ?? 'Medical Staff';
  final authorRole = currentUser?.role.displayName ?? 'Clinician';

  showDialog(
    context: context,
    builder: (dialogCtx) {
      return StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF8B5CF6).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    LucideIcons.stethoscope,
                    color: Color(0xFF8B5CF6),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  existingItem != null
                      ? 'Edit Diagnosis'
                      : 'Add New Diagnosis',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 500,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF0F172A)
                            : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            LucideIcons.user,
                            size: 14,
                            color: Color(0xFF64748B),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Clinician Staff ID: $staffId ($authorName)',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: nameCtrl,
                      decoration: InputDecoration(
                        labelText: 'Diagnosis Name *',
                        hintText: 'e.g. Acute Appendicitis, Hypertension...',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        prefixIcon: const Icon(
                          LucideIcons.activity,
                          size: 18,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: icdCtrl,
                      decoration: InputDecoration(
                        labelText: 'ICD-10 Code (Optional)',
                        hintText: 'e.g. K35.8, I10...',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        prefixIcon: const Icon(
                          LucideIcons.fileCode,
                          size: 18,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<DiagnosisStatus>(
                            initialValue: selectedStatus,
                            decoration: InputDecoration(
                              labelText: 'Status',
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            items: DiagnosisStatus.values.map((s) {
                              return DropdownMenuItem(
                                value: s,
                                child: Text(s.displayName),
                              );
                            }).toList(),
                            onChanged: (val) {
                              if (val != null) {
                                setDialogState(() => selectedStatus = val);
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: DropdownButtonFormField<DiagnosisPriority>(
                            initialValue: selectedPriority,
                            decoration: InputDecoration(
                              labelText: 'Priority',
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            items: DiagnosisPriority.values.map((p) {
                              return DropdownMenuItem(
                                value: p,
                                child: Text(p.displayName),
                              );
                            }).toList(),

                            onChanged: (val) {
                              if (val != null) {
                                setDialogState(() => selectedPriority = val);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: notesCtrl,
                      maxLines: 3,
                      decoration: InputDecoration(
                        labelText: 'Clinical Notes / Description (Optional)',
                        hintText:
                            'Add clinical justification or supporting observations...',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogCtx).pop(),
                child: const Text('Cancel'),
              ),
              ElevatedButton.icon(
                icon: const Icon(LucideIcons.check, size: 16),
                label: Text(
                  existingItem != null
                      ? 'Update Diagnosis'
                      : 'Save Diagnosis',
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF8B5CF6),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                ),
                onPressed: () async {
                  final name = nameCtrl.text.trim();
                  if (name.isEmpty) {
                    AppToast.snackbar(
                      'Error',
                      'Diagnosis Name is required',
                      snackPosition: SnackPosition.BOTTOM,
                    );
                    return;
                  }

                  final diagData = DiagnosisData(
                    diagnosisName: name,
                    icd10Code: icdCtrl.text.trim().isEmpty
                        ? null
                        : icdCtrl.text.trim(),
                    status: selectedStatus,
                    priority: selectedPriority,
                    notes: notesCtrl.text.trim().isEmpty
                        ? null
                        : notesCtrl.text.trim(),
                  );

                  if (existingItem != null &&
                      existingItem.sourceEntry != null &&
                      existingItem.sourceEntryType ==
                          ClinicalEntryType.diagnosis) {
                    // Neither the version counter nor the history is set
                    // here any more: updateClinicalEntry bumps the counter,
                    // and the database records the version itself.
                    final updatedEntry = existingItem.sourceEntry!.copyWith(
                      diagnosis: diagData,
                      updatedAt: DateTime.now(),
                    );
                    // Saved before the dialog closes: a refused save keeps
                    // it open with the diagnosis in it.
                    try {
                      await patientCtrl.updateClinicalEntry(updatedEntry);
                    } on Object {
                      return;
                    }
                    if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
                  } else if (existingItem != null &&
                      existingItem.sourceEntry == null) {
                    Navigator.of(dialogCtx).pop();
                  } else {
                    final entry = ClinicalEntry(
                      id:
                          existingItem?.sourceEntryId ??
                          'diag_${DateTime.now().millisecondsSinceEpoch}',
                      encounterId: encounter.id,
                      patientId: patient.id,
                      type: ClinicalEntryType.diagnosis,
                      authorId: staffId,
                      authorName: authorName,
                      authorRole: authorRole,
                      createdAt: existingItem?.addedAt ?? DateTime.now(),
                      diagnosis: diagData,
                    );

                    try {
                      if (existingItem != null) {
                        await patientCtrl.updateClinicalEntry(entry);
                      } else {
                        await patientCtrl.addClinicalEntry(entry);
                      }
                    } on Object {
                      return;
                    }
                    if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
                  }
                },
              ),
            ],
          );
        },
      );
    },
  );
}

