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
      AppToast.error('Nothing to save', 'Please enter at least one test result.');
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
      AppToast.error('Not saved', '$e'.replaceFirst('Bad state: ', ''));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final priorityLabel = widget.order.priorityLabel;
    final visitId = widget.order.encounter.visitId;

    return AppDialog(
      title: 'Quick Result Entry',
      icon: LucideIcons.flaskConical,
      maxWidth: AppDimensions.dialogLarge,
      showClose: !_submitting,
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: _submitting ? null : _submit,
          icon: _submitting
              ? SizedBox(
                  width: AppDimensions.iconXs,
                  height: AppDimensions.iconXs,
                  child: CircularProgressIndicator(strokeWidth: 2, color: colors.onAccent),
                )
              : const Icon(LucideIcons.checkCheck, size: AppDimensions.iconSm),
          label: const Text('Complete & Release'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppInset(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.order.patientName, style: context.text.cardTitle),
                      if (visitId != null && visitId.isNotEmpty)
                        Text(
                          'Visit: $visitId',
                          style: context.text.bodySmall.copyWith(color: colors.textMuted),
                        ),
                    ],
                  ),
                ),
                if (priorityLabel != null) ...[
                  const SizedBox(width: AppSpacing.sm),
                  AppBadge(label: priorityLabel, color: widget.order.request.priority.color),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text('Enter Test Findings', style: context.text.cardTitle),
          const SizedBox(height: AppSpacing.sm),
          if (_formOnly.isNotEmpty) ...[
            Text(
              '${_formOnly.join(', ')} ${_formOnly.length == 1 ? 'is' : 'are'} '
              'entered in the full results form.',
              key: const Key('lab-quick-form-only'),
              style: context.text.helper,
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          for (final test in _tests) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: _testEntry(context, test),
            ),
          ],
          const Divider(height: AppSpacing.xl),
          Text('Overall Clinical Interpretation (Optional)', style: context.text.label),
          const SizedBox(height: AppSpacing.xsPlus),
          TextField(
            controller: _generalResultCtrl,
            maxLines: 2,
            decoration: const InputDecoration(
              hintText: 'e.g. Parasitemia detected, species confirmed P. falciparum.',
            ),
          ),
        ],
      ),
    );
  }

  /// One test's entry: its catalog name (the ordered text under it when
  /// that differs), its tube, the qualitative answers where they apply,
  /// and the field.
  Widget _testEntry(BuildContext context, String test) {
    final colors = context.colors;
    final name = LabTest.forOrderedTest(test, widget.catalog)?.name ?? test;
    final tube = LabTubeHelper.forTest(test);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(name, style: context.text.cardTitle),
            AppBadge(label: tube.label, color: Color(tube.colorHex)),
          ],
        ),
        if (name != test) Text(test, style: context.text.caption),
        const SizedBox(height: AppSpacing.xsPlus),
        if (_isQualitativeTest(test)) ...[
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: ['Negative', 'Positive', 'Indeterminate'].map((opt) {
              final isSel = _testControllers[test]?.text == opt;
              final color = opt == 'Positive'
                  ? colors.danger
                  : (opt == 'Negative' ? colors.success : colors.warning);
              return ChoiceChip(
                label: Text(
                  opt,
                  style: AppTypography.caption.copyWith(color: isSel ? colors.onAccent : null),
                ),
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
          const SizedBox(height: AppSpacing.xsPlus),
        ],
        TextField(
          controller: _testControllers[test],
          decoration: const InputDecoration(
            hintText: 'Enter result value or observation...',
          ),
        ),
      ],
    );
  }
}
