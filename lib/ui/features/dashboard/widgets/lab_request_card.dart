import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/lab_models.dart';
import '../../../../data/models/lab_worklist.dart';
import '../../../../data/models/patient.dart';
import '../../auth/controllers/auth_controller.dart';
import 'lab_critical_callback_dialog.dart';
import 'lab_specimen_print.dart';
import '../../../design_system/design_system.dart';

/// One laboratory request on the portal's worklist.
///
/// The card it replaces said most things several times over: a running
/// order's stage appeared as an accent bar, a stepper, a banner, a pill, a
/// badge and a waiting label; results appeared as pills and again as text.
/// Here each fact has one place. The status pill says where the order has got
/// to, the stepper says where the specimen is, the footer says who asked and
/// how long ago, and a banner appears only for what needs action - a rejected
/// specimen, a critical value nobody has rung through.
class LabRequestCard extends StatelessWidget {
  // Keyed by its order where the list holds it (the portal's item, the
  // completed list's), not here, where the key could not be seen.
  const LabRequestCard({
    super.key,
    required this.item,
    required this.locationLabel,
    required this.catalog,
    required this.canEnterResults,
    this.canCollect = false,
    this.canBloodBank = false,
    this.canViewPatientChart = false,
    required this.now,
    required this.onAdvance,
    required this.onRedraw,
    required this.onStartRun,
    required this.onQuickResult,
    required this.onReject,
    required this.onBloodGroup,
    this.onSecondCheck,
    this.onOpenPatient,
    this.onOpenEncounter,
    this.patient,
    this.onOpen,
    this.latestResults = const [],
  });

  final LabWorklistItem item;
  final Patient? patient;

  /// The order's latest structured results, read for every card on the
  /// worklist in one query by the portal ([wantsResults] says which). Each
  /// card used to open a realtime channel of its own, and a long list
  /// passed the limit of channels a client may hold.
  final List<LabResult> latestResults;

  /// Where the patient is: see [labLocationLabel]. Empty while the order's
  /// encounter has not loaded, rather than a guess.
  final String locationLabel;
  final List<LabTest> catalog;
  final bool canEnterResults;

  /// May draw and send a specimen (collect_specimen); receiving it, a run,
  /// a quick result and a call-back are the laboratory's (enter_lab_results).
  /// Each action is offered only to whoever the database lets take it.
  final bool canCollect;

  /// May record a blood group as the blood bank (manage_blood_bank).
  final bool canBloodBank;
  final bool canViewPatientChart;
  final DateTime now;

  /// Opens the results form; null when this user may not enter results or
  /// the patient has not loaded, and then the card is not tappable.
  final VoidCallback? onOpen;
  final VoidCallback onAdvance;
  final VoidCallback onRedraw;
  final VoidCallback onStartRun;
  final VoidCallback onQuickResult;
  final VoidCallback onReject;
  final VoidCallback onBloodGroup;

  /// Confirms a critical or corrected value as the second person
  /// (check_lab_results); null hides the button.
  final VoidCallback? onSecondCheck;
  final VoidCallback? onOpenPatient;
  final VoidCallback? onOpenEncounter;

