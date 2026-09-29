import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../auth/controllers/auth_controller.dart';
import '../controllers/surface_layout_controller.dart';
import '../../../../../app/theme/app_theme.dart';

/// Says so when a surface is not showing what the clinician arranged.
///
/// Follows `DegradedAccessBanner`: it names the consequence rather than the
/// cause, offers the one action that mends it, and is **not dismissible** while
/// the condition lasts — hiding it quietly is the failure this replaces.
///
/// Two conditions, deliberately worded differently:
///
///  - the saved arrangement could not be read, so this is the default and
///    changes will not be kept;
///  - the saved arrangement was written by a newer build, so this session is
///    leaving it alone rather than overwriting it.
///
/// The second is the one that would otherwise look like data loss on a shared
/// tablet part-way through a rollout.
class SurfaceLayoutNotice extends StatelessWidget {
  final SurfaceLayoutController controller;

  const SurfaceLayoutNotice({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final failed = controller.loadError.value != null;
      final newer = controller.sawNewerSchema.value;
      if (!failed && !newer) return const SizedBox.shrink();

      final roleName = Get.isRegistered<AuthController>()
          ? Get.find<AuthController>()
              .getRoleDisplayName(Get.find<AuthController>().user.value?.role)
          : 'your role';

      final message = newer
          ? 'This ${controller.registry.displayName.toLowerCase()} was arranged '
              'by a newer version of the app. Showing the $roleName default '
              'instead, and leaving your arrangement untouched.'
          : 'Your saved ${controller.registry.displayName.toLowerCase()} could '
              'not be loaded — showing the $roleName default. Changes will not '
              'be saved.';

      // Amber rather than red: nothing clinical is wrong or hidden, and the red
      // on this screen belongs to allergies and to MCI.
      const accent = Color(0xFFB45309);

      return Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: accent.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            const Icon(LucideIcons.layoutGrid, size: 16, color: accent),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: accent,
                ),
              ),
            ),
            if (failed) ...[
              const SizedBox(width: 12),
              TextButton(
                key: const ValueKey('retry-surface-layout'),
                onPressed: controller.retry,
                child: const Text(
                  'Retry',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: accent,
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    });
  }
}

/// Announces widgets that appeared in this release, once.
///
/// A new card turning up unexplained reads as a bug; a new card nobody is told
/// about reaches nobody, because clinicians do not browse galleries looking for
/// what the team shipped for them. So it is added *and* mentioned, exactly once
/// per widget per user — the ledger in the saved layout is what makes "once"
/// true rather than "every load".
class SurfaceNewWidgetNotice extends StatelessWidget {
  final SurfaceLayoutController controller;

  const SurfaceNewWidgetNotice({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final ids = controller.newWidgetIds;
      if (ids.isEmpty) return const SizedBox.shrink();

      final titles = ids
          .map((id) => controller.registry.metaById(id)?.title)
          .whereType<String>()
          .toList();
      if (titles.isEmpty) return const SizedBox.shrink();

      final what = titles.length == 1
          ? '${titles.single} is new'
          : '${titles.take(titles.length - 1).join(', ')} and ${titles.last} '
              'are new';

      const accent = AppTheme.action;

      return Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: accent.withValues(alpha: 0.30)),
        ),
        child: Row(
          children: [
            const Icon(LucideIcons.sparkles, size: 16, color: accent),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '$what — added to the bottom of your '
                '${controller.registry.displayName.toLowerCase()}.',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: accent,
                ),
              ),
            ),
            IconButton(
              key: const ValueKey('dismiss-surface-new-widgets'),
              tooltip: 'Dismiss',
              icon: const Icon(LucideIcons.x, size: 14, color: accent),
              onPressed: controller.dismissNewWidgetNotice,
            ),
          ],
        ),
      );
    });
  }
}
