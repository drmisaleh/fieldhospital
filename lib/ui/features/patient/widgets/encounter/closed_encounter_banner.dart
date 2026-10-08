import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

/// Says, above a closed encounter's chart or canvas, that it is read-only
/// and how it is changed: a closed visit takes no new orders, notes or
/// edits (ClinicalService.isClosed), only addenda to its signed notes.
class ClosedEncounterBanner extends StatelessWidget {
  final ClinicalService encounter;

  const ClosedEncounterBanner({super.key, required this.encounter});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final discharged = encounter.dischargeDateTime;
    final message = discharged != null
        ? 'This visit was closed on '
            '${DateFormat('dd MMM yyyy, HH:mm').format(discharged)} and is '
            'read-only: no new orders, notes or changes. Signed notes still '
            'take an addendum. Revert the discharge to change the record.'
        : 'This visit was cancelled as opened in error and is read-only.';

    return Container(
      key: const ValueKey('closed-encounter-banner'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: AppColors.tint(colors.textMuted),
        border: Border(
          bottom: BorderSide(color: AppColors.tintBorder(colors.textMuted)),
        ),
      ),
      child: Row(
        children: [
          Icon(
            LucideIcons.lock,
            size: AppDimensions.iconSm,
            color: colors.textSecondary,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: context.text.bodySmall.copyWith(color: colors.textBody),
            ),
          ),
        ],
      ),
    );
  }
}
