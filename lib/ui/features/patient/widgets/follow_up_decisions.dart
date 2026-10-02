import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/follow_up_due.dart';
import '../../../../data/models/standing_order_schedule.dart';
import '../../../design_system/design_system.dart';

/// What each open follow-up of an encounter becomes when the patient leaves:
/// kept open on the patient, done, or cancelled with a reason. Held by the
/// discharge for as long as it is open, and read when it is carried out.
class FollowUpDecisionsController extends ChangeNotifier {
  final Map<String, FollowUpDecisionKind> _choices = {};
  final Map<String, TextEditingController> _notes = {};

  FollowUpDecisionKind? choiceOf(String actionId) => _choices[actionId];

  void choose(String actionId, FollowUpDecisionKind kind) {
    _choices[actionId] = kind;
    notifyListeners();
  }

  TextEditingController noteFor(String actionId) =>
      _notes.putIfAbsent(actionId, TextEditingController.new);

  /// The decision for each of [followUps] that has one.
  List<FollowUpDecision> decisionsFor(Iterable<FollowUpActionOrder> followUps) => [
        for (final f in followUps)
          if (_choices[f.id] case final kind?)
            FollowUpDecision(
              actionId: f.id,
              decision: kind,
              note: kind == FollowUpDecisionKind.keep ? null : _notes[f.id]?.text.trim(),
            ),
      ];

  @override
  void dispose() {
    for (final c in _notes.values) {
      c.dispose();
    }
    super.dispose();
  }
}

/// The discharge's "Open follow-ups" step: every follow-up this encounter
/// ordered that nobody has closed, each needing a decision before the
/// patient leaves (apply_follow_up_decisions, 20261109100000). Sits inside
/// the discharge's Form, whose validation asks for any left undecided.
class FollowUpDecisionsSection extends StatelessWidget {
  final List<FollowUpActionOrder> followUps;
  final FollowUpDecisionsController controller;

  /// Whether the clinician may cancel one (cancel_follow_up's permission). A
  /// nurse carrying out the discharge keeps it open or marks it done.
  final bool mayCancel;

  /// When due is measured from. The clock, unless a test fixes it.
  final DateTime? now;

  const FollowUpDecisionsSection({
    super.key,
    required this.followUps,
    required this.controller,
    this.mayCancel = true,
    this.now,
  });

  @override
  Widget build(BuildContext context) {
    if (followUps.isEmpty) return const SizedBox.shrink();
    final sorted = [...followUps]..sort(compareFollowUps);
    return AppCard(
      key: const Key('follow-up-decisions'),
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppSectionHeader(
              title: 'Open follow-ups',
              icon: LucideIcons.calendarClock,
              color: DueState.due.color,
              subtitle: 'Ordered in this visit and not yet closed. Kept open, '
                  'each stays on the patient and its orderer is reminded when it is due.',
            ),
            for (final f in sorted) ...[
              const SizedBox(height: AppSpacing.md),
              _row(context, f),
            ],
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, FollowUpActionOrder f) {
    final choice = controller.choiceOf(f.id);
    final at = now ?? DateTime.now();
    final state = FollowUpDue.of(f)?.stateAt(at);
    final date = f.targetDate == null
        ? null
        : DateFormat('EEE d MMM HH:mm').format(f.targetDate!);
    final when = date == null
        ? 'No date'
        : state == DueState.overdue
            ? 'Was due $date'
            : 'Due by $date';
    final kinds = [
      FollowUpDecisionKind.keep,
      FollowUpDecisionKind.done,
      if (mayCancel) FollowUpDecisionKind.cancel,
    ];

    return AppInset(
      key: Key('follow-up-decision-${f.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(f.title, style: context.text.cardTitle),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            when,
            style: context.text.bodySmall.copyWith(color: state?.color),
          ),
          const SizedBox(height: AppSpacing.sm),
          FormField<FollowUpDecisionKind>(
            initialValue: choice,
            validator: (_) => controller.choiceOf(f.id) == null
                ? 'Choose what happens to this follow-up'
                : null,
            builder: (field) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    for (final k in kinds)
                      ChoiceChip(
                        key: Key('follow-up-${f.id}-${k.name}'),
                        label: Text(k.label),
                        selected: choice == k,
                        color: AppChip.fill(context, selected: context.colors.selected),
                        onSelected: (_) {
                          controller.choose(f.id, k);
                          field.didChange(k);
                        },
                      ),
                  ],
                ),
                if (field.hasError) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(field.errorText!, style: context.text.error),
                ],
              ],
            ),
          ),
          if (choice == FollowUpDecisionKind.cancel || choice == FollowUpDecisionKind.done) ...[
            const SizedBox(height: AppSpacing.sm),
            TextFormField(
              key: Key('follow-up-note-${f.id}'),
              controller: controller.noteFor(f.id),
              textCapitalization: TextCapitalization.sentences,
              minLines: 1,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: choice == FollowUpDecisionKind.cancel
                    ? 'Why it is cancelled *'
                    : 'How it was done (optional)',
              ),
              validator: (v) =>
                  choice == FollowUpDecisionKind.cancel && (v == null || v.trim().isEmpty)
                      ? 'Say why this follow-up is cancelled'
                      : null,
            ),
          ],
        ],
      ),
    );
  }
}
