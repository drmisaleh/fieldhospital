import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/checkpoint_form.dart';
import '../../../design_system/design_system.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import 'checkpoint_form_editor_dialog.dart';

/// Settings panel for the checkpoint-form catalogue (`checkpoint_forms`):
/// the forms an encounter is asked to fill in on arrival, on admission,
/// after an operation, before discharge, and so on.
///
/// Anyone can read it; manage_checkpoint_forms adds, edits, deactivates
/// and reactivates, the same permission the table policies check, so the
/// buttons appear exactly when the server would accept the write.
class CheckpointFormCatalogPanel extends StatelessWidget {
  const CheckpointFormCatalogPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final patientCtrl = Get.find<PatientController>();
    final canEdit =
        Get.isRegistered<AuthController>() &&
        Get.find<AuthController>().can(AppPermissions.manageCheckpointForms);

    return AppCard(
      key: const Key('checkpoint-form-catalog'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppSectionHeader(
            title: 'Care Prompts',
            icon: LucideIcons.clipboardList,
            subtitle:
                'Forms the chart asks for at fixed points: on arrival, on '
                'admission, after an operation, before discharge. A care '
                'prompt that holds discharge must be signed before the '
                'patient leaves.',
          ),
          if (canEdit) ...[
            const SizedBox(height: AppSpacing.md),
            Wrap(
              alignment: WrapAlignment.end,
              children: [
                FilledButton.icon(
                  key: const Key('checkpoint-form-add'),
                  icon: const Icon(
                    LucideIcons.plus,
                    size: AppDimensions.iconSm,
                  ),
                  label: const Text('Add Care Prompt'),
                  onPressed: () => _edit(context, patientCtrl, null),
                ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Obx(() {
            final forms = patientCtrl.checkpointForms.toList()
              ..sort(CheckpointForm.compare);
            if (forms.isEmpty) {
              return const AppEmptyState(
                icon: LucideIcons.clipboardList,
                title: 'No care prompts yet',
                message:
                    'Add a care prompt to capture structured data, such as the '
                    'date of injury, at a point in the encounter.',
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, form) in forms.indexed) ...[
                  if (i > 0)
                    Divider(
                      height: AppSpacing.lg,
                      color: context.colors.divider,
                    ),
                  _FormRow(
                    form: form,
                    canEdit: canEdit,
                    onEdit: () => _edit(context, patientCtrl, form),
                    onToggleActive: () => _toggleActive(patientCtrl, form),
                  ),
                ],
              ],
            );
          }),
        ],
      ),
    );
  }

  Future<void> _edit(
    BuildContext context,
    PatientController ctrl,
    CheckpointForm? form,
  ) async {
    final forms = ctrl.checkpointForms.toList();
    await showAppDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CheckpointFormEditorDialog(
        form: form,
        takenCodes: {for (final f in forms) f.code},
        nextSortOrder:
            forms.fold<int>(0, (m, f) => f.sortOrder > m ? f.sortOrder : m) +
            10,
      ),
    );
  }

  Future<void> _toggleActive(
    PatientController ctrl,
    CheckpointForm form,
  ) async {
    try {
      // Only the switch: the whole cached form would undo an edit saved
      // since this list last heard of it.
      await ctrl.patientRepo.setCheckpointFormActive(form.id, !form.active);
      AppToast.success(
        form.active ? 'Care prompt deactivated' : 'Care prompt reactivated',
        form.active
            ? '${form.name} is no longer asked. Its answers are kept.'
            : '${form.name} is asked again.',
      );
    } catch (e) {
      AppToast.error(
        'Care prompt not changed',
        '$e'.replaceFirst('Bad state: ', ''),
      );
    }
  }
}

/// One form in the catalogue: its name, what it asks, when it is due.
class _FormRow extends StatelessWidget {
  final CheckpointForm form;
  final bool canEdit;
  final VoidCallback onEdit;
  final VoidCallback onToggleActive;

  const _FormRow({
    required this.form,
    required this.canEdit,
    required this.onEdit,
    required this.onToggleActive,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final live = form.liveFields;
    final when = form.isManualOnly
        ? 'Started by hand'
        : {
            for (final t in form.triggers)
              if (t.event != CheckpointEvent.manual) t.event.label,
          }.join(' · ');
    return Padding(
      key: ValueKey('checkpoint-form-${form.code}'),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                form.name,
                style: context.text.cardTitle.copyWith(
                  color: form.active ? null : colors.textMuted,
                ),
              ),
              if (form.requiredForDischarge)
                AppBadge(
                  label: 'Holds discharge',
                  color: colors.warningStrong,
                  icon: LucideIcons.lock,
                ),
              if (!form.active) AppBadge.neutral(context, 'Inactive'),
            ],
          ),
          if (form.description != null) ...[
            const SizedBox(height: AppSpacing.xxs),
            Text(form.description!, style: context.text.bodySmall),
          ],
          const SizedBox(height: AppSpacing.xs),
          Text(
            '${live.length} ${live.length == 1 ? 'field' : 'fields'}: '
            '${live.map((f) => f.label).join(', ')}',
            style: context.text.caption,
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text('Due: $when', style: context.text.caption),
          if (canEdit) ...[
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.sm,
              children: [
                TextButton.icon(
                  key: Key('checkpoint-form-edit-${form.code}'),
                  style: AppButtonStyles.dense(),
                  icon: const Icon(
                    LucideIcons.pencil,
                    size: AppDimensions.iconSm,
                  ),
                  label: const Text('Edit'),
                  onPressed: onEdit,
                ),
                TextButton(
                  key: Key('checkpoint-form-toggle-${form.code}'),
                  style: AppButtonStyles.dense(),
                  onPressed: onToggleActive,
                  child: Text(form.active ? 'Deactivate' : 'Reactivate'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
