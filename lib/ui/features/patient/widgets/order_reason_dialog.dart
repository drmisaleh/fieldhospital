import 'package:flutter/material.dart';

import '../../../design_system/design_system.dart';

/// Asks for the words an order's step is recorded with: why it is stopped
/// ("GCS 15 for 24 h"), why a follow-up is cancelled, or how it was done.
///
/// Pops the text, trimmed - empty only when [required] is false - or null
/// when the clinician backs out. The reason lands on the order's history
/// (app.status_reason, record_action_event).
class OrderReasonDialog extends StatefulWidget {
  final String title;
  final String message;
  final String label;
  final String? hint;
  final String confirmLabel;
  final String keepLabel;
  final bool required;
  final Key fieldKey;
  final Key confirmKey;

  const OrderReasonDialog({
    super.key,
    required this.title,
    required this.message,
    required this.confirmLabel,
    this.label = 'Reason',
    this.hint,
    this.keepLabel = 'Keep',
    this.required = true,
    this.fieldKey = const Key('order-reason-field'),
    this.confirmKey = const Key('order-reason-confirm'),
  });

  /// Stopping an order (discontinue_order).
  const OrderReasonDialog.discontinue({super.key, required String orderTitle})
      : title = 'Discontinue this order?',
        message = '"$orderTitle" stops now, and is no longer shown to nurses as in progress.',
        label = 'Reason',
        hint = 'e.g. GCS 15 for 24 h, mobilising',
        confirmLabel = 'Discontinue',
        keepLabel = 'Keep',
        required = true,
        fieldKey = const Key('discontinue-reason-field'),
        confirmKey = const Key('confirm-discontinue');

  /// Withdrawing a follow-up (cancel_follow_up).
  const OrderReasonDialog.cancelFollowUp({super.key, required String orderTitle})
      : title = 'Cancel this follow-up?',
        message = '"$orderTitle" is withdrawn, and nobody is reminded of it again.',
        label = 'Reason',
        hint = 'e.g. Seen at the referral hospital, no longer indicated',
        confirmLabel = 'Cancel follow-up',
        keepLabel = 'Keep',
        required = true,
        fieldKey = const Key('cancel-follow-up-reason'),
        confirmKey = const Key('confirm-cancel-follow-up');

  /// The rest of a repeating lab series (stop_lab_series).
  const OrderReasonDialog.stopSeries({super.key, required String orderTitle})
      : title = 'Stop this series?',
        message = 'The draws of "$orderTitle" not yet taken are cancelled. Those drawn go on to their results.',
        label = 'Reason',
        hint = 'e.g. Hb stable for 48 h, no longer needed daily',
        confirmLabel = 'Stop series',
        keepLabel = 'Keep',
        required = true,
        fieldKey = const Key('stop-series-reason'),
        confirmKey = const Key('confirm-stop-series');

  /// A follow-up that was done (complete_follow_up); how is optional.
  const OrderReasonDialog.completeFollowUp({super.key, required String orderTitle})
      : title = 'Mark this follow-up done?',
        message = '"$orderTitle" is closed, and leaves the open follow-ups.',
        label = 'How (optional)',
        hint = 'e.g. CT repeated 4 Oct, no change',
        confirmLabel = 'Mark done',
        keepLabel = 'Back',
        required = false,
        fieldKey = const Key('complete-follow-up-note'),
        confirmKey = const Key('confirm-complete-follow-up');

  @override
  State<OrderReasonDialog> createState() => _OrderReasonDialogState();
}

class _OrderReasonDialogState extends State<OrderReasonDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = _controller.text.trim();
    return AlertDialog(
      title: Text(widget.title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: AppDimensions.dialogSmall),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.message),
            const SizedBox(height: AppSpacing.lg),
            TextField(
              key: widget.fieldKey,
              controller: _controller,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              minLines: 1,
              maxLines: 4,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: widget.label, hintText: widget.hint),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(widget.keepLabel),
        ),
        FilledButton(
          key: widget.confirmKey,
          onPressed: widget.required && text.isEmpty ? null : () => Navigator.of(context).pop(text),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
