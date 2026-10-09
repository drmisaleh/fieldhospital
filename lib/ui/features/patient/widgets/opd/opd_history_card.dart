import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/clinical_entry.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/diagnosis_model.dart';
import '../../../../../data/models/lab_models.dart';
import '../../../../../data/services/database_service.dart';
import '../../../../design_system/design_system.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../smart_tools/clinical_markdown_view.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';

/// What the clinician reads before seeing the patient, without leaving the
/// visit for the full chart: the problem list, the last visit and what was
/// written then, and the latest results from other visits. Epic puts these
/// in the Storyboard and SnapShot.
class OpdHistoryCard extends StatefulWidget {
  final ClinicalService encounter;

  /// The patient's long-term problems (DiagnosisScope.chronicProblem).
  final List<DiagnosisModel> problems;

  /// The patient's visit signed off before this one, if any.
  final ClinicalService? lastVisit;

  /// The patient's results; those of this visit are left to its orders.
  final List<LabResult> results;

  const OpdHistoryCard({
    super.key,
    required this.encounter,
    required this.problems,
    required this.lastVisit,
    required this.results,
  });

  /// How many results, one per test, the card shows.
  static const resultCount = 8;

  /// The visit signed off most recently before [current], of any kind, from
  /// the patient's [encounters].
  static ClinicalService? lastVisitBefore(
    ClinicalService current,
    Iterable<ClinicalService> encounters,
  ) {
    final earlier = encounters
        .where((e) =>
            e.patientId == current.patientId &&
            e.id != current.id &&
            e.dischargeDateTime != null &&
            e.timestamp.isBefore(current.timestamp))
        .toList()
      ..sort((a, b) => b.dischargeDateTime!.compareTo(a.dischargeDateTime!));
    return earlier.firstOrNull;
  }

  /// The latest result of each test from visits other than [encounterId],
  /// newest first, at most [resultCount].
  static List<LabResult> recentResults(String encounterId, Iterable<LabResult> results) {
    final latest = <String, LabResult>{};
    for (final r in results) {
      if (r.encounterId == encounterId) continue;
      final key = r.componentCode.isEmpty ? r.componentName : r.componentCode;
      final seen = latest[key];
      if (seen == null || r.reportedAt.isAfter(seen.reportedAt)) latest[key] = r;
    }
    return (latest.values.toList()..sort((a, b) => b.reportedAt.compareTo(a.reportedAt)))
        .take(resultCount)
        .toList();
  }

  /// The clinician's note on a visit that was signed most recently, as
  /// markdown: its document, or its SOAP sections for a note written before
  /// documents were kept.
  static String? lastSignedNote(Iterable<ClinicalEntry> entries) {
    const clinicianNotes = {
      ClinicalEntryType.clinicalProgress,
      ClinicalEntryType.consultation,
      ClinicalEntryType.fullHxEx,
    };
    final signed = entries
        .where((e) => clinicianNotes.contains(e.type) && e.status == ClinicalNoteStatus.signed)
        .toList()
      ..sort((a, b) => (b.signedAt ?? b.createdAt).compareTo(a.signedAt ?? a.createdAt));
    final note = signed.firstOrNull;
    if (note == null) return null;
    final doc = note.document?.trim() ?? '';
    if (doc.isNotEmpty) return doc;
    final soap = note.clinicalProgress;
    if (soap == null) return null;
    final text = [
      for (final (title, body) in [
        ('Subjective', soap.subjective),
        ('Objective', soap.objective),
        ('Assessment', soap.assessment),
        ('Plan', soap.plan),
      ])
        if (body.trim().isNotEmpty) '## $title\n${body.trim()}',
    ].join('\n\n');
    return text.isEmpty ? null : text;
  }

  @override
  State<OpdHistoryCard> createState() => _OpdHistoryCardState();
}

class _OpdHistoryCardState extends State<OpdHistoryCard> {
  Stream<List<ClinicalEntry>>? _lastVisitEntries;
  String? _boundVisitId;
  bool _showNote = false;

  @override
  void initState() {
    super.initState();
    _bind();
  }

  @override
  void didUpdateWidget(OpdHistoryCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _bind();
  }

  void _bind() {
    final id = widget.lastVisit?.id;
    if (id == _boundVisitId) return;
    _boundVisitId = id;
    _showNote = false;
    _lastVisitEntries = id == null || !Get.isRegistered<DatabaseService>()
        ? null
        : LiveFeeds.stream('Notes', () => Get.find<DatabaseService>().getClinicalEntriesStream(id));
  }

