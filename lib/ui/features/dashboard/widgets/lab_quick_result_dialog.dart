import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/lab_models.dart';
import '../../../../data/models/lab_worklist.dart';
import '../../../../data/services/database_service.dart';
import '../../../design_system/design_system.dart';

/// Quick result entry modal for rapid diagnostic tests (RDTs) and point-of-care testing.
///
/// It takes only the tests answered by one value ([LabTest.takesOneValue]);
/// a panel or a blood group on the same order is left to the lab form.
class LabQuickResultDialog extends StatefulWidget {
  final LabWorklistItem order;
  final List<LabTest> catalog;

  const LabQuickResultDialog({
    super.key,
    required this.order,
    required this.catalog,
  });

  @override
  State<LabQuickResultDialog> createState() => _LabQuickResultDialogState();
}

class _LabQuickResultDialogState extends State<LabQuickResultDialog> {
  final Map<String, TextEditingController> _testControllers = {};
  final TextEditingController _generalResultCtrl = TextEditingController();
  final TextEditingController _technicianNotesCtrl = TextEditingController();
  bool _submitting = false;

  late final List<String> _tests = [
    for (final t in widget.order.request.tests)
      if (LabTest.takesOneValue(t, widget.catalog)) t,
  ];
  late final List<String> _formOnly = [
    for (final t in widget.order.request.tests)
      if (!_tests.contains(t)) LabTest.labelFor(t, widget.catalog),
  ];

  @override
  void initState() {
    super.initState();
    for (final test in _tests) {
      _testControllers[test] = TextEditingController(
        text: widget.order.request.testResults[test] ?? '',
      );
    }
    _generalResultCtrl.text = widget.order.request.result ?? '';
    _technicianNotesCtrl.text = widget.order.request.technicianNotes ?? '';
  }

  @override
  void dispose() {
    for (final c in _testControllers.values) {
      c.dispose();
    }
    _generalResultCtrl.dispose();
    _technicianNotesCtrl.dispose();
    super.dispose();
  }

  bool _isQualitativeTest(String test) {
    final t = test.toLowerCase();
    return t.contains('rdt') ||
        t.contains('malaria') ||
        t.contains('hiv') ||
        t.contains('syphilis') ||
        t.contains('vdrl') ||
        t.contains('rpr') ||
        t.contains('pregnancy') ||
        t.contains('hcg') ||
        t.contains('dengue') ||
        t.contains('covid') ||
        t.contains('hepatitis') ||
        t.contains('hbsag') ||
        t.contains('hcv');
  }

