import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/app_permissions.dart';
import '../../../../../data/models/patient.dart';
import '../../../../../data/models/patient_history.dart';
import '../../../../../data/services/database_service.dart';
import '../../../../design_system/design_system.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../../controllers/patient_controller.dart';
import '../../controllers/patient_history_feed.dart';
import '../allergies/patient_allergy_panel.dart';
import 'history_dialogs.dart';

/// The sections that need reviewing: never reviewed, or reviewed longer ago
/// than the hospital allows.
Set<HistorySection> historyDueSections(Map<HistorySection, HistorySectionReview> reviews) =>
    {for (final r in reviews.values) if (r.needsReview) r.section};

/// The patient's history in a dialog, from a visit: reviews and additions
/// are taken in [encounterId].
Future<void> showPatientHistory(BuildContext context, Patient patient, {String? encounterId}) => showAppDialog<void>(
      context: context,
      builder: (_) => Dialog(
        insetPadding: const EdgeInsets.all(AppSpacing.lg),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: AppDimensions.dialogXLarge),
          child: SingleChildScrollView(
            child: PatientHistoryCard(patient: patient, encounterId: encounterId),
          ),
        ),
      ),
    );

/// A patient's history (20261229100000): nine sections, each with what this
/// hospital recorded beside what was reported, and when it was last gone
/// through with the patient. Anything reported can be added at any visit;
/// a section past its review interval says so, and nothing is held.
class PatientHistoryCard extends StatefulWidget {
  const PatientHistoryCard({super.key, required this.patient, this.encounterId});

  final Patient patient;

  /// The visit this is opened from, if any: reviews and entries are taken in it.
  final String? encounterId;

  @override
  State<PatientHistoryCard> createState() => _PatientHistoryCardState();
}

class _PatientHistoryCardState extends State<PatientHistoryCard> {
  late final DatabaseService _db = Get.find<DatabaseService>();
  late PatientHistoryFeed _feed = PatientHistoryFeed(_db, widget.patient.id);
  final Set<HistorySection> _open = {};
  bool _busy = false;

