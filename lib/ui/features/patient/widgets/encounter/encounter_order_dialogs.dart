import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:board_datetime_picker/board_datetime_picker.dart';

import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/patient.dart';
import '../../../../../data/models/clinical_action_models.dart';
import '../../../common/widgets/app_toast.dart';
import '../../../surgery/controllers/surgery_controller.dart';
import '../../../workspace/widgets/patient_scope.dart';
import '../../controllers/patient_controller.dart';
import '../../views/clinical_plan_form_view.dart';

/// The order-entry dialogs the chart opens.
///
/// A request - lab, imaging, medication - is one order, placed outside any
/// plan: the order form, opened on its section. It used to be the whole plan
/// form, type, title and narrative, for one test. A plan is still started
/// from [showEncounterClinicalPlanDialog].


// --- DIALOGS ---
void showEncounterClinicalPlanDialog(
  BuildContext context,
  PatientController patientCtrl,
  ClinicalService encounter, {
  ActionCategory initialCategory = ActionCategory.laboratory,
}) {
  ClinicalPlanFormView.open(
    context,
    encounterId: encounter.id,
    encounter: encounter,
    patient: PatientScope.sessionOrFocused(context).selectedPatient.value,
    section: initialCategory,
  );
}

void _showEncounterOrderForm(
  BuildContext context,
  ClinicalService encounter,
  ActionCategory section,
) {
  ClinicalPlanFormView.openOrders(
    context,
    encounterId: encounter.id,
    encounter: encounter,
    patient: PatientScope.sessionOrFocused(context).selectedPatient.value,
    section: section,
  );
}

void showEncounterRequestLabDialog(
  BuildContext context,
  PatientController patientCtrl,
  ClinicalService encounter,
) {
  _showEncounterOrderForm(context, encounter, ActionCategory.laboratory);
}

void showEncounterRequestRadiologyDialog(
  BuildContext context,
  PatientController patientCtrl,
  ClinicalService encounter,
) {
  _showEncounterOrderForm(context, encounter, ActionCategory.radiology);
}

void showEncounterPrescribeMedicationDialog(
  BuildContext context,
  PatientController patientCtrl,
  ClinicalService encounter,
) {
  _showEncounterOrderForm(context, encounter, ActionCategory.medication);
}

void showEncounterPostponeSurgeryDialog(
  BuildContext context,
  SurgeryActionOrder surgery,
  String providerName,
) {
  final reasonCtrl = TextEditingController();
  DateTime newDate = surgery.scheduledDateTime.add(const Duration(days: 1));
  final surgeryCtrl = Get.find<SurgeryController>();

  showDialog(
    context: context,
    builder: (context) {
      return StatefulBuilder(
        builder: (context, setModalState) {
          return AlertDialog(
            title: const Text('Postpone Surgery'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Select new scheduled date and enter postponement reason:',
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  icon: const Icon(LucideIcons.calendar),
                  label: Text(
                    DateFormat('EEE, MMM dd, yyyy  HH:mm').format(newDate),
                  ),
                  onPressed: () async {
                    final picked = await showBoardDateTimePicker(
                      context: context,
                      pickerType: DateTimePickerType.datetime,
                      initialDate: newDate,
                      minimumDate: DateTime.now().subtract(
                        const Duration(days: 1),
                      ),
                    );
                    if (picked != null) {
                      setModalState(() {
                        newDate = picked;
                      });
                    }
                  },
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: reasonCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Postponement Reason',
                    hintText: 'e.g. Patient unstable, OT overrun',
                    border: OutlineInputBorder(),
                  ),
                  maxLines: 2,
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () async {
                  if (reasonCtrl.text.trim().isEmpty) {
                    AppToast.snackbar(
                      'Required',
                      'Please enter a postponement reason',
                      snackPosition: SnackPosition.BOTTOM,
                    );
                    return;
                  }
                  await surgeryCtrl.postponeSurgery(
                    surgery,
                    newDate: newDate,
                    reason: reasonCtrl.text.trim(),
                    providerName: providerName,
                  );
                  if (context.mounted) Navigator.pop(context);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.orange,
                ),
                child: const Text('Confirm Postpone'),
              ),
            ],
          );
        },
      );
    },
  );
}

