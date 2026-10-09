import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/services/live_feeds.dart';
import '../../../design_system/design_system.dart';

/// Says which live data is not current, across the top of the workspace.
///
/// A feed that fails ([LiveFeeds]) keeps its last rows on screen and is
/// opened again on its own; this says so meanwhile, so an empty board or a
/// medication chart without today's doses is not taken for the truth. Not
/// dismissible: it goes when the feed delivers again.
class LiveDataBanner extends StatelessWidget {
  const LiveDataBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final feeds = LiveFeeds.instance;
    return Obx(() {
      final failing = feeds.failingFeeds;
      if (failing.isEmpty) return const SizedBox.shrink();
      final colors = context.colors;
      final why = {for (final e in feeds.failures.values) e}.join('\n');
      return Container(
        key: const Key('live-data-banner'),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.xs),
        decoration: BoxDecoration(
          color: AppColors.tint(colors.warning),
          border: Border(bottom: BorderSide(color: AppColors.tintBorder(colors.warning))),
        ),
        child: Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xxs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Icon(LucideIcons.wifiOff, size: AppDimensions.iconMd, color: colors.warningStrong),
            Tooltip(
              message: why,
              child: Text(
                'Not live: ${failing.join(', ')}. What is shown may be out of date; reconnecting.',
                style: context.text.body,
              ),
            ),
            TextButton(
              key: const Key('live-data-retry'),
              onPressed: feeds.retryAll,
              child: const Text('Retry now'),
            ),
          ],
        ),
      );
    });
  }
}
