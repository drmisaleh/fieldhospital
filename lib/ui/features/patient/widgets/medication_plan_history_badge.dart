import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/medication_models.dart';
import '../../../../data/services/database_service.dart';

/// Shows a small indicator when a medication order's audit trail
/// ([MedicationOrderActionLog] entries) contains more than one distinct
/// clinical plan — i.e. the order was created under one plan and later
/// modified (held/resumed/adjusted/stopped) under a different one.
///
/// Renders nothing while loading or when only a single plan (or none) is
/// on record, so it's safe to drop next to any order's name unconditionally.
class MedicationPlanHistoryBadge extends StatelessWidget {
  final String orderId;

  const MedicationPlanHistoryBadge({super.key, required this.orderId});

  @override
  Widget build(BuildContext context) {
    final db = Get.find<DatabaseService>();
    return StreamBuilder<List<MedicationOrderActionLog>>(
      stream: db.getMedicationOrderActionsStream(orderId),
      builder: (context, snapshot) {
        final entries = snapshot.data ?? const <MedicationOrderActionLog>[];
        final planEntries =
            entries.where((e) => e.planId != null && e.planId!.isNotEmpty).toList()
              ..sort((a, b) => a.performedAt.compareTo(b.performedAt));

        final distinctPlanIds = planEntries.map((e) => e.planId).toSet();
        if (distinctPlanIds.length < 2) return const SizedBox.shrink();

        final lastEntry = planEntries.last;
        final lastPlanTitle = lastEntry.planTitle ?? 'another plan';

        return Tooltip(
          message: planEntries
              .map((e) =>
                  '${e.actionType.displayName} via "${e.planTitle ?? 'Untitled Plan'}" — '
                  '${DateFormat('dd MMM, HH:mm').format(e.performedAt)}')
              .join('\n'),
          child: Container(
            margin: const EdgeInsets.only(left: 6),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFFEDE9FE),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFF8B5CF6)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(LucideIcons.gitBranch, size: 10, color: Color(0xFF6D28D9)),
                const SizedBox(width: 3),
                Flexible(
                  child: Text(
                    'Modified via $lastPlanTitle',
                    style: const TextStyle(
                      fontSize: 9,
                      color: Color(0xFF6D28D9),
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
