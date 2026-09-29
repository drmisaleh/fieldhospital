import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../auth/controllers/auth_controller.dart';
import '../controllers/surface_layout_controller.dart';
import '../../../../../app/theme/app_theme.dart';

/// The strip along the top of a surface being rearranged.
///
/// Rendered inside the page's own scrolling content rather than over the chart's
/// tab bar, which belongs to the chart. The always-reachable Done control is the
/// host's job, not this bar's.
class SurfaceEditBar extends StatelessWidget {
  final SurfaceLayoutController controller;

  /// Opens the gallery. Null until there is one to open.
  final VoidCallback? onAddWidget;

  const SurfaceEditBar({
    super.key,
    required this.controller,
    this.onAddWidget,
  });

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      if (!controller.editMode.value) return const SizedBox.shrink();

      final isDark = Theme.of(context).brightness == Brightness.dark;
      const accent = AppTheme.action;
      final removed = controller.lastRemoved.value;
      final roleName = Get.isRegistered<AuthController>()
          ? Get.find<AuthController>()
              .getRoleDisplayName(Get.find<AuthController>().user.value?.role)
          : null;

      return Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: isDark
              ? accent.withValues(alpha: 0.16)
              : accent.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: accent.withValues(alpha: 0.35)),
        ),
        child: Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Icon(LucideIcons.layoutGrid, size: 16, color: accent),
            Text(
              'Customising ${controller.registry.displayName}',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: accent,
              ),
            ),
            if (removed != null)
              // Named rather than "Undo" alone: after three edits, which removal
              // is being undone is not obvious.
              TextButton.icon(
                key: const ValueKey('surface_undo_remove'),
                onPressed: controller.undoRemove,
                icon: const Icon(LucideIcons.undo2, size: 14),
                label: Text(
                  'Undo removing '
                  '${controller.registry.metaById(removed.placement.widgetId)?.title ?? 'widget'}',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            if (onAddWidget != null)
              TextButton.icon(
                key: const ValueKey('surface_add_widget'),
                onPressed: onAddWidget,
                icon: const Icon(LucideIcons.plus, size: 14),
                label: const Text('Add widget', style: TextStyle(fontSize: 12)),
              ),
            TextButton.icon(
              key: const ValueKey('surface_reset_default'),
              onPressed: () => _confirmReset(context, roleName),
              icon: const Icon(LucideIcons.rotateCcw, size: 14),
              label: Text(
                roleName == null ? 'Reset to default' : 'Reset to $roleName default',
                style: const TextStyle(fontSize: 12),
              ),
            ),
            FilledButton(
              key: const ValueKey('surface_done_editing'),
              onPressed: controller.exitEdit,
              style: FilledButton.styleFrom(
                backgroundColor: accent,
                visualDensity: VisualDensity.compact,
              ),
              child: const Text('Done', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
      );
    });
  }

  /// Reset is the one control here that is not undoable, so it asks first.
  /// Removing a card is not worth a dialog; discarding everything a clinician
  /// arranged is.
  Future<void> _confirmReset(BuildContext context, String? roleName) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset this view?'),
        content: Text(
          'Your arrangement of ${controller.registry.displayName.toLowerCase()} '
          'will be discarded and replaced with the '
          '${roleName == null ? 'default' : '$roleName default'}. This cannot be '
          'undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep mine'),
          ),
          FilledButton(
            key: const ValueKey('surface_confirm_reset'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (confirmed == true) await controller.resetToRoleDefault();
  }
}

/// The Done control, reachable however far the clinician has scrolled.
///
/// A surface can be several screens tall, and an edit bar pinned to the top of
/// the content is not somewhere you can get back to one-handed.
class SurfaceEditDonePill extends StatelessWidget {
  final SurfaceLayoutController controller;

  const SurfaceEditDonePill({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      if (!controller.editMode.value) return const SizedBox.shrink();
      return Positioned(
        right: 20,
        bottom: 20,
        child: FloatingActionButton.extended(
          key: const ValueKey('surface_done_editing_pill'),
          backgroundColor: AppTheme.action,
          foregroundColor: Colors.white,
          onPressed: controller.exitEdit,
          icon: const Icon(LucideIcons.check, size: 18),
          label: const Text('Done'),
        ),
      );
    });
  }
}

/// The only thing read mode adds to a surface.
///
/// Deliberately small and quiet: a clinician who never rearranges anything
/// should not be able to tell this machinery exists.
class SurfaceCustomiseButton extends StatelessWidget {
  final SurfaceLayoutController controller;

  const SurfaceCustomiseButton({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      if (controller.editMode.value) return const SizedBox.shrink();
      final blocked = controller.editBlockedReason;
      return Align(
        alignment: Alignment.centerRight,
        child: IconButton(
          key: const ValueKey('surface_customise'),
          tooltip: blocked ?? 'Customise this view',
          visualDensity: VisualDensity.compact,
          icon: Icon(
            LucideIcons.layoutGrid,
            size: 16,
            color: blocked == null ? Colors.grey[600] : Colors.grey[400],
          ),
          onPressed: blocked == null ? controller.enterEdit : null,
        ),
      );
    });
  }
}
