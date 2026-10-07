import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../../app/routes/app_links.dart';
import '../../../models/encounter_timeline_models.dart';
import '../../../../../design_system/design_system.dart';

/// The last few things that happened, as a way in to the timeline rather than a
/// substitute for it — which is why it shows four entries and a link, and why it
/// needs [onGoToTab].

Widget buildEncounterRecentActivityCard(
  BuildContext context,
  List<EncounterEventItem> timelineEvents,
  void Function(EncounterTab) onGoToTab,
) {
  final colors = context.colors;
  final recent = timelineEvents.take(4).toList();

  return AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The title wraps rather than pushing the link off the card: a
        // clinician can make this card as narrow as a third of the screen.
        // The link has at most half the row, and wraps inside it at a large
        // text size.
        LayoutBuilder(
          builder: (context, constraints) => AppSectionHeader(
            icon: LucideIcons.history,
            title: 'RECENT ACTIVITY',
            color: colors.accent,
            tintTitle: false,
            trailing: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: constraints.maxWidth / 2),
              child: TextButton(
                onPressed: () => onGoToTab(EncounterTab.timeline),
                child: const Text('View Timeline →', textAlign: TextAlign.end),
              ),
            ),
          ),
        ),
        const Divider(height: AppSpacing.lg),
        if (recent.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            child: Text(
              'No activity logged yet',
              style: context.text.bodySmall.copyWith(
                fontStyle: FontStyle.italic,
                color: colors.textMuted,
              ),
            ),
          )
        else
          Column(
            children: recent.map((item) {
              return Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.smPlus),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      DateFormat('HH:mm').format(item.date),
                      style: AppTypography.badge.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title ?? item.type.name,
                            style: AppTypography.bodySmall.copyWith(
                              fontWeight: FontWeight.bold,
                              color: colors.textPrimary,
                            ),
                          ),
                          if (item.subtitle != null &&
                              item.subtitle!.isNotEmpty)
                            Text(
                              item.subtitle!,
                              style: context.text.caption.copyWith(
                                color: colors.textSecondary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
      ],
    ),
  );
}