  @override
  void didUpdateWidget(covariant PatientHistoryCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.patient.id != widget.patient.id) {
      _feed.dispose();
      _feed = PatientHistoryFeed(_db, widget.patient.id);
      _open.clear();
    }
  }

  @override
  void dispose() {
    _feed.dispose();
    super.dispose();
  }

  bool _can(List<String> permissions) =>
      !Get.isRegistered<AuthController>() || Get.find<AuthController>().canAny(permissions);

  bool get _canWrite => _can([AppPermissions.updatePatientHistory]);
  bool get _canAllergy => _can([AppPermissions.recordAllergy]);
  bool get _canDose => _can([AppPermissions.recordVitals, AppPermissions.enterProgressNote]);

  /// The patient as the database last said, so the allergy stamp follows a review.
  Patient get _patient {
    if (!Get.isRegistered<PatientController>()) return widget.patient;
    return Get.find<PatientController>().patients.firstWhereOrNull((p) => p.id == widget.patient.id) ??
        widget.patient;
  }

  Future<void> _run(String done, Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      AppToast.success('History', done);
    } catch (e) {
      AppToast.error('Not saved', '$e'.replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add(HistorySection section) async {
    switch (section) {
      case HistorySection.allergies:
        return showAllergyRecord(context, _patient, encounterId: widget.encounterId);
      case HistorySection.pastMedical:
        final c = await showReportedConditionDialog(context);
        if (c == null) return;
        return _run(
          '${c.name} added to the problem list.',
          () => _db.addReportedCondition(
            patientId: widget.patient.id,
            name: c.name,
            icd10Code: c.icd10Code,
            onsetDate: c.onsetDate,
            resolved: c.resolved,
            source: c.source,
            notes: c.notes,
          ),
        );
      case HistorySection.immunisations:
        final dose = await showReportedDoseDialog(context, patientId: widget.patient.id);
        if (dose == null) return;
        return _run('${dose.vaccine} ${dose.dose} recorded.', () => _db.addImmunisation(dose));
      default:
        final entry = await showHistoryEntryDialog(context, patientId: widget.patient.id, section: section);
        if (entry == null) return;
        return _run(
            '${entry.summary} recorded.', () => _db.savePatientHistoryEntry(entry, encounterId: widget.encounterId));
    }
  }

  Future<void> _edit(PatientHistoryEntry e) async {
    final entry =
        await showHistoryEntryDialog(context, patientId: widget.patient.id, section: e.section, existing: e);
    if (entry == null) return;
    await _run('${entry.summary} updated.', () => _db.savePatientHistoryEntry(entry, encounterId: widget.encounterId));
  }

  Future<void> _strike(PatientHistoryEntry e) async {
    final reason = await showStrikeReasonDialog(context, e.summary);
    if (reason == null) return;
    await _run('${e.summary} struck out.', () => _db.strikePatientHistoryEntry(e.id, reason));
  }

  Future<void> _review(
    Map<HistorySection, HistorySectionReview> reviews,
    Map<HistorySection, HistorySectionContent> contents, {
    Set<HistorySection>? only,
  }) async {
    final choice = await showHistoryReviewDialog(
      context,
      reviews: reviews,
      emptySections: {for (final e in contents.entries) if (e.value.isEmpty) e.key},
      canReviewAllergies: _canAllergy,
      only: only,
    );
    if (choice == null) return;
    await _run(
      choice.sections.length == 1
          ? '${choice.sections.first.label} reviewed.'
          : '${choice.sections.length} sections reviewed.',
      () => _db.reviewPatientHistory(
        widget.patient.id,
        choice.sections,
        encounterId: widget.encounterId,
        nothingToReport: choice.nothingToReport,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _feed,
      builder: (context, _) {
        final reviews = _feed.reviewsFor(_patient);
        final contents = _feed.contents();
        final due = historyDueSections(reviews);
        return AppCard(
          key: const Key('patient-history'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppSectionHeader(
                title: 'History',
                icon: LucideIcons.history,
                tintTitle: false,
                subtitle: 'Recorded here, and as reported',
                trailing: _feed.loading
                    ? null
                    : due.isEmpty
                        ? AppBadge(label: 'Up to date', color: context.colors.successStrong)
                        : AppBadge(
                            key: const Key('history-due-badge'),
                            label: '${due.length} to review',
                            color: context.colors.warningStrong,
                          ),
              ),
              if (_canWrite) ...[
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    FilledButton.icon(
                      key: const Key('history-review-all'),
                      onPressed: _busy || _feed.loading ? null : () => _review(reviews, contents),
                      icon: const Icon(LucideIcons.listChecks, size: AppDimensions.iconSm),
                      label: const Text('Review history'),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              if (_feed.loading)
                const AppLoadingState()
              else
                for (final s in HistorySection.values)
                  _SectionTile(
                    key: Key('history-section-${s.wire}'),
                    section: s,
                    review: reviews[s]!,
                    content: contents[s]!,
                    open: _open.contains(s),
                    last: s == HistorySection.values.last,
                    onToggle: () => setState(() => _open.contains(s) ? _open.remove(s) : _open.add(s)),
                    actions: _actions(s, reviews, contents),
                    noteText: _feed.noteHistory[s],
                    noteSource: _feed.noteHistoryAt == null
                        ? null
                        : 'From the last history note, ${DateFormat('d MMM yyyy').format(_feed.noteHistoryAt!)}'
                            '${_feed.noteHistoryBy == null ? '' : ' by ${_feed.noteHistoryBy}'}',
                    onEdit: _canWrite ? _edit : null,
                    onStrike: _canWrite ? _strike : null,
                  ),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _actions(
    HistorySection s,
    Map<HistorySection, HistorySectionReview> reviews,
    Map<HistorySection, HistorySectionContent> contents,
  ) {
    final canAdd = switch (s) {
      HistorySection.allergies => true,
      HistorySection.immunisations => _canDose,
      _ => _canWrite,
    };
    final canReview = _canWrite && (s != HistorySection.allergies || _canAllergy);
    return [
      if (canAdd)
        OutlinedButton.icon(
          key: Key('history-add-${s.wire}'),
          onPressed: _busy ? null : () => _add(s),
          icon: Icon(s == HistorySection.allergies ? LucideIcons.shieldAlert : LucideIcons.plus,
              size: AppDimensions.iconSm),
          label: Text(switch (s) {
            HistorySection.allergies => 'Open allergy record',
            HistorySection.pastMedical => 'Add past condition',
            HistorySection.immunisations => 'Add vaccination',
            _ => 'Add',
          }),
        ),
      if (canReview)
        TextButton.icon(
          key: Key('history-reviewed-${s.wire}'),
          onPressed: _busy ? null : () => _review(reviews, contents, only: {s}),
          icon: const Icon(LucideIcons.check, size: AppDimensions.iconSm),
          label: const Text('Mark reviewed'),
        ),
    ];
  }
}

class _SectionTile extends StatelessWidget {
  const _SectionTile({
    super.key,
    required this.section,
    required this.review,
    required this.content,
    required this.open,
    required this.last,
    required this.onToggle,
    required this.actions,
    this.onEdit,
    this.onStrike,
    this.noteText,
    this.noteSource,
  });

  final HistorySection section;
  final HistorySectionReview review;
  final HistorySectionContent content;
  final bool open;
  final bool last;
  final VoidCallback onToggle;
  final List<Widget> actions;
  final ValueChanged<PatientHistoryEntry>? onEdit;
  final ValueChanged<PatientHistoryEntry>? onStrike;

  /// What the last history note said of this section, in its own words.
  final String? noteText;
  final String? noteSource;

  String get _emptyLabel =>
      review.nothingToReport ? section.nothingToReportLabel ?? 'Nothing recorded' : 'Nothing recorded';

  /// What the collapsed row says of the section.
  String _preview() {
    if (content.isEmpty) return noteText != null ? 'Only in the last history note' : _emptyLabel;
    final names = content.lines.where((l) => !l.inactive).map((l) => l.title).toList();
    if (names.isEmpty) return '${content.lines.length} in the past';
    final shown = names.take(3).join(', ');
    return names.length > 3 ? '$shown and ${names.length - 3} more' : shown;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final warning = content.lines.any((l) => l.warning);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          key: Key('history-toggle-${section.wire}'),
          borderRadius: AppRadius.buttonAll,
          onTap: onToggle,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xxs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(section.label, style: context.text.cardTitle),
                          if (warning) AppBadge(label: 'Reaction', color: colors.dangerStrong),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xxs),
                      if (!open) Text(_preview(), style: context.text.bodySmall),
                      Text(
                        historyReviewLabel(review),
                        style: context.text.caption.copyWith(color: historyReviewColor(context, review.state)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Icon(open ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                    size: AppDimensions.iconSm, color: colors.textMuted),
              ],
            ),
          ),
        ),
        if (open)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (content.isEmpty)
                  Text(_emptyLabel, style: context.text.bodySmall)
                else
                  for (final l in content.lines) _Line(line: l, onEdit: onEdit, onStrike: onStrike),
                if (noteText != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  AppInset(
                    key: Key('history-note-${section.wire}'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (noteSource != null) Text(noteSource!, style: context.text.caption),
                        const SizedBox(height: AppSpacing.xxs),
                        Text(noteText!, style: context.text.body),
                      ],
                    ),
                  ),
                ],
                if (actions.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(spacing: AppSpacing.sm, runSpacing: AppSpacing.xs, children: actions),
                ],
              ],
            ),
          ),
        if (!last) Divider(height: 1, color: colors.divider),
      ],
    );
  }
}

