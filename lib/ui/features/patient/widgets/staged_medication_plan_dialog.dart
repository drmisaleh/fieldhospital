import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/clinical_plan_model.dart';
import '../../../../data/models/staged_medication_change.dart';
import '../../../../data/services/clinical_plan_templates.dart';
import '../controllers/medication_controller.dart';
import '../../../../app/theme/app_theme.dart';

class StagedMedicationPlanDialog extends StatefulWidget {
  final MedicationController medicationController;

  const StagedMedicationPlanDialog({
    super.key,
    required this.medicationController,
  });

  static Future<bool?> show(
    BuildContext context, {
    required MedicationController medicationController,
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Container(
          width: 780,
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.88,
          ),
          child: StagedMedicationPlanDialog(
            medicationController: medicationController,
          ),
        ),
      ),
    );
  }

  @override
  State<StagedMedicationPlanDialog> createState() => _StagedMedicationPlanDialogState();
}

class _StagedMedicationPlanDialogState extends State<StagedMedicationPlanDialog> {
  late final TextEditingController _titleController;
  late final TextEditingController _summaryController;
  PlanType _selectedPlanType = PlanType.initialManagement;
  bool _isSubmitting = false;
  bool _isNarrativeCustomized = false;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: 'Medication Management Plan');
    final initialSummary = ClinicalPlanTemplates.generateMedicationNarrativeSummary(
      widget.medicationController.stagedChanges,
    );
    _summaryController = TextEditingController(text: initialSummary);
  }

  void _updateGeneratedNarrative() {
    if (!_isNarrativeCustomized) {
      _summaryController.text = ClinicalPlanTemplates.generateMedicationNarrativeSummary(
        widget.medicationController.stagedChanges,
      );
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _summaryController.dispose();
    super.dispose();
  }

  Future<void> _handleConfirm() async {
    final ctrl = widget.medicationController;
    if (ctrl.stagedChanges.isEmpty) {
      Navigator.of(context).pop(false);
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      await ctrl.commitStagedMedicationPlan(
        planTitle: _titleController.text.trim().isNotEmpty
            ? _titleController.text.trim()
            : 'Medication Management Plan',
        summary: _summaryController.text.trim().isNotEmpty
            ? _summaryController.text.trim()
            : null,
        planType: _selectedPlanType,
      );
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ctrl = widget.medicationController;

    return Obx(() {
      final stagedList = ctrl.stagedChanges.toList();

      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF059669).withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(LucideIcons.clipboardCheck, color: Color(0xFF059669), size: 24),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Text(
                            'Review & Confirm Medication Plan',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(width: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFF059669).withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '${stagedList.length} Staged Item${stagedList.length == 1 ? "" : "s"}',
                              style: const TextStyle(
                                color: Color(0xFF059669),
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Confirming will create a unified Clinical Plan containing all staged medication actions',
                        style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[600]),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(LucideIcons.x),
                  onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(false),
                ),
              ],
            ),

            const SizedBox(height: 16),
            const Divider(height: 1),
            const SizedBox(height: 16),

            // Scrollable Content
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Plan Metadata Inputs Card
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Plan Properties',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 3,
                                child: TextFormField(
                                  controller: _titleController,
                                  enabled: !_isSubmitting,
                                  decoration: InputDecoration(
                                    labelText: 'Plan Title *',
                                    isDense: true,
                                    filled: true,
                                    fillColor: isDark ? const Color(0xFF1E293B) : Colors.white,
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                flex: 2,
                                child: DropdownButtonFormField<PlanType>(
                                  value: _selectedPlanType,
                                  isDense: true,
                                  decoration: InputDecoration(
                                    labelText: 'Plan Type',
                                    filled: true,
                                    fillColor: isDark ? const Color(0xFF1E293B) : Colors.white,
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                  items: PlanType.values.map((type) {
                                    return DropdownMenuItem(
                                      value: type,
                                      child: Row(
                                        children: [
                                          Icon(type.icon, size: 14, color: type.color),
                                          const SizedBox(width: 6),
                                          Text(type.displayName, style: const TextStyle(fontSize: 12)),
                                        ],
                                      ),
                                    );
                                  }).toList(),
                                  onChanged: _isSubmitting
                                      ? null
                                      : (val) {
                                          if (val != null) setState(() => _selectedPlanType = val);
                                        },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _summaryController,
                            enabled: !_isSubmitting,
                            maxLines: 3,
                            onChanged: (_) {
                              _isNarrativeCustomized = true;
                            },
                            decoration: InputDecoration(
                              labelText: 'Plan Summary / Clinical Narrative',
                              hintText: 'Clinical narrative generated automatically from staged medication actions. Edit if needed.',
                              isDense: true,
                              filled: true,
                              fillColor: isDark ? const Color(0xFF1E293B) : Colors.white,
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 20),

                    // Staged Changes List Header
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Staged Medication Actions',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                        ),
                        if (stagedList.isNotEmpty && !_isSubmitting)
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: const Color(0xFFDC2626),
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                            ),
                            icon: const Icon(LucideIcons.trash2, size: 14),
                            label: const Text('Discard All', style: TextStyle(fontSize: 12)),
                            onPressed: () async {
                              if (!await confirmDiscardStagedChanges(context, stagedList.length)) return;
                              ctrl.clearStagedChanges();
                              if (context.mounted) Navigator.of(context).pop(false);
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),

                    if (stagedList.isEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(32),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF1E293B) : Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                        ),
                        child: Center(
                          child: Text(
                            'No medication changes are currently staged.',
                            style: TextStyle(color: isDark ? Colors.grey[400] : Colors.grey[600]),
                          ),
                        ),
                      )
                    else
                      ListView.separated(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: stagedList.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, idx) {
                          final item = stagedList[idx];
                          return _buildStagedItemCard(item, isDark);
                        },
                      ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 16),
            const Divider(height: 1),
            const SizedBox(height: 16),

            // Footer Action Buttons
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                OutlinedButton.icon(
                  onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(false),
                  icon: const Icon(LucideIcons.arrowLeft, size: 16),
                  label: const Text('Back to Medication Workspace'),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF059669),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: _isSubmitting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(LucideIcons.checkCheck, size: 18),
                  label: Text(
                    _isSubmitting
                        ? 'Creating Plan...'
                        : 'Confirm & Create Plan (${stagedList.length})',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  onPressed: (_isSubmitting || stagedList.isEmpty) ? null : _handleConfirm,
                ),
              ],
            ),
          ],
        ),
      );
    });
  }

  Widget _buildStagedItemCard(StagedMedicationChange item, bool isDark) {
    final color = item.changeType.color;
    final icon = item.changeType.icon;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.3), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, color: color, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        item.changeType.displayName,
                        style: TextStyle(
                          color: color,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        item.medicationName,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  item.summaryDescription,
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? Colors.grey[300] : const Color(0xFF334155),
                  ),
                ),
                if (item.changeType == StagedMedicationChangeType.adjust &&
                    item.changes != null &&
                    item.changes!.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: item.changes!.entries.map((e) {
                      final from = e.value['from'] ?? '';
                      final to = e.value['to'] ?? '';
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: isDark
                                ? const Color(0xFF475569)
                                : const Color(0xFFCBD5E1),
                          ),
                        ),
                        child: RichText(
                          text: TextSpan(
                            style: TextStyle(
                              fontSize: 10,
                              color: isDark
                                  ? Colors.grey[300]
                                  : const Color(0xFF1E293B),
                            ),
                            children: [
                              TextSpan(
                                text: '${e.key}: ',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              TextSpan(
                                text: '$from ',
                                style: const TextStyle(
                                  decoration: TextDecoration.lineThrough,
                                  color: Color(0xFFDC2626),
                                ),
                              ),
                              const TextSpan(text: '→ '),
                              TextSpan(
                                text: to,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF059669),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
                if (item.reason != null &&
                    item.reason!.isNotEmpty &&
                    item.changeType != StagedMedicationChangeType.hold &&
                    item.changeType != StagedMedicationChangeType.stop) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Reason: ${item.reason}',
                    style: TextStyle(
                      fontSize: 11,
                      fontStyle: FontStyle.italic,
                      color: isDark ? Colors.grey[400] : AppTheme.action,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (!_isSubmitting)
            IconButton(
              icon: const Icon(LucideIcons.trash2, size: 16, color: Color(0xFFEF4444)),
              tooltip: 'Remove staged action',
              onPressed: () {
                widget.medicationController.removeStagedChange(item.id);
                _updateGeneratedNarrative();
              },
            ),
        ],
      ),
    );
  }
}

/// Asks before [count] staged medication changes are thrown away: they were
/// cleared with one tap, a doctor's plan with them.
Future<bool> confirmDiscardStagedChanges(BuildContext context, int count) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Discard staged changes?'),
      content: Text(count == 1
          ? 'The staged change is thrown away; nothing has been applied.'
          : 'All $count staged changes are thrown away; nothing has been applied.'),
      actions: [
        TextButton(
          key: const Key('discard-staged-keep'),
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Keep'),
        ),
        FilledButton(
          key: const Key('discard-staged-confirm'),
          style: FilledButton.styleFrom(backgroundColor: ctx.colors.danger),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Discard'),
        ),
      ],
    ),
  );
  return ok ?? false;
}
