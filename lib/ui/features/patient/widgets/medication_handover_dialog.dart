import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/medication_handover.dart';
import '../../../../data/models/medication_models.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

/// The MAR at shift change: what is outstanding, what happened this shift
/// and what comes next, for the nurse taking over (MedicationHandover). It
/// can be copied into a note or a message.
class MedicationHandoverDialog extends StatelessWidget {
  final MedicationHandover handover;

  const MedicationHandoverDialog({super.key, required this.handover});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final h = handover;
    String slot(MedicationChartSlot s) => '${MedicationHandover.doseOf(s.order)} · due ${h.timeOf(s.scheduledTime)}';
    String at(MedicationAdministrationRecord r) => h.timeOf(r.administeredTime ?? r.createdAt);

    final sections = <Widget>[
      _section(context, 'overdue', 'Overdue', colors.dangerStrong, h.overdue.map(slot)),
      _section(context, 'due', 'Due now', colors.warningStrong, h.dueNow.map(slot)),
      _section(context, 'missed', 'Missed', colors.dangerStrong, h.missed.map(slot)),
      _section(context, 'not-given', 'Not given this shift', colors.warningStrong, h.notGiven.map((r) {
        final why = r.reasonNotGiven?.trim();
        return '${MedicationHandover.recordDose(r)} · ${r.status.displayName.toLowerCase()} at ${at(r)}'
            '${why == null || why.isEmpty ? '' : ': $why'}';
      })),
      _section(context, 'reassess', 'PRN reassessment', colors.infoStrong, h.reassessments.map((r) {
        final due = r.reassessDueAt!;
        return '${MedicationHandover.recordDose(r)} · given ${at(r)}'
            '${r.prnReason == null ? '' : ' for ${r.prnReason}'} · '
            '${due.isAfter(h.now) ? 'reassess at' : 'reassessment due since'} ${h.timeOf(due)}';
      })),
      _section(context, 'given', 'Given this shift', colors.successStrong, h.given.map((r) {
        return '${MedicationHandover.recordDose(r)} · ${at(r)}${r.prnReason == null ? '' : ' (PRN for ${r.prnReason})'}';
      })),
      _section(context, 'next', 'Due in the next 6 hours', colors.textSecondary,
          h.dueNext.map((d) => '${MedicationHandover.doseOf(d.order)} · ${h.timeOf(d.at)}')),
      _section(context, 'infusions', 'Infusions', colors.infoStrong,
          h.infusions.map((o) => '${o.medicationName}: ${MedicationHandover.infusionStatus(o)}')),
      _section(context, 'hold', 'On hold', colors.warningStrong, h.onHold.map(MedicationHandover.doseOf)),
    ];

    return AppDialog(
      key: const Key('mar-handover'),
      title: 'Medication handover',
      subtitle: '${h.shiftName} shift, from ${h.timeOf(h.shiftStart)} to ${h.timeOf(h.now)}',
      icon: LucideIcons.clipboardList,
      maxWidth: AppDimensions.dialogLarge,
      actions: [
        OutlinedButton.icon(
          key: const Key('mar-handover-copy'),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: h.toPlainText()));
            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              const SnackBar(content: Text('Handover copied')),
            );
          },
          icon: const Icon(LucideIcons.copy, size: AppDimensions.iconSm),
          label: const Text('Copy'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Done'),
        ),
      ],
      child: h.isEmpty
          ? Text(
              'Nothing outstanding, and nothing charted this shift.',
              key: const Key('mar-handover-empty'),
              style: context.text.body.copyWith(color: colors.textMuted),
            )
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: sections),
    );
  }

  /// One part of the handover, left out when it has nothing.
  Widget _section(BuildContext context, String key, String title, Color hue, Iterable<String> items) {
    final list = items.toList();
    if (list.isEmpty) return const SizedBox.shrink();
    return Padding(
      key: ValueKey('mar-handover-$key'),
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(title, style: context.text.sectionTitle.copyWith(color: hue)),
              AppBadge(label: '${list.length}', color: hue, outlined: true),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          AppInset(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final item in list)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
                    child: Text(item, style: context.text.body),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