enum _LineAction { edit, strike }

class _Line extends StatelessWidget {
  const _Line({required this.line, this.onEdit, this.onStrike});

  final HistoryLine line;
  final ValueChanged<PatientHistoryEntry>? onEdit;
  final ValueChanged<PatientHistoryEntry>? onStrike;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final entry = line.entry;
    final titleStyle = context.text.clinicalValue.copyWith(
      color: line.warning ? colors.dangerStrong : (line.inactive ? colors.textMuted : null),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(line.title, style: titleStyle),
                if (line.detail != null) Text(line.detail!, style: context.text.bodySmall),
                const SizedBox(height: AppSpacing.xxs),
                Wrap(
                  spacing: AppSpacing.xsPlus,
                  runSpacing: AppSpacing.xxs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (line.when != null) Text(line.when!, style: context.text.clinicalMeta),
                    line.reported
                        ? AppBadge.neutral(context, 'Reported${line.source == null ? '' : ' · ${line.source}'}')
                        : AppBadge(label: 'Recorded here', color: colors.accent),
                    if (line.inactive && entry?.section == HistorySection.medications)
                      AppBadge.neutral(context, 'Stopped'),
                  ],
                ),
              ],
            ),
          ),
          if (entry != null && (onEdit != null || onStrike != null))
            PopupMenuButton<_LineAction>(
              key: Key('history-line-menu-${entry.id}'),
              tooltip: 'Change',
              icon: Icon(LucideIcons.ellipsisVertical, size: AppDimensions.iconSm, color: colors.textMuted),
              onSelected: (a) => switch (a) {
                _LineAction.edit => onEdit?.call(entry),
                _LineAction.strike => onStrike?.call(entry),
              },
              itemBuilder: (_) => [
                if (onEdit != null) const PopupMenuItem(value: _LineAction.edit, child: Text('Change')),
                if (onStrike != null)
                  const PopupMenuItem(value: _LineAction.strike, child: Text('Strike out (entered in error)')),
              ],
            ),
        ],
      ),
    );
  }
}
