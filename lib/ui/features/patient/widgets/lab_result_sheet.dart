import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_action_step.dart';
import '../../../../data/models/lab_models.dart';
import '../../../../data/models/lab_worklist.dart';
import '../../../design_system/design_system.dart';
import '../../auth/controllers/auth_controller.dart';
import 'lab_trend_sheet.dart';
import 'order_history_sheet.dart';
import 'order_row.dart' show ActionStatusBadge;

/// A lab order's result, as a clinician reads it from the order list: each
/// value with its unit, reference range and flag in words, what it replaced
/// when it was corrected, and whether a clinician has signed it off - who,
/// when, and what was done about a critical value. Tapping a lab order used
/// to open the laboratory's entry form for anyone who may enter results,
/// which is where a result is written, not read.
class LabResultSheet extends StatelessWidget {
  final LabActionOrder order;

  /// The encounter's structured results; the sheet picks this order's.
  final List<LabResult> labResults;

  /// Opens the laboratory's entry form, for whoever may enter results.
  final VoidCallback? onEnterResults;

  /// Signs the result off, for whoever may and when it waits for it. Called
  /// once the sheet has closed, so its own dialogs open over the list.
  final VoidCallback? onReview;

  /// When "ago" is measured from. The clock, unless a test fixes it.
  final DateTime? now;

  const LabResultSheet({
    super.key,
    required this.order,
    this.labResults = const [],
    this.onEnterResults,
    this.onReview,
    this.now,
  });

