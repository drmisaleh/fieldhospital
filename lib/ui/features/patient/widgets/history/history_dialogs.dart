import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/immunisation.dart';
import '../../../../../data/models/patient_history.dart';
import '../../../../design_system/design_system.dart';

/// The forms of a patient's history (20261229100000). Each returns what was
/// entered, or null when cancelled; the caller saves it.

/// A reported entry of [section], new or [existing].
Future<PatientHistoryEntry?> showHistoryEntryDialog(
  BuildContext context, {
  required String patientId,
  required HistorySection section,
  PatientHistoryEntry? existing,
}) =>
    showAppDialog<PatientHistoryEntry>(
      context: context,
      builder: (_) => _HistoryEntryDialog(patientId: patientId, section: section, existing: existing),
    );

/// A condition the patient reports, for the problem list.
class ReportedCondition {
  const ReportedCondition({
    required this.name,
    this.icd10Code,
    this.onsetDate,
    this.resolved = false,
    this.source = HistorySource.patient,
    this.notes,
  });

  final String name;
  final String? icd10Code;
  final DateTime? onsetDate;
  final bool resolved;
  final HistorySource source;
  final String? notes;
}

Future<ReportedCondition?> showReportedConditionDialog(BuildContext context) =>
    showAppDialog<ReportedCondition>(context: context, builder: (_) => const _ReportedConditionDialog());

/// A vaccination given elsewhere, from the patient's card or word.
Future<Immunisation?> showReportedDoseDialog(BuildContext context, {required String patientId}) =>
    showAppDialog<Immunisation>(context: context, builder: (_) => _ReportedDoseDialog(patientId: patientId));

/// Why an entry is struck out.
Future<String?> showStrikeReasonDialog(BuildContext context, String what) =>
    showAppDialog<String>(context: context, builder: (_) => _StrikeReasonDialog(what: what));

/// What was reviewed with the patient: the sections ticked, and those with
/// nothing to report.
class HistoryReviewChoice {
  const HistoryReviewChoice(this.sections, this.nothingToReport);

  final Set<HistorySection> sections;
  final Set<HistorySection> nothingToReport;
}

/// Which sections were gone through with the patient. Those due are ticked
/// to begin with; an empty section may be marked as having nothing to report.
Future<HistoryReviewChoice?> showHistoryReviewDialog(
  BuildContext context, {
  required Map<HistorySection, HistorySectionReview> reviews,
  required Set<HistorySection> emptySections,
  required bool canReviewAllergies,
  Set<HistorySection>? only,
}) =>
    showAppDialog<HistoryReviewChoice>(
      context: context,
      builder: (_) => _HistoryReviewDialog(
        reviews: reviews,
        emptySections: emptySections,
        canReviewAllergies: canReviewAllergies,
        only: only,
      ),
    );

/// "Reviewed 3 Mar 2026 by Dr Amal", "Review due", "Never reviewed".
String historyReviewLabel(HistorySectionReview r) {
  final at = r.reviewedAt;
  if (at == null) return 'Never reviewed';
  final when = DateFormat('d MMM yyyy').format(at);
  final who = r.reviewedByName == null ? '' : ' by ${r.reviewedByName}';
  return r.state == HistoryReviewState.due ? 'Review due · last $when$who' : 'Reviewed $when$who';
}

Color historyReviewColor(BuildContext context, HistoryReviewState s) => switch (s) {
      HistoryReviewState.current => context.colors.successStrong,
      HistoryReviewState.due => context.colors.warningStrong,
      HistoryReviewState.never => context.colors.textMuted,
    };

// ---------------------------------------------------------------------------

/// When something happened, as well as it is known.
enum _WhenKind { none, year, date, words }

class _HistoryEntryDialog extends StatefulWidget {
  const _HistoryEntryDialog({required this.patientId, required this.section, this.existing});

  final String patientId;
  final HistorySection section;
  final PatientHistoryEntry? existing;

  @override
  State<_HistoryEntryDialog> createState() => _HistoryEntryDialogState();
}

