import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/mci_incident.dart';
import '../../common/widgets/app_toast.dart';
import '../controllers/mci_controller.dart';

/// Opens a modal dialog to add an incident (event) to the active MCI declaration.
/// Returns the newly created event ID, or null if cancelled.
Future<String?> showAddMciEventDialog(
  BuildContext context, {
  MciController? ctrl,
}) {
  final controller = ctrl ??
      (Get.isRegistered<MciController>() ? Get.find<MciController>() : null);
  if (controller == null) return Future.value(null);

  return showDialog<String>(
    context: context,
    builder: (dialogContext) => AddMciEventDialog(controller: controller),
  );
}

class AddMciEventDialog extends StatefulWidget {
  final MciController controller;

  const AddMciEventDialog({super.key, required this.controller});

  @override
  State<AddMciEventDialog> createState() => _AddMciEventDialogState();
}

class _AddMciEventDialogState extends State<AddMciEventDialog> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _notesCtrl = TextEditingController();
  MciIncidentType _selectedType = MciIncidentType.trauma;
  bool _submitting = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _submitting = true);
    try {
      final eventId = await widget.controller.addMciEvent(
        name: _nameCtrl.text.trim(),
        incidentType: _selectedType.toWire(),
        notes: _notesCtrl.text.trim().isNotEmpty ? _notesCtrl.text.trim() : null,
      );

      if (mounted) {
        AppToast.show(
          title: 'Incident Added',
          message: 'Added "${_nameCtrl.text.trim()}" to active MCI.',
          type: ToastType.success,
        );
        Navigator.of(context).pop(eventId);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _submitting = false);
        AppToast.show(
          title: 'Failed to Add Incident',
          message: e.toString(),
          type: ToastType.error,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFFDC2626).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(
              LucideIcons.triangleAlert,
              color: Color(0xFFDC2626),
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Text(
              'Add Incident to Active MCI',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Adds another incident / mechanism of injury under the active MCI declaration. Casualties can immediately be attributed to this incident.',
                style: TextStyle(
                  fontSize: 12,
                  color: isDark ? Colors.grey[400] : Colors.grey[700],
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _nameCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Incident Name / Location *',
                  hintText: 'e.g. Secondary Collapse, Market Blast, Bus Crash',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(LucideIcons.mapPin, size: 18),
                ),
                validator: (val) {
                  if (val == null || val.trim().isEmpty) {
                    return 'Incident name is required';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<MciIncidentType>(
                initialValue: _selectedType,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Incident Type / Mechanism',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(LucideIcons.flame, size: 18),
                ),
                items: MciIncidentType.values
                    .map((t) => DropdownMenuItem(
                          value: t,
                          child: Text(
                            t.displayName,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ))
                    .toList(),
                onChanged: (t) {
                  if (t != null) setState(() => _selectedType = t);
                },
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _notesCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Notes (Optional)',
                  hintText: 'e.g. Estimated 10-15 additional casualties',
                  border: OutlineInputBorder(),
                  alignLabelWithHint: true,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFFDC2626),
            foregroundColor: Colors.white,
          ),
          onPressed: _submitting ? null : _submit,
          icon: _submitting
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(LucideIcons.plus, size: 16),
          label: Text(_submitting ? 'Adding...' : 'Add Incident'),
        ),
      ],
    );
  }
}
