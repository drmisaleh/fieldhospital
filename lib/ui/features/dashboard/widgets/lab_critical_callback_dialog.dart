import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/lab_worklist.dart';
import '../../../../data/services/database_service.dart';
import '../../../design_system/design_system.dart';
import '../../auth/controllers/auth_controller.dart';

/// Dialog to document telephone notification and read-back verification of critical lab results.
class LabCriticalCallbackDialog extends StatefulWidget {
  final LabWorklistItem order;
  final String? criticalSummary;

  const LabCriticalCallbackDialog({
    super.key,
    required this.order,
    this.criticalSummary,
  });

  @override
  State<LabCriticalCallbackDialog> createState() => _LabCriticalCallbackDialogState();
}

class _LabCriticalCallbackDialogState extends State<LabCriticalCallbackDialog> {
  final TextEditingController _recipientCtrl = TextEditingController();
  final TextEditingController _notesCtrl = TextEditingController();
  /// Ticked by whoever made the call, once the value was read back to them;
  /// never ticked for them (record_lab_critical_callback refuses without).
  bool _readBackConfirmed = false;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    // Default recipient to ordering clinician if available
    final requestedBy = orderRequesterName(widget.order.request);
    if (requestedBy.isNotEmpty &&
        requestedBy != 'Clinician' &&
        requestedBy != AuthController.resolvingUserName &&
        requestedBy != AuthController.unknownUserName) {
      _recipientCtrl.text = requestedBy;
    }
  }

  @override
  void dispose() {
    _recipientCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final recipient = _recipientCtrl.text.trim();
    if (recipient.isEmpty) {
      AppToast.error('Not saved', 'Please enter the name of the clinician or nurse who received the call.');
      return;
    }

    if (!_readBackConfirmed) {
      AppToast.error('Not saved', 'Read-back confirmation is required for critical value escalation.');
      return;
    }

    setState(() => _submitting = true);
    try {
      await Get.find<DatabaseService>().recordLabCriticalCallback(
        labRequestId: widget.order.request.id,
        recipientName: recipient,
        readBackConfirmed: _readBackConfirmed,
        notes: _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      AppToast.error('Call-back not saved', '$e'.replaceFirst('Bad state: ', ''));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final summary = widget.criticalSummary;

    return AppDialog(
      title: 'Document Critical Value Call-Back',
      icon: LucideIcons.phoneCall,
      color: colors.dangerStrong,
      maxWidth: AppDimensions.dialogMedium,
      showClose: !_submitting,
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          key: const Key('lab-callback-save'),
          onPressed: _submitting || !_readBackConfirmed ? null : _submit,
          style: AppButtonStyles.destructive(context),
          icon: _submitting
              ? SizedBox(
                  width: AppDimensions.iconXs,
                  height: AppDimensions.iconXs,
                  child: CircularProgressIndicator(strokeWidth: 2, color: colors.onAccent),
                )
              : const Icon(LucideIcons.checkCheck, size: AppDimensions.iconSm),
          label: const Text('Save Critical Callback'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppCard(
            padding: AppInsets.cardDense,
            radius: AppRadius.inset,
            color: AppColors.tint(colors.dangerStrong),
            borderColor: AppColors.tintBorder(colors.dangerStrong),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.order.patientName, style: context.text.cardTitle),
                const SizedBox(height: AppSpacing.xs),
                if (summary != null && summary.isNotEmpty)
                  Text(
                    'Panic Values: $summary',
                    style: context.text.bodySmall.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colors.dangerStrong,
                    ),
                  )
                else
                  Text(
                    'Tests: ${widget.order.request.tests.join(', ')}',
                    style: context.text.bodySmall.copyWith(color: colors.textBody),
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text('Recipient Provider / Staff *', style: context.text.label),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _recipientCtrl,
            decoration: const InputDecoration(
              hintText: 'e.g. Dr. Jane Smith (ED Attending)',
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _readBackConfirmed,
            onChanged: (val) => setState(() => _readBackConfirmed = val ?? false),
            title: Text(
              'Critical value verbally communicated and read back for confirmation',
              style: context.text.label.copyWith(color: colors.textBody),
            ),
            subtitle: Text(
              'Complies with clinical safety standards (CAP protocol)',
              style: context.text.caption,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text('Callback Notes / Clinical Orders Received', style: context.text.label),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _notesCtrl,
            maxLines: 2,
            decoration: const InputDecoration(
              hintText: 'e.g. Informed clinician of K+ 6.8 mmol/L. Repeat sample requested after calcium gluconate.',
            ),
          ),
        ],
      ),
    );
  }
}