class _HistoryEntryDialogState extends State<_HistoryEntryDialog> {
  late final HistorySectionSpec _spec = HistorySectionSpec.of(widget.section);
  late final _summary = TextEditingController(text: widget.existing?.summary ?? '');
  late final _notes = TextEditingController(text: widget.existing?.notes ?? '');
  late final _year = TextEditingController(
    text: widget.existing?.occurredPrecision == HistoryDatePrecision.year ? '${widget.existing!.occurredOn!.year}' : '',
  );
  late final _words = TextEditingController(text: widget.existing?.occurredNote ?? '');
  final Map<String, TextEditingController> _text = {};
  final Map<String, Object?> _values = {};
  late HistorySource _source = widget.existing?.source ?? HistorySource.patient;
  late HistoryEntryStatus _status = widget.existing?.status ?? HistoryEntryStatus.active;
  late _WhenKind _when = _initialWhen();
  late DateTime? _date =
      widget.existing?.occurredPrecision == HistoryDatePrecision.year ? null : widget.existing?.occurredOn;
  String? _error;

  _WhenKind _initialWhen() {
    final e = widget.existing;
    if (e == null) return _WhenKind.none;
    if (e.occurredOn != null) {
      return e.occurredPrecision == HistoryDatePrecision.year ? _WhenKind.year : _WhenKind.date;
    }
    return e.occurredNote != null ? _WhenKind.words : _WhenKind.none;
  }

  @override
  void initState() {
    super.initState();
    for (final f in _spec.fields) {
      final v = widget.existing?.details[f.key];
      if (f.isFlag) {
        _values[f.key] = v == true;
      } else if (f.options.isNotEmpty) {
        _values[f.key] = v?.toString();
      } else {
        _text[f.key] = TextEditingController(text: v?.toString() ?? '');
      }
    }
  }