  static final _primaryButton = FilledButton.styleFrom(
    backgroundColor: AppTheme.action,
    foregroundColor: Colors.white,
    visualDensity: VisualDensity.compact,
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.mdPlus,
      vertical: AppSpacing.smPlus,
    ),
    textStyle: AppTypography.tableCell.copyWith(fontWeight: FontWeight.w600),
  );

  /// The one colour that says how this order stands.
  static Color tone(LabWorklistItem item, AppSurfaces surfaces) {
    if (item.isRejected) return LabResultFlag.criticalHigh.color;
    if (item.isCompleted) return LabResultFlag.normal.color;
    if (item.isOverdue) return LabResultFlag.abnormal.color;
    final r = item.request;
    if (r.hasPreliminaryResults || r.isPartiallyResulted)
      return LabResultFlag.high.color;
    // "Running" has a colour of its own: not the action blue, which means
    // "press me" across the app.
    if (r.isRunning) return surfaces.infoStrong;
    return surfaces.secondaryText;
  }

  /// "2nd", "3rd": how many times this order's specimen has been refused.
  static String ordinal(int n) {
    final suffix = (n % 100 >= 11 && n % 100 <= 13)
        ? 'th'
        : switch (n % 10) {
            1 => 'st',
            2 => 'nd',
            3 => 'rd',
            _ => 'th',
          };
    return '$n$suffix';
  }

  /// What the next specimen step is called to the person doing it.
  static String advanceLabel(LabSpecimenStage next) => switch (next) {
    LabSpecimenStage.collected => 'Mark drawn',
    LabSpecimenStage.sent => 'Mark sent',
    LabSpecimenStage.received => 'Mark received',
    _ => 'Advance',
  };

  /// Whether [r] has results to show, and so a place in the portal's
  /// results query.
  static bool wantsResults(LabActionOrder r) {
    return r.testResults.isNotEmpty ||
        (r.result?.trim().isNotEmpty ?? false) ||
        r.isPartiallyResulted ||
        r.hasPreliminaryResults ||
        r.isCompleted;
  }

  @override
  Widget build(BuildContext context) => _buildCard(context, latestResults);

  Widget _buildCard(BuildContext context, List<LabResult> latest) {
    final surfaces = AppSurfaces.of(context);
    final r = item.request;
    final statusTone = tone(item, surfaces);
    final byTest = labResultsByTest(r, latest, catalog);
    final critical = [
      for (final x in latest)
        if (x.isCritical) x,
    ];
    // The order says so itself (criticalResult); the latest results say so
    // too, before the order's change has arrived.
    final callbackPending =
        r.criticalCallbackPending ||
        (critical.isNotEmpty && r.criticalCallbackAt == null);
    final alertColor = LabResultFlag.criticalHigh.color;

    return Material(
      color: surfaces.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.xl),
        side: BorderSide(
          color: item.isRejected || callbackPending
              ? alertColor.withValues(alpha: 0.5)
              : (item.isCompleted
                    ? statusTone.withValues(alpha: 0.35)
                    : surfaces.border),
          width: item.isRejected || callbackPending ? 1.5 : 1.0,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Stack(
          children: [
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: 4,
              child: Container(
                decoration: BoxDecoration(
                  color: statusTone,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(AppRadius.xl),
                    bottomLeft: Radius.circular(AppRadius.xl),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.mdPlus,
                AppSpacing.mdPlus,
                AppSpacing.mdPlus,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _header(context, surfaces, statusTone),
                  const SizedBox(height: AppSpacing.smPlus),
                  _tests(surfaces, byTest),
                  if (_note != null) ...[
                    const SizedBox(height: AppSpacing.xsPlus),
                    Text(
                      _note!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodySmall.copyWith(
                        color: surfaces.mutedText,
                      ),
                    ),
                  ],
                  if (!item.isCompleted) ...[
                    const SizedBox(height: AppSpacing.smPlus),
                    _stepper(surfaces, statusTone),
                  ],
                  ..._results(surfaces, latest, byTest),
                  if (item.isCompleted && item.isAwaitingReview)
                    _banner(
                      surfaces,
                      color: LabResultFlag.high.color,
                      icon: LucideIcons.clock,
                      title:
                          'Results Published · Awaiting Clinician Review & Sign-Off',
                      body:
                          'Bench analysis complete. Findings require clinical review and cosign.',
                    ),
                  if (r.secondCheckDue)
                    _banner(
                      surfaces,
                      color: LabResultFlag.high.color,
                      icon: LucideIcons.userCheck,
                      title: 'Released · awaiting a second check',
                      body: [
                        if (r.correctionReason?.trim().isNotEmpty ?? false)
                          'Corrected: ${r.correctionReason!.trim()}',
                        'A critical or corrected value is on the chart. Somebody else in the '
                            'laboratory confirms it.',
                      ].join('\n'),
                      trailing: canEnterResults && onSecondCheck != null
                          ? TextButton(
                              key: Key('lab-second-check-${r.id}'),
                              onPressed: onSecondCheck,
                              child: const Text('Confirm check'),
                            )
                          : null,
                    ),
                  if (item.isRejected)
                    _banner(
                      surfaces,
                      color: alertColor,
                      icon: LucideIcons.triangleAlert,
                      title:
                          'Redraw required'
                          '${r.previousRejections > 0 ? ' · ${ordinal(r.previousRejections + 1)} rejection' : ''}',
                      body: [
                        if (r.rejectionNotes?.trim().isNotEmpty ?? false)
                          r.rejectionNotes!.trim(),
                        if (r.rejectedBy != null || r.rejectedAt != null)
                          'Logged by ${r.rejectedBy ?? 'the laboratory'}'
                              '${r.rejectedAt == null ? '' : ' · ${DateFormat('HH:mm').format(r.rejectedAt!)}'}',
                      ].join('\n'),
                    ),
                  if (callbackPending)
                    _banner(
                      surfaces,
                      color: alertColor,
                      icon: LucideIcons.phoneCall,
                      title: 'Critical value: call-back not logged',
                      body: critical
                          .map(
                            (x) =>
                                '${x.componentName} ${x.textValue}${x.unit == null ? '' : ' ${x.unit}'}',
                          )
                          .join(' · '),
                      trailing: !canEnterResults
                          ? null
                          : TextButton(
                              key: Key('lab-critical-call-${r.id}'),
                              style: TextButton.styleFrom(
                                foregroundColor: alertColor,
                              ),
                              onPressed: () => showDialog<bool>(
                                context: context,
                                builder: (_) => LabCriticalCallbackDialog(
                                  order: item,
                                  criticalSummary: critical
                                      .map(
                                        (x) =>
                                            '${x.componentName}: ${x.textValue} ${x.unit ?? ''}',
                                      )
                                      .join(' · '),
                                ),
                              ),
                              child: const Text('Log call-back'),
                            ),
                    ),
                  const SizedBox(height: AppSpacing.md),
                  _footer(context, surfaces),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --- the patient line, and how the order stands ---------------------------

  Widget _header(BuildContext context, AppSurfaces surfaces, Color statusTone) {
    final r = item.request;
    final identity = [
      ?r.accessionNumber,
      ?_ageSex,
      if (item.encounter.visitId?.trim().isNotEmpty ?? false)
        'Visit ${item.encounter.visitId!.trim()}',
      if (locationLabel.isNotEmpty) locationLabel,
    ].join(' · ');
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Wrap(
            spacing: 8,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                item.patientName,
                style: AppTypography.cardTitle.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                identity,
                style: AppTypography.bodySmall.copyWith(
                  color: surfaces.mutedText,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        // A loose Flexible leaves its unused share empty, which parked the
        // chips and the menu mid-card; Align fills the share and pins them to
        // the end.
        Flexible(
          child: Align(
            alignment: AlignmentDirectional.topEnd,
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (item.priorityLabel != null)
                  _pill(item.priorityLabel!, r.priority.color),
                _pill(
                  _statusText,
                  statusTone,
                  key: Key('lab-progress-${r.id}'),
                ),
                if (item.isCompleted) _reviewPill(surfaces),
              ],
            ),
          ),
        ),
        _moreMenu(context, surfaces),
      ],
    );
  }

  String? get _ageSex {
    final p = patient;
    if (p == null || p.id == 'unknown') return null;
    final age = p.age >= 1 ? '${p.age}y' : p.ageString;
    final sex = switch (p.gender) {
      Gender.male => 'M',
      Gender.female => 'F',
      Gender.other => '',
    };
    return sex.isEmpty ? age : '$sex $age';
  }

  /// One status: where an open order has got to, or when it finished.
  String get _statusText {
    if (!item.isCompleted) return item.progressLabel;
    final done = item.completedAt!;
    final sameDay =
        done.year == now.year && done.month == now.month && done.day == now.day;
    return 'Done ${DateFormat(sameDay ? 'HH:mm' : 'd MMM HH:mm').format(done)}';
  }

  Widget _reviewPill(AppSurfaces surfaces) {
    final review = item.request.resultReview;
    if (item.isAwaitingReview) {
      return _pill(
        'Awaiting review',
        LabResultFlag.high.color,
        key: Key('lab-review-${item.request.id}'),
      );
    }
    return Tooltip(
      message:
          'Reviewed${review?.reviewedBy == null ? '' : ' by ${review!.reviewedBy}'}'
          '${review == null ? '' : ' at ${DateFormat('d MMM HH:mm').format(review.reviewedAt)}'}',
      child: _pill(
        'Reviewed',
        LabResultFlag.normal.color,
        key: Key('lab-review-${item.request.id}'),
      ),
    );
  }

  Widget _moreMenu(BuildContext context, AppSurfaces surfaces) {
    final id = item.request.id;
    final open = !item.isCompleted && !item.isRejected;
    final allowPatient =
        canViewPatientChart && onOpenPatient != null && patient != null;
    final allowEncounter = canViewPatientChart && onOpenEncounter != null;
    // Panels and blood groups go through the lab form.
    final quick =
        open &&
        canEnterResults &&
        item.request.tests.any((t) => LabTest.takesOneValue(t, catalog));
    // As reject_lab_specimen and record_blood_group allow.
    final reject = open && (canEnterResults || canCollect);
    final group = item.isBloodBank && (canEnterResults || canBloodBank);

    // A numbered specimen's tube label, for whoever handles the tube.
    final label =
        item.request.accessionNumber != null && (canCollect || canEnterResults);
    final hasAnyAction =
        quick || reject || group || label || allowPatient || allowEncounter;
    if (!hasAnyAction) return const SizedBox.shrink();

    return PopupMenuButton<VoidCallback>(
      key: Key('lab-more-$id'),
      tooltip: 'More actions',
      icon: Icon(
        LucideIcons.ellipsisVertical,
        size: 18,
        color: surfaces.secondaryText,
      ),
      padding: EdgeInsets.zero,
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        if (quick)
          PopupMenuItem(
            key: Key('lab-quick-result-$id'),
            value: onQuickResult,
            child: const _MenuRow(LucideIcons.zap, 'Quick result'),
          ),
        if (reject) ...[
          PopupMenuItem(
            key: Key('lab-reject-$id'),
            value: onReject,
            child: const _MenuRow(LucideIcons.ban, 'Reject specimen'),
          ),
        ],
        if (group)
          PopupMenuItem(
            key: Key('lab-group-$id'),
            value: onBloodGroup,
            child: const _MenuRow(LucideIcons.droplet, 'Record blood group'),
          ),
        if (allowEncounter)
          PopupMenuItem(
            key: Key('lab-encounter-$id'),
            value: onOpenEncounter!,
            child: const _MenuRow(LucideIcons.clipboardList, 'Open encounter'),
          ),
        if (label)
          PopupMenuItem(
            key: Key('lab-print-label-$id'),
            value: () => printLabTubeLabels(
              [item],
              patients: {if (patient != null) item.request.patientId: patient!},
            ),
            child: const _MenuRow(LucideIcons.tag, 'Print tube label'),
          ),
        if (allowPatient)
          PopupMenuItem(
            key: Key('lab-patient-$id'),
            value: onOpenPatient!,
            child: const _MenuRow(LucideIcons.user, 'Open patient profile'),
          ),
      ],
    );
  }

  // --- the tests, and what came back ---------------------------------------

  Widget _tests(AppSurfaces surfaces, Map<String, List<LabResult>> byTest) {
    final r = item.request;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final test in r.tests)
          _testChip(surfaces, test, byTest[test] ?? const []),
      ],
    );
  }

  Widget _testChip(AppSurfaces surfaces, String test, List<LabResult> results) {
    final r = item.request;
    final catalogTest = LabTest.forOrderedTest(test, catalog);
    final tube = LabTubeHelper.forTest(test, specimenSource: r.specimenSource);
    final sendOut = catalogTest?.isSendOut ?? false;
    final prelim =
        r.preliminaryTests.contains(test) &&
        (r.testResults[test] ?? '').isNotEmpty;
    final critical = results.any((x) => x.isCritical);
    return Tooltip(
      message: sendOut ? 'Send-out' : tube.label,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: 9,
          vertical: AppSpacing.xs,
        ),
        decoration: ShapeDecoration(
          color: surfaces.inset,
          shape: StadiumBorder(side: BorderSide(color: surfaces.border)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (sendOut)
              Icon(LucideIcons.truck, size: 12, color: LabResultFlag.high.color)
            else
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: Color(tube.colorHex),
                  shape: BoxShape.circle,
                ),
              ),
            const SizedBox(width: AppSpacing.xsPlus),
            Flexible(
              child: Text(
                catalogTest?.name ?? test,
                style: AppTypography.bodySmall.copyWith(
                  color: surfaces.insetText,
                ),
              ),
            ),
            if (prelim) ...[
              const SizedBox(width: AppSpacing.xsPlus),
              Text(
                'Prelim',
                style: AppTypography.caption.copyWith(
                  fontWeight: FontWeight.w600,
                  color: LabResultFlag.high.color,
                ),
              ),
            ],
            if (critical) ...[
              const SizedBox(width: AppSpacing.xsPlus),
              Icon(
                LucideIcons.triangleAlert,
                size: 12,
                color: LabResultFlag.criticalHigh.color,
              ),
            ],
          ],
        ),
      ),
    );
  }

  String? get _note {
    final r = item.request;
    final parts = [
      if (r.specimenSource?.trim().isNotEmpty ?? false)
        r.specimenSource!.trim(),
      if (r.clinicalNotes?.trim().isNotEmpty ?? false) r.clinicalNotes!.trim(),
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  /// The structured values as flag pills, critical first; plain text only for
  /// a test that has no structured result to show, and the general findings.
  List<Widget> _results(
    AppSurfaces surfaces,
    List<LabResult> latest,
    Map<String, List<LabResult>> byTest,
  ) {
    final r = item.request;
    final textOnly = <(String, String, String)>[
      for (final test in r.tests)
        if ((byTest[test] ?? const []).isEmpty &&
            (r.testResults[test]?.trim().isNotEmpty ?? false))
          (test, LabTest.labelFor(test, catalog), r.testResults[test]!.trim()),
      for (final entry in r.testResults.entries)
        if (!r.tests.contains(entry.key) &&
            !latest.any(
              (x) => x.componentCode.toLowerCase() == entry.key.toLowerCase(),
            ) &&
            entry.value.trim().isNotEmpty)
          (entry.key, LabTest.labelFor(entry.key, catalog), entry.value.trim()),
    ];
    final findings = r.result?.trim() ?? '';
    if (latest.isEmpty && textOnly.isEmpty && findings.isEmpty) return const [];

    int rank(LabResultFlag f) => f.isCritical ? 0 : (f.isAbnormal ? 1 : 2);
    final sorted = [...latest]
      ..sort((a, b) => rank(a.flag).compareTo(rank(b.flag)));

    return [
      const SizedBox(height: AppSpacing.md),
      Container(
        key: Key('lab-flags-${r.id}'),
        decoration: BoxDecoration(
          color: surfaces.inset,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: surfaces.border),
        ),
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Wraps at a large text size rather than pushing the time off
            // the card.
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xxs,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      LucideIcons.flaskConical,
                      size: 14,
                      color: surfaces.secondaryText,
                    ),
                    const SizedBox(width: AppSpacing.xsPlus),
                    Flexible(
                      child: Text(
                        item.isCompleted ? 'Lab Results' : 'Interim Findings',
                        style: AppTypography.bodySmall.copyWith(
                          fontWeight: FontWeight.w600,
                          color: surfaces.secondaryText,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ),
                  ],
                ),
                if (item.isCompleted && item.completedAt != null)
                  Text(
                    'Finalized ${DateFormat('d MMM, HH:mm').format(item.completedAt!)}',
                    style: AppTypography.caption.copyWith(
                      color: surfaces.mutedText,
                    ),
                  ),
              ],
            ),
            if (sorted.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.smPlus),
              Wrap(
                key: Key('lab-flags-wrap-${r.id}'),
                spacing: 8,
                runSpacing: 8,
                children: [for (final x in sorted) _flagPill(surfaces, x)],
              ),
            ],
            if (textOnly.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              for (final (_, label, value) in textOnly)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2.5),
                  // One run of text, so a long label wraps with its value
                  // instead of pushing it off the card.
                  child: Text.rich(
                    TextSpan(
                      style: AppTypography.bodySmall.copyWith(color: surfaces.insetText),
                      children: [
                        TextSpan(
                          text: '$label: ',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        TextSpan(text: value),
                      ],
                    ),
                  ),
                ),
            ],
            if (findings.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Container(
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: surfaces.card,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  border: Border.all(color: surfaces.border),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      LucideIcons.fileText,
                      size: 13,
                      color: surfaces.mutedText,
                    ),
                    const SizedBox(width: AppSpacing.xsPlus),
                    Expanded(
                      child: Text(
                        'Findings: $findings',
                        style: AppTypography.bodySmall.copyWith(
                          color: surfaces.insetText,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    ];
  }

  Widget _flagPill(AppSurfaces surfaces, LabResult x) {
    final unit = x.unit == null || x.unit!.isEmpty || x.numericValue == null
        ? ''
        : ' ${x.unit}';
    final color = x.flag.isAbnormal ? x.flag.color : surfaces.insetText;
    final hasRefRange =
        (x.refRangeText?.trim().isNotEmpty ?? false) ||
        (x.refRangeLow != null && x.refRangeHigh != null);
    final refRange = x.refRangeText?.trim().isNotEmpty ?? false
        ? x.refRangeText!.trim()
        : (x.refRangeLow != null && x.refRangeHigh != null
              ? '${x.refRangeLow}–${x.refRangeHigh}'
              : (x.refRangeLow != null
                    ? '≥ ${x.refRangeLow}'
                    : (x.refRangeHigh != null ? '≤ ${x.refRangeHigh}' : '')));

    return Container(
      key: Key('lab-flag-${item.request.id}-${x.componentCode}'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.smPlus,
        vertical: 4.5,
      ),
      decoration: BoxDecoration(
        color: x.flag.isAbnormal
            ? x.flag.color.withValues(alpha: 0.10)
            : surfaces.card,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(
          color: x.flag.isAbnormal
              ? x.flag.color.withValues(alpha: 0.45)
              : surfaces.border,
          width: x.flag.isCritical ? 1.5 : 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (x.flag.isCritical) ...[
            Icon(LucideIcons.triangleAlert, size: 12, color: x.flag.color),
            const SizedBox(width: 5),
          ] else if (x.flag == LabResultFlag.high) ...[
            Icon(LucideIcons.arrowUp, size: 12, color: x.flag.color),
            const SizedBox(width: AppSpacing.xs),
          ] else if (x.flag == LabResultFlag.low) ...[
            Icon(LucideIcons.arrowDown, size: 12, color: x.flag.color),
            const SizedBox(width: AppSpacing.xs),
          ],
          // A clinical value wraps; it is never cut off.
          Flexible(
            child: Text.rich(
              TextSpan(
                style: AppTypography.bodySmall.copyWith(color: color),
                children: [
                  TextSpan(
                    text: '${x.componentName}: ',
                    style: TextStyle(
                      fontWeight: x.flag.isAbnormal
                          ? FontWeight.w600
                          : FontWeight.w500,
                    ),
                  ),
                  TextSpan(
                    text: '${x.textValue}$unit',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: x.flag.isAbnormal
                          ? x.flag.color
                          : surfaces.insetText,
                    ),
                  ),
                  if (hasRefRange && refRange.isNotEmpty)
                    TextSpan(
                      text: ' (Ref: $refRange)',
                      style: AppTypography.caption.copyWith(
                        fontWeight: FontWeight.w400,
                        color: surfaces.mutedText,
                      ),
                    ),
                  if (x.flag.isAbnormal)
                    TextSpan(
                      text: ' · ${x.flagLabel}',
                      style: AppTypography.caption.copyWith(
                        fontWeight: FontWeight.w700,
                        color: x.flag.color,
                      ),
                    ),
                  if (x.isPreliminary)
                    TextSpan(
                      text: ' · Prelim',
                      style: AppTypography.caption.copyWith(
                        fontWeight: FontWeight.w700,
                        color: LabResultFlag.high.color,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // --- where the specimen is -------------------------------------------------

  Widget _stepper(AppSurfaces surfaces, Color statusTone) {
    const stages = [
      (LabSpecimenStage.requested, 'Ordered'),
      (LabSpecimenStage.collected, 'Drawn'),
      (LabSpecimenStage.sent, 'In transit'),
      (LabSpecimenStage.received, 'In lab'),
      (LabSpecimenStage.resulted, 'Resulted'),
    ];
    final current = stages.indexWhere((s) => s.$1 == item.stage);
    final reached = item.isRejected ? statusTone : AppTheme.accentTeal;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < stages.length; i++) ...[
            if (i > 0)
              Container(
                width: 20,
                height: 2,
                margin: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                color: i <= current ? reached : surfaces.border,
              ),
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i < current
                    ? reached
                    : (i == current ? reached.withValues(alpha: 0.15) : null),
                border: Border.all(
                  color: i <= current ? reached : surfaces.border,
                  width: 1.5,
                ),
              ),
              child: i < current
                  ? const Icon(LucideIcons.check, size: 9, color: Colors.white)
                  : (i == current && item.isRejected
                        ? Icon(LucideIcons.ban, size: 9, color: reached)
                        : null),
            ),
            const SizedBox(width: AppSpacing.xs),
            Text(
              stages[i].$2,
              style: AppTypography.caption.copyWith(
                fontWeight: i == current ? FontWeight.w600 : FontWeight.w400,
                color: i == current ? surfaces.insetText : surfaces.mutedText,
              ),
            ),
          ],
        ],
      ),
    );
  }

  // --- who asked, how long ago, and what to do next -------------------------

  Widget _footer(BuildContext context, AppSurfaces surfaces) {
    final r = item.request;
    final muted = AppTypography.bodySmall.copyWith(color: surfaces.mutedText);
    final requested = r.timestamp;
    final sameDay =
        requested.year == now.year &&
        requested.month == now.month &&
        requested.day == now.day;
    List<InlineSpan> segments() => <InlineSpan>[
      TextSpan(text: orderRequesterName(r)),
      TextSpan(
        text:
            'Requested ${DateFormat(sameDay ? 'HH:mm' : 'd MMM HH:mm').format(requested)}',
      ),
      if (!item.isCompleted)
        TextSpan(
          text: 'Waiting ${item.waitedLabel}',
          style: item.isOverdue
              ? TextStyle(
                  color: LabResultFlag.abnormal.color,
                  fontWeight: FontWeight.w600,
                )
              : null,
        )
      else if (item.turnaround != null)
        TextSpan(
          text: 'Turnaround ${LabWorklistItem.formatWaited(item.turnaround!)}',
        ),
      if (r.currentRunStartedAt != null && !item.isCompleted)
        TextSpan(
          text:
              'Run started ${DateFormat('HH:mm').format(r.currentRunStartedAt!)}'
              '${r.processingStartedBy == null ? '' : ' by ${r.processingStartedBy}'}',
        ),
      if (r.criticalCallbackAt != null)
        TextSpan(
          text:
              'Call-back to ${r.criticalCallbackTo ?? 'clinician'} '
              '${DateFormat('HH:mm').format(r.criticalCallbackAt!)}',
        ),
    ];
    Widget metaText() {
      final parts = segments();
      return Text.rich(
        TextSpan(
          style: muted,
          children: [
            for (var i = 0; i < parts.length; i++) ...[
              if (i > 0) const TextSpan(text: ' · '),
              parts[i],
            ],
          ],
        ),
        key: Key('lab-meta-${r.id}'),
      );
    }

    // The orderer's name may still be loading; Obx repaints it when it lands.
    final meta = Get.isRegistered<AuthController>() ? Obx(metaText) : metaText();

    final buttons = _buttons(context);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 8,
      spacing: 12,
      children: [
        meta,
        if (buttons.isNotEmpty) Wrap(spacing: 8, children: buttons),
      ],
    );
  }

  /// The next step for the specimen, and result entry.
  List<Widget> _buttons(BuildContext context) {
    final r = item.request;
    final id = r.id;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final action = dark ? AppTheme.actionBright : AppTheme.action;

    if (item.isCompleted) {
      final viewResults = onOpen != null
          ? OutlinedButton.icon(
              key: Key('lab-view-$id'),
              style: OutlinedButton.styleFrom(
                foregroundColor: action,
                side: BorderSide(color: action.withValues(alpha: 0.4)),
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                textStyle: AppTypography.bodySmall.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              onPressed: onOpen,
              icon: const Icon(LucideIcons.fileText, size: 14),
              label: const Text('View full report'),
            )
          : null;

      final viewEncounter = canViewPatientChart && onOpenEncounter != null
          ? TextButton.icon(
              key: Key('lab-encounter-btn-$id'),
              style: TextButton.styleFrom(
                foregroundColor: action,
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.smPlus,
                  vertical: AppSpacing.sm,
                ),
                textStyle: AppTypography.bodySmall.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
              onPressed: onOpenEncounter,
              icon: const Icon(LucideIcons.arrowUpRight, size: 14),
              label: const Text('View encounter'),
            )
          : null;

      return [?viewResults, ?viewEncounter];
    }
    Widget? step;
    // As advance_lab_specimen allows: the ward draws and sends, the
    // laboratory receives.
    final mayMove = canCollect || canEnterResults;
    final next = item.stage.next;
    if (item.isRejected && mayMove) {
      step = FilledButton.icon(
        key: Key('lab-redraw-$id'),
        style: _primaryButton,
        onPressed: onRedraw,
        icon: const Icon(LucideIcons.rotateCcw, size: 14),
        label: const Text('Mark redrawn'),
      );
    } else if (!item.isRejected &&
        next != null &&
        (next == LabSpecimenStage.received ? canEnterResults : mayMove)) {
      step = FilledButton.icon(
        key: Key('lab-advance-$id'),
        style: _primaryButton,
        onPressed: onAdvance,
        icon: const Icon(LucideIcons.arrowRight, size: 14),
        label: Text(advanceLabel(next)),
      );
    } else if (canEnterResults &&
        !item.isRejected &&
        item.stage == LabSpecimenStage.received &&
        !r.isRunning &&
        !r.isPartiallyResulted) {
      step = FilledButton.icon(
        key: Key('lab-start-run-$id'),
        style: _primaryButton,
        onPressed: onStartRun,
        icon: const Icon(LucideIcons.flaskConical, size: 14),
        label: const Text('Start run'),
      );
    }

    Widget? enter;
    if (canEnterResults && !item.isRejected && onOpen != null) {
      final label = Text(
        r.isPartiallyResulted ? 'Enter more results' : 'Enter results',
      );
      const icon = Icon(LucideIcons.clipboardPen, size: 14);
      final dark = Theme.of(context).brightness == Brightness.dark;
      final action = dark ? AppTheme.actionBright : AppTheme.action;
      enter = step == null
          ? FilledButton.icon(
              key: Key('lab-enter-$id'),
              style: _primaryButton,
              onPressed: onOpen,
              icon: icon,
              label: label,
            )
          : OutlinedButton.icon(
              key: Key('lab-enter-$id'),
              style: OutlinedButton.styleFrom(
                foregroundColor: action,
                side: BorderSide(color: action.withValues(alpha: 0.5)),
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.mdPlus,
                  vertical: AppSpacing.smPlus,
                ),
                textStyle: AppTypography.tableCell.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              onPressed: onOpen,
              icon: icon,
              label: label,
            );
    }
    return [?step, ?enter];
  }

  // --- small parts -----------------------------------------------------------

  static Widget _pill(String text, Color color, {Key? key}) =>
      AppBadge(key: key, label: text, color: color, outlined: true);

  Widget _banner(
    AppSurfaces surfaces, {
    required Color color,
    required IconData icon,
    required String title,
    String body = '',
    Widget? trailing,
  }) {
    return Container(
      margin: const EdgeInsets.only(top: AppSpacing.smPlus),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.smPlus,
        AppSpacing.sm,
        AppSpacing.xsPlus,
        AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTypography.bodySmall.copyWith(
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
                if (body.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    body,
                    style: AppTypography.bodySmall.copyWith(
                      color: surfaces.insetText,
                    ),
                  ),
                ],
                // The action under the words, not beside them: beside them
                // it pushed the banner off the card at a large text size.
                if (trailing != null)
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: trailing,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow(this.icon, this.label);

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 16),
      const SizedBox(width: AppSpacing.smPlus),
      Flexible(
        child: Text(
          label,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.tableCell,
        ),
      ),
    ],
  );
}
