import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_action_step.dart';
import '../../../../data/models/lab_models.dart';
import '../../../../data/models/lab_worklist.dart';
import '../../../design_system/design_system.dart';
import '../../../widgets/attachment_section.dart';
import '../../auth/controllers/auth_controller.dart';
import 'lab_trend_sheet.dart';
import 'order_history_sheet.dart';
import 'order_row.dart' show ActionStatusBadge;

// A lab's result, or an imaging study's report, as a clinician reads it from
// the order list, with whether a clinician has signed it off. Tapping either
// used to open the department's entry form for whoever may enter results -
// where a result is written, not read - and nothing at all for anyone else.

String _ago(DateTime at, DateTime? now) {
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

Future<void> _showSheet(BuildContext context, Widget sheet) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: AppDimensions.dialogLarge),
      builder: (_) => sheet,
    );

/// A lab order's result: each value with its unit, reference range and flag
/// in words, what it replaced when it was corrected, the laboratory's note
/// and critical call-back, and its sign-off.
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
      _showSheet(
        context,
        LabResultSheet(
          order: order,
          labResults: labResults,
          onEnterResults: onEnterResults,
          onReview: onReview,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final text = context.text;
    final values = LabResult.latestFor(order.id, labResults);
    // Results entered before they were saved one by one (20261005100000)
    // are the order's own text.
    final textValues = values.isNotEmpty
        ? const <MapEntry<String, String>>[]
        : order.testResults.entries.where((e) => e.value.trim().isNotEmpty).toList();
    final summary = order.result?.trim();
    final techNotes = order.technicianNotes?.trim();
    final resulted = hasResult(order);
    final enteredBy = values.map((v) => v.reportedBy?.trim()).whereType<String>().firstOrNull;

    return _ResultSheetFrame(
      key: Key('lab-result-sheet-${order.id}'),
      order: order,
      now: now,
      sectionTitle: 'Result',
      onReview: onReview,
      onEnter: onEnterResults,
      enterLabel: resulted ? 'Edit results' : 'Enter results',
      enterIcon: LucideIcons.flaskConical,
      body: [
        if (order.isExternal)
          Text(
            [
              'Outside result',
              if (order.externalFacility?.trim().isNotEmpty ?? false)
                order.externalFacility!.trim(),
            ].join(': '),
            style: text.bodySmall,
          ),
        if (!resulted && values.isEmpty && textValues.isEmpty)
          AppInset(
            key: Key('lab-result-none-${order.id}'),
            child: Text(
              order.isRejected
                  ? 'No result: the specimen was rejected'
                      '${order.rejectionReason == null ? '' : ' (${order.rejectionReason})'}'
                      ', and is to be drawn again.'
                  : 'No result yet - the specimen is ${LabSpecimenStage.of(order).waitingFor}.',
              style: text.body,
            ),
          )
        else ...[
          if (order.completedAt != null || enteredBy != null)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Text(
                [
                  if (order.completedAt != null) 'Entered ${_clock(order.completedAt!)}',
                  if (enteredBy != null) 'by $enteredBy',
                ].join(' '),
                style: text.caption,
              ),
            ),
          if (order.correctionReason?.trim().isNotEmpty ?? false)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Text(
                [
                  'Corrected',
                  if (order.correctedAt != null) _clock(order.correctedAt!),
                  if (order.correctedBy != null) 'by ${order.correctedBy}',
                ].join(' ') +
                    ': ${order.correctionReason!.trim()}',
                key: Key('lab-result-corrected-${order.id}'),
                style: text.bodySmall.copyWith(color: colors.warningStrong),
              ),
            ),
          if (order.secondCheckDue)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Text(
                'Released before its second check in the laboratory: a critical or corrected '
                'value somebody else there has still to confirm.',
                key: Key('lab-result-check-due-${order.id}'),
                style: text.bodySmall.copyWith(color: colors.warningStrong),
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
      ],
    );
  }
}

/// An imaging order's report: the study asked for and why, the report in
/// full, the radiographer's note, the images, and its sign-off.
class ImagingReportSheet extends StatelessWidget {
  final RadiologyActionOrder order;

  /// Opens the imaging record page, for whoever may upload imaging.
  final VoidCallback? onEnterReport;

  /// Signs the report off, for whoever may and when it waits for it. Called
  /// once the sheet has closed.
  final VoidCallback? onReview;

  /// When "ago" is measured from. The clock, unless a test fixes it.
  final DateTime? now;

  const ImagingReportSheet({
    super.key,
    required this.order,
    this.onEnterReport,
    this.onReview,
    this.now,
  });

  static Future<void> show(
    BuildContext context, {
    required RadiologyActionOrder order,
    VoidCallback? onEnterReport,
    VoidCallback? onReview,
  }) =>
      _showSheet(
        context,
        ImagingReportSheet(order: order, onEnterReport: onEnterReport, onReview: onReview),
      );

