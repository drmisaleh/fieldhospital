import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/lab_models.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/services/database_service.dart';
import '../../../../data/services/service_provider.dart';
import '../../../design_system/design_system.dart';
import '../../../widgets/attachment_section.dart';

/// Modal dialog for recording laboratory results analyzed outside the facility
/// or prior to admission (historical records, district hospital transfers, private clinics).
class EnterOutsideLabDialog extends StatefulWidget {
  final Patient patient;
  final ClinicalService encounter;
  final List<LabTest> catalog;
  final DatabaseService? database;

  const EnterOutsideLabDialog({
    super.key,
    required this.patient,
    required this.encounter,
    required this.catalog,
    this.database,
  });

  static Future<bool?> show(
    BuildContext context, {
    required Patient patient,
    required ClinicalService encounter,
    required List<LabTest> catalog,
    DatabaseService? database,
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => EnterOutsideLabDialog(
        patient: patient,
        encounter: encounter,
        catalog: catalog,
        database: database,
      ),
    );
  }

  @override
  State<EnterOutsideLabDialog> createState() => _EnterOutsideLabDialogState();
}

class _EnterOutsideLabDialogState extends State<EnterOutsideLabDialog> {
  final _facilityCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  final _customTestNameCtrl = TextEditingController();
  final _customUnitCtrl = TextEditingController();
  final _customValueCtrl = TextEditingController();
  final _customLowCtrl = TextEditingController();
  final _customHighCtrl = TextEditingController();

  /// When the specimen was drawn. No default: a report entered without
  /// choosing it would be charted as drawn today.
  DateTime? _collectedAt;
  LabTest? _selectedTest;
  bool _isCustomTest = false;

  /// That each value was checked against the unit beside it: ours, which
  /// an outside report may not use.
  bool _unitsConfirmed = false;

  /// The outside lab's own flag, for an unlisted test with no range to
  /// judge it by.
  LabResultFlag? _customFlag;

  final Map<String, TextEditingController> _componentControllers = {};
  List<String> _attachments = [];
  bool _isSaving = false;

  static const _facilityPresets = [
    'District General Hospital',
    'Regional Referral Hospital',
    'Private Laboratory',
    'NGO Field Clinic',
    'Patient / Family Report',
  ];

  DatabaseService get _db =>
      widget.database ??
      (Get.isRegistered<DatabaseService>()
          ? Get.find<DatabaseService>()
          : ServiceProvider.to.db);

  /// The patient's age when the specimen was drawn, which the reference
  /// range is chosen by - not their age today.
  int get _ageDays => (_collectedAt ?? DateTime.now())
      .difference(widget.patient.dateOfBirth)
      .inDays;
  String get _gender => widget.patient.gender.name;

  DateTime get _birthDay {
    final dob = widget.patient.dateOfBirth;
    return DateTime(dob.year, dob.month, dob.day);
  }

  @override
  void initState() {
    super.initState();
    // No test is chosen for the user: a preselected one is saved by mistake.
    if (!widget.catalog.any((t) => t.isActive)) _isCustomTest = true;
  }

  @override
  void dispose() {
    _facilityCtrl.dispose();
    _notesCtrl.dispose();
    _customTestNameCtrl.dispose();
    _customUnitCtrl.dispose();
    _customValueCtrl.dispose();
    _customLowCtrl.dispose();
    _customHighCtrl.dispose();
    for (final c in _componentControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _selectTest(LabTest test) {
    setState(() {
      _selectedTest = test;
      _isCustomTest = false;
      _unitsConfirmed = false;
      for (final c in _componentControllers.values) {
        c.dispose();
      }
      _componentControllers.clear();
      for (final comp in test.components) {
        _componentControllers[comp.code] = TextEditingController();
      }
    });
  }

  Future<void> _pickCollectionDate() async {
    final now = DateTime.now();
    final first = _birthDay.isAfter(now)
        ? DateTime(now.year, now.month, now.day)
        : _birthDay;
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: _collectedAt ?? now,
      firstDate: first,
      lastDate: now,
    );
    if (pickedDate == null || !mounted) return;

    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_collectedAt ?? now),
    );
    if (pickedTime == null || !mounted) return;

