import 'package:flutter/material.dart';

import '../../../design_system/design_system.dart';

/// Asks for the words an order's step is recorded with: why it is stopped
/// ("GCS 15 for 24 h"), why a follow-up is cancelled, or how it was done.
///
/// Pops the text, trimmed - empty only when [required] is false - or null
/// when the clinician backs out. The reason lands on the order's history
/// (app.status_reason, record_action_event).
///
/// The app's form dialog (AppDialog): a question with a field to fill is a
/// form, not a yes/no.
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

  /// Withdrawing a lab, an imaging study, a procedure or a consult not yet
  /// done (discontinue_order).
  const OrderReasonDialog.cancelOrder({super.key, required String orderTitle})
      : title = 'Cancel this order?',
        message = '"$orderTitle" is withdrawn before it is done, and leaves every worklist. '
            'The reason is kept on its history.',
        label = 'Reason',
        hint = 'e.g. Ordered in error, no longer indicated',
        confirmLabel = 'Cancel order',
        keepLabel = 'Keep',
        required = true,
        fieldKey = const Key('cancel-order-reason'),
        confirmKey = const Key('confirm-cancel-order');

  /// Cosigning a verbal order another doctor gave (cosign_order): the
  /// doctor named on it cosigns without a reason, anyone else says why.
  const OrderReasonDialog.cosign({
    super.key,
    required String orderTitle,
    required String givenBy,
  })  : title = 'Cosign for $givenBy?',
        message = '"$orderTitle" was given by $givenBy. You are cosigning it in their '
            'place: say why. The reason is kept with the order.',
        label = 'Reason',
        hint = 'e.g. Dr Haddad off shift; I reviewed and agree with the order',
        confirmLabel = 'Cosign',
        keepLabel = 'Back',
        required = true,
        fieldKey = const Key('cosign-reason-field'),
        confirmKey = const Key('confirm-cosign');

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

  /// Changing a value on a completed laboratory order (record_lab_results,
  /// 20261221200001): the new value goes beside the old one, the orderer is
  /// told, and somebody else in the laboratory checks it.
  const OrderReasonDialog.correctResult({super.key, required String orderTitle})
      : title = 'Correct a released result?',
        message = '"$orderTitle" was released. The corrected value goes on the chart beside '
            'the one it replaces, the clinician who ordered it is told, and somebody else in '
            'the laboratory checks it.',
        label = 'Reason for the correction',
        hint = 'e.g. Transcription error; sample rerun after haemolysis',
        confirmLabel = 'Correct result',
        keepLabel = 'Back',
        required = true,
        fieldKey = const Key('correct-result-reason'),
        confirmKey = const Key('confirm-correct-result');

  /// Marking a laboratory test not run ("N/A"): the reason goes in the
  /// laboratory's note, beside the results.
  OrderReasonDialog.notRun({super.key, required List<String> tests})
      : title = 'Not run?',
        message = '${tests.join(', ')} will be marked N/A - not run. Say why: it is kept in the '
            'laboratory\'s note with the results.',
        label = 'Reason',
        hint = 'e.g. No reagent; sample insufficient for this test',
        confirmLabel = 'Mark not run',
        keepLabel = 'Back',
        required = true,
        fieldKey = const Key('not-run-reason'),
        confirmKey = const Key('confirm-not-run');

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
    return AppDialog(
      title: widget.title,
      maxWidth: AppDimensions.dialogSmall,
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
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.message, style: context.text.body),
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
    );
  }
}