  @override
  void dispose() {
    for (final c in [_summary, _notes, _year, _words, ..._text.values]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _trim(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  void _save() {
    final summary = _summary.text.trim();
    if (summary.isEmpty) {
      setState(() => _error = 'Enter the ${_spec.summaryLabel.toLowerCase()}.');
      return;
    }
    DateTime? on;
    HistoryDatePrecision? precision;
    String? note;
    final now = DateTime.now();
    switch (_when) {
      case _WhenKind.none:
        break;
      case _WhenKind.year:
        final y = int.tryParse(_year.text.trim());
        if (y == null || y < 1900 || y > now.year) {
          setState(() => _error = 'Enter a year from 1900 to ${now.year}.');
          return;
        }
        on = DateTime(y);
        precision = HistoryDatePrecision.year;
      case _WhenKind.date:
        if (_date == null) {
          setState(() => _error = 'Pick the date.');
          return;
        }
        on = _date;
        precision = HistoryDatePrecision.day;
      case _WhenKind.words:
        note = _trim(_words);
    }
    final details = <String, dynamic>{};
    for (final f in _spec.fields) {
      if (f.isFlag) {
        if (_values[f.key] == true) details[f.key] = true;
      } else if (f.options.isNotEmpty) {
        if (_values[f.key] != null) details[f.key] = _values[f.key];
      } else {
        final v = _trim(_text[f.key]!);
        if (v != null) details[f.key] = f.isNumber ? (num.tryParse(v) ?? v) : v;
      }
    }
    Navigator.of(context).pop(PatientHistoryEntry(
      id: widget.existing?.id ?? '',
      patientId: widget.patientId,
      section: widget.section,
      summary: summary,
      occurredOn: on,
      occurredPrecision: precision,
      occurredNote: note,
      source: _source,
      status: _status,
      details: details,
      notes: _trim(_notes),
    ));
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date ?? now,
      firstDate: DateTime(1900),
      lastDate: now,
    );
    if (picked != null) setState(() => _date = picked);
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: AppSpacing.md);
    final statusLabels = _spec.statusLabels;
    return AppDialog(
      title: '${widget.existing == null ? 'Add to' : 'Change'} ${widget.section.label.toLowerCase()}',
      subtitle: 'As reported, not recorded here.',
      icon: LucideIcons.history,
      maxWidth: AppDimensions.dialogMedium,
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const Key('history-entry-save'), onPressed: _save, child: const Text('Save')),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_spec.summaryOptions.isNotEmpty) ...[
            Text(_spec.summaryLabel, style: context.text.label),
            const SizedBox(height: AppSpacing.xs),
            _Choices(
              keyPrefix: 'history-summary',
              options: _spec.summaryOptions,
              selected: _spec.summaryOptions.contains(_summary.text) ? _summary.text : null,
              onSelected: (v) => setState(() => _summary.text = v ?? ''),
            ),
            gap,
          ] else ...[
            TextField(
              key: const Key('history-summary'),
              controller: _summary,
              autofocus: widget.existing == null,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: _spec.summaryLabel),
            ),
            gap,
          ],
          if (statusLabels != null) ...[
            _Choices(
              keyPrefix: 'history-status',
              options: [statusLabels.$1, statusLabels.$2],
              selected: _status == HistoryEntryStatus.inactive ? statusLabels.$2 : statusLabels.$1,
              onSelected: (v) => setState(
                  () => _status = v == statusLabels.$2 ? HistoryEntryStatus.inactive : HistoryEntryStatus.active),
            ),
            gap,
          ],
          for (final f in _spec.fields) ...[
            if (f.isFlag)
              CheckboxListTile(
                key: Key('history-field-${f.key}'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _values[f.key] == true,
                title: Text(f.label, style: context.text.body),
                onChanged: (v) => setState(() => _values[f.key] = v ?? false),
              )
            else if (f.options.isNotEmpty) ...[
              Text(f.label, style: context.text.label),
              const SizedBox(height: AppSpacing.xs),
              _Choices(
                keyPrefix: 'history-field-${f.key}',
                options: f.options,
                selected: _values[f.key] as String?,
                onSelected: (v) => setState(() => _values[f.key] = v),
              ),
            ] else
              TextField(
                key: Key('history-field-${f.key}'),
                controller: _text[f.key],
                keyboardType: f.isNumber ? TextInputType.number : TextInputType.text,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(labelText: f.label),
              ),
            gap,
          ],
          Text(_spec.whenLabel, style: context.text.label),
          const SizedBox(height: AppSpacing.xs),
          _Choices(
            keyPrefix: 'history-when',
            options: const ['Not known', 'Year', 'Date', 'In words'],
            selected: switch (_when) {
              _WhenKind.none => 'Not known',
              _WhenKind.year => 'Year',
              _WhenKind.date => 'Date',
              _WhenKind.words => 'In words',
            },
            onSelected: (v) => setState(() => _when = switch (v) {
                  'Year' => _WhenKind.year,
                  'Date' => _WhenKind.date,
                  'In words' => _WhenKind.words,
                  _ => _WhenKind.none,
                }),
          ),
          if (_when == _WhenKind.year) ...[
            const SizedBox(height: AppSpacing.sm),
            TextField(
              key: const Key('history-year'),
              controller: _year,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Year'),
            ),
          ],
          if (_when == _WhenKind.date) ...[
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                key: const Key('history-date'),
                onPressed: _pickDate,
                icon: const Icon(LucideIcons.calendar, size: AppDimensions.iconSm),
                label: Text(_date == null ? 'Pick the date' : DateFormat('d MMM yyyy').format(_date!)),
              ),
            ),
          ],
          if (_when == _WhenKind.words) ...[
            const SizedBox(height: AppSpacing.sm),
            TextField(
              key: const Key('history-words'),
              controller: _words,
              decoration: const InputDecoration(labelText: 'When', hintText: 'e.g. as a child, last winter'),
            ),
          ],
          gap,
          Text('Source', style: context.text.label),
          const SizedBox(height: AppSpacing.xs),
          _SourceChoices(source: _source, onSelected: (s) => setState(() => _source = s)),
          gap,
          TextField(
            key: const Key('history-notes'),
            controller: _notes,
            minLines: 1,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Notes (optional)'),
          ),
          if (_error != null) ...[
            gap,
            Text(_error!, style: context.text.error),
          ],
        ],
      ),
    );
  }
}

class _ReportedConditionDialog extends StatefulWidget {
  const _ReportedConditionDialog();

  @override
  State<_ReportedConditionDialog> createState() => _ReportedConditionDialogState();
}