    setState(() {
      _collectedAt = DateTime(
        pickedDate.year,
        pickedDate.month,
        pickedDate.day,
        pickedTime.hour,
        pickedTime.minute,
      );
    });
  }

  /// Whether a value has been entered against a component that has a unit,
  /// so the user must say they checked it is in that unit.
  bool get _needsUnitCheck {
    final test = _selectedTest;
    if (_isCustomTest || test == null) return false;
    return test.components.any(
      (c) =>
          (c.unit?.trim().isNotEmpty ?? false) &&
          (_componentControllers[c.code]?.text.trim().isNotEmpty ?? false),
    );
  }

  /// A value's flag as a mark in its box: ▾ low, ▴ high, doubled when
  /// critical, N normal. The word is its tooltip and what a screen reader
  /// says.
  Widget _flagMarker(String code, LabResultFlag flag) {
    final icon = switch (flag) {
      LabResultFlag.low => LucideIcons.chevronDown,
      LabResultFlag.criticalLow => LucideIcons.chevronsDown,
      LabResultFlag.high => LucideIcons.chevronUp,
      LabResultFlag.criticalHigh => LucideIcons.chevronsUp,
      LabResultFlag.abnormal => LucideIcons.triangleAlert,
      LabResultFlag.normal => null,
    };
    return Tooltip(
      key: Key('outside-lab-flag-$code'),
      message: flag.label,
      child: Semantics(
        label: flag.label,
        excludeSemantics: true,
        child: icon == null
            ? Text(
                'N',
                style: context.text.label.copyWith(
                  color: flag.color,
                  fontWeight: FontWeight.bold,
                ),
              )
            : Icon(icon, size: 18, color: flag.color),
      ),
    );
  }

  LabResultFlag _evaluateComponentFlag(LabTestComponent comp, String rawText) {
    final numVal = double.tryParse(rawText.trim());
    if (numVal == null) return LabResultFlag.normal;
    return comp.evaluateFlag(numVal, gender: _gender, ageDays: _ageDays);
  }

  /// An unlisted test's flag: against the range the report gave, else the
  /// flag the report gave; null when neither is known yet.
  LabResultFlag? _customFlagFor(double? value, double? low, double? high) {
    if (value != null && (low != null || high != null)) {
      if (low != null && value < low) return LabResultFlag.low;
      if (high != null && value > high) return LabResultFlag.high;
      return LabResultFlag.normal;
    }
    return _customFlag;
  }

  Future<void> _submit() async {
    final facility = _facilityCtrl.text.trim();
    if (facility.isEmpty) {
      AppToast.error(
        'Required Field',
        'Please enter or select the outside performing facility',
      );
      return;
    }
    final collectedAt = _collectedAt;
    if (collectedAt == null) {
      AppToast.error(
        'Required Field',
        'Choose when the specimen was collected',
      );
      return;
    }
    if (collectedAt.isAfter(DateTime.now())) {
      AppToast.error(
        'Collection Time',
        'A specimen cannot have been collected in the future',
      );
      return;
    }
    if (collectedAt.isBefore(_birthDay)) {
      AppToast.error(
        'Collection Time',
        'The collection date is before the patient was born',
      );
      return;
    }
    if (!_isCustomTest && _selectedTest == null) {
      AppToast.error('Required Field', 'Choose the test the report is for');
      return;
    }

    final List<LabResult> results = [];
    final List<String> testNames = [];

    if (_isCustomTest) {
      final name = _customTestNameCtrl.text.trim();
      final val = _customValueCtrl.text.trim();
      if (name.isEmpty || val.isEmpty) {
        AppToast.error(
          'Incomplete Test',
          'Please provide both test name and result value',
        );
        return;
      }
      final numVal = double.tryParse(val);
      final low = double.tryParse(_customLowCtrl.text.trim());
      final high = double.tryParse(_customHighCtrl.text.trim());
      final flag = _customFlagFor(numVal, low, high);
      if (flag == null) {
        AppToast.error(
          'Flag',
          'Give the reference range, or say how the report flagged it',
        );
        return;
      }
      testNames.add(name);
      results.add(
        LabResult(
          id: '',
          actionId: '',
          patientId: widget.patient.id,
          encounterId: widget.encounter.id,
          componentCode: name.toLowerCase().replaceAll(RegExp(r'\s+'), '_'),
          componentName: name,
          unit: _customUnitCtrl.text.trim().isEmpty
              ? null
              : _customUnitCtrl.text.trim(),
          numericValue: numVal,
          textValue: val,
          refRangeLow: low,
          refRangeHigh: high,
          flag: flag,
          reportedAt: collectedAt,
          createdAt: DateTime.now(),
          isExternal: true,
          externalFacility: facility,
          externalCollectedAt: collectedAt,
        ),
      );
    } else if (_selectedTest != null) {
      final test = _selectedTest!;
      testNames.add(test.name);

      for (final comp in test.components) {
        final ctrl = _componentControllers[comp.code];
        final val = ctrl?.text.trim() ?? '';
        if (val.isEmpty) continue;

        final numVal = double.tryParse(val);
        final flag = _evaluateComponentFlag(comp, val);
        final effectiveRange = comp.rangeFor(
          gender: _gender,
          ageDays: _ageDays,
        );

        results.add(
          LabResult(
            id: '',
            actionId: '',
            patientId: widget.patient.id,
            encounterId: widget.encounter.id,
            componentId: comp.id.isNotEmpty ? comp.id : null,
            componentCode: comp.code,
            componentName: comp.name,
            unit: comp.unit,
            numericValue: numVal,
            textValue: val,
            refRangeLow: effectiveRange.low,
            refRangeHigh: effectiveRange.high,
            refRangeText: comp.displayRefRange,
            flag: flag,
            reportedAt: collectedAt,
            createdAt: DateTime.now(),
            isExternal: true,
            externalFacility: facility,
            externalCollectedAt: collectedAt,
          ),
        );
      }

      if (results.isEmpty) {
        AppToast.error(
          'No Values',
          'Please enter at least one analyte result value',
        );
        return;
      }
      if (_needsUnitCheck && !_unitsConfirmed) {
        AppToast.error(
          'Units',
          'Check each value is in the unit shown beside it',
        );
        return;
      }
    }

    setState(() => _isSaving = true);
    try {
      await _db.recordOutsideLabResults(
        patientId: widget.patient.id,
        encounterId: widget.encounter.id,
        externalFacility: facility,
        externalCollectedAt: collectedAt,
        tests: testNames,
        results: results,
        attachments: _attachments,
        clinicalNotes: _notesCtrl.text.trim().isEmpty
            ? null
            : _notesCtrl.text.trim(),
      );

      if (!mounted) return;
      AppToast.success(
        'Outside Labs Recorded',
        'Outside lab results recorded successfully',
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      AppToast.error('Save Failed', '$e'.replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = context.text;

    return AppDialog(
      title: 'Enter Outside Lab Results',
      subtitle:
          'Record historical or external laboratory results brought by the patient',
      icon: LucideIcons.externalLink,
      color: colors.accent,
      maxWidth: AppDimensions.dialogLarge,
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          icon: _isSaving
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(LucideIcons.check, size: 16),
          label: Text(_isSaving ? 'Saving...' : 'Save Outside Results'),
          onPressed: _isSaving ? null : _submit,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Outside Performing Facility Section
          AppCard(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Outside Performing Facility / Source *',
                  style: textTheme.label.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: AppSpacing.xs),
                TextField(
                  controller: _facilityCtrl,
                  decoration: InputDecoration(
                    hintText:
                        'e.g. District General Hospital, Al-Shifa, MSF Clinic',
                    prefixIcon: Icon(
                      LucideIcons.building2,
                      size: 16,
                      color: colors.textMuted,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: _facilityPresets.map((preset) {
                    return ActionChip(
                      label: Text(preset, style: textTheme.caption),
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        setState(() => _facilityCtrl.text = preset);
                      },
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          // 2. Collection Date & Time Section
          AppCard(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Specimen Collection Date & Time',
                        style: textTheme.label.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xxs),
                      if (_collectedAt == null)
                        Text(
                          'Not set: choose the date and time on the report',
                          key: const Key('outside-lab-collected-unset'),
                          style: textTheme.error,
                        )
                      else
                        Text(
                          DateFormat(
                            'EEE, d MMM yyyy – HH:mm',
                          ).format(_collectedAt!),
                          style: textTheme.body.copyWith(color: colors.accent),
                        ),
                    ],
                  ),
                ),
                OutlinedButton.icon(
                  icon: const Icon(LucideIcons.calendar, size: 14),
                  label: Text(
                    _collectedAt == null ? 'Set Date' : 'Change Date',
                  ),
                  style: AppButtonStyles.dense(),
                  onPressed: _pickCollectionDate,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          // 3. Test & Analyte Selection
          AppCard(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Wraps rather than overflowing at large text.
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Laboratory Test / Panel',
                      style: textTheme.label.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    TextButton.icon(
                      icon: Icon(
                        _isCustomTest ? LucideIcons.list : LucideIcons.plus,
                        size: 14,
                      ),
                      label: Text(
                        _isCustomTest
                            ? 'Select From Catalog'
                            : 'Custom Unlisted Test',
                      ),
                      style: AppButtonStyles.dense(),
                      onPressed: () {
                        setState(() => _isCustomTest = !_isCustomTest);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),

                if (_isCustomTest) ...[
                  // Custom test entry fields
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: _customTestNameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Test Name *',
                            hintText: 'e.g. Ferritin, Vitamin D',
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        flex: 1,
                        child: TextField(
                          controller: _customUnitCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Unit (optional)',
                            hintText: 'e.g. ng/mL',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  TextField(
                    controller: _customValueCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Result Value *',
                      hintText: 'e.g. 45.2, Positive, Negative',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  // The report's own range, when it gives one: the value is
                  // flagged against it.
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const Key('outside-lab-custom-low'),
                          controller: _customLowCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                            signed: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Range low (optional)',
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: TextField(
                          key: const Key('outside-lab-custom-high'),
                          controller: _customHighCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                            signed: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Range high (optional)',
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ],
                  ),
                  // With no range to judge it by, the report's own flag.
                  if (!(double.tryParse(_customValueCtrl.text.trim()) != null &&
                      (double.tryParse(_customLowCtrl.text.trim()) != null ||
                          double.tryParse(_customHighCtrl.text.trim()) !=
                              null))) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      'Flagged on the report as *',
                      style: textTheme.caption.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xs,
                      children: [
                        for (final f in const [
                          LabResultFlag.normal,
                          LabResultFlag.abnormal,
                        ])
                          ChoiceChip(
                            key: Key('outside-lab-custom-flag-${f.dbValue}'),
                            label: Text(f.label),
                            selected: _customFlag == f,
                            onSelected: (on) =>
                                setState(() => _customFlag = on ? f : null),
                          ),
                      ],
                    ),
                  ],
                ] else ...[
                  // Catalog test selector dropdown
                  // Fills the field and wraps a long name - in the menu and
                  // once chosen - rather than running off the dialog.
                  DropdownButtonFormField<LabTest>(
                    key: const Key('outside-lab-test'),
                    initialValue: _selectedTest,
                    isExpanded: true,
                    itemHeight: null,
                    hint: const Text('Choose the test'),
                    decoration: const InputDecoration(
                      labelText: 'Select Catalog Test',
                      prefixIcon: Icon(LucideIcons.flaskConical, size: 16),
                    ),
                    items: [
                      for (final test in widget.catalog.where((t) => t.isActive))
                        DropdownMenuItem(
                          value: test,
                          child: Text('${test.name} (${test.category})'),
                        ),
                    ],
                    onChanged: (test) {
                      if (test != null) _selectTest(test);
                    },
                  ),
                  const SizedBox(height: AppSpacing.md),

                  // Analytes input list
                  if (_selectedTest != null &&
                      _selectedTest!.components.isNotEmpty) ...[
                    Text(
                      'Enter Measured Analytes (${_selectedTest!.components.length} components)',
                      style: textTheme.caption.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    ..._selectedTest!.components.map((comp) {
                      final ctrl = _componentControllers[comp.code];
                      final val = ctrl?.text ?? '';
                      final flag = _evaluateComponentFlag(comp, val);

                      return Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              flex: 3,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    comp.name,
                                    style: textTheme.body.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  if (comp.displayRefRange.isNotEmpty)
                                    Text(
                                      'Ref: ${comp.displayRefRange}',
                                      style: textTheme.caption.copyWith(
                                        color: colors.textMuted,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              flex: 2,
                              child: TextField(
                                controller: ctrl,
                                keyboardType:
                                    comp.resultType == LabResultTypes.numeric
                                    ? const TextInputType.numberWithOptions(
                                        decimal: true,
                                      )
                                    : TextInputType.text,
                                decoration: InputDecoration(
                                  hintText: 'Value',
                                  // Ours, shown while typing: the report's
                                  // may differ, and must be converted first.
                                  suffixText: comp.unit,
                                  // The flag, inside the box: only for a
                                  // number, which is all a range can judge.
                                  suffixIcon: double.tryParse(val.trim()) == null
                                      ? null
                                      : _flagMarker(comp.code, flag),
                                  suffixIconConstraints: const BoxConstraints(
                                    minWidth: AppSpacing.xxl,
                                    minHeight: AppSpacing.xxl,
                                  ),
                                  isDense: true,
                                ),
                                onChanged: (_) => setState(() {}),
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                    if (_needsUnitCheck)
                      // Its own Material: the card's background would hide
                      // the tile's ink.
                      Material(
                        type: MaterialType.transparency,
                        child: CheckboxListTile(
                          key: const Key('outside-lab-units-confirmed'),
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          value: _unitsConfirmed,
                          onChanged: (v) =>
                              setState(() => _unitsConfirmed = v ?? false),
                          title: Text(
                            'Each value is in the unit shown beside it',
                            style: textTheme.body,
                          ),
                          subtitle: Text(
                            'Convert any value the report gives in another unit before saving.',
                            style: textTheme.caption.copyWith(
                              color: colors.textMuted,
                            ),
                          ),
                        ),
                      ),
                  ],
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          // 4. Clinical Remarks & External Accession
          AppCard(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Clinical Remarks & Accession Number',
                  style: textTheme.label.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: AppSpacing.xs),
                TextField(
                  controller: _notesCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    hintText:
                        'e.g. Accession #98214; Patient presented physical lab printout; Verified by Dr. ...',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          // 5. Scanned Report Attachment
          AttachmentSection(
            attachments: _attachments,
            onAttachmentsChanged: (updated) =>
                setState(() => _attachments = updated),
            title: 'Scan or Photo of Outside Lab Report (Optional)',
          ),
        ],
      ),
    );
  }
}
