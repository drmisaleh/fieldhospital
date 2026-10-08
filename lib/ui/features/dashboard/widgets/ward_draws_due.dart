import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_action_step.dart';
import '../../../../data/models/lab_draw_schedule.dart';
import '../../../../data/models/lab_worklist.dart';
import '../../../../data/models/standing_order_schedule.dart';
import '../../../design_system/design_system.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/widgets/order_row.dart';

/// The ward's timed lab draws by round - "06:00 · due now · 4 patients" -
/// so the nurse at 05:45 takes every patient's 06:00 bloods in one pass,
/// rather than finding them chart by chart. Overdue rounds first, then due,
/// then those coming in the next hours (drawRounds).
class WardDrawsDueCard extends StatelessWidget {
  final List<DrawRound> rounds;

  /// The patient's name, and their bed, for a draw.
  final String Function(LabActionOrder draw) patientOf;
  final String? Function(LabActionOrder draw) bedOf;

  /// Opens the draw's chart.
  final void Function(LabActionOrder draw)? onOpen;

  /// When due is measured from. The clock, unless a test fixes it.
  final DateTime? now;

  /// The hospital's UTC offset (hospital_settings.time_zone): a round's
  /// time is shown on the hospital's clock, not the device's. Null: the
  /// device's own.
  final Duration? offset;

  const WardDrawsDueCard({
    super.key,
    required this.rounds,
    required this.patientOf,
    required this.bedOf,
    this.onOpen,
    this.now,
    this.offset,
  });

  static bool get _mayDraw {
    if (!Get.isRegistered<AuthController>()) return false;
    final auth = Get.find<AuthController>();
    return mayTakeActionStep(
      ActionStep.specimen(LabSpecimenStage.collected),
      ActionCategory.laboratory,
      auth.can,
    );
  }

  /// Marks [draws] drawn, one by one, saying what did not happen and why.
  static Future<void> markDrawn(List<LabActionOrder> draws) async {
    final step = ActionStep.specimen(LabSpecimenStage.collected);
    final failed = <String>[];
    for (final d in draws) {
      try {
        if (!await OrderRow.executeStep(d, step)) failed.add('${d.title}: nothing to do');
      } catch (e) {
        failed.add('${d.title}: ${'$e'.replaceFirst('Bad state: ', '')}');
      }
    }
    if (failed.isEmpty) {
      AppToast.success(
        draws.length == 1 ? 'Marked drawn' : '${draws.length} draws marked drawn',
        draws.length == 1 ? draws.single.title : 'Each is on its way to the laboratory.',
        duration: const Duration(seconds: 2),
      );
    } else {
      AppToast.error('Not all marked drawn', failed.join('\n'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final at = now ?? DateTime.now();
    final mayDraw = _mayDraw;
    final open = rounds
        .where((r) => r.stateAt(at) != DueState.upcoming)
        .fold<int>(0, (n, r) => n + r.draws.length);

    return AppCard(
      key: const Key('ward-draws-due'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSectionHeader(
            title: 'Draws due',
            icon: LucideIcons.testTube,
            color: DueState.due.color,
            subtitle: 'Timed lab draws by round: due from half an hour before, overdue an hour after',
          ),
          if (open > 0) ...[
            const SizedBox(height: AppSpacing.sm),
            Wrap(children: [AppBadge(label: '$open to draw now', color: DueState.due.color)]),
          ],
          if (rounds.isEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Text('No timed draws in the next 12 hours.', style: context.text.bodySmall),
          ],
          for (final round in rounds) ...[
            const SizedBox(height: AppSpacing.md),
            _round(context, round, at, mayDraw),
          ],
        ],
      ),
    );
  }

  Widget _round(BuildContext context, DrawRound round, DateTime at, bool mayDraw) {
    final state = round.stateAt(at);
    final roundAt = onHospitalClock(round.at, offset);
    final today = onHospitalClock(at, offset);
    final sameDay = roundAt.year == today.year && roundAt.month == today.month && roundAt.day == today.day;
    final time = DateFormat(sameDay ? 'HH:mm' : 'EEE d MMM HH:mm').format(roundAt);
    final when = switch (state) {
      DueState.upcoming => 'in ${_span(round.at.difference(at))}',
      DueState.due => 'due now',
      DueState.overdue => 'overdue by ${_span(at.difference(round.at))}',
    };
    // One row per patient: their 06:00 FBC, U&E and CRP are one draw.
    final byPatient = <String, List<LabActionOrder>>{};
    for (final d in round.draws) {
      (byPatient[d.patientId] ??= []).add(d);
    }

    return AppInset(
      key: Key('draw-round-${round.at.toIso8601String()}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(time, style: context.text.cardTitle),
              AppBadge(label: when, color: state.color),
              Text(
                '${byPatient.length} ${byPatient.length == 1 ? 'patient' : 'patients'}',
                style: context.text.caption,
              ),
              if (mayDraw && state != DueState.upcoming && round.draws.length > 1)
                TextButton(
                  key: Key('draw-round-all-${round.at.toIso8601String()}'),
                  style: AppButtonStyles.dense(),
                  onPressed: () => markDrawn(round.draws),
                  child: const Text('Mark all drawn'),
                ),
            ],
          ),
          for (final entry in byPatient.entries) ...[
            const SizedBox(height: AppSpacing.sm),
            _patientRow(context, entry.value, state, mayDraw),
          ],
        ],
      ),
    );
  }

  Widget _patientRow(BuildContext context, List<LabActionOrder> draws, DueState state, bool mayDraw) {
    final first = draws.first;
    final bed = bedOf(first);
    final tests = {for (final d in draws) ...d.tests}.join(', ');
    return InkWell(
      key: Key('draw-patient-${first.id}'),
      borderRadius: AppRadius.buttonAll,
      onTap: onOpen == null ? null : () => onOpen!(first),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
        // On a phone at a large text size the button goes under the name,
        // as an order row's step does.
        child: LayoutBuilder(builder: (context, constraints) {
          final who = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                bed == null || bed.isEmpty ? patientOf(first) : '${patientOf(first)} · Bed $bed',
                style: context.text.body,
              ),
              Text(tests, style: context.text.bodySmall),
            ],
          );
          final button = mayDraw && state != DueState.upcoming
              ? OutlinedButton(
                  key: Key('draw-mark-${first.id}'),
                  onPressed: () => markDrawn(draws),
                  child: const Text('Mark drawn'),
                )
              : null;
          if (button == null) return who;
          if (constraints.maxWidth / AppDimensions.textFactor(context) < 320) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [who, const SizedBox(height: AppSpacing.xs), button],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [Expanded(child: who), const SizedBox(width: AppSpacing.sm), button],
          );
        }),
      ),
    );
  }

  /// "45m", "2h", "2h 10m".
  static String _span(Duration d) {
    if (d.inMinutes < 60) return '${d.inMinutes}m';
    final m = d.inMinutes % 60;
    return m == 0 ? '${d.inHours}h' : '${d.inHours}h ${m}m';
  }
}
