import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/checkpoint_form.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../design_system/design_system.dart';

/// Says, before anyone presses Discharge, which checkpoint forms still hold
/// it: the same forms checkpoint_forms_hold_discharge would name in its
/// refusal. Nothing when none do.
class CheckpointFormsHoldBanner extends StatelessWidget {
  /// The encounter's due forms; those that hold discharge are listed.
  final List<CheckpointFormDue> due;

  /// The way the patient is leaving; only forms that hold it are listed.
  final EncounterDisposition disposition;

  const CheckpointFormsHoldBanner({
    super.key,
    required this.due,
    required this.disposition,
  });

  @override
  Widget build(BuildContext context) {
    final holding = [
      for (final d in due)
        if (d.holds(disposition)) d,
    ];
    if (holding.isEmpty) return const SizedBox.shrink();
    final colors = context.colors;
    return Container(
      key: const Key('checkpoint-forms-hold-banner'),
      padding: AppInsets.cardDense,
      decoration: BoxDecoration(
        color: AppColors.tint(colors.warning),
        borderRadius: AppRadius.insetAll,
        border: Border.all(color: AppColors.tintBorder(colors.warning)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            LucideIcons.lock,
            size: AppDimensions.iconMd,
            color: colors.warningStrong,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  holding.length == 1
                      ? 'Sign this care prompt before discharge'
                      : 'Sign these care prompts before discharge',
                  style: context.text.cardTitle,
                ),
                const SizedBox(height: AppSpacing.xs),
                for (final d in holding)
                  Text(
                    d.responseStatus == CheckpointResponseStatus.draft
                        ? '${d.title} - draft, not signed'
                        : d.title,
                    style: context.text.body,
                  ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'They are on the chart, under Care prompts.',
                  style: context.text.caption,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
