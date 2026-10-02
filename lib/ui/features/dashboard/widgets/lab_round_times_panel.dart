import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/lab_draw_schedule.dart';
import '../../../../data/services/database_service.dart';
import '../../../design_system/design_system.dart';
import '../../auth/controllers/auth_controller.dart';

/// The hospital's ward round times - what "Morning round" and "Evening
/// round" on a lab order mean (hospital_settings). For whoever configures
/// the facility; set once for the whole hospital.
class LabRoundTimesPanel extends StatefulWidget {
  const LabRoundTimesPanel({super.key});

  @override
  State<LabRoundTimesPanel> createState() => _LabRoundTimesPanelState();
}

class _LabRoundTimesPanelState extends State<LabRoundTimesPanel> {
  LabRoundTimes? _times;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final times = await Get.find<DatabaseService>().getLabRoundTimes();
      if (mounted) setState(() => _times = times);
    } catch (_) {
      if (mounted) setState(() => _times = LabRoundTimes.defaults);
    }
  }

  Future<void> _change({required bool morning}) async {
    final current = _times ?? LabRoundTimes.defaults;
    final minutes = morning ? current.morningMinutes : current.eveningMinutes;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
      helpText: morning ? 'Morning round' : 'Evening round',
    );
    if (picked == null || !mounted) return;
    final value = picked.hour * 60 + picked.minute;
    final next = LabRoundTimes(
      morningMinutes: morning ? value : current.morningMinutes,
      eveningMinutes: morning ? current.eveningMinutes : value,
    );
    setState(() => _saving = true);
    try {
      await Get.find<DatabaseService>().setLabRoundTimes(next);
      if (mounted) setState(() => _times = next);
      AppToast.success('Round times saved', 'Morning ${next.morning}, evening ${next.evening}.');
    } catch (e) {
      AppToast.error('Round times not saved', '$e'.replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final times = _times;
    final mayChange = Get.isRegistered<AuthController>() &&
        Get.find<AuthController>().can(AppPermissions.configureFacility);
    Widget row(String label, String value, {required bool morning}) => AppDetailRow.custom(
          label: label,
          valueWidget: Wrap(
            spacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                value,
                key: Key('round-time-${morning ? 'morning' : 'evening'}'),
                style: context.text.clinicalValue,
              ),
              if (mayChange)
                TextButton(
                  key: Key('round-time-change-${morning ? 'morning' : 'evening'}'),
                  style: AppButtonStyles.dense(),
                  onPressed: _saving ? null : () => _change(morning: morning),
                  child: const Text('Change'),
                ),
            ],
          ),
        );

    return AppCard(
      key: const Key('lab-round-times-panel'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppSectionHeader(
            title: 'Ward round times',
            icon: LucideIcons.clock,
            subtitle: 'What "Morning round" and "Evening round" mean when a lab draw is timed',
          ),
          const SizedBox(height: AppSpacing.md),
          if (times == null)
            const AppLoadingState()
          else ...[
            row('Morning round', times.morning, morning: true),
            const SizedBox(height: AppSpacing.sm),
            row('Evening round', times.evening, morning: false),
          ],
        ],
      ),
    );
  }
}