  @override
  Widget build(BuildContext context) {
    final text = context.text;
    final report = order.reportSummary?.trim();
    final techNotes = order.technicianNotes?.trim();
    final indication = order.clinicalIndication?.trim();
    final resulted = hasResult(order);
    final study = [
      order.modality.trim(),
      order.bodySite.trim(),
      if (order.contrast) 'with contrast',
    ].where((s) => s.isNotEmpty).join(' · ');

    return _ResultSheetFrame(
      key: Key('imaging-report-sheet-${order.id}'),
      order: order,
      now: now,
      sectionTitle: 'Report',
      onReview: onReview,
      onEnter: onEnterReport,
      enterLabel: resulted ? 'Edit report' : 'Add report',
      enterIcon: LucideIcons.scanLine,
      lead: [
        if (study.isNotEmpty) Text(study, key: Key('imaging-study-${order.id}'), style: text.body),
        if (indication != null && indication.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xxs),
            child: Text('Indication: $indication', style: text.bodySmall),
          ),
      ],
      body: [
        if (!resulted && (report == null || report.isEmpty))
          AppInset(
            key: Key('imaging-report-none-${order.id}'),
            child: Text('No report yet - ${statusLabel(order).toLowerCase()}.', style: text.body),
          )
        else ...[
          if (order.completedAt != null)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Text('Reported ${_clock(order.completedAt!)}', style: text.caption),
            ),
          // What the radiographer marked as needing action now, above the
          // report it comes from: in words and an icon, not colour alone.
          if (order.criticalFinding case final finding?)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: AppInset(
                key: Key('imaging-critical-${order.id}'),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      LucideIcons.triangleAlert,
                      size: AppDimensions.iconSm,
                      color: LabResultFlag.criticalHigh.color,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        'Critical finding: $finding',
                        style: text.body.copyWith(
                          color: LabResultFlag.criticalHigh.color,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          // The report whole: it is the result.
          Text(
            report == null || report.isEmpty ? 'Images only; no written report.' : report,
            key: Key('imaging-report-text-${order.id}'),
            style: text.body,
          ),
        ],
        if (techNotes != null && techNotes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Text('Radiographer note: $techNotes', style: text.bodySmall),
          ),
        if (order.attachments.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.md),
            child: AttachmentSection(
              key: Key('imaging-images-${order.id}'),
              attachments: order.attachments,
              isEditable: false,
              title: 'Images & documents',
            ),
          ),
      ],
    );
  }
}

/// What the two sheets share: the order and where it stands, who ordered it
/// and when, its result, its sign-off, and what may be done from here.
class _ResultSheetFrame extends StatelessWidget {
  final ClinicalAction order;
  final DateTime? now;

  /// Under the title, before the result: what was asked for.
  final List<Widget> lead;

  final String sectionTitle;
  final List<Widget> body;
  final VoidCallback? onReview;
  final VoidCallback? onEnter;
  final String enterLabel;
  final IconData enterIcon;

  const _ResultSheetFrame({
    super.key,
    required this.order,
    required this.now,
    this.lead = const [],
    required this.sectionTitle,
    required this.body,
    required this.onReview,
    required this.onEnter,
    required this.enterLabel,
    required this.enterIcon,
  });

  @override
  Widget build(BuildContext context) {
    final text = context.text;
    final category = order.actionCategory;
    final auth = Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;
    final by = auth?.getUserName(order.requestedById, fallback: order.requestedBy) ??
        order.requestedBy;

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
                  'ordered ${_ago(order.createdAt, now)} by $by',
                ].join(' · '),
                style: text.caption,
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    if (lead.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.sm),
                      ...lead,
                    ],
                    section(sectionTitle),
                    ...body,
                    if (hasResult(order)) ...[
                      section('Review'),
                      _ReviewNote(order: order, now: now),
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
                      key: Key('result-review-${order.id}'),
                      onPressed: () => closeThen(review),
                      icon: const Icon(LucideIcons.fileCheck, size: AppDimensions.iconSm),
                      label: const Text('Mark reviewed'),
                    ),
                  if (onEnter case final enter?)
                    OutlinedButton.icon(
                      key: Key('result-enter-${order.id}'),
                      onPressed: () => closeThen(enter),
                      icon: Icon(enterIcon, size: AppDimensions.iconSm),
                      label: Text(enterLabel),
                    ),
                  TextButton.icon(
                    key: Key('result-history-${order.id}'),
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
  final ClinicalAction order;
  final DateTime? now;

  const _ReviewNote({required this.order, required this.now});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final text = context.text;
    final review = resultReviewOf(order);
    final waiting = awaitsResultReview(order);
    final String line;
    final Color hue;
    if (waiting) {
      hue = ActionStanding.pending.color;
      line = review == null
          ? 'Not yet signed off by a clinician.'
          : 'Entered again since ${review.reviewedBy ?? 'a clinician'} signed it off '
              '${_ago(review.reviewedAt, now)}: not yet signed off again.';
    } else if (review == null || review.backfilled) {
      hue = colors.textMuted;
      line = 'Entered before results were signed off.';
    } else {
      hue = ActionStanding.done.color;
      line = 'Signed off by ${review.reviewedBy ?? 'a clinician'}, ${_ago(review.reviewedAt, now)}.';
    }
    final response = waiting ? null : review?.criticalResponse?.trim();
    return AppInset(
      key: Key('result-review-note-${order.id}'),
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
