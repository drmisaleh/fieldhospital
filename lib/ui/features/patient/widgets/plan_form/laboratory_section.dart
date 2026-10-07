part of '../clinical_plan_form.dart';

/// The laboratory section: tests, priority and when to draw.
extension _LaboratorySection on _ClinicalPlanFormState {
  /// The hospital's round times; the defaults stand if they cannot be read.
  Future<void> _loadRoundTimes() async {
    try {
      final times = await Get.find<DatabaseService>().getLabRoundTimes();
      if (mounted) setState(() => _roundTimes = times);
    } catch (_) {}
  }

  /// The tests a lab order may pick from: the laboratory's catalogue, or -
  /// before it has loaded, or where there is none - the common ones.
  List<LabTestOption> _labTestOptions() {
    final catalogue = Get.isRegistered<PatientController>()
        ? Get.find<PatientController>().labCatalog.where((t) => t.isActive).toList()
        : <LabTest>[];
    if (catalogue.isNotEmpty) {
      return [
        for (final t in catalogue)
          LabTestOption(name: t.name, category: t.category, isSendOut: t.isSendOut),
      ];
    }
    return [
      for (final (category, tests) in _commonLabTests)
        for (final name in tests) LabTestOption(name: name, category: category),
    ];
  }

  static const _commonLabTests = [
    (
      'Hematology & Coagulation',
      [
        'CBC',
        'Coagulation (PT/INR, PTT)',
        'D-Dimer',
        'Blood Group & Crossmatch',
        'Blood Smear',
      ],
    ),
    (
      'Biochemistry & Organ Panels',
      [
        'RFT / BMP (Creat, Urea, Lytes)',
        'LFT (Liver Enzymes)',
        'Electrolytes (Na, K, Cl)',
        'CRP',
        'Troponin / Cardiac',
        'Lactate',
        'Blood Glucose',
        'ABG / VBG',
        'Lipase',
      ],
    ),
    (
      'Microbiology & Urinalysis',
      [
        'Blood Culture x2',
        'Urine Culture & Sensitivity',
        'Urinalysis (Dipstick)',
        'Sputum Culture',
        'Wound Swab Culture',
        'Malaria Rapid / Smear',
      ],
    ),
  ];
  Widget _buildLabForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _priorityChoice(
          'lab',
          _labPriority,
          (p) => setState(() => _labPriority = p),
        ),
        const SizedBox(height: AppSpacing.md),

        LabTestPicker(
          options: _labTestOptions(),
          selected: _selectedLabTests,
          onToggle: (name) => setState(() {
            if (!_selectedLabTests.remove(name)) _selectedLabTests.add(name);
          }),
        ),
        _fieldError('lab-tests', stillMissing: _selectedLabTests.isEmpty),
        const SizedBox(height: AppSpacing.lg),

        LabDrawTimingPicker(
          value: _labTiming,
          rounds: _roundTimes,
          onChanged: (t) => setState(() => _labTiming = t),
        ),
        const SizedBox(height: AppSpacing.lg),

        // Clinical Notes / Indication
        TextField(
          controller: _labNotesController,
          decoration: const InputDecoration(
            labelText:
                'Clinical Notes / Specimen Site / Special Instructions',
            hintText:
                'e.g. Pre-antibiotic draw, stat draw from central line',
            isDense: true,
            contentPadding: AppInsets.field,
            border: OutlineInputBorder(
              borderRadius: AppRadius.inputAll,
            ),
          ),
        ),
      ],
    );
  }
}
