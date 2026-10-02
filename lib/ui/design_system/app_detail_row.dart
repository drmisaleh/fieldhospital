import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';

/// A label and its value on one line: "Arrival mode ... Ambulance". The
/// label sits back (13, muted), the value is what the reader came for (13
/// bold, right-aligned). Both wrap; neither is cut.
///
/// The label takes two parts of the width and the value three, as the
/// encounter chart's rows always have. Below about 320px of width - which a
/// large text size reaches on a phone - the value moves under its label.
class AppDetailRow extends StatelessWidget {
  final String label;
  final String value;
  final IconData? icon;

  /// A value with more to it than text: a badge, a link.
  final Widget? valueWidget;

  const AppDetailRow({
    super.key,
    required this.label,
    required this.value,
    this.icon,
  }) : valueWidget = null;

  const AppDetailRow.custom({
    super.key,
    required this.label,
    required Widget this.valueWidget,
    this.icon,
  }) : value = '';

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final labelStyle = AppTypography.tableCell.copyWith(
      fontWeight: FontWeight.w500,
      color: colors.textMuted,
    );
    final valueStyle = context.text.clinicalValue;
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked =
            constraints.maxWidth / AppDimensions.textFactor(context) < 320;
        final labelText = Text(label, style: labelStyle);
        final valueChild =
            valueWidget ??
            Text(
              value,
              textAlign: stacked ? TextAlign.start : TextAlign.end,
              style: valueStyle,
            );
        final iconWidget = icon == null
            ? null
            : Padding(
                padding: const EdgeInsets.only(right: AppSpacing.smPlus),
                child: Icon(
                  icon,
                  size: AppDimensions.iconSm,
                  color: colors.textMuted,
                ),
              );
        if (stacked) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ?iconWidget,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    labelText,
                    const SizedBox(height: AppSpacing.xxs),
                    valueChild,
                  ],
                ),
              ),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ?iconWidget,
            Expanded(flex: 2, child: labelText),
            const SizedBox(width: AppSpacing.smPlus),
            Expanded(
              flex: 3,
              child: valueWidget == null
                  ? valueChild
                  : Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: valueChild,
                    ),
            ),
          ],
        );
      },
    );
  }
}