  static Future<void> show(
    BuildContext context, {
    required LabActionOrder order,
    List<LabResult> labResults = const [],
    VoidCallback? onEnterResults,
    VoidCallback? onReview,
  }) =>
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        constraints: const BoxConstraints(maxWidth: AppDimensions.dialogLarge),
        builder: (_) => LabResultSheet(
          order: order,
          labResults: labResults,
          onEnterResults: onEnterResults,
          onReview: onReview,
        ),
      );

  static AuthController? get _auth =>
      Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;

  String _ago(DateTime at) {
    final waited = (now ?? DateTime.now()).difference(at);
    return waited.inMinutes < 1
        ? 'just now'
        : waited.inHours < 1
            ? '${waited.inMinutes}m ago'
            : waited.inDays < 1
                ? '${waited.inHours}h ago'
                : '${waited.inDays}d ago';
  }

  String _clock(DateTime at) => DateFormat('d MMM HH:mm').format(at);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final text = context.text;
    final category = order.actionCategory;
    final values = LabResult.latestFor(order.id, labResults);
    // Results entered before they were saved one by one (20261005100000)
    // are the order's own text.
    final textValues = values.isNotEmpty
        ? const <MapEntry<String, String>>[]
        : order.testResults.entries.where((e) => e.value.trim().isNotEmpty).toList();
    final summary = order.result?.trim();
    final techNotes = order.technicianNotes?.trim();
    final resulted = hasResult(order);
    final by = _auth?.getUserName(order.requestedById, fallback: order.requestedBy) ??
        order.requestedBy;
    final enteredBy = values.map((v) => v.reportedBy?.trim()).whereType<String>().firstOrNull;

    Widget section(String title) => Padding(
          padding: const EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.sm),
          child: Text(title, style: text.sectionTitle),
        );

    final navigator = Navigator.of(context);
    void closeThen(VoidCallback then) {
      navigator.pop();
      then();
    }

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lgPlus,
            0,
            AppSpacing.lgPlus,
            AppSpacing.lgPlus,
          ),
          child: Column(
            key: Key('lab-result-sheet-${order.id}'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xxs),
                    child: Icon(category.icon, color: category.color, size: AppDimensions.iconLg),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(child: Text(order.title, style: text.dialogTitle)),
                  const SizedBox(width: AppSpacing.sm),
                  ActionStatusBadge(action: order),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                [
                  category.displayName,
                  if (order.priority != ActionPriority.routine) order.priority.displayName,
                  'ordered ${_ago(order.createdAt)} by $by',
                ].join(' · '),
                style: text.caption,
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    if (order.isExternal)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.sm),
                        child: Text(
                          [
                            'Outside result',
                            if (order.externalFacility?.trim().isNotEmpty ?? false)
                              order.externalFacility!.trim(),
                          ].join(': '),
                          style: text.bodySmall,
                        ),
                      ),
                    section('Result'),
                    if (!resulted && values.isEmpty && textValues.isEmpty)
                      AppInset(
                        key: Key('lab-result-none-${order.id}'),
                        child: Text(
                          order.isRejected
                              ? 'No result: the specimen was rejected'
                                  '${order.rejectionReason == null ? '' : ' (${order.rejectionReason})'}'
                                  ', and is to be drawn again.'
                              : 'No result yet - the specimen is '
                                  '${LabSpecimenStage.of(order).waitingFor}.',
                          style: text.body,
                        ),
                      )
                    else ...[
                      if (order.completedAt != null || enteredBy != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                          child: Text(
                            [
                              if (order.completedAt != null)
                                'Entered ${_clock(order.completedAt!)}',
                              if (enteredBy != null) 'by $enteredBy',
                            ].join(' '),
                            style: text.caption,
                          ),
                        ),
                      for (final v in values)
                        _ValueRow(
                          key: Key('lab-result-value-${order.id}-${v.componentCode}'),
                          result: v,
                          replaced: LabResult.replacedBy(v, labResults),
                          onTap: () => LabTrendSheet.show(
                            context,
                            patientId: order.patientId,
                            componentCode: v.componentCode,
                            componentName: v.componentName,
                          ),
                        ),
                      for (final e in textValues)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: Text(e.key, style: text.body)),
                              const SizedBox(width: AppSpacing.md),
                              Flexible(child: Text(e.value.trim(), style: text.clinicalValue)),
                            ],
                          ),
                        ),
                      if (summary != null && summary.isNotEmpty && values.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.xs),
                          child: Text(summary, style: text.body),
                        ),
                      if (order.incompleteTests.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.sm),
                          child: Text(
                            'Still to come: ${order.incompleteTests.join(', ')}',
                            style: text.bodySmall.copyWith(color: colors.warningStrong),
                          ),
                        ),
                    ],
                    if (techNotes != null && techNotes.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.sm),
                        child: Text('Laboratory note: $techNotes', style: text.bodySmall),
                      ),
                    if (order.criticalCallbackTo?.trim().isNotEmpty ?? false)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.sm),
                        child: Text(
                          [
                            'Phoned to ${order.criticalCallbackTo!.trim()}',
                            if (order.criticalCallbackAt != null) _clock(order.criticalCallbackAt!),
                            if (order.criticalCallbackBy != null) 'by ${order.criticalCallbackBy}',
                            if (order.criticalCallbackReadBack == true) 'read back',
                          ].join(' · '),
                          key: Key('lab-result-callback-${order.id}'),
                          style: text.bodySmall,
                        ),
                      ),
                    if (resulted) ...[
                      section('Review'),
                      _ReviewNote(order: order, ago: _ago),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  if (onReview case final review?)
                    FilledButton.icon(
                      key: Key('lab-result-review-${order.id}'),
                      onPressed: () => closeThen(review),
                      icon: const Icon(LucideIcons.fileCheck, size: AppDimensions.iconSm),
                      label: const Text('Mark reviewed'),
                    ),
                  if (onEnterResults case final enter?)
                    OutlinedButton.icon(
                      key: Key('lab-result-enter-${order.id}'),
                      onPressed: () => closeThen(enter),
                      icon: const Icon(LucideIcons.flaskConical, size: AppDimensions.iconSm),
                      label: Text(resulted ? 'Edit results' : 'Enter results'),
                    ),
                  TextButton.icon(
                    key: Key('lab-result-history-${order.id}'),
                    onPressed: () => closeThen(() => OrderHistorySheet.show(context, order)),
                    icon: const Icon(LucideIcons.history, size: AppDimensions.iconSm),
                    label: const Text('History'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One value: its name and reference range, and the value with its unit and
/// flag in words and an arrow - never colour alone. Never cut short. Tapping
/// it opens the value's trend.
class _ValueRow extends StatelessWidget {
  final LabResult result;
  final List<LabResult> replaced;
  final VoidCallback onTap;

  const _ValueRow({super.key, required this.result, required this.replaced, required this.onTap});

  String? get _range {
    final low = result.refRangeLow;
    final high = result.refRangeHigh;
    String n(double v) => v == v.roundToDouble() ? v.toInt().toString() : '$v';
    if (low != null && high != null) return '${n(low)}–${n(high)}';
    if (low != null) return '≥ ${n(low)}';
    if (high != null) return '≤ ${n(high)}';
    final t = result.refRangeText?.trim();
    return t == null || t.isEmpty ? null : t;
  }

  @override
  Widget build(BuildContext context) {
    final text = context.text;
    final flag = result.flag;
    final unit = result.unit?.trim();
    final arrow = switch (flag) {
      LabResultFlag.low || LabResultFlag.criticalLow => '↓ ',
      LabResultFlag.high || LabResultFlag.criticalHigh => '↑ ',
      LabResultFlag.abnormal => '! ',
      LabResultFlag.normal => '',
    };
    final range = _range;
    final notes = [
      if (range != null) 'Ref $range',
      if (result.isPreliminary) 'preliminary',
      if (replaced.isNotEmpty) 'amended, was ${replaced.first.textValue.trim()}',
    ];
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadius.buttonAll,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xsPlus, horizontal: AppSpacing.xs),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(result.componentName, style: text.body),
                  if (notes.isNotEmpty) Text(notes.join(' · '), style: text.clinicalMeta),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Flexible(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '${result.textValue}${unit == null || unit.isEmpty ? '' : ' $unit'}',
                      style: text.clinicalValue.copyWith(
                        color: flag.isAbnormal ? flag.color : null,
                      ),
                    ),
                    if (flag.isAbnormal)
                      TextSpan(
                        text: '\n$arrow${flag.label}',
                        style: AppTypography.badge.copyWith(color: flag.color),
                      ),
                  ],
                ),
                textAlign: TextAlign.end,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Whether a clinician has signed the result off: who and when, and what
/// was done about a critical value; or that it waits for one.
class _ReviewNote extends StatelessWidget {
  final LabActionOrder order;
  final String Function(DateTime) ago;

  const _ReviewNote({required this.order, required this.ago});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final text = context.text;
    final review = order.resultReview;
    final waiting = awaitsResultReview(order);
    final String line;
    final Color hue;
    if (waiting) {
      hue = ActionStanding.pending.color;
      line = review == null
          ? 'Not yet signed off by a clinician.'
          : 'Entered again since ${review.reviewedBy ?? 'a clinician'} signed it off '
              '${ago(review.reviewedAt)}: not yet signed off again.';
    } else if (review == null || review.backfilled) {
      hue = colors.textMuted;
      line = 'Entered before results were signed off.';
    } else {
      hue = ActionStanding.done.color;
      line = 'Signed off by ${review.reviewedBy ?? 'a clinician'}, ${ago(review.reviewedAt)}.';
    }
    final response = waiting ? null : review?.criticalResponse?.trim();
    return AppInset(
      key: Key('lab-result-review-note-${order.id}'),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            waiting ? LucideIcons.clock : LucideIcons.circleCheck,
            size: AppDimensions.iconSm,
            color: hue,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(line, style: text.body),
                if (response != null && response.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Text('Acted on: $response', style: text.bodySmall),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
