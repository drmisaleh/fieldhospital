import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/lab_batch.dart';
import '../../../../data/models/lab_models.dart';
import '../../../../data/models/lab_worklist.dart';
import '../../../../data/services/database_service.dart';

/// Entering a run of results at once: pick the test the bench just ran, and
/// type down the column.
class LabBatchEntry extends StatefulWidget {
  final List<LabWorklistItem> items;
  final void Function(String message, {bool isError}) onSaid;

  const LabBatchEntry({super.key, required this.items, required this.onSaid});

  @override
  State<LabBatchEntry> createState() => _LabBatchEntryState();
}

class _LabBatchEntryState extends State<LabBatchEntry> {
  String? _test;
  final Map<String, TextEditingController> _values = {};
  bool _saving = false;

  @override
  void dispose() {
    for (final c in _values.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _controllerFor(LabBatchRow row) =>
      _values.putIfAbsent(
        '${row.item.request.id}|${row.test}',
        () => TextEditingController(text: row.existing ?? ''),
      );

  /// The lab catalog, to flag each value against its test. None - and so no
  /// flag, as before - if it cannot be had; the run is saved regardless.
  Future<List<LabTest>> _catalog(DatabaseService db) async {
    try {
      return await db.getLabCatalog();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _save(List<LabBatchRow> rows) async {
    final entries = <LabBatchRow, String>{
      for (final row in rows) row: _controllerFor(row).text,
    };
    final now = DateTime.now();
    final updates = LabBatch.apply(entries, now: now);
    if (updates.isEmpty) {
      widget.onSaid('Nothing was entered.', isError: true);
      return;
    }
    setState(() => _saving = true);
    final db = Get.find<DatabaseService>();
    var written = 0;
    // The values one by one, each flagged, as the lab form saves them. A
    // failure here loses no result - each is on its request already - so it
    // is reported, not allowed to stop the run.
    final structured = LabBatch.structuredResults(
      entries,
      await _catalog(db),
      now: now,
    );
    Object? unflagged;
    try {
      for (final order in updates) {
        await db.updateLabRequest(order);
        written++;
        final results = structured.where((r) => r.actionId == order.id).toList();
        if (results.isEmpty) continue;
        try {
          await db.saveLabResults(actionId: order.id, results: results);
        } catch (e) {
          unflagged ??= e;
        }
      }
      if (!mounted) return;
      setState(() {
        _saving = false;
        _values.clear();
      });
      final closed = updates.where((o) => o.isCompleted).length;
      widget.onSaid(
        '$written request(s) updated'
        '${closed == 0 ? '' : ', $closed completed'}'
        '${unflagged == null ? '.' : ', but not as individual results, so no value is flagged: '
            '${'$unflagged'.replaceFirst('Bad state: ', '')}'}',
        isError: unflagged != null,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      // Say how far it got: some of the run is worse than none only if
      // nobody is told which.
      widget.onSaid(
        written == 0
            ? '${'$e'.replaceFirst('Bad state: ', '')}'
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
                  child: Text('${e.key} — ${e.value.length} awaiting',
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
          else ...[
            for (final row in rows) _row(isDark, row),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                key: const Key('lab-batch-save'),
                onPressed: _saving ? null : () => _save(rows),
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

  Widget _row(bool isDark, LabBatchRow row) {
    final priority = row.item.priorityLabel;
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
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Flexible(
                    child: Text(row.patientName,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                  if (priority != null) ...[
                    const SizedBox(width: 6),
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
                  '${row.stage.label} · ${row.item.waitedLabel}',
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: TextField(
              key: Key('lab-batch-value-${row.item.request.id}'),
              controller: _controllerFor(row),
              decoration: InputDecoration(
                labelText: row.test,
                hintText: row.existing == null ? null : 'was ${row.existing}',
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
