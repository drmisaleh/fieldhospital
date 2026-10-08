import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../design_system/design_system.dart';

/// What the pharmacy does with a medicine going home: check it, then supply
/// it. A supply waits for the check (the soft gate, 20261220200003): an
/// order still to be verified, or queried, offers Verify and Query to whoever
/// may verify, and its Supply button says why it waits.
class PharmacyCheckActions extends StatelessWidget {
  final MedicationOrder order;
  final bool canVerify;
  final bool canDispense;

  /// Whether some of it has been supplied already.
  final bool supplied;

  /// The Supply button's key; `rx-supply-<order id>` when null.
  final Key? supplyKey;

  final VoidCallback onVerify;
  final VoidCallback onQuery;
  final VoidCallback onSupply;

  const PharmacyCheckActions({
    super.key,
    required this.order,
    required this.canVerify,
    required this.canDispense,
    required this.onVerify,
    required this.onQuery,
    required this.onSupply,
    this.supplied = false,
    this.supplyKey,
  });

  /// Whether the order waits for the pharmacist's check.
  static bool awaitsCheck(MedicationOrder o) =>
      o.verificationStatus == VerificationStatus.pending || o.verificationStatus == VerificationStatus.queried;

  @override
  Widget build(BuildContext context) {
    if (!order.isLive) return const SizedBox.shrink();
    final waiting = awaitsCheck(order);
    final queried = order.verificationStatus == VerificationStatus.queried;
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (waiting && canVerify) ...[
          FilledButton.icon(
            key: ValueKey('rx-verify-${order.id}'),
            onPressed: onVerify,
            icon: const Icon(LucideIcons.check, size: AppDimensions.iconSm),
            label: const Text('Verify'),
          ),
          OutlinedButton.icon(
            key: ValueKey('rx-query-${order.id}'),
            onPressed: onQuery,
            icon: const Icon(LucideIcons.messageSquare, size: AppDimensions.iconSm),
            label: Text(queried ? 'Query again' : 'Query'),
          ),
        ],
        if (canDispense)
          Tooltip(
            message: waiting ? (queried ? 'Queried: supplied once it is answered and verified' : 'Verify first') : '',
            child: OutlinedButton.icon(
              key: supplyKey ?? ValueKey('rx-supply-${order.id}'),
              onPressed: waiting ? null : onSupply,
              icon: const Icon(LucideIcons.package, size: AppDimensions.iconSm),
              label: Text(supplied ? 'Supply more' : 'Supply'),
            ),
          ),
      ],
    );
  }
}
