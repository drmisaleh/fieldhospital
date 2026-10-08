import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/lab_worklist.dart';
import '../../../../data/services/database_service.dart';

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
    final requestedBy = widget.order.request.requestedBy;
    if (requestedBy.isNotEmpty && requestedBy.toLowerCase() != 'clinician') {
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
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Please enter the name of the clinician or nurse who received the call.'),
        backgroundColor: Color(0xFFDC2626),
      ));
      return;
    }

    if (!_readBackConfirmed) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Read-back confirmation is required for critical value escalation.'),
        backgroundColor: Color(0xFFDC2626),
      ));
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
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('$e'.replaceFirst('Bad state: ', '')),
        backgroundColor: const Color(0xFFDC2626),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return AlertDialog(
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFFDC2626).withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(LucideIcons.phoneCall, color: Color(0xFFDC2626), size: 20),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Text(
              'Document Critical Value Call-Back',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFDC2626).withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: const Color(0xFFDC2626).withValues(alpha: 0.3),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.order.patientName,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    const SizedBox(height: 4),
                    if (widget.criticalSummary != null && widget.criticalSummary!.isNotEmpty)
                      Text(
                        'Panic Values: ${widget.criticalSummary}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFDC2626),
                        ),
                      )
                    else
                      Text(
                        'Tests: ${widget.order.request.tests.join(', ')}',
                        style: const TextStyle(fontSize: 12),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Recipient Provider / Staff *',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _recipientCtrl,
                decoration: InputDecoration(
                  hintText: 'e.g. Dr. Jane Smith (ED Attending)',
                  hintStyle: const TextStyle(fontSize: 12),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  filled: true,
                  fillColor: isDark ? const Color(0xFF1E293B) : Colors.white,
                ),
              ),
              const SizedBox(height: 16),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _readBackConfirmed,
                onChanged: (val) => setState(() => _readBackConfirmed = val ?? false),
                title: const Text(
                  'Critical value verbally communicated and read back for confirmation',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'Complies with clinical safety standards (CAP / ICRC protocol)',
                  style: TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Callback Notes / Clinical Orders Received',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _notesCtrl,
                maxLines: 2,
                decoration: InputDecoration(
                  hintText: 'e.g. Informed clinician of K+ 6.8 mmol/L. Repeat sample requested after calcium gluconate.',
                  hintStyle: const TextStyle(fontSize: 12),
                  contentPadding: const EdgeInsets.all(12),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  filled: true,
                  fillColor: isDark ? const Color(0xFF1E293B) : Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        ElevatedButton.icon(
          key: const Key('lab-callback-save'),
          onPressed: _submitting || !_readBackConfirmed ? null : _submit,
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFFDC2626),
            foregroundColor: Colors.white,
          ),
          icon: _submitting
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Icon(LucideIcons.checkCheck, size: 16),
          label: const Text('Save Critical Callback'),
        ),
      ],
    );
  }
}
