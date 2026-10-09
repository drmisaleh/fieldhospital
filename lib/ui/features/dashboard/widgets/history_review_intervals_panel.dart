import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/patient_history.dart';
import '../../../../data/services/database_service.dart';
import '../../../design_system/design_system.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_history_feed.dart';

/// How long a review of each section of a patient's history lasts before
/// the chart asks for it again (hospital_settings.history_review_days,
/// 20261229100000). For whoever configures the facility.
class HistoryReviewIntervalsPanel extends StatefulWidget {
  const HistoryReviewIntervalsPanel({super.key});

  @override
  State<HistoryReviewIntervalsPanel> createState() => _HistoryReviewIntervalsPanelState();
}

class _HistoryReviewIntervalsPanelState extends State<HistoryReviewIntervalsPanel> {
  HistoryReviewPolicy? _policy;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final p = await Get.find<DatabaseService>().getHistoryReviewPolicy();
      if (mounted) setState(() => _policy = p);
    } catch (_) {
      if (mounted) setState(() => _policy = const HistoryReviewPolicy());
    }
  }

  Future<void> _change(HistorySection s) async {
    final current = (_policy ?? const HistoryReviewPolicy()).daysFor(s);
    final days = await showAppDialog<int>(
      context: context,
      builder: (_) => _DaysDialog(section: s, days: current),
    );
    if (days == null || days == current || !mounted) return;
    setState(() => _saving = true);
    try {
      await Get.find<DatabaseService>().setHistoryReviewDays({s: days});
      PatientHistoryFeed.invalidatePolicy();
      await _load();
      AppToast.success('Review interval saved', '${s.label}: every $days days.');
    } catch (e) {
      AppToast.error('Review interval not saved', '$e'.replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final policy = _policy;
    final mayChange =
        Get.isRegistered<AuthController>() && Get.find<AuthController>().can(AppPermissions.configureFacility);
    return AppCard(
      key: const Key('history-review-intervals-panel'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppSectionHeader(
            title: 'History review intervals',
            icon: LucideIcons.history,
            subtitle: "How long a review of each part of a patient's history lasts before the chart asks again",
          ),
          const SizedBox(height: AppSpacing.md),
          if (policy == null)
            const AppLoadingState()
          else
            for (final s in HistorySection.values)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: AppDetailRow.custom(
                  label: s.label,
                  valueWidget: Wrap(
                    spacing: AppSpacing.sm,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Every ${policy.daysFor(s)} days',
                        key: Key('history-interval-${s.wire}'),
                        style: context.text.clinicalValue,
                      ),
                      if (mayChange)
                        TextButton(
                          key: Key('history-interval-change-${s.wire}'),
                          style: AppButtonStyles.dense(),
                          onPressed: _saving ? null : () => _change(s),
                          child: const Text('Change'),
                        ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

class _DaysDialog extends StatefulWidget {
  const _DaysDialog({required this.section, required this.days});

  final HistorySection section;
  final int days;

  @override
  State<_DaysDialog> createState() => _DaysDialogState();
}

class _DaysDialogState extends State<_DaysDialog> {
  late final _days = TextEditingController(text: '${widget.days}');
  String? _error;

  @override
  void dispose() {
    _days.dispose();
    super.dispose();
  }

  void _save() {
    final d = int.tryParse(_days.text.trim());
    if (d == null || d < 1 || d > 3650) {
      setState(() => _error = 'A whole number of days from 1 to 3650.');
      return;
    }
    Navigator.of(context).pop(d);
  }

  @override
  Widget build(BuildContext context) => AppDialog(
        title: widget.section.label,
        subtitle: 'Ask for a review again after this many days.',
        icon: LucideIcons.history,
        maxWidth: AppDimensions.dialogSmall,
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(key: const Key('history-interval-save'), onPressed: _save, child: const Text('Save')),
        ],
        child: TextField(
          key: const Key('history-interval-days'),
          controller: _days,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: 'Days', errorText: _error),
          onSubmitted: (_) => _save(),
        ),
      );
}
