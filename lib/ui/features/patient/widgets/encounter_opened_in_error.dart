import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

/// Whether [encounter] may be offered "Opened in Error": still open, not
/// already closed that way. The server decides the rest (nothing clinical
/// on it, mark_encounter_opened_in_error).
bool canMarkOpenedInError(ClinicalService encounter) =>
    encounter.cancelledAt == null && encounter.dischargeDateTime == null;

/// Closes [encounter] as opened in error after asking why. An encounter is
/// never deleted: it stays in the patient's history, closed, with the
/// reason. Returns whether it was closed; the server's refusal is shown.
Future<bool> markEncounterOpenedInError(
  BuildContext context,
  ClinicalService encounter,
) async {
  final reason = await showAppDialog<String>(
    context: context,
    builder: (_) => const _OpenedInErrorDialog(),
  );
  if (reason == null) return false;
  try {
    await Get.find<PatientController>()
        .patientRepo
        .markEncounterOpenedInError(encounter.id, reason);
    AppToast.success('Encounter closed', 'Closed as opened in error.');
    return true;
  } catch (e) {
    AppToast.error('Encounter not closed', '$e'.replaceFirst('Bad state: ', ''));
    return false;
  }
}

/// Reopens an encounter closed as opened in error.
Future<bool> restoreEncounterOpenedInError(ClinicalService encounter) async {
  try {
    await Get.find<PatientController>()
        .patientRepo
        .restoreEncounterOpenedInError(encounter.id);
    AppToast.success('Encounter restored', 'It is open again.');
    return true;
  } catch (e) {
    AppToast.error('Encounter not restored', '$e'.replaceFirst('Bad state: ', ''));
    return false;
  }
}

/// Why an encounter was opened in error. Pops the reason, or null.
class _OpenedInErrorDialog extends StatefulWidget {
  const _OpenedInErrorDialog();

  @override
  State<_OpenedInErrorDialog> createState() => _OpenedInErrorDialogState();
}

class _OpenedInErrorDialogState extends State<_OpenedInErrorDialog> {
  final _reason = TextEditingController();

  static const _common = [
    'Wrong patient',
    'Duplicate encounter',
    'Opened by mistake',
  ];

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = _reason.text.trim();
    return AppDialog(
      title: 'Opened in Error',
      subtitle: 'Closes this encounter as one that did not happen. It stays '
          'in the patient\'s history, marked with the reason.',
      icon: LucideIcons.fileX,
      color: context.colors.dangerStrong,
      maxWidth: AppDimensions.dialogSmall,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Keep Encounter'),
        ),
        FilledButton(
          key: const Key('opened-in-error-confirm'),
          style: AppButtonStyles.destructive(context),
          onPressed: text.isEmpty ? null : () => Navigator.of(context).pop(text),
          child: const Text('Close Encounter'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Only an encounter with no orders, signed note, diagnosis, dose '
            'given or result on it can be closed this way; one with any of '
            'those is discharged.',
            style: context.text.caption,
          ),
          const SizedBox(height: AppSpacing.field),
          Wrap(
            spacing: AppSpacing.xsPlus,
            runSpacing: AppSpacing.xsPlus,
            children: [
              for (final c in _common)
                ChoiceChip(
                  label: Text(c),
                  selected: text == c,
                  onSelected: (_) => setState(() => _reason.text = c),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.field),
          TextField(
            key: const Key('opened-in-error-reason'),
            controller: _reason,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Reason'),
          ),
        ],
      ),
    );
  }
}
