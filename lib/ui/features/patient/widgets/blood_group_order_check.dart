import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/lab_models.dart';
import '../../../../data/models/patient.dart';
import '../../../design_system/design_system.dart';
import '../controllers/patient_controller.dart';

/// The blood groupings among [tests]: ABO & Rh, by name or catalog code.
List<String> groupingTests(Iterable<String> tests) =>
    [for (final t in tests) if (LabTest.isBloodGroupTest(t)) t];

/// Asks before a blood grouping is ordered for a patient whose blood group is
/// already on record. True to go ahead: nothing to ask, or the clinician
/// chose to order anyway.
///
/// A soft check. A second, independent sample is how a group is confirmed,
/// so ordering one is often right; but a grouping never changes the group on
/// record (change_patient_blood_group does, with a reason), and a clinician
/// ordering one to "find out the group" should know it is already there.
Future<bool> confirmGroupingOrders(
  BuildContext context, {
  required String patientId,
  required Iterable<String> tests,
}) async {
  final grouping = groupingTests(tests);
  if (grouping.isEmpty) return true;
  final patient = Get.isRegistered<PatientController>()
      ? Get.find<PatientController>().patients.firstWhereOrNull((p) => p.id == patientId)
      : null;
  final group = patient?.bloodGroup?.trim() ?? '';
  if (group.isEmpty || !context.mounted) return true;
  final go = await showDialog<bool>(
    context: context,
    builder: (_) => BloodGroupOnRecordDialog(patient: patient!, tests: grouping),
  );
  return go == true;
}

/// [confirmGroupingOrders] for the plan-shaped paths, which order
/// [ClinicalAction]s.
Future<bool> confirmGroupingActions(
  BuildContext context, {
  required String patientId,
  required Iterable<ClinicalAction> actions,
}) =>
    confirmGroupingOrders(
      context,
      patientId: patientId,
      tests: [for (final a in actions.whereType<LabActionOrder>()) ...a.tests],
    );

class BloodGroupOnRecordDialog extends StatelessWidget {
  final Patient patient;
  final List<String> tests;

  const BloodGroupOnRecordDialog({super.key, required this.patient, required this.tests});

  @override
  Widget build(BuildContext context) {
    final group = patient.bloodGroup!.trim();
    return AlertDialog(
      key: const Key('blood-group-on-record'),
      icon: const Icon(LucideIcons.droplet, size: AppDimensions.iconXl),
      title: const Text('Blood group already on record'),
      content: SizedBox(
        width: AppDimensions.dialogMedium,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              patient.bloodGroupDisputed
                  ? '${patient.name} is on record as $group, disputed: a later '
                      'sample grouped differently. A regroup is what settles it.'
                  : '${patient.name} is on record as $group.',
              style: context.text.cardTitle,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'A new grouping is kept as another sample and does not change '
              'the group on record. A second, independent sample confirms it '
              'for transfusion; a group that is wrong is changed from the '
              "patient's blood group, with a reason.",
              style: context.text.body,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text('Ordering: ${tests.join(', ')}', style: context.text.bodySmall),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Go back'),
        ),
        FilledButton(
          key: const Key('confirm-grouping-order'),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Order anyway'),
        ),
      ],
    );
  }
}
