import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_action_models.dart';

/// What the pharmacy has supplied for [order], beside its name on the
/// medication chart (docs/pharmacy-portal-design.md §5): how long it lasts,
/// or that it has run out. Nothing when the pharmacy has supplied nothing,
/// since many drugs come from ward stock.
class MedicationSupplyBadge extends StatelessWidget {
  final MedicationOrder order;

  /// The time to judge the supply at; now when null.
  final DateTime? now;

  const MedicationSupplyBadge({super.key, required this.order, this.now});

  @override
  Widget build(BuildContext context) {
    final supply = order.supply;
    if (supply == null || !order.isLive) return const SizedBox.shrink();
    final until = supply.suppliedUntil;
    final tooltip = [
      '${supply.quantityLabel} issued to the ward',
      if (supply.lastDispensedAt != null) 'last on ${DateFormat('d MMM HH:mm').format(supply.lastDispensedAt!)}',
    ].join(', ');
    switch (supply.stateAt(now ?? DateTime.now())) {
      case SupplyState.none:
        return const SizedBox.shrink();
      case SupplyState.ok:
        return _chip(
          until == null ? 'Supplied' : 'Supply to ${DateFormat('d MMM').format(until)}',
          const Color(0xFF475569),
          tooltip,
        );
      case SupplyState.endingSoon:
        return _chip('Supply ends ${DateFormat('HH:mm').format(until!)}', const Color(0xFFB45309), tooltip);
      case SupplyState.ranOut:
        return _chip('Supply ran out', const Color(0xFFBE123C), tooltip);
    }
  }

  Widget _chip(String label, Color color, String tooltip) => Tooltip(
        message: tooltip,
        child: Container(
          key: ValueKey('supply-badge-${order.id}'),
          margin: const EdgeInsets.only(left: 6),
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          decoration: BoxDecoration(
            color: color.withAlpha(20),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: color.withAlpha(80)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(LucideIcons.package, size: 10, color: color),
              const SizedBox(width: 3),
              Text(label, style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: color)),
            ],
          ),
        ),
      );
}