  @override
  Widget build(BuildContext context) {
    final results = OpdHistoryCard.recentResults(widget.encounter.id, widget.results);
    return AppCard(
      key: const Key('opd-history-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppSectionHeader(
            title: 'History',
            icon: LucideIcons.history,
            tintTitle: false,
          ),
          const SizedBox(height: AppSpacing.md),
          _label(context, 'Problem list', LucideIcons.listChecks),
          const SizedBox(height: AppSpacing.xs),
          _problems(context),
          const SizedBox(height: AppSpacing.md),
          _label(context, 'Last visit', LucideIcons.calendarCheck),
          const SizedBox(height: AppSpacing.xs),
          _lastVisit(context),
          const SizedBox(height: AppSpacing.md),
          _label(context, 'Recent results', LucideIcons.flaskConical),
          const SizedBox(height: AppSpacing.xs),
          if (results.isEmpty)
            _none(context, 'No results from earlier visits.')
          else
            for (final r in results) _ResultLine(result: r),
        ],
      ),
    );
  }

  Widget _label(BuildContext context, String text, IconData icon) => Row(
        children: [
          Icon(icon, size: AppDimensions.iconSm, color: context.colors.textMuted),
          const SizedBox(width: AppSpacing.xs),
          Flexible(child: Text(text, style: context.text.label)),
        ],
      );

  Widget _none(BuildContext context, String text) =>
      Text(text, style: context.text.bodySmall.copyWith(color: context.colors.textFaint));

  Widget _problems(BuildContext context) {
    final active = widget.problems
        .where((p) =>
            p.status != DiagnosisClinicalStatus.resolved &&
            p.status != DiagnosisClinicalStatus.cancelled &&
            p.status != DiagnosisClinicalStatus.ruledOut)
        .toList();
    if (active.isEmpty) return _none(context, 'No long-term problems recorded.');
    return Wrap(
      key: const Key('opd-history-problems'),
      spacing: AppSpacing.xsPlus,
      runSpacing: AppSpacing.xs,
      children: [
        for (final p in active)
          AppBadge(
            label: p.icd10Code == null ? p.diagnosisName : '${p.diagnosisName} (${p.icd10Code})',
            color: context.colors.info,
            icon: LucideIcons.listChecks,
          ),
      ],
    );
  }

  Widget _lastVisit(BuildContext context) {
    final visit = widget.lastVisit;
    if (visit == null) return _none(context, 'No earlier visit: this is the first.');
    final auth = Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;
    final who = visit.attendingId == null ? '' : auth?.getUserName(visit.attendingId, fallback: '') ?? '';
    final where = visit.type == ServiceType.opd
        ? (visit.clinicName?.isNotEmpty == true ? visit.clinicName! : 'Outpatient visit')
        : visit.type.displayName;
    final line = [
      DateFormat('EEE d MMM yyyy').format(visit.timestamp),
      where,
      if (who.isNotEmpty) who,
    ].join(' · ');

    return StreamBuilder<List<ClinicalEntry>>(
      stream: _lastVisitEntries,
      builder: (context, snap) {
        final note = OpdHistoryCard.lastSignedNote(snap.data ?? const []);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(line, style: context.text.body),
                if (note != null)
                  TextButton.icon(
                    key: const Key('opd-history-toggle-note'),
                    style: AppButtonStyles.dense(),
                    onPressed: () => setState(() => _showNote = !_showNote),
                    icon: Icon(
                      _showNote ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                      size: AppDimensions.iconXs,
                    ),
                    label: Text(_showNote ? 'Hide note' : 'Show note'),
                  ),
              ],
            ),
            if (snap.hasData && note == null)
              _none(context, 'No signed note on that visit.'),
            if (note != null && _showNote) ...[
              const SizedBox(height: AppSpacing.xs),
              ClinicalMarkdownView(source: note, collapsibleSections: true),
            ],
          ],
        );
      },
    );
  }
}

/// "Haemoglobin  9.8 g/dL  Low  · 22 Sep": a result, in full.
class _ResultLine extends StatelessWidget {
  final LabResult result;

  const _ResultLine({required this.result});

  @override
  Widget build(BuildContext context) {
    final r = result;
    final value = r.textValue.trim().isNotEmpty
        ? r.textValue.trim()
        : (r.numericValue == null ? '-' : NumberFormat('0.##').format(r.numericValue));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
      child: Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.xxs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(r.componentName, style: context.text.body),
          Text(
            [value, if (r.unit?.isNotEmpty == true) r.unit!].join(' '),
            style: context.text.cardTitle,
          ),
          if (r.flag != LabResultFlag.normal) AppBadge(label: r.flagLabel, color: r.flag.color),
          if (r.isPreliminary) AppBadge.neutral(context, 'Preliminary'),
          Text(DateFormat('d MMM yyyy').format(r.reportedAt), style: context.text.caption),
        ],
      ),
    );
  }
}
