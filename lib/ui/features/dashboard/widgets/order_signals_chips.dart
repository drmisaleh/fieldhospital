import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_action_step.dart';
import '../../../../data/models/standing_order_schedule.dart';
import '../../patient/widgets/order_row.dart';
import '../controllers/ward_order_signals_controller.dart';

/// On a ward card, what waits on the patient's orders: "2 new results",
/// "3 new orders", "1 overdue". Nothing when nothing waits, or when the ward
/// list has not registered [WardOrderSignalsController].
///
/// [compact] fits a bed tile: an icon and a number each, the words in a
/// tooltip.
class OrderSignalsChips extends StatelessWidget {
  final String encounterId;
  final bool compact;

  const OrderSignalsChips({super.key, required this.encounterId, this.compact = false});

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<WardOrderSignalsController>()) return const SizedBox.shrink();
    final ctrl = Get.find<WardOrderSignalsController>();
    return Obx(() {
      final s = ctrl.signalsFor(encounterId);
      if (s.isEmpty) return const SizedBox.shrink();
      return Wrap(
        key: Key('order-signals-$encounterId'),
        spacing: compact ? 4 : 6,
        runSpacing: 4,
        children: [
          if (s.newResults > 0)
            _chip(LucideIcons.fileCheck, s.newResults,
                s.newResults == 1 ? 'new result' : 'new results', ActionStanding.pending.color),
          if (s.unacknowledged > 0)
            _chip(LucideIcons.bellRing, s.unacknowledged,
                s.unacknowledged == 1 ? 'new order' : 'new orders', newOrderColor),
          if (s.overdue > 0)
            _chip(LucideIcons.alarmClock, s.overdue, 'overdue', DueState.overdue.color),
          if (s.drawsDue > 0)
            _chip(LucideIcons.testTube, s.drawsDue, s.drawsDue == 1 ? 'draw due' : 'draws due',
                DueState.due.color),
        ],
      );
    });
  }

  Widget _chip(IconData icon, int count, String words, Color color) {
    final label = '$count $words';
    return Tooltip(
      message: label,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: compact ? 5 : 8, vertical: compact ? 1 : 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: compact ? 11 : 12, color: color),
            SizedBox(width: compact ? 2 : 4),
            Text(
              compact ? '$count' : label,
              style: TextStyle(
                fontSize: compact ? 10 : 11,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
