import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/app_permissions.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/primary_survey.dart';
import '../../../../../data/services/database_service.dart';
import '../../../../design_system/design_system.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../order_reason_dialog.dart';
import 'primary_survey_dialog.dart';

/// A trauma patient's primary surveys on one visit: the latest in full, a
/// running clock while a tourniquet is on, and the earlier ones (those
/// entered in error struck through, with why).
///
/// The one place a survey is recorded, on the ER trauma card, the
/// admission's Trauma tab and the casualty's resuscitation tab alike, so
/// all three read and write the same rows (primary_surveys).
class PrimarySurveyCard extends StatefulWidget {
  final ClinicalService encounter;

  /// Whether the viewer may write on this chart at all; a closed visit is
  /// read-only whatever this says.
  final bool canEdit;

  /// The card's heading; "Primary surveys in the ER" where an admission
  /// shows the visit it came from.
  final String title;

  const PrimarySurveyCard({
    super.key,
    required this.encounter,
    this.canEdit = true,
    this.title = 'Primary survey',
  });

  @override
  State<PrimarySurveyCard> createState() => _PrimarySurveyCardState();
}

class _PrimarySurveyCardState extends State<PrimarySurveyCard> {
  Stream<List<PrimarySurvey>>? _surveys;
  bool _showEarlier = false;

  DatabaseService? get _db =>
      Get.isRegistered<DatabaseService>() ? Get.find<DatabaseService>() : null;

  AuthController? get _auth =>
      Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;

  bool get _mayRecord =>
      widget.canEdit &&
      !widget.encounter.isClosed &&
      ((_auth?.can(AppPermissions.recordVitals) ?? false) ||
          (_auth?.can(AppPermissions.enterProgressNote) ?? false));

  @override
  void initState() {
    super.initState();
    _surveys = _db?.getPrimarySurveysStream(widget.encounter.id);
  }