  Future<void> _submit() async {
    final resultsMap = <String, String>{};
    for (final entry in _testControllers.entries) {
      final val = entry.value.text.trim();
      if (val.isNotEmpty) {
        resultsMap[entry.key] = val;
      }
    }

    if (resultsMap.isEmpty && _generalResultCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Please enter at least one test result.'),
        backgroundColor: Color(0xFFDC2626),
      ));
      return;
    }

    // As the lab form: results wait for the site's own catalog, and a
    // number field holds a number.
    final fallback = Get.find<DatabaseService>().labCatalogFallbackReason;
    String? refusal = fallback == null
        ? null
        : 'Results cannot be entered: the site\'s laboratory catalog is not available ($fallback).';
    for (final entry in resultsMap.entries) {
      if (refusal != null) break;
      final comp = LabTest.forOrderedTest(entry.key, widget.catalog)?.components.firstOrNull;
      if (comp?.resultType == LabResultTypes.numeric && !LabNumber.accepts(entry.value)) {
        refusal = LabNumber.refusal(comp!.name, entry.value);
      }
    }
    if (refusal != null) {
      AppToast.error('Not saved', refusal);
      return;
    }

    setState(() => _submitting = true);
    try {
      final db = Get.find<DatabaseService>();
      final now = DateTime.now();

      // Create and persist structured results with flags
      final structured = <LabResult>[];
      for (final entry in resultsMap.entries) {
        final testName = entry.key;
        final rawVal = entry.value;
        final catalogTest = LabTest.forOrderedTest(testName, widget.catalog);

        final comp = (catalogTest != null && catalogTest.components.isNotEmpty)
            ? catalogTest.components.first
            : null;

        // Judged as the server judges it (evaluate_lab_flag), which keeps
        // its own: a number against the range, an answer against the
        // component's abnormal and critical answers. The component goes
        // with it - without it the server had nothing to judge by.
        final numVal = comp == null || comp.resultType == LabResultTypes.numeric
            ? LabNumber.parse(rawVal)
            : null;
        final flag = comp != null
            ? comp.flagFor(rawVal)
            : (const ['positive', 'reactive', 'detected'].contains(rawVal.trim().toLowerCase())
                ? LabResultFlag.abnormal
                : LabResultFlag.normal);

        structured.add(LabResult(
          id: '${widget.order.request.id}-${testName.hashCode}',
          actionId: widget.order.request.id,
          patientId: widget.order.encounter.patientId,
          encounterId: widget.order.encounter.id,
          componentId: comp?.id,
          componentCode: comp?.code ?? catalogTest?.code ?? testName,
          componentName: comp?.name ?? catalogTest?.name ?? testName,
          unit: comp?.unit,
          numericValue: numVal,
          textValue: rawVal,
          refRangeLow: comp?.refRangeLow,
          refRangeHigh: comp?.refRangeHigh,
          flag: flag,
          reportedAt: now,
          createdAt: now,
        ));
      }

      // The values and the order's record of them together, or neither
      // (record_lab_results): the order used to be closed first and its
      // values filed after, so a failure left it complete and unflagged. The
      // server closes it once every ordered test has a value, as the lab
      // form and batch entry close it; a quick result for one of three tests
      // leaves it open with that one in.
      await db.recordLabResults(
        order: widget.order.request.copyWith(
          testResults: {...widget.order.request.testResults, ...resultsMap},
          result: _generalResultCtrl.text.trim().isEmpty ? null : _generalResultCtrl.text.trim(),
          technicianNotes: _technicianNotesCtrl.text.trim().isEmpty ? null : _technicianNotesCtrl.text.trim(),
        ),
        results: structured,
        basedOn: widget.order.request.testResults,
      );

      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('$e'.replaceFirst('Bad state: ', '')),
        backgroundColor: const Color(0xFFDC2626),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return AlertDialog(
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFF0D9488).withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(LucideIcons.flaskConical, color: Color(0xFF0D9488), size: 20),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Text(
              'Quick Result Entry',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E293B) : Colors.grey.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isDark ? const Color(0xFF334155) : Colors.grey.shade200,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.order.patientName,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                        if (widget.order.encounter.icrcId != null &&
                            widget.order.encounter.icrcId!.isNotEmpty)
                          Text(
                            'ICRC: ${widget.order.encounter.icrcId}',
                            style: const TextStyle(fontSize: 12, color: Colors.grey),
                          ),
                      ],
                    ),
                    if (widget.order.priorityLabel != null)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: widget.order.request.priority.color.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          widget.order.priorityLabel!,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: widget.order.request.priority.color,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Enter Test Findings',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              if (_formOnly.isNotEmpty) ...[
                Text(
                  '${_formOnly.join(', ')} ${_formOnly.length == 1 ? 'is' : 'are'} '
                  'entered in the full results form.',
                  key: const Key('lab-quick-form-only'),
                  style: context.text.helper,
                ),
                const SizedBox(height: 8),
              ],
              for (final test in _tests) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(test, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                          const SizedBox(width: 8),
                          Builder(builder: (_) {
                            final tube = LabTubeHelper.forTest(test);
                            return Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: Color(tube.colorHex).withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                tube.label,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: Color(tube.colorHex),
                                ),
                              ),
                            );
                          }),
                        ],
                      ),
                      const SizedBox(height: 6),
                      if (_isQualitativeTest(test)) ...[
                        Wrap(
                          spacing: 8,
                          children: ['Negative', 'Positive', 'Indeterminate'].map((opt) {
                            final isSel = _testControllers[test]?.text == opt;
                            final color = opt == 'Positive'
                                ? const Color(0xFFEF4444)
                                : (opt == 'Negative' ? const Color(0xFF10B981) : const Color(0xFFF59E0B));
                            return ChoiceChip(
                              label: Text(opt, style: TextStyle(fontSize: 11, color: isSel ? Colors.white : null)),
                              selected: isSel,
                              color: AppChip.fill(context, selected: color),
                              onSelected: (selected) {
                                setState(() {
                                  _testControllers[test]?.text = selected ? opt : '';
                                });
                              },
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 6),
                      ],
                      TextField(
                        controller: _testControllers[test],
                        decoration: InputDecoration(
                          hintText: 'Enter result value or observation...',
                          hintStyle: const TextStyle(fontSize: 12),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                          filled: true,
                          fillColor: isDark ? const Color(0xFF1E293B) : Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const Divider(height: 24),
              const Text(
                'Overall Clinical Interpretation (Optional)',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _generalResultCtrl,
                maxLines: 2,
                decoration: InputDecoration(
                  hintText: 'e.g. Parasitemia detected, species confirmed P. falciparum.',
                  hintStyle: const TextStyle(fontSize: 12),
                  contentPadding: const EdgeInsets.all(10),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  filled: true,
                  fillColor: isDark ? const Color(0xFF1E293B) : Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        ElevatedButton.icon(
          onPressed: _submitting ? null : _submit,
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF0D9488),
            foregroundColor: Colors.white,
          ),
          icon: _submitting
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Icon(LucideIcons.checkCheck, size: 16),
          label: const Text('Complete & Release'),
        ),
      ],
    );
  }
}