void showEncounterCancelSurgeryDialog(BuildContext context, SurgeryActionOrder surgery) {
  final reasonCtrl = TextEditingController();
  final surgeryCtrl = Get.find<SurgeryController>();

  showDialog(
    context: context,
    builder: (context) {
      return AlertDialog(
        title: const Text('Cancel Surgery'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Are you sure you want to cancel this surgery? Enter reason below:',
            ),
            const SizedBox(height: 16),
            TextField(
              controller: reasonCtrl,
              decoration: const InputDecoration(
                labelText: 'Cancellation Reason',
                border: OutlineInputBorder(),
              ),
              maxLines: 2,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
          ElevatedButton(
            onPressed: () async {
              if (reasonCtrl.text.trim().isEmpty) {
                AppToast.snackbar(
                  'Required',
                  'Please enter a cancellation reason',
                  snackPosition: SnackPosition.BOTTOM,
                );
                return;
              }
              await surgeryCtrl.cancelSurgery(
                surgery,
                reason: reasonCtrl.text.trim(),
              );
              if (context.mounted) Navigator.pop(context);
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Confirm Cancel'),
          ),
        ],
      );
    },
  );
}

void showEncounterAddSurgeryDialog(
  BuildContext context,
  Patient patient,
  ClinicalService encounter,
) {
  final patientCtrl = Get.find<PatientController>();
  showEncounterClinicalPlanDialog(
    context,
    patientCtrl,
    encounter,
    initialCategory: ActionCategory.surgery,
  );
}

void showEncounterSurgeryCompletionDialog(
  BuildContext context,
  SurgeryActionOrder surgery,
) {
  final formKey = GlobalKey<FormState>();
  final positionCtrl = TextEditingController(
    text: surgery.patientPosition ?? 'Supine',
  );
  final anesthesiaTypeCtrl = TextEditingController(
    text: surgery.anesthesiaType ?? 'General Anesthesia',
  );
  final surgeonCtrl = TextEditingController(text: surgery.surgeonName);
  final assistantCtrl = TextEditingController(
    text: surgery.assistantSurgeon ?? '',
  );
  final scrubCtrl = TextEditingController(text: surgery.scrubNurse ?? '');
  final circulateCtrl = TextEditingController(
    text: surgery.circulatingNurse ?? '',
  );
  final anesthesiaDocCtrl = TextEditingController(
    text: surgery.effectiveAnesthesiaDoctor,
  );
  final anesthesiaTechCtrl = TextEditingController(
    text: surgery.anesthesiaTechnician ?? '',
  );
  final findingsCtrl = TextEditingController(text: surgery.findings ?? '');
  final descCtrl = TextEditingController(
    text: surgery.procedureDescription ?? '',
  );
  final planCtrl = TextEditingController(text: surgery.postOpPlan ?? '');
  final postOpDiagCtrl = TextEditingController(
    text: surgery.postOpDiagnosis ?? surgery.preOpDiagnosis ?? '',
  );
  final notesCtrl = TextEditingController(text: surgery.surgicalNotes ?? '');
  final surgeryCtrl = Get.find<SurgeryController>();

  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (context) {
      return AlertDialog(
        title: const Text('Complete Surgery Report'),
        content: Form(
          key: formKey,
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: positionCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Patient Position (e.g. Supine, Lithotomy)',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: anesthesiaTypeCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Anesthesia Type',
                    ),
                    validator: (val) =>
                        val == null || val.isEmpty ? 'Required' : null,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: surgeonCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Surgeon Name',
                          ),
                          validator: (val) =>
                              val == null || val.isEmpty ? 'Required' : null,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: assistantCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Assistant Surgeon',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: scrubCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Scrub Nurse',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: circulateCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Circulating Nurse',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: anesthesiaDocCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Anesthesia Doctor',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: anesthesiaTechCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Anesthesia Tech',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: postOpDiagCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Post-Operative Diagnosis',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: findingsCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Intraoperative Findings',
                    ),
                    maxLines: 2,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: descCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Procedure Description',
                    ),
                    maxLines: 3,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: planCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Post-Op Plan',
                    ),
                    maxLines: 2,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: notesCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Surgical Notes',
                    ),
                    maxLines: 2,
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              if (formKey.currentState!.validate()) {
                await surgeryCtrl.completeSurgery(
                  surgery,
                  patientPosition: positionCtrl.text.trim(),
                  anesthesiaType: anesthesiaTypeCtrl.text.trim(),
                  surgeonName: surgeonCtrl.text.trim(),
                  assistantSurgeon: assistantCtrl.text.trim(),
                  scrubNurse: scrubCtrl.text.trim(),
                  circulatingNurse: circulateCtrl.text.trim(),
                  anesthesiaDoctor: anesthesiaDocCtrl.text.trim(),
                  anesthesiaTechnician: anesthesiaTechCtrl.text.trim(),
                  findings: findingsCtrl.text.trim(),
                  procedureDescription: descCtrl.text.trim(),
                  postOpPlan: planCtrl.text.trim(),
                  postOpDiagnosis: postOpDiagCtrl.text.trim(),
                  surgicalNotes: notesCtrl.text.trim(),
                );
                if (!context.mounted) return;
                Navigator.pop(context);
              }
            },
            child: const Text('Submit Report'),
          ),
        ],
      );
    },
  );
}

// --- ENCOUNTER DIAGNOSES SECTION METHODS ---

