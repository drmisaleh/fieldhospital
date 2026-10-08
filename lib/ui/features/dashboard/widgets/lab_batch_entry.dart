import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/lab_batch.dart';
import '../../../../data/models/lab_models.dart';
import '../../../../data/models/lab_worklist.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/services/database_service.dart';
import '../../../design_system/design_system.dart';
import 'lab_specimen_print.dart';

/// Entering a run of results at once: pick the test the bench just ran, and
/// type down the column. A test with several parameters gets a field per
/// parameter on every row, as the lab form gives it; one with a single
/// value gets one field.
class LabBatchEntry extends StatefulWidget {
  final List<LabWorklistItem> items;
  final void Function(String message, {bool isError}) onSaid;

  /// The patients behind the rows, by id, so a value is flagged against the
  /// range for their age and sex. Optional: without it the adult range is
  /// used here, and the server flags again regardless.
  final Map<String, Patient> patientsById;

  const LabBatchEntry({
    super.key,
    required this.items,
    required this.onSaid,
    this.patientsById = const {},
  });

  @override
  State<LabBatchEntry> createState() => _LabBatchEntryState();
}

class _LabBatchEntryState extends State<LabBatchEntry> {
  String? _test;
  final Map<String, TextEditingController> _values = {};
  bool _saving = false;
  List<LabTest> _catalog = const [];
  bool _catalogLoaded = false;

  @override
  void initState() {
    super.initState();
    _loadCatalog();
  }

