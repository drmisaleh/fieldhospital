import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../design_system/design_system.dart';

/// A board's warning that some open visits have been open far too long.
///
/// An ER visit open for days, or an outpatient "ready since" last week, is
/// almost always a patient who left without the visit being closed. On the
/// board they looked like everyone else, marked only by a small red time
/// chip, so the counts and Call Next were quietly wrong.
class StaleVisitsNotice extends StatelessWidget {
  final String title;
  final String message;

  const StaleVisitsNotice({super.key, required this.title, required this.message});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppCard(
      color: AppColors.tint(colors.warning),
      borderColor: AppColors.tintBorder(colors.warning),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(LucideIcons.clockAlert, size: AppDimensions.iconMd, color: colors.warning),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.text.cardTitle),
                const SizedBox(height: AppSpacing.xxs),
                Text(message, style: context.text.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