class _ReportedConditionDialogState extends State<_ReportedConditionDialog> {
  final _name = TextEditingController();
  final _code = TextEditingController();
  final _notes = TextEditingController();
  final _year = TextEditingController();
  HistorySource _source = HistorySource.patient;
  bool _resolved = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _code, _notes, _year]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Name the condition.');
      return;
    }
    DateTime? onset;
    if (_year.text.trim().isNotEmpty) {
      final y = int.tryParse(_year.text.trim());
      if (y == null || y < 1900 || y > DateTime.now().year) {
        setState(() => _error = 'Enter a year from 1900 to ${DateTime.now().year}.');
        return;
      }
      onset = DateTime(y);
    }
    Navigator.of(context).pop(ReportedCondition(
      name: name,
      icd10Code: _code.text.trim().isEmpty ? null : _code.text.trim().toUpperCase(),
      onsetDate: onset,
      resolved: _resolved,
      source: _source,
      notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: AppSpacing.md);
    return AppDialog(
      title: 'Add a past condition',
      subtitle: 'It goes on the problem list, marked as reported.',
      icon: LucideIcons.clipboardList,
      maxWidth: AppDimensions.dialogMedium,
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const Key('reported-condition-save'), onPressed: _save, child: const Text('Save')),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('reported-condition-name'),
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Condition', hintText: 'e.g. Type 2 diabetes'),
          ),
          gap,
          TextField(
            key: const Key('reported-condition-code'),
            controller: _code,
            decoration: const InputDecoration(labelText: 'ICD-10 code (optional)'),
          ),
          gap,
          TextField(
            key: const Key('reported-condition-year'),
            controller: _year,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Since (year, optional)'),
          ),
          gap,
          _Choices(
            keyPrefix: 'reported-condition-status',
            options: const ['Still has it', 'Resolved'],
            selected: _resolved ? 'Resolved' : 'Still has it',
            onSelected: (v) => setState(() => _resolved = v == 'Resolved'),
          ),
          gap,
          Text('Source', style: context.text.label),
          const SizedBox(height: AppSpacing.xs),
          _SourceChoices(source: _source, onSelected: (s) => setState(() => _source = s)),
          gap,
          TextField(
            controller: _notes,
            minLines: 1,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Notes (optional)'),
          ),
          if (_error != null) ...[
            gap,
            Text(_error!, style: context.text.error),
          ],
        ],
      ),
    );
  }
}

class _ReportedDoseDialog extends StatefulWidget {
  const _ReportedDoseDialog({required this.patientId});

  final String patientId;

  @override
  State<_ReportedDoseDialog> createState() => _ReportedDoseDialogState();
}

class _ReportedDoseDialogState extends State<_ReportedDoseDialog> {
  final _vaccine = TextEditingController();
  final _dose = TextEditingController(text: '1');
  DateTime? _givenOn;
  String? _error;

  static final _vaccines = {for (final d in epiSchedule) d.vaccine}.toList();

  @override
  void dispose() {
    _vaccine.dispose();
    _dose.dispose();
    super.dispose();
  }

  void _save() {
    final vaccine = _vaccine.text.trim();
    final dose = int.tryParse(_dose.text.trim());
    if (vaccine.isEmpty) return setState(() => _error = 'Name the vaccine.');
    if (dose == null || dose < 0) return setState(() => _error = 'Enter the dose number (0 for a birth dose).');
    if (_givenOn == null) return setState(() => _error = 'Pick the date it was given.');
    Navigator.of(context).pop(Immunisation(
      id: '',
      patientId: widget.patientId,
      vaccine: vaccine,
      dose: dose,
      givenOn: _givenOn!,
      source: ImmunisationSource.reported,
    ));
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _givenOn ?? now,
      firstDate: DateTime(1900),
      lastDate: now,
    );
    if (picked != null) setState(() => _givenOn = picked);
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: AppSpacing.md);
    return AppDialog(
      title: 'Add a vaccination',
      subtitle: 'Given elsewhere, from the card or as the patient says.',
      icon: LucideIcons.syringe,
      maxWidth: AppDimensions.dialogSmall,
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const Key('reported-dose-save'), onPressed: _save, child: const Text('Save')),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Choices(
            keyPrefix: 'reported-dose-vaccine',
            options: _vaccines,
            selected: _vaccines.contains(_vaccine.text) ? _vaccine.text : null,
            onSelected: (v) => setState(() => _vaccine.text = v ?? ''),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            key: const Key('reported-dose-vaccine'),
            controller: _vaccine,
            decoration: const InputDecoration(labelText: 'Vaccine'),
            onChanged: (_) => setState(() {}),
          ),
          gap,
          TextField(
            key: const Key('reported-dose-number'),
            controller: _dose,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Dose number'),
          ),
          gap,
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              key: const Key('reported-dose-date'),
              onPressed: _pickDate,
              icon: const Icon(LucideIcons.calendar, size: AppDimensions.iconSm),
              label: Text(_givenOn == null ? 'Date given' : 'Given ${DateFormat('d MMM yyyy').format(_givenOn!)}'),
            ),
          ),
          if (_error != null) ...[
            gap,
            Text(_error!, style: context.text.error),
          ],
        ],
      ),
    );
  }
}

class _StrikeReasonDialog extends StatefulWidget {
  const _StrikeReasonDialog({required this.what});

  final String what;

  @override
  State<_StrikeReasonDialog> createState() => _StrikeReasonDialogState();
}