  @override
  void dispose() {
    for (final c in _values.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// The lab catalog, to lay each test out and flag each value. None - and
  /// so one plain field and no flag, as before - if it cannot be had; the
  /// run is saved regardless.
  Future<void> _loadCatalog() async {
    List<LabTest> catalog = const [];
    try {
      catalog = await Get.find<DatabaseService>().getLabCatalog();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _catalog = catalog;
      _catalogLoaded = true;
    });
  }

  String _key(LabBatchRow row, [String? code]) =>
      '${row.item.request.id}|${row.test}${code == null ? '' : '|$code'}';

  TextEditingController _controllerFor(LabBatchRow row) =>
      _values.putIfAbsent(_key(row), () => TextEditingController(text: row.existing ?? ''));

  TextEditingController _parameterControllerFor(LabBatchRow row, LabTest test, LabTestComponent c) =>
      _values.putIfAbsent(
        _key(row, c.code),
        () => TextEditingController(text: row.existingByCode(test)[c.code] ?? ''),
      );

  Future<void> _save(List<LabBatchRow> rows, LabTest? parameterTest) async {
    // As the lab form: results wait for the site's own catalog, and a
    // number field holds a number.
    final fallback = Get.find<DatabaseService>().labCatalogFallbackReason;
    if (fallback != null) {
      widget.onSaid(
        'Results cannot be entered: the site\'s laboratory catalog is not available ($fallback).',
        isError: true,
      );
      return;
    }
    for (final row in rows) {
      final components = parameterTest?.components ??
          (LabTest.forOrderedTest(row.test, _catalog)?.components ?? const <LabTestComponent>[]);
      if (parameterTest == null && components.length != 1) continue;
      for (final c in components) {
        if (c.resultType != LabResultTypes.numeric) continue;
        final value = parameterTest == null
            ? _controllerFor(row).text
            : _parameterControllerFor(row, parameterTest, c).text;
        if (!LabNumber.accepts(value)) {
          widget.onSaid(LabNumber.refusal('${row.patientName}, ${c.name}', value), isError: true);
          return;
        }
      }
    }
    final now = DateTime.now();
    final Map<LabBatchRow, String> entries;
    final List<LabResult> structured;
    var incomplete = <LabBatchRow>{};
    if (parameterTest == null) {
      entries = {for (final row in rows) row: _controllerFor(row).text};
      structured = LabBatch.structuredResults(entries, _catalog, now: now);
    } else {
      final byParameter = {
        for (final row in rows)
          row: {
            for (final c in parameterTest.components)
              c.code: _parameterControllerFor(row, parameterTest, c).text,
          },
      };
      entries = LabBatch.summaries(byParameter, _catalog);
      incomplete = {
        for (final e in byParameter.entries)
          if (parameterTest.isBegunNotFinished(e.value)) e.key,
      };
      structured = LabBatch.parameterResults(
        byParameter,
        _catalog,
        now: now,
        patients: widget.patientsById,
      );
    }
    final updates = LabBatch.apply(entries, now: now, incomplete: incomplete);
    if (updates.isEmpty) {
      widget.onSaid('Nothing was entered.', isError: true);
      return;
    }
    setState(() => _saving = true);
    final db = Get.find<DatabaseService>();
    // What each request held when the batch was loaded: values somebody
    // else has entered since are refused rather than written over.
    final loaded = {for (final row in rows) row.item.request.id: row.item.request.testResults};
    var written = 0;
    var closed = 0;
    try {
      // Each request's values, flagged one by one, and its record of them
      // together or not at all (record_lab_results). The request used to be
      // completed first and its values filed after, so a failure there left
      // it closed with nothing flagged.
      for (final order in updates) {
        final complete = await db.recordLabResults(
          order: order,
          results: [for (final r in structured) if (r.actionId == order.id) r],
          basedOn: loaded[order.id],
        );
        written++;
        if (complete) closed++;
      }
      if (!mounted) return;
      setState(() {
        _saving = false;
        _values.clear();
      });
      widget.onSaid(
        '$written request(s) updated${closed == 0 ? '' : ', $closed completed'}.',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      // Say how far it got: some of the run is worse than none only if
      // nobody is told which.
      widget.onSaid(
        written == 0
            ? '$e'.replaceFirst('Bad state: ', '')
            : 'Saved $written of ${updates.length}, then: '
                '${'$e'.replaceFirst('Bad state: ', '')}',
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final byTest = LabBatch.pendingByTest(widget.items);
    final test = _test != null && byTest.containsKey(_test) ? _test : null;
    final rows = test == null ? const <LabBatchRow>[] : byTest[test]!;
    final parameterTest = test == null ? null : LabBatch.parameterTestFor(test, _catalog);
    final muted = context.text.bodySmall.copyWith(color: colors.textMuted);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Batch entry', style: context.text.sectionTitle),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Pick the test the bench just ran and type down the column. A '
          'request is only closed once every test it asked for has a result.',
          style: muted,
        ),
        const SizedBox(height: AppSpacing.md),
        if (byTest.isEmpty)
          const AppEmptyState.card(
            key: Key('lab-batch-empty'),
            icon: LucideIcons.beaker,
            title: 'Nothing outstanding',
            message: 'Every request in view has its results.',
          )
        else ...[
          DropdownButtonFormField<String>(
            key: const Key('lab-batch-test'),
            initialValue: test,
            isExpanded: true,
            // Not dense: a dense button is one line high, and a test's
            // name wraps at a large text size rather than being cut.
            isDense: false,
            decoration: const InputDecoration(labelText: 'Test', isDense: true),
            items: [
              for (final e in byTest.entries)
                DropdownMenuItem(
                  value: e.key,
                  child: Text('${LabTest.labelFor(e.key, _catalog)} — ${e.value.length} awaiting'),
                ),
            ],
            onChanged: (v) => setState(() => _test = v),
          ),
          const SizedBox(height: AppSpacing.md),
          if (test == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
              child: Text('Choose a test to start.', style: muted),
            )
          else if (!_catalogLoaded)
            const Padding(
              padding: EdgeInsets.all(AppSpacing.lg),
              child: Center(
                child: SizedBox(
                  width: AppDimensions.iconXl,
                  height: AppDimensions.iconXl,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else ...[
            if (parameterTest != null)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: Text(
                  '${parameterTest.name}: ${parameterTest.components.length} parameters per patient. '
                  'A patient with nothing entered is left as they were.',
                  key: const Key('lab-batch-parameters'),
                  style: muted,
                ),
              ),
            for (final row in rows) _row(context, row, parameterTest),
            const SizedBox(height: AppSpacing.md),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                key: const Key('lab-batch-save'),
                onPressed: _saving ? null : () => _save(rows, parameterTest),
                icon: const Icon(LucideIcons.check, size: AppDimensions.iconSm),
                label: Text(_saving
                    ? 'Saving…'
                    : 'Save ${rows.length} result(s)'),
              ),
            ),
          ],
        ],
      ],
    );
  }

  Widget _row(BuildContext context, LabBatchRow row, LabTest? parameterTest) {
    final priority = row.item.priorityLabel;
    final patient = widget.patientsById[row.item.request.patientId];
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: AppSpacing.xsPlus,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            // The whole name, never cut: with the second identifier below it,
            // what a value is matched to the right patient by.
            Text(row.patientName, style: context.text.cardTitle),
            if (priority != null)
              AppBadge(label: priority, color: row.item.request.priority.color),
          ],
        ),
        const SizedBox(height: AppSpacing.xxs),
        Text(
          // The stage is shown and never enforced: a bench that does
          // not use the steps must still be able to type a result.
          [
            ?row.item.request.accessionNumber,
            if (labPatientIdentifier(patient).isNotEmpty) labPatientIdentifier(patient),
            row.stage.label,
            row.item.waitedLabel,
          ].join(' · '),
          style: context.text.caption,
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: AppCard(
        key: Key('lab-batch-row-${row.item.request.id}'),
        padding: AppInsets.cardDense,
        radius: AppRadius.inset,
        child: parameterTest == null
            ? LayoutBuilder(builder: (context, constraints) {
                final field = TextField(
                  key: Key('lab-batch-value-${row.item.request.id}'),
                  controller: _controllerFor(row),
                  decoration: InputDecoration(
                    labelText: LabTest.labelFor(row.test, _catalog),
                    hintText: row.existing == null ? null : 'was ${row.existing}',
                    isDense: true,
                  ),
                );
                // Side by side while the name and the field both have room;
                // stacked when the text is large for the width.
                final stacked = constraints.maxWidth / AppDimensions.textFactor(context) <
                    AppBreakpoints.compact;
                if (stacked) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [header, const SizedBox(height: AppSpacing.smPlus), field],
                  );
                }
                return Row(
                  children: [
                    Expanded(flex: 3, child: header),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(flex: 2, child: field),
                  ],
                );
              })
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  header,
                  const SizedBox(height: AppSpacing.smPlus),
                  Wrap(
                    spacing: AppSpacing.smPlus,
                    runSpacing: AppSpacing.smPlus,
                    children: [
                      for (final c in parameterTest.components)
                        _parameterField(context, row, parameterTest, c, patient),
                    ],
                  ),
                ],
              ),
      ),
    );
  }

  /// One parameter's field on one row: a number with its unit and the
  /// range for this patient, a choice, or free text. Each is as wide as it
  /// was at 100% text, grown with the text size (and never wider than the
  /// row); its value, options and range wrap rather than being cut.
  Widget _parameterField(
    BuildContext context,
    LabBatchRow row,
    LabTest test,
    LabTestComponent c,
    Patient? patient,
  ) {
    final ctrl = _parameterControllerFor(row, test, c);
    final key = Key('lab-batch-value-${row.item.request.id}-${c.code}');
    if (c.resultType == LabResultTypes.select && c.options.isNotEmpty) {
      final current = c.options.contains(ctrl.text) ? ctrl.text : null;
      return SizedBox(
        width: AppDimensions.scaled(context, 200),
        child: DropdownButtonFormField<String>(
          key: key,
          isExpanded: true,
          isDense: false,
          initialValue: current,
          decoration: InputDecoration(
            labelText: c.name,
            isDense: true,
            contentPadding: AppInsets.field,
          ),
          items: [
            DropdownMenuItem<String>(
              value: null,
              child: Text('—', style: TextStyle(color: context.colors.textFaint)),
            ),
            for (final o in c.options) DropdownMenuItem(value: o, child: Text(o)),
          ],
          onChanged: (v) => ctrl.text = v ?? '',
        ),
      );
    }
    final numeric = c.resultType == LabResultTypes.numeric;
    final String? helper;
    if (numeric) {
      final range = c.rangeFor(
        gender: patient?.gender.name,
        ageDays: patient == null ? null : DateTime.now().difference(patient.dateOfBirth).inDays,
      );
      helper = range.label == null ? 'Ref: ${range.displayRange}' : 'Ref (${range.label}): ${range.displayRange}';
    } else {
      helper = null;
    }
    return SizedBox(
      width: AppDimensions.scaled(context, numeric ? 150 : 260),
      child: TextField(
        key: key,
        controller: ctrl,
        keyboardType: numeric
            ? const TextInputType.numberWithOptions(decimal: true, signed: true)
            : TextInputType.text,
        decoration: InputDecoration(
          labelText: LabTest.shortName(c.name),
          suffixText: c.unit,
          helperText: helper,
          helperStyle: context.text.caption,
          // The range is a clinical value: it wraps, never cut short.
          helperMaxLines: 4,
          isDense: true,
          contentPadding: AppInsets.field,
        ),
      ),
    );
  }
}
