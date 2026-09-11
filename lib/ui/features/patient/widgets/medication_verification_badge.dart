import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_action_models.dart';

/// The pharmacy's check of [order], beside its name on the medication chart
/// (docs/pharmacy-portal-design.md §5). A badge, not a gate: an unverified or
/// queried order can still be given, and the chart says so. Nothing for an
/// order that needs no check.
class MedicationVerificationBadge extends StatelessWidget {
  final MedicationOrder order;

  const MedicationVerificationBadge({super.key, required this.order});

  @override
  Widget build(BuildContext context) {
    final by = order.verifiedBy ?? 'the pharmacy';
    final at = order.verifiedAt == null ? '' : ', ${DateFormat('d MMM HH:mm').format(order.verifiedAt!)}';
    switch (order.verificationStatus) {
      case VerificationStatus.notRequired:
        return const SizedBox.shrink();
      case VerificationStatus.pending:
        return _chip(
          'Unverified',
          LucideIcons.clock,
          const Color(0xFFB45309),
          'Not yet checked by the pharmacy. It can still be given.',
        );
      case VerificationStatus.queried:
        return _chip(
          'Pharmacy query',
          LucideIcons.messageSquare,
          const Color(0xFFBE123C),
          'Queried by $by$at: ${order.verificationNote ?? 'speak to the pharmacist'}',
        );
      case VerificationStatus.verified:
        return _chip(
          'Verified',
          LucideIcons.check,
          const Color(0xFF15803D),
          'Checked by $by$at${order.verificationNote == null ? '' : ': ${order.verificationNote}'}',
        );
    }
  }

  Widget _chip(String label, IconData icon, Color color, String tooltip) => Tooltip(
        message: tooltip,
        child: Container(
          key: ValueKey('verification-badge-${order.id}'),
          margin: const EdgeInsets.only(left: 6),
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          decoration: BoxDecoration(
            color: color.withAlpha(24),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: color.withAlpha(90)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 10, color: color),
              const SizedBox(width: 3),
              Text(label, style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: color)),
            ],
          ),
        ),
      );
}