class _StrikeReasonDialogState extends State<_StrikeReasonDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: 'Strike out ${widget.what}?',
      subtitle: 'It stays on the record as entered in error.',
      icon: LucideIcons.eraser,
      color: context.colors.dangerStrong,
      maxWidth: AppDimensions.dialogSmall,
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const Key('history-strike-confirm'),
          style: AppButtonStyles.destructive(context),
          onPressed: () {
            if (_reason.text.trim().isEmpty) return;
            Navigator.of(context).pop(_reason.text.trim());
          },
          child: const Text('Strike out'),
        ),
      ],
      child: TextField(
        key: const Key('history-strike-reason'),
        controller: _reason,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Why', hintText: 'e.g. wrong patient'),
      ),
    );
  }
}

class _HistoryReviewDialog extends StatefulWidget {
  const _HistoryReviewDialog({
    required this.reviews,
    required this.emptySections,
    required this.canReviewAllergies,
    this.only,
  });

  final Map<HistorySection, HistorySectionReview> reviews;
  final Set<HistorySection> emptySections;
  final bool canReviewAllergies;
  final Set<HistorySection>? only;

  @override
  State<_HistoryReviewDialog> createState() => _HistoryReviewDialogState();
}

class _HistoryReviewDialogState extends State<_HistoryReviewDialog> {
  late final List<HistorySection> _sections = [
    for (final s in HistorySection.values)
      if ((widget.only == null || widget.only!.contains(s)) &&
          (s != HistorySection.allergies || widget.canReviewAllergies))
        s,
  ];
  late final Set<HistorySection> _ticked = {
    for (final s in _sections)
      if (widget.only != null || (widget.reviews[s]?.needsReview ?? true)) s,
  };
  final Set<HistorySection> _none = {};

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: 'Review history',
      subtitle: 'Tick what you went through with the patient. Anything new is added in its section.',
      icon: LucideIcons.listChecks,
      maxWidth: AppDimensions.dialogMedium,
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const Key('history-review-confirm'),
          onPressed: _ticked.isEmpty
              ? null
              : () => Navigator.of(context).pop(HistoryReviewChoice(
                    {..._ticked},
                    {for (final s in _none) if (_ticked.contains(s)) s},
                  )),
          child: Text(_ticked.isEmpty ? 'Mark reviewed' : 'Mark ${_ticked.length} reviewed'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final s in _sections) _row(context, s),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, HistorySection s) {
    final review = widget.reviews[s];
    final none = s.nothingToReportLabel;
    final canSayNone = none != null && widget.emptySections.contains(s);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CheckboxListTile(
            key: Key('history-review-${s.wire}'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _ticked.contains(s),
            onChanged: (v) => setState(() => v == true ? _ticked.add(s) : _ticked.remove(s)),
            title: Text(s.label, style: context.text.cardTitle),
            subtitle: review == null
                ? null
                : Text(
                    historyReviewLabel(review),
                    style: context.text.caption.copyWith(color: historyReviewColor(context, review.state)),
                  ),
          ),
          if (canSayNone && _ticked.contains(s))
            Padding(
              padding: const EdgeInsetsDirectional.only(start: AppSpacing.xxl),
              child: Wrap(
                children: [
                  FilterChip(
                    key: Key('history-review-none-${s.wire}'),
                    label: Text(none),
                    selected: _none.contains(s),
                    onSelected: (v) => setState(() => v ? _none.add(s) : _none.remove(s)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Choices extends StatelessWidget {
  const _Choices({required this.keyPrefix, required this.options, required this.selected, required this.onSelected});

  final String keyPrefix;
  final List<String> options;
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: AppSpacing.xsPlus,
        runSpacing: AppSpacing.xsPlus,
        children: [
          for (final o in options)
            ChoiceChip(
              key: Key('$keyPrefix-$o'),
              label: Text(o),
              selected: selected == o,
              onSelected: (v) => onSelected(v ? o : null),
            ),
        ],
      );
}

class _SourceChoices extends StatelessWidget {
  const _SourceChoices({required this.source, required this.onSelected});

  final HistorySource source;
  final ValueChanged<HistorySource> onSelected;

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: AppSpacing.xsPlus,
        runSpacing: AppSpacing.xsPlus,
        children: [
          for (final s in HistorySource.values)
            ChoiceChip(
              key: Key('history-source-${s.wire}'),
              label: Text(s.label),
              selected: source == s,
              onSelected: (_) => onSelected(s),
            ),
        ],
      );
}
