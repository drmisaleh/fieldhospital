import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/diagnosis_model.dart';
import '../controllers/diagnosis_controller.dart';

class LinkOrderToDiagnosisDialog extends StatefulWidget {
  final DiagnosisModel diagnosis;

  const LinkOrderToDiagnosisDialog({super.key, required this.diagnosis});

  static Future<void> show(BuildContext context, DiagnosisModel diagnosis) {
    return showDialog(
      context: context,
      builder: (context) => LinkOrderToDiagnosisDialog(diagnosis: diagnosis),
    );
  }

  @override
  State<LinkOrderToDiagnosisDialog> createState() => _LinkOrderToDiagnosisDialogState();
}

class _LinkOrderToDiagnosisDialogState extends State<LinkOrderToDiagnosisDialog> {
  String _selectedActivityType = 'lab';
  final TextEditingController _activityIdController = TextEditingController();

  @override
  void dispose() {
    _activityIdController.dispose();
    super.dispose();
  }

  void _submitLink() {
    final activityId = _activityIdController.text.trim();
    if (activityId.isEmpty) return;

    final controller = Get.find<DiagnosisController>();
    controller.linkActivityToDiagnosis(widget.diagnosis.id, _selectedActivityType, activityId);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        width: 500,
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(LucideIcons.link, color: theme.colorScheme.primary, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Link Order to Diagnosis',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                      Text(
                        'Problem-Oriented EMR: ${widget.diagnosis.diagnosisName}',
                        style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(LucideIcons.x, size: 20),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Divider(height: 1),
            const SizedBox(height: 16),

            DropdownButtonFormField<String>(
              initialValue: _selectedActivityType,
              decoration: const InputDecoration(
                labelText: 'Activity / Order Type',
                prefixIcon: Icon(LucideIcons.listFilter, size: 18),
              ),
              items: const [
                DropdownMenuItem(value: 'lab', child: Text('Laboratory Request')),
                DropdownMenuItem(value: 'radiology', child: Text('Radiology Request')),
                DropdownMenuItem(value: 'medication', child: Text('Medication Order')),
                DropdownMenuItem(value: 'procedure', child: Text('Bedside Procedure')),
                DropdownMenuItem(value: 'consultation', child: Text('Consultation Request')),
                DropdownMenuItem(value: 'surgery', child: Text('Surgical Order')),
                DropdownMenuItem(value: 'note', child: Text('Progress Note')),
              ],
              onChanged: (val) {
                if (val != null) setState(() => _selectedActivityType = val);
              },
            ),
            const SizedBox(height: 16),

            TextFormField(
              controller: _activityIdController,
              decoration: const InputDecoration(
                labelText: 'Order / Record ID',
                hintText: 'Enter order code or document ID (e.g. lab_12345)',
                prefixIcon: Icon(LucideIcons.fileCode, size: 18),
              ),
            ),
            const SizedBox(height: 20),

            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 12),
                ElevatedButton.icon(
                  onPressed: _submitLink,
                  icon: const Icon(LucideIcons.link, size: 16),
                  label: const Text('Link to Diagnosis'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
