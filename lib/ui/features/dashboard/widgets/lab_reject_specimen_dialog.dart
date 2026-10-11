import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/lab_worklist.dart';
import '../../../../data/services/database_service.dart';
import '../../../design_system/design_system.dart';

/// Dialog to reject an unsuitable laboratory specimen with a documented reason.
class LabRejectSpecimenDialog extends StatefulWidget {
  final LabWorklistItem order;

  const LabRejectSpecimenDialog({super.key, required this.order});

  @override
  State<LabRejectSpecimenDialog> createState() => _LabRejectSpecimenDialogState();
}

class _LabRejectSpecimenDialogState extends State<LabRejectSpecimenDialog> {
  /// Chosen by whoever rejects it; never chosen for them. It used to start
  /// at "hemolyzed", so a rejection saved in a hurry said so whatever the
  /// fault was.
  LabRejectionReason? _selectedReason;
  final TextEditingController _notesCtrl = TextEditingController();
  bool _submitting = false;

  @override
  void dispose() {
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _submitting = true);
    try {
      await Get.find<DatabaseService>().rejectLabSpecimen(
        labRequestId: widget.order.request.id,
        reason: _selectedReason!.code,
        notes: _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      AppToast.error('Specimen not rejected', '$e'.replaceFirst('Bad state: ', ''));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final visitId = widget.order.encounter.visitId;

    return AppDialog(
      title: 'Reject Specimen & Request Redraw',
      icon: LucideIcons.ban,
      color: colors.dangerStrong,
      maxWidth: AppDimensions.dialogMedium,
      showClose: !_submitting,
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          key: const Key('lab-reject-submit'),
          onPressed: _submitting || _selectedReason == null ? null : _submit,
          style: AppButtonStyles.destructive(context),
          icon: _submitting
              ? SizedBox(
                  width: AppDimensions.iconXs,
                  height: AppDimensions.iconXs,
                  child: CircularProgressIndicator(strokeWidth: 2, color: colors.onAccent),
                )
              : const Icon(LucideIcons.ban, size: AppDimensions.iconSm),
          label: const Text('Reject Specimen'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppInset(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.order.patientName, style: context.text.cardTitle),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Tests: ${widget.order.request.tests.join(', ')}',
                  style: context.text.bodySmall.copyWith(color: colors.textBody),
                ),
                if (visitId != null && visitId.isNotEmpty)
                  Text(
                    'Visit ID: $visitId',
                    style: context.text.bodySmall.copyWith(color: colors.textMuted),
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text('Rejection Reason *', style: context.text.label),
          const SizedBox(height: AppSpacing.sm),
          DropdownButtonFormField<LabRejectionReason>(
            key: const Key('lab-reject-reason'),
            initialValue: _selectedReason,
            isExpanded: true,
            // Not dense: a dense button is one line high, and a reason
            // wraps at a large text size.
            isDense: false,
            hint: const Text('Choose the reason'),
            items: [
              for (final r in LabRejectionReason.values)
                DropdownMenuItem(value: r, child: Text(r.label)),
            ],
            onChanged: (val) {
              if (val != null) setState(() => _selectedReason = val);
            },
          ),
          const SizedBox(height: AppSpacing.lg),
          Text('Additional Notes for Ward / Ordering Clinician', style: context.text.label),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _notesCtrl,
            maxLines: 3,
            decoration: const InputDecoration(
              hintText: 'e.g. Grossly hemolyzed sample received from ED. Please redraw 4mL in purple top tube.',
            ),
          ),
        ],
      ),
    );
  }
}
