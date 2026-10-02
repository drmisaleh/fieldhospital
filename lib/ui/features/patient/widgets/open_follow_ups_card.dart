import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/follow_up_due.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/standing_order_schedule.dart';
import '../../../design_system/design_system.dart';
import '../../workspace/widgets/patient_scope.dart';
import 'order_row.dart';

/// The patient's follow-ups still open, from every visit - "Repeat CT in
/// 48 h" ordered in the ER stays in sight on the ward round, and on the OPD
/// visit a week later, until someone marks it done or cancels it with a
/// reason (20261109100000). Overdue first, then by date; undated last.
///
/// Takes its list as given and keeps no stream of its own:
/// [PatientOpenFollowUps] reads it from the chart's session.
class OpenFollowUpsCard extends StatelessWidget {
  final List<FollowUpActionOrder> followUps;

  /// The chart this card is on, so its own follow-ups say "this visit".
  final String currentEncounterId;

  /// The patient's encounters, for where each follow-up came from.
  final List<ClinicalService> encounters;
  final Patient? patient;

  /// Shows "No open follow-ups" rather than nothing: on the Overview, where
  /// the card has a place of its own.
  final bool showWhenEmpty;

  /// When due is measured from. The clock, unless a test fixes it.
  final DateTime? now;

  /// Space around the card when it shows, so a chart that stacks it above
  /// other cards leaves no gap when there is nothing to show.
  final EdgeInsetsGeometry margin;

  const OpenFollowUpsCard({
    super.key,
    required this.followUps,
    required this.currentEncounterId,
    this.encounters = const [],
    this.patient,
    this.showWhenEmpty = false,
    this.now,
    this.margin = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    if (followUps.isEmpty && !showWhenEmpty) return const SizedBox.shrink();
    final at = now ?? DateTime.now();
    final sorted = [...followUps]..sort(compareFollowUps);
    final overdue = sorted
        .where((f) => FollowUpDue.of(f)?.stateAt(at) == DueState.overdue)
        .length;
    final byId = {for (final e in encounters) e.id: e};
    // The rows measure due from the same moment as the counts above.
    final schedule = StandingSchedule.of(actions: sorted, now: at);

    return Padding(
      padding: margin,
      child: AppCard(
        key: const Key('open-follow-ups'),
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: AppInsets.card,
              // The counts go under the title, where they wrap at a large
              // text size instead of pushing the header off a phone.
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const AppSectionHeader(
                    title: 'Open follow-ups',
                    icon: LucideIcons.calendarClock,
                    subtitle: 'From every visit, until marked done or cancelled',
                  ),
                  if (sorted.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xs,
                      children: [
                        if (overdue > 0)
                          AppBadge(
                            label: '$overdue overdue',
                            color: DueState.overdue.color,
                          ),
                        AppBadge.neutral(context, '${sorted.length} open'),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            if (sorted.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.card,
                  0,
                  AppSpacing.card,
                  AppSpacing.card,
                ),
                child: Text(
                  'No open follow-ups.',
                  style: context.text.bodySmall,
                ),
              ),
            for (final f in sorted) ...[
              Divider(height: 1, color: context.colors.divider),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.sm,
                  AppSpacing.md,
                  0,
                ),
                child: Text(
                  _origin(f, byId[f.encounterId]),
                  key: Key('follow-up-origin-${f.id}'),
                  style: context.text.caption,
                ),
              ),
              OrderRow(
                key: Key('open-follow-up-${f.id}'),
                action: f,
                patient: patient,
                encounter: byId[f.encounterId],
                now: at,
                schedule: schedule,
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// "From this visit", or "From ER Visit · 28 Sep 2026".
  String _origin(FollowUpActionOrder f, ClinicalService? from) {
    if (f.encounterId == currentEncounterId) return 'From this visit';
    if (from == null) return 'From an earlier visit';
    final when = DateFormat(
      'd MMM yyyy',
    ).format(from.admissionDateTime ?? from.timestamp);
    return 'From ${from.type.displayName} · $when';
  }
}

/// [OpenFollowUpsCard] fed from the chart's session (PatientScope): the
/// patient's open follow-ups, kept current as they are placed and closed.
class PatientOpenFollowUps extends StatelessWidget {
  final ClinicalService encounter;
  final Patient? patient;
  final bool showWhenEmpty;
  final EdgeInsetsGeometry margin;

  const PatientOpenFollowUps({
    super.key,
    required this.encounter,
    this.patient,
    this.showWhenEmpty = false,
    this.margin = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    // Read outside Obx: the session opened its stream when it was created.
    final session = PatientScope.sessionOrFocused(context);
    return Obx(
      () => OpenFollowUpsCard(
        followUps: session.openFollowUps.toList(),
        encounters: session.selectedPatientEncounters.toList(),
        currentEncounterId: encounter.id,
        patient: patient,
        showWhenEmpty: showWhenEmpty,
        margin: margin,
      ),
    );
  }
}
