import 'package:flutter/material.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../data/models/clinical_service.dart';
import '../../data/models/app_permissions.dart';
import '../features/auth/controllers/auth_controller.dart';
import '../features/patient/controllers/patient_controller.dart';

void showEditTriageDialog(
  BuildContext context,
  ClinicalService encounter,
) {
  // Single chokepoint for every triage badge that opens this dialog. The
  // database rejects the write anyway (guard_encounter_transitions), but a
  // raw Postgres exception is not an answer to give a clinician mid-shift.
  final authCtrl = Get.isRegistered<AuthController>()
      ? Get.find<AuthController>()
      : null;
  if (authCtrl == null || !authCtrl.can(AppPermissions.triagePatient)) {
    AppToast.snackbar(
      'Not Authorized',
      'Assigning a triage level requires the '
          '${AppPermissions.getLabel(AppPermissions.triagePatient)} permission.',
      snackPosition: SnackPosition.BOTTOM,
    );
    return;
  }

  final patientCtrl = Get.find<PatientController>();
  ErTriageLevel selectedLevel = encounter.triageLevel ?? ErTriageLevel.nonUrgent;

  bool isSaving = false;

  showDialog(
    context: context,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setState) {
          return Dialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Container(
              width: 460,
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: selectedLevel.color.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(selectedLevel.icon, color: selectedLevel.color, size: 22),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Update ER Triage Priority',
                              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                            ),
                            Text(
                              'Encounter #${encounter.id.substring(0, encounter.id.length.clamp(0, 8))}',
                              style: const TextStyle(fontSize: 12, color: Colors.grey),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Select the priority triage category for this emergency patient:',
                    style: TextStyle(fontSize: 13, color: Colors.grey),
                  ),
                  const SizedBox(height: 16),
                  Column(
                    children: ErTriageLevel.values.map((level) {
                      final isSelected = selectedLevel == level;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8.0),
                        child: InkWell(
                          onTap: isSaving
                              ? null
                              : () {
                                  setState(() {
                                    selectedLevel = level;
                                  });
                                },
                          borderRadius: BorderRadius.circular(12),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            decoration: BoxDecoration(
                              color: isSelected ? level.color.withValues(alpha: 0.15) : Colors.transparent,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isSelected ? level.color : Colors.grey.shade300,
                                width: isSelected ? 2.0 : 1.0,
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 12,
                                  height: 12,
                                  decoration: BoxDecoration(
                                    color: level.color,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Icon(level.icon, size: 16, color: level.color),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    level.displayName,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                                      color: isSelected ? level.color : null,
                                    ),
                                  ),
                                ),
                                if (isSelected)
                                  Icon(LucideIcons.checkCircle2, size: 18, color: level.color),
                              ],
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: isSaving ? null : () => Navigator.of(dialogContext).pop(),
                        child: const Text('Cancel'),
                      ),
                      const SizedBox(width: 12),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: selectedLevel.color,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                        ),
                        icon: isSaving
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(LucideIcons.save, size: 16),
                        label: const Text('Save Triage Status'),
                        onPressed: isSaving
                            ? null
                            : () async {
                                setState(() => isSaving = true);
                                try {
                                  final updatedEncounter = encounter.copyWith(triageLevel: selectedLevel);
                                  await patientCtrl.updateEncounter(updatedEncounter);

                                  if (context.mounted) {
                                    Navigator.of(dialogContext).pop();
                                  }
                                } finally {
                                  if (context.mounted) {
                                    setState(() => isSaving = false);
                                  }
                                }
                              },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}
