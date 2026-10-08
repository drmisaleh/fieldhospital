import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/lab_batch.dart';
import '../../../../data/models/lab_models.dart';
import '../../../../data/models/lab_worklist.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/services/database_service.dart';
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
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final byTest = LabBatch.pendingByTest(widget.items);
    final test = _test != null && byTest.containsKey(_test) ? _test : null;
    final rows = test == null ? const <LabBatchRow>[] : byTest[test]!;
    final parameterTest = test == null ? null : LabBatch.parameterTestFor(test, _catalog);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Batch entry',
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        const Text(
          'Pick the test the bench just ran and type down the column. A '
          'request is only closed once every test it asked for has a result.',
          style: TextStyle(fontSize: 12, color: Colors.grey),
        ),
        const SizedBox(height: 12),
        if (byTest.isEmpty)
          Container(
            key: const Key('lab-batch-empty'),
            padding: const EdgeInsets.all(32),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0)),
            ),
            child: const Column(children: [
              Icon(LucideIcons.beaker, size: 32, color: Colors.grey),
              SizedBox(height: 10),
              Text('Nothing outstanding',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
              SizedBox(height: 4),
              Text('Every request in view has its results.',
                  style: TextStyle(color: Colors.grey, fontSize: 13)),
            ]),
          )
        else ...[
          DropdownButtonFormField<String>(
            key: const Key('lab-batch-test'),
            initialValue: test,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Test',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: [
              for (final e in byTest.entries)
                DropdownMenuItem(
                  value: e.key,
                  child: Text(
                      '${LabTest.labelFor(e.key, _catalog)} — ${e.value.length} awaiting',
                      overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => setState(() => _test = v),
          ),
          const SizedBox(height: 12),
          if (test == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text('Choose a test to start.',
                  style: TextStyle(color: Colors.grey, fontSize: 13)),
            )
          else if (!_catalogLoaded)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(
                child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)),
              ),
            )
          else ...[
            if (parameterTest != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  '${parameterTest.name}: ${parameterTest.components.length} parameters per patient. '
                  'A patient with nothing entered is left as they were.',
                  key: const Key('lab-batch-parameters'),
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ),
            for (final row in rows) _row(isDark, row, parameterTest),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                key: const Key('lab-batch-save'),
                onPressed: _saving ? null : () => _save(rows, parameterTest),
                icon: const Icon(LucideIcons.check, size: 16),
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

  Widget _row(bool isDark, LabBatchRow row, LabTest? parameterTest) {
    final priority = row.item.priorityLabel;
    final patient = widget.patientsById[row.item.request.patientId];
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          // The whole name, never cut: with the second identifier below it,
          // what a value is matched to the right patient by.
          Text(row.patientName, style: const TextStyle(fontWeight: FontWeight.bold)),
          if (priority != null) ...[
            Text(priority,
                style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: row.item.request.priority.color)),
          ],
        ]),
        const SizedBox(height: 2),
        Text(
          // The stage is shown and never enforced: a bench that does
          // not use the steps must still be able to type a result.
          [
            ?row.item.request.accessionNumber,
            if (labPatientIdentifier(patient).isNotEmpty) labPatientIdentifier(patient),
            row.stage.label,
            row.item.waitedLabel,
          ].join(' · '),
          style: const TextStyle(fontSize: 11, color: Colors.grey),
        ),
      ],
    );

    return Container(
      key: Key('lab-batch-row-${row.item.request.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
            color:
                isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
      ),
      child: parameterTest == null
          ? Row(
              children: [
                Expanded(flex: 3, child: header),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: TextField(
                    key: Key('lab-batch-value-${row.item.request.id}'),
                    controller: _controllerFor(row),
                    decoration: InputDecoration(
                      labelText: LabTest.labelFor(row.test, _catalog),
                      hintText: row.existing == null ? null : 'was ${row.existing}',
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                header,
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final c in parameterTest.components)
                      _parameterField(row, parameterTest, c, patient),
                  ],
                ),
              ],
            ),
    );
  }

  /// One parameter's field on one row: a number with its unit and the
  /// range for this patient, a choice, or free text.
  Widget _parameterField(LabBatchRow row, LabTest test, LabTestComponent c, Patient? patient) {
    final ctrl = _parameterControllerFor(row, test, c);
    final key = Key('lab-batch-value-${row.item.request.id}-${c.code}');
    if (c.resultType == LabResultTypes.select && c.options.isNotEmpty) {
      final current = c.options.contains(ctrl.text) ? ctrl.text : null;
      return SizedBox(
        width: 200,
        child: DropdownButtonFormField<String>(
          key: key,
          isExpanded: true,
          initialValue: current,
          decoration: InputDecoration(
            labelText: c.name,
            border: const OutlineInputBorder(),
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          ),
          items: [
            const DropdownMenuItem<String>(value: null, child: Text('—', style: TextStyle(color: Colors.grey))),
            for (final o in c.options) DropdownMenuItem(value: o, child: Text(o, overflow: TextOverflow.ellipsis)),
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
      width: numeric ? 150 : 260,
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
          helperStyle: const TextStyle(fontSize: 9, color: Colors.grey),
          border: const OutlineInputBorder(),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        ),
      ),
    );
  }
}
