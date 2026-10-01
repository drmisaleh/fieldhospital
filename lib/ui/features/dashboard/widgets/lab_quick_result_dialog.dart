import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/lab_models.dart';
import '../../../../data/models/lab_worklist.dart';
import '../../../../data/services/database_service.dart';

/// Quick result entry modal for rapid diagnostic tests (RDTs) and point-of-care testing.
class LabQuickResultDialog extends StatefulWidget {
  final LabWorklistItem order;

  const LabQuickResultDialog({super.key, required this.order});

  @override
  State<LabQuickResultDialog> createState() => _LabQuickResultDialogState();
}

class _LabQuickResultDialogState extends State<LabQuickResultDialog> {
  final Map<String, TextEditingController> _testControllers = {};
  final TextEditingController _generalResultCtrl = TextEditingController();
  final TextEditingController _technicianNotesCtrl = TextEditingController();
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    for (final test in widget.order.request.tests) {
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

    setState(() => _submitting = true);
    try {
      final db = Get.find<DatabaseService>();
      final now = DateTime.now();

      // Closed only once every ordered test has a value, as the lab form
      // and batch entry close it; a quick result for one of three tests
      // leaves the order open with that one in.
      final merged = {...widget.order.request.testResults, ...resultsMap};
      // A whole value typed here settles a panel begun elsewhere.
      final incomplete = [
        for (final t in widget.order.request.incompleteTests)
          if (!resultsMap.containsKey(t)) t,
      ];
      final draft = widget.order.request
          .copyWith(testResults: merged, incompleteTests: incomplete);
      final complete = draft.readyToComplete;
      final updatedOrder = widget.order.request.copyWith(
        status: complete ? 'completed' : null,
        completedAt: complete ? now : null,
        updatedAt: now,
        testResults: merged,
        incompleteTests: incomplete,
        result: _generalResultCtrl.text.trim().isEmpty ? null : _generalResultCtrl.text.trim(),
        technicianNotes: _technicianNotesCtrl.text.trim().isEmpty ? null : _technicianNotesCtrl.text.trim(),
      );

      await db.updateLabRequest(updatedOrder);

      // Create and persist structured results with flags
      final catalog = await db.getLabCatalog();
      final catalogByCode = {for (final t in catalog) t.code.toLowerCase(): t};
      final catalogByName = {for (final t in catalog) t.name.toLowerCase(): t};

      final structured = <LabResult>[];
      for (final entry in resultsMap.entries) {
        final testName = entry.key;
        final rawVal = entry.value;
        final catalogTest = catalogByName[testName.toLowerCase()] ?? catalogByCode[testName.toLowerCase()];

        final comp = (catalogTest != null && catalogTest.components.isNotEmpty)
            ? catalogTest.components.first
            : null;

        final numVal = double.tryParse(rawVal);
        LabResultFlag flag = LabResultFlag.normal;
        if (comp != null && numVal != null) {
          flag = comp.evaluateFlag(numVal);
        } else if (rawVal.toLowerCase() == 'positive' || rawVal.toLowerCase() == 'reactive') {
          flag = LabResultFlag.abnormal;
        }

        structured.add(LabResult(
          id: '${widget.order.request.id}-${testName.hashCode}',
          actionId: widget.order.request.id,
          patientId: widget.order.encounter.patientId,
          encounterId: widget.order.encounter.id,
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

      if (structured.isNotEmpty) {
        await db.saveLabResults(actionId: widget.order.request.id, results: structured);
      }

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
              for (final test in widget.order.request.tests) ...[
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
                              selectedColor: color,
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
