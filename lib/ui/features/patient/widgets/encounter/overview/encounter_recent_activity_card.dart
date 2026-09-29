import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../../app/routes/app_links.dart';
import '../../../models/encounter_timeline_models.dart';
import '../../../../../../app/theme/app_theme.dart';

/// The last few things that happened, as a way in to the timeline rather than a
/// substitute for it — which is why it shows four entries and a link, and why it
/// needs [onGoToTab].

Widget buildEncounterRecentActivityCard(
  BuildContext context,
  List<EncounterEventItem> timelineEvents,
  void Function(EncounterTab) onGoToTab,
) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final recent = timelineEvents.take(4).toList();

  return Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(
        color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // Flexible with an ellipsis rather than a fixed Row: a clinician
            // can now make this card as narrow as a third of the screen, and a
            // heading is the part of a card that may safely be cut.
            Flexible(
              child: Row(
                children: const [
                  Icon(LucideIcons.history, size: 16, color: AppTheme.actionBright),
                  SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'RECENT ACTIVITY',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: () => onGoToTab(EncounterTab.timeline),
              child: const Text(
                'View Timeline →',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        const Divider(height: 16),
        if (recent.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'No activity logged yet',
              style: TextStyle(
                fontSize: 12,
                fontStyle: FontStyle.italic,
                color: Colors.grey[500],
              ),
            ),
          )
        else
          Column(
            children: recent.map((item) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      DateFormat('HH:mm').format(item.date),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.grey[400] : Colors.grey[600],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title ?? item.type.name,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          if (item.subtitle != null &&
                              item.subtitle!.isNotEmpty)
                            Text(
                              item.subtitle!,
                              style: TextStyle(
                                fontSize: 11,
                                color: isDark
                                    ? Colors.grey[400]
                                    : Colors.grey[600],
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
