import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../design_system/design_system.dart';

/// Asks when an imaging study is booked for, as it is scheduled: the ward
/// sees "X-ray at 14:30" on the order instead of only "scheduled".
///
/// Pops the date and time, or null when the clinician backs out. Starts at
/// the next quarter hour; a slot already gone by may be chosen too - the
/// study was booked by phone and is entered after.
class ScheduleStudyDialog extends StatefulWidget {
  final String orderTitle;

  /// The clock the dialog starts from; the device's own when null.
  final DateTime? now;

  const ScheduleStudyDialog({super.key, required this.orderTitle, this.now});

  static Future<DateTime?> show(BuildContext context, {required String orderTitle}) =>
      showDialog<DateTime>(
        context: context,
        builder: (_) => ScheduleStudyDialog(orderTitle: orderTitle),
      );

  @override
  State<ScheduleStudyDialog> createState() => _ScheduleStudyDialogState();
}

class _ScheduleStudyDialogState extends State<ScheduleStudyDialog> {
  late final DateTime _now = widget.now ?? DateTime.now();
  late DateTime _at = _nextQuarter(_now);

  static DateTime _nextQuarter(DateTime t) {
    final base = DateTime(t.year, t.month, t.day, t.hour);
    return base.add(Duration(minutes: (t.minute ~/ 15 + 1) * 15));
  }

  Future<void> _pickDate() async {
    final today = DateTime(_now.year, _now.month, _now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: _at,
      firstDate: today.subtract(const Duration(days: 1)),
      lastDate: today.add(const Duration(days: 90)),
    );
    if (picked == null) return;
    setState(() => _at = DateTime(picked.year, picked.month, picked.day, _at.hour, _at.minute));
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_at),
    );
    if (picked == null) return;
    setState(() => _at = DateTime(_at.year, _at.month, _at.day, picked.hour, picked.minute));
  }

  void _set(DateTime at) => setState(() => _at = at);

  @override
  Widget build(BuildContext context) {
    final tomorrow = DateTime(_now.year, _now.month, _now.day + 1, 8);
    return AppDialog(
      key: const Key('schedule-study-dialog'),
      title: 'Schedule this study',
      maxWidth: AppDimensions.dialogSmall,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Back'),
        ),
        FilledButton(
          key: const Key('confirm-schedule'),
          onPressed: () => Navigator.of(context).pop(_at),
          child: const Text('Schedule'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('When is "${widget.orderTitle}" booked for?', style: context.text.body),
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('schedule-date'),
                  onPressed: _pickDate,
                  icon: const Icon(LucideIcons.calendar, size: 16),
                  label: Text(DateFormat('EEE d MMM yyyy').format(_at)),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('schedule-time'),
                  onPressed: _pickTime,
                  icon: const Icon(LucideIcons.clock, size: 16),
                  label: Text(DateFormat.Hm().format(_at)),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              ActionChip(label: const Text('Now'), onPressed: () => _set(_now)),
              ActionChip(
                label: const Text('In 1 h'),
                onPressed: () => _set(_now.add(const Duration(hours: 1))),
              ),
              ActionChip(
                label: const Text('Tomorrow 08:00'),
                onPressed: () => _set(tomorrow),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