  @override
  void didUpdateWidget(covariant PrimarySurveyCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.encounter.id != widget.encounter.id) {
      _surveys = _db?.getPrimarySurveysStream(widget.encounter.id);
      _showEarlier = false;
    }
  }

  Future<void> _record(PrimarySurvey? previous) async {
    final db = _db;
    if (db == null) return;
    final saved = await PrimarySurveyDialog.show(
      context,
      patientId: widget.encounter.patientId,
      encounterId: widget.encounter.id,
      surveyedByName: _auth?.user.value?.name,
      previous: previous,
      onSave: (survey) => db.recordPrimarySurvey(survey),
    );
    if (saved == true) {
      AppToast.success(
        'Survey recorded',
        'The primary survey is on the chart.',
      );
    }
  }

  Future<void> _enteredInError(PrimarySurvey survey) async {
    final db = _db;
    if (db == null) return;
    final reason = await showAppDialog<String>(
      context: context,
      builder: (_) => const OrderReasonDialog(
        title: 'Mark this survey entered in error?',
        message:
            'It stays on the chart, struck through, with your reason. '
            'Record the survey again if its findings were wrong.',
        confirmLabel: 'Entered in error',
        keepLabel: 'Keep it',
        fieldKey: Key('primary-survey-error-reason'),
        confirmKey: Key('primary-survey-error-confirm'),
      ),
    );
    if (reason == null || reason.isEmpty) return;
    try {
      await db.markPrimarySurveyEnteredInError(survey.id, reason);
    } catch (e) {
      AppToast.error('Could not correct the survey', '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<PrimarySurvey>>(
      stream: _surveys,
      builder: (context, snap) {
        final all = snap.data ?? const <PrimarySurvey>[];
        final current = currentSurveys(all);
        final latest = current.isEmpty ? null : current.first;
        final earlier = [...all.where((s) => s.id != latest?.id)]
          ..sort((a, b) => b.surveyedAt.compareTo(a.surveyedAt));
        final tourniquetSince = tourniquetOnSince(all);
        final colors = context.colors;

        return AppCard(
          key: const Key('primary-survey-card'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppSectionHeader(
                title: widget.title,
                subtitle: latest == null
                    ? (snap.hasError
                          ? 'The surveys could not be loaded.'
                          : 'No survey recorded on this visit yet.')
                    : _byLine(latest),
                icon: LucideIcons.shieldAlert,
                color: colors.dangerStrong,
                tintTitle: false,
              ),
              if (tourniquetSince != null) ...[
                const SizedBox(height: AppSpacing.md),
                _TourniquetClock(since: tourniquetSince),
              ],
              if (latest != null) ...[
                if (latest.criticalFindings.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.md),
                  SurveyCriticalBanner(findings: latest.criticalFindings),
                ],
                const SizedBox(height: AppSpacing.sm),
                for (final e in latest.letterSummaries.entries)
                  AppDetailRow(
                    label: '${e.key.letter}  ${e.key.label}',
                    value: e.value,
                  ),
                if (latest.notes != null) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(latest.notes!, style: context.text.body),
                ],
              ],
              if (_mayRecord || earlier.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (_mayRecord)
                      FilledButton.icon(
                        key: const Key('primary-survey-record'),
                        onPressed: () => _record(latest),
                        icon: const Icon(
                          LucideIcons.plus,
                          size: AppDimensions.iconSm,
                        ),
                        label: Text(
                          latest == null ? 'Record survey' : 'Repeat survey',
                        ),
                      ),
                    if (_mayRecord && latest != null)
                      TextButton(
                        key: const Key('primary-survey-latest-error'),
                        onPressed: () => _enteredInError(latest),
                        child: const Text('Entered in error'),
                      ),
                    if (earlier.isNotEmpty)
                      TextButton.icon(
                        key: const Key('primary-survey-earlier'),
                        onPressed: () =>
                            setState(() => _showEarlier = !_showEarlier),
                        icon: Icon(
                          _showEarlier
                              ? LucideIcons.chevronUp
                              : LucideIcons.chevronDown,
                          size: AppDimensions.iconSm,
                        ),
                        label: Text('Earlier surveys (${earlier.length})'),
                      ),
                  ],
                ),
              ],
              if (_showEarlier)
                for (final s in earlier) _earlierRow(s),
            ],
          ),
        );
      },
    );
  }

  String _byLine(PrimarySurvey s) {
    final at = DateFormat('d MMM HH:mm').format(s.surveyedAt);
    final by = s.surveyedByName;
    return by == null || by.isEmpty ? 'Surveyed $at' : 'Surveyed $at by $by';
  }

  Widget _earlierRow(PrimarySurvey s) {
    final colors = context.colors;
    final summary = s.letterSummaries.entries
        .map((e) => '${e.key.letter} ${e.value}')
        .join('; ');
    final struck = s.isEnteredInError;
    final textStyle = context.text.bodySmall.copyWith(
      decoration: struck ? TextDecoration.lineThrough : null,
    );
    return Padding(
      key: ValueKey('primary-survey-row-${s.id}'),
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: AppInset(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(_byLine(s), style: context.text.label),
                if (struck)
                  AppBadge.neutral(context, 'Entered in error')
                else if (s.criticalFindings.isNotEmpty)
                  AppBadge(label: 'Critical', color: colors.dangerStrong),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(summary.isEmpty ? (s.notes ?? '') : summary, style: textStyle),
            if (struck && s.enteredInErrorReason != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Why: ${s.enteredInErrorReason}',
                style: context.text.caption,
              ),
            ],
            if (!struck && _mayRecord)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  onPressed: () => _enteredInError(s),
                  child: const Text('Entered in error'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// How long the tourniquet in force has been on, ticking.
class _TourniquetClock extends StatefulWidget {
  final DateTime since;

  const _TourniquetClock({required this.since});

  @override
  State<_TourniquetClock> createState() => _TourniquetClockState();
}

class _TourniquetClockState extends State<_TourniquetClock> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final on = DateTime.now().difference(widget.since);
    final h = on.inHours;
    final m = on.inMinutes.remainder(60);
    final length = h > 0
        ? '$h h ${m.toString().padLeft(2, '0')} min'
        : '$m min';
    final hue = context.colors.dangerStrong;
    return Container(
      key: const Key('primary-survey-tourniquet'),
      padding: AppInsets.cardDense,
      decoration: BoxDecoration(
        color: AppColors.tint(hue),
        borderRadius: AppRadius.insetAll,
        border: Border.all(color: AppColors.tintBorder(hue)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(LucideIcons.timer, size: AppDimensions.iconSm, color: hue),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              'Tourniquet on for $length, since '
              '${DateFormat('HH:mm').format(widget.since)}',
              style: context.text.clinicalValue.copyWith(color: hue),
            ),
          ),
        ],
      ),
    );
  }
}
