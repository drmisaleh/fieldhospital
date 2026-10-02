import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/lab_draw_schedule.dart';
import '../../../design_system/design_system.dart';

/// When a lab request is drawn, and whether it repeats, as the order form
/// holds it before it is added.
class LabDrawTiming {
  /// Which quick pick it came from, for the chips: now, morning, evening,
  /// in4h, in6h or custom.
  final String choice;

  /// Null is now.
  final DateTime? drawAt;

  /// Null draws once; otherwise the hours between draws.
  final int? everyHours;
  final int count;

  const LabDrawTiming({this.choice = 'now', this.drawAt, this.everyHours, this.count = 3});

  static const now = LabDrawTiming();

  bool get repeats => everyHours != null;

  /// The draws a series of [everyHours] may have, kept within the cap.
  int get boundedCount =>
      everyHours == null ? 1 : count.clamp(2, LabRepeat.maxCountFor(everyHours!));

  LabDrawTiming withWhen(String choice, DateTime? drawAt) =>
      LabDrawTiming(choice: choice, drawAt: drawAt, everyHours: everyHours, count: count);

  LabDrawTiming withRepeat(int? everyHours, {int? count}) => LabDrawTiming(
        choice: choice,
        drawAt: drawAt,
        everyHours: everyHours,
        count: count ?? this.count,
      );

  factory LabDrawTiming.of(LabActionOrder order) => LabDrawTiming(
        choice: order.drawAt == null ? 'now' : 'custom',
        drawAt: order.drawAt,
        everyHours: (order.seriesCount ?? 1) > 1 ? order.seriesEveryHours : null,
        count: order.seriesCount ?? 3,
      );
}

/// "Draw at Thu 3 Oct 06:00", "3 draws daily from Thu 3 Oct 06:00" - what a
/// staged lab request's timing is, or null when it is one draw now.
String? labTimingSummary(LabActionOrder order) {
  final at = order.drawAt == null ? 'now' : DateFormat('EEE d MMM HH:mm').format(order.drawAt!);
  final count = order.seriesCount ?? 1;
  if (count > 1 && order.seriesEveryHours != null) {
    return '$count draws ${LabRepeat.describeEvery(order.seriesEveryHours!)} from $at';
  }
  return order.drawAt == null ? null : 'Draw at $at';
}

/// The lab section's "When to draw" and "Repeat": the 06:00 bloods ordered
/// on the evening round, and the daily FBC for three days.
class LabDrawTimingPicker extends StatelessWidget {
  final LabDrawTiming value;
  final ValueChanged<LabDrawTiming> onChanged;
  final LabRoundTimes rounds;

  /// When "now" is. The clock, unless a test fixes it.
  final DateTime? now;

  const LabDrawTimingPicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.rounds = LabRoundTimes.defaults,
    this.now,
  });

  static const _everies = [24, 12, 8, 6];
  static const _counts = [2, 3, 5, 7, 14];

  Future<void> _pick(BuildContext context) async {
    final at = now ?? DateTime.now();
    final start = value.drawAt ?? at;
    final day = await showDatePicker(
      context: context,
      initialDate: start,
      firstDate: DateTime(at.year, at.month, at.day),
      lastDate: at.add(const Duration(days: LabRepeat.maxDays)),
      helpText: 'Draw on',
    );
    if (day == null || !context.mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(start),
      helpText: 'Draw at',
    );
    if (time == null) return;
    onChanged(value.withWhen('custom', DateTime(day.year, day.month, day.day, time.hour, time.minute)));
  }

  @override
  Widget build(BuildContext context) {
    final at = now ?? DateTime.now();
    final colors = context.colors;
    Widget chip(String key, String label, bool selected, VoidCallback onTap) => ChoiceChip(
          key: Key('lab-$key'),
          label: Text(label),
          selected: selected,
          showCheckmark: false,
          color: AppChip.fill(context, selected: colors.selected),
          onSelected: (_) => onTap(),
        );

    final times = value.repeats
        ? LabRepeat(everyHours: value.everyHours!, count: value.boundedCount)
            .drawTimes(value.drawAt ?? at)
        : const <DateTime>[];
    String clock(DateTime t) => DateFormat('EEE d MMM HH:mm').format(t);

    return Column(
      key: const Key('lab-draw-timing'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('When to draw', style: context.text.label),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            chip('draw-now', 'Now', value.choice == 'now', () => onChanged(value.withWhen('now', null))),
            chip('draw-morning', 'Morning round (${rounds.morning})', value.choice == 'morning',
                () => onChanged(value.withWhen('morning', rounds.nextMorning(at)))),
            chip('draw-evening', 'Evening round (${rounds.evening})', value.choice == 'evening',
                () => onChanged(value.withWhen('evening', rounds.nextEvening(at)))),
            chip('draw-in4h', 'In 4 h', value.choice == 'in4h',
                () => onChanged(value.withWhen('in4h', at.add(const Duration(hours: 4))))),
            chip('draw-in6h', 'In 6 h', value.choice == 'in6h',
                () => onChanged(value.withWhen('in6h', at.add(const Duration(hours: 6))))),
            chip('draw-custom', 'Pick a time', value.choice == 'custom', () => _pick(context)),
          ],
        ),
        if (value.drawAt != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Draw at ${clock(value.drawAt!)}. Scheduled until shortly before then: not on the '
            "ward's draw list or the laboratory's bench yet.",
            key: const Key('lab-draw-at-text'),
            style: context.text.caption,
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        Text('Repeat', style: context.text.label),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            chip('repeat-once', 'Once', !value.repeats, () => onChanged(value.withRepeat(null))),
            for (final every in _everies)
              chip('repeat-$every', every == 24 ? 'Daily' : 'Every $every h', value.everyHours == every,
                  () => onChanged(value.withRepeat(every))),
          ],
        ),
        if (value.repeats) ...[
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Draws', style: context.text.label),
              for (final n in _counts.where((n) => n <= LabRepeat.maxCountFor(value.everyHours!)))
                chip('repeat-count-$n', '$n', value.boundedCount == n,
                    () => onChanged(value.withRepeat(value.everyHours, count: n))),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            '${times.length} draws, ${LabRepeat.describeEvery(value.everyHours!)}: '
            '${clock(times.first)} to ${clock(times.last)}. A series runs a week at most, '
            'then is renewed.',
            key: const Key('lab-repeat-text'),
            style: context.text.caption,
          ),
        ],
      ],
    );
  }
}
