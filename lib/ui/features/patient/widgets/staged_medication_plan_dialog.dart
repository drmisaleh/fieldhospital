import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/clinical_plan_model.dart';
import '../../../../data/models/staged_medication_change.dart';
import '../../../../data/services/clinical_plan_templates.dart';
import '../controllers/medication_controller.dart';
import '../../../design_system/design_system.dart';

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
      // The theme gives the dialog its card colour and corners.
      builder: (context) => Dialog(
        child: Container(
          width: AppDimensions.dialogXLarge,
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

  /// Below this width (at the user's text size) the title and plan type
  /// fields stack instead of sharing a row.
  static const double _fieldsStackWidth = 520;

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
    final ctrl = widget.medicationController;

    return Obx(() {
      final colors = context.colors;
      final text = context.text;
      final stagedList = ctrl.stagedChanges.toList();

      final titleField = TextFormField(
        controller: _titleController,
        enabled: !_isSubmitting,
        decoration: const InputDecoration(
          labelText: 'Plan Title *',
          isDense: true,
        ),
      );
      final planTypeField = DropdownButtonFormField<PlanType>(
        value: _selectedPlanType,
        isDense: true,
        // The selected type gets the field's width, so its name can give
        // way at a large text size instead of overflowing.
        isExpanded: true,
        decoration: const InputDecoration(
          labelText: 'Plan Type',
        ),
        items: PlanType.values.map((type) {
          return DropdownMenuItem(
            value: type,
            child: Row(
              children: [
                Icon(type.icon, size: AppDimensions.iconXs, color: type.color),
                const SizedBox(width: AppSpacing.xsPlus),
                Flexible(
                  child: Text(
                    type.displayName,
                    style: AppTypography.bodySmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          );
        }).toList(),
        onChanged: _isSubmitting
            ? null
            : (val) {
                if (val != null) setState(() => _selectedPlanType = val);
              },
      );

      return Padding(
        padding: AppInsets.dialog,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The header scrolls with the body: at a large text size on a
            // phone a wrapped title alone can take half the dialog, and only
            // the actions need to stay in reach.
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
            // Header
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppIconTile(
                  icon: LucideIcons.clipboardCheck,
                  color: colors.successStrong,
                  size: AppIconTileSize.page,
                  circle: true,
                ),
                const SizedBox(width: AppSpacing.mdPlus),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // The count goes under the title when both no longer
                      // fit on one line.
                      Wrap(
                        spacing: AppSpacing.smPlus,
                        runSpacing: AppSpacing.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Review & Confirm Medication Plan',
                            style: text.dialogTitle,
                          ),
                          AppBadge(
                            label: '${stagedList.length} Staged Item${stagedList.length == 1 ? "" : "s"}',
                            color: colors.successStrong,
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        'Confirming will create a unified Clinical Plan containing all staged medication actions',
                        style: text.bodySmall.copyWith(color: colors.textMuted),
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

            const SizedBox(height: AppSpacing.lg),
            const Divider(height: 1),
            const SizedBox(height: AppSpacing.lg),

            // Scrollable Content
            Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Plan Metadata Inputs Card
                    AppInset(
                      padding: AppInsets.card,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Plan Properties', style: text.cardTitle),
                          const SizedBox(height: AppSpacing.md),
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final stack = constraints.maxWidth / AppDimensions.textFactor(context) <
                                  _fieldsStackWidth;
                              if (stack) {
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    titleField,
                                    const SizedBox(height: AppSpacing.field),
                                    planTypeField,
                                  ],
                                );
                              }
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(flex: 3, child: titleField),
                                  const SizedBox(width: AppSpacing.md),
                                  Expanded(flex: 2, child: planTypeField),
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: AppSpacing.md),
                          TextFormField(
                            controller: _summaryController,
                            enabled: !_isSubmitting,
                            maxLines: 3,
                            onChanged: (_) {
                              _isNarrativeCustomized = true;
                            },
                            decoration: const InputDecoration(
                              labelText: 'Plan Summary / Clinical Narrative',
                              hintText: 'Clinical narrative generated automatically from staged medication actions. Edit if needed.',
                              isDense: true,
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: AppSpacing.lgPlus),

                    // Staged Changes List Header
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppSpacing.sm,
                        children: [
                          Text('Staged Medication Actions', style: text.cardTitle),
                          if (stagedList.isNotEmpty && !_isSubmitting)
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                foregroundColor: colors.dangerStrong,
                                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                              ),
                              icon: const Icon(LucideIcons.trash2, size: AppDimensions.iconXs),
                              label: const Text('Discard All', style: AppTypography.label),
                              onPressed: () async {
                                if (!await confirmDiscardStagedChanges(context, stagedList.length)) return;
                                ctrl.clearStagedChanges();
                                if (context.mounted) Navigator.of(context).pop(false);
                              },
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),

                    if (stagedList.isEmpty)
                      const AppEmptyState.card(
                        icon: LucideIcons.clipboardList,
                        title: 'No medication changes are currently staged.',
                      )
                    else
                      ListView.separated(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: stagedList.length,
                        separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.sm),
                        itemBuilder: (context, idx) {
                          final item = stagedList[idx];
                          return _buildStagedItemCard(context, item);
                        },
                      ),
                  ],
                ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: AppSpacing.lg),
            const Divider(height: 1),
            const SizedBox(height: AppSpacing.lg),

            // Footer Action Buttons: they wrap onto two lines when large
            // text no longer fits them side by side.
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  OutlinedButton.icon(
                    onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(false),
                    icon: const Icon(LucideIcons.arrowLeft, size: AppDimensions.iconSm),
                    label: const Text('Back to Medication Workspace'),
                  ),
                  FilledButton.icon(
                    style: AppButtonStyles.filledIn(colors.successStrong),
                    icon: _isSubmitting
                        ? const SizedBox(
                            width: AppDimensions.iconSm,
                            height: AppDimensions.iconSm,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(LucideIcons.checkCheck, size: AppDimensions.iconMd),
                    label: Text(
                      _isSubmitting
                          ? 'Creating Plan...'
                          : 'Confirm & Create Plan (${stagedList.length})',
                      style: AppTypography.button.copyWith(fontWeight: FontWeight.bold),
                    ),
                    onPressed: (_isSubmitting || stagedList.isEmpty) ? null : _handleConfirm,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    });
  }

  Widget _buildStagedItemCard(BuildContext context, StagedMedicationChange item) {
    final colors = context.colors;
    final text = context.text;
    final color = item.changeType.color;
    final icon = item.changeType.icon;

    return Container(
      padding: AppInsets.cardDense,
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: AppRadius.insetAll,
        border: Border.all(color: AppColors.tintBorder(color), width: 1.2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppIconTile(icon: icon, color: color),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppBadge(label: item.changeType.displayName, color: color),
                    const SizedBox(width: AppSpacing.sm),
                    // The drug's name wraps; it is never cut short.
                    Expanded(
                      child: Text(
                        item.medicationName,
                        style: text.cardTitle,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  item.summaryDescription,
                  style: text.bodySmall.copyWith(color: colors.textBody),
                ),
                if (item.changeType == StagedMedicationChangeType.adjust &&
                    item.changes != null &&
                    item.changes!.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.xsPlus),
                  Wrap(
                    spacing: AppSpacing.xsPlus,
                    runSpacing: AppSpacing.xs,
                    children: item.changes!.entries.map((e) {
                      final from = e.value['from'] ?? '';
                      final to = e.value['to'] ?? '';
                      return Container(
                        padding: AppInsets.badge,
                        decoration: BoxDecoration(
                          color: colors.inset,
                          borderRadius: AppRadius.badgeAll,
                          border: Border.all(color: colors.borderStrong),
                        ),
                        // Text.rich, not RichText, so the change grows with
                        // the user's text size.
                        child: Text.rich(
                          TextSpan(
                            style: AppTypography.caption.copyWith(color: colors.textPrimary),
                            children: [
                              TextSpan(
                                text: '${e.key}: ',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              TextSpan(
                                text: '$from ',
                                style: TextStyle(
                                  decoration: TextDecoration.lineThrough,
                                  color: colors.dangerStrong,
                                ),
                              ),
                              const TextSpan(text: '→ '),
                              TextSpan(
                                text: to,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: colors.successStrong,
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
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Reason: ${item.reason}',
                    style: text.caption.copyWith(
                      fontStyle: FontStyle.italic,
                      color: colors.accent,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (!_isSubmitting)
            IconButton(
              icon: Icon(LucideIcons.trash2, size: AppDimensions.iconSm, color: colors.danger),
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
