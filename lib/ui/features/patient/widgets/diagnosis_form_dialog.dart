import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/diagnosis_model.dart';
import '../../../../data/models/user_profile.dart';
import '../../../../data/services/diagnosis_dictionary_service.dart';
import '../../../../data/services/service_provider.dart';
import '../../../design_system/design_system.dart';
import '../../auth/controllers/auth_controller.dart';

class DiagnosisFormDialog extends StatefulWidget {
  final String patientId;
  final String? encounterId;
  final DiagnosisModel? existingDiagnosis;

  const DiagnosisFormDialog({
    super.key,
    required this.patientId,
    this.encounterId,
    this.existingDiagnosis,
  });

  static Future<DiagnosisModel?> show(
    BuildContext context, {
    required String patientId,
    String? encounterId,
    DiagnosisModel? existingDiagnosis,
  }) {
    return showDialog<DiagnosisModel>(
      context: context,
      barrierDismissible: false,
      builder: (context) => DiagnosisFormDialog(
        patientId: patientId,
        encounterId: encounterId,
        existingDiagnosis: existingDiagnosis,
      ),
    );
  }

  /// Asks for a new diagnosis and saves it: the dialog only returns what
  /// was written, and two "Add Dx" buttons (the ER board, the clinic's SOAP
  /// note) closed it and saved nothing. Null when the clinician backs out
  /// or the save fails, which is said.
  static Future<DiagnosisModel?> addNew(
    BuildContext context, {
    required String patientId,
    String? encounterId,
  }) async {
    final dx = await show(context, patientId: patientId, encounterId: encounterId);
    if (dx == null) return null;
    try {
      final id = await Get.find<ServiceProvider>().db.addDiagnosis(dx);
      return dx.copyWith(id: id);
    } catch (e) {
      AppToast.error('Diagnosis not saved', '$e');
      return null;
    }
  }

  @override
  State<DiagnosisFormDialog> createState() => _DiagnosisFormDialogState();
}

class _DiagnosisFormDialogState extends State<DiagnosisFormDialog> {
  final _formKey = GlobalKey<FormState>();
  final DiagnosisDictionaryService _dictionary = DiagnosisDictionaryService();

  late final TextEditingController _nameController;
  late final TextEditingController _icd10Controller;
  late final TextEditingController _snomedController;
  late final TextEditingController _bodySystemController;
  late final TextEditingController _bodySiteController;
  late final TextEditingController _suspectedCauseController;
  late final TextEditingController _notesController;
  late final TextEditingController _searchController;
  late final TextEditingController _symptomInputController;

  DiagnosisScope _scope = DiagnosisScope.encounter;
  DiagnosisStage _stage = DiagnosisStage.working;
  DiagnosisClinicalStatus _status = DiagnosisClinicalStatus.active;
  DiagnosisPriority _priority = DiagnosisPriority.primary;
  DiagnosisSeverity _severity = DiagnosisSeverity.moderate;
  // A new diagnosis starts as a working one, so probable: it started as
  // "Working" and "Confirmed" at once.
  DiagnosisCertainty _certainty = DiagnosisCertainty.probable;
  String _laterality = 'unspecified';

  List<String> _associatedSymptoms = [];
  List<String> _associatedFindings = [];
  List<String> _differentialDiagnoses = [];
  List<String> _complications = [];

  List<DiagnosisLibraryItem> _searchResults = [];
  List<DiagnosisLibraryItem> _symptomSuggestions = [];
  bool _showSearchResults = false;

  @override
  void initState() {
    super.initState();
    final d = widget.existingDiagnosis;

    _nameController = TextEditingController(text: d?.diagnosisName ?? '');
    _icd10Controller = TextEditingController(text: d?.icd10Code ?? '');
    _snomedController = TextEditingController(text: d?.snomedCode ?? '');
    _bodySystemController = TextEditingController(text: d?.bodySystem ?? '');
    _bodySiteController = TextEditingController(text: d?.bodySite ?? '');
    _suspectedCauseController = TextEditingController(text: d?.suspectedCause ?? '');
    _notesController = TextEditingController(text: d?.notes ?? '');
    _searchController = TextEditingController();
    _symptomInputController = TextEditingController();

    if (d != null) {
      _scope = d.scope;
      _stage = d.stage;
      _status = d.status;
      _priority = d.priority;
      _severity = d.severity;
      _certainty = d.certainty;
      _laterality = d.laterality ?? 'unspecified';
      _associatedSymptoms = List.from(d.associatedSymptoms);
      _associatedFindings = List.from(d.associatedFindings);
      _differentialDiagnoses = List.from(d.differentialDiagnoses);
      _complications = List.from(d.complications);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _icd10Controller.dispose();
    _snomedController.dispose();
    _bodySystemController.dispose();
    _bodySiteController.dispose();
    _suspectedCauseController.dispose();
    _notesController.dispose();
    _searchController.dispose();
    _symptomInputController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String query) {
    if (query.trim().isEmpty) {
      setState(() {
        _searchResults = [];
        _showSearchResults = false;
      });
      return;
    }
    setState(() {
      _searchResults = _dictionary.search(query);
      _showSearchResults = true;
    });
  }

  void _applyLibraryItem(DiagnosisLibraryItem item) {
    setState(() {
      _nameController.text = item.diagnosisName;
      _icd10Controller.text = item.icd10Code;
      _snomedController.text = item.snomedCode;
      _bodySystemController.text = item.bodySystem;
      if (item.defaultBodySite != null && item.defaultBodySite!.isNotEmpty) {
        _bodySiteController.text = item.defaultBodySite!;
      }
      if (item.defaultLaterality != null) {
        _laterality = item.defaultLaterality!.toLowerCase();
      }
      for (final sym in item.commonSymptoms) {
        if (!_associatedSymptoms.contains(sym)) {
          _associatedSymptoms.add(sym);
        }
      }
      for (final diff in item.commonDifferentials) {
        if (!_differentialDiagnoses.contains(diff)) {
          _differentialDiagnoses.add(diff);
        }
      }
      _showSearchResults = false;
      _searchController.clear();
    });
  }

  void _addSymptom(String symptom) {
    final trimmed = symptom.trim();
    if (trimmed.isEmpty || _associatedSymptoms.contains(trimmed)) return;
    setState(() {
      _associatedSymptoms.add(trimmed);
      _symptomInputController.clear();
      _symptomSuggestions = _dictionary.suggestDiagnosesForSymptoms(_associatedSymptoms);
    });
  }

  void _removeSymptom(String symptom) {
    setState(() {
      _associatedSymptoms.remove(symptom);
      _symptomSuggestions = _dictionary.suggestDiagnosesForSymptoms(_associatedSymptoms);
    });
  }

  void _saveForm() {
    if (!_formKey.currentState!.validate()) return;

    final authController = Get.find<AuthController>();
    final currentUser = authController.user.value;

    final now = DateTime.now();
    final isNew = widget.existingDiagnosis == null;

    final model = DiagnosisModel(
      id: widget.existingDiagnosis?.id ?? '',
      patientId: widget.patientId,
      encounterId: widget.encounterId,
      scope: _scope,
      diagnosisName: _nameController.text.trim(),
      icd10Code: _icd10Controller.text.trim().isNotEmpty ? _icd10Controller.text.trim() : null,
      snomedCode: _snomedController.text.trim().isNotEmpty ? _snomedController.text.trim() : null,
      bodySystem: _bodySystemController.text.trim().isNotEmpty ? _bodySystemController.text.trim() : null,
      bodySite: _bodySiteController.text.trim().isNotEmpty ? _bodySiteController.text.trim() : null,
      laterality: _laterality,
      severity: _severity,
      certainty: _certainty,
      stage: _stage,
      status: _status,
      priority: _priority,
      associatedSymptoms: _associatedSymptoms,
      associatedFindings: _associatedFindings,
      differentialDiagnoses: _differentialDiagnoses,
      suspectedCause: _suspectedCauseController.text.trim().isNotEmpty ? _suspectedCauseController.text.trim() : null,
      complications: _complications,
      notes: _notesController.text.trim().isNotEmpty ? _notesController.text.trim() : null,
      diagnosedById: isNew ? (currentUser?.uid ?? 'staff_1') : widget.existingDiagnosis!.diagnosedById,
      diagnosedByName: isNew ? (currentUser?.name ?? 'Clinician') : widget.existingDiagnosis!.diagnosedByName,
      diagnosedByRole: isNew ? currentUser?.role.displayName : widget.existingDiagnosis!.diagnosedByRole,
      createdAt: isNew ? now : widget.existingDiagnosis!.createdAt,
      updatedAt: now,
      history: widget.existingDiagnosis?.history ?? [],
      linkedLabRequestIds: widget.existingDiagnosis?.linkedLabRequestIds ?? [],
      linkedRadiologyRequestIds: widget.existingDiagnosis?.linkedRadiologyRequestIds ?? [],
      linkedMedicationOrderIds: widget.existingDiagnosis?.linkedMedicationOrderIds ?? [],
      linkedProcedureIds: widget.existingDiagnosis?.linkedProcedureIds ?? [],
      linkedConsultationIds: widget.existingDiagnosis?.linkedConsultationIds ?? [],
      linkedSurgicalRecordIds: widget.existingDiagnosis?.linkedSurgicalRecordIds ?? [],
      linkedClinicalEntryIds: widget.existingDiagnosis?.linkedClinicalEntryIds ?? [],
    );

    Navigator.of(context).pop(model);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isNew = widget.existingDiagnosis == null;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        width: 850,
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.9),
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            // Title Header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    LucideIcons.stethoscope,
                    color: theme.colorScheme.primary,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isNew ? 'Record New Diagnosis' : 'Edit Diagnosis',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'Comprehensive clinical reasoning, taxonomy coding & lifecycle management',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(LucideIcons.x),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Divider(height: 1),
            const SizedBox(height: 16),

            // Form Body
            Expanded(
              child: SingleChildScrollView(
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Smart Assistant Search Bar
                      Container(
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceVariant.withOpacity(0.4),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: theme.colorScheme.outlineVariant),
                        ),
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(LucideIcons.sparkles, size: 18, color: Color(0xFF8B5CF6)),
                                const SizedBox(width: 8),
                                Text(
                                  'Smart Search Library (ICD-10 & SNOMED CT)',
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: const Color(0xFF8B5CF6),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _searchController,
                              onChanged: _onSearchChanged,
                              decoration: InputDecoration(
                                hintText: 'Type condition (e.g. Appendicitis, STEMI) or ICD-10 code (K35)...',
                                prefixIcon: const Icon(LucideIcons.search, size: 18),
                                suffixIcon: _searchController.text.isNotEmpty
                                    ? IconButton(
                                        icon: const Icon(LucideIcons.x, size: 16),
                                        onPressed: () {
                                          _searchController.clear();
                                          _onSearchChanged('');
                                        },
                                      )
                                    : null,
                                isDense: true,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                            ),

                            // Search Dropdown List
                            if (_showSearchResults && _searchResults.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Container(
                                constraints: const BoxConstraints(maxHeight: 220),
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.surface,
                                  borderRadius: BorderRadius.circular(8),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withOpacity(0.1),
                                      blurRadius: 8,
                                      offset: const Offset(0, 4),
                                    )
                                  ],
                                ),
                                // ListTile paints its ink on the nearest Material; without this
                                // it would be hidden under the decorated container.
                                child: Material(
                                  type: MaterialType.transparency,
                                  child: ListView.separated(
                                    shrinkWrap: true,
                                    itemCount: _searchResults.length,
                                    separatorBuilder: (_, __) => const Divider(height: 1),
                                    itemBuilder: (context, index) {
                                      final item = _searchResults[index];
                                      return ListTile(
                                        dense: true,
                                        title: Text(
                                          item.diagnosisName,
                                          style: const TextStyle(fontWeight: FontWeight.bold),
                                        ),
                                        subtitle: Text(
                                          'ICD-10: ${item.icd10Code} | SNOMED: ${item.snomedCode} | System: ${item.bodySystem}',
                                          style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
                                        ),
                                        trailing: const Icon(LucideIcons.chevronRight, size: 16),
                                        onTap: () => _applyLibraryItem(item),
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Scope & Identification Row
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: TextFormField(
                              controller: _nameController,
                              decoration: const InputDecoration(
                                labelText: 'Diagnosis Name *',
                                prefixIcon: Icon(LucideIcons.activity, size: 18),
                              ),
                              validator: (val) => val == null || val.trim().isEmpty ? 'Required' : null,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 1,
                            child: DropdownButtonFormField<DiagnosisScope>(
                              isExpanded: true,
                              initialValue: _scope,
                              decoration: const InputDecoration(labelText: 'Scope *'),
                              items: DiagnosisScope.values.map((s) {
                                return DropdownMenuItem(
                                  value: s,
                                  child: Text(s.displayName, style: const TextStyle(fontSize: 12)),
                                );
                              }).toList(),
                              onChanged: (val) {
                                if (val != null) setState(() => _scope = val);
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Medical Taxonomy Coding
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _icd10Controller,
                              decoration: const InputDecoration(
                                labelText: 'ICD-10 Code',
                                hintText: 'e.g. K35.80',
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _snomedController,
                              decoration: const InputDecoration(
                                labelText: 'SNOMED CT Code',
                                hintText: 'e.g. 85189001',
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _bodySystemController,
                              decoration: const InputDecoration(
                                labelText: 'Body System',
                                hintText: 'e.g. Gastrointestinal',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Clinical Lifecycle & Status
                      const Text(
                        'Clinical Lifecycle & Classification',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<DiagnosisStage>(
                              isExpanded: true,
                              initialValue: _stage,
                              decoration: const InputDecoration(labelText: 'Stage / Category'),
                              items: DiagnosisStage.values.map((st) {
                                return DropdownMenuItem(
                                  value: st,
                                  child: Row(
                                    children: [
                                      Container(width: 8, height: 8, decoration: BoxDecoration(color: st.color, shape: BoxShape.circle)),
                                      const SizedBox(width: 8),
                                      Flexible(child: Text(st.displayName, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis)),
                                    ],
                                  ),
                                );
                              }).toList(),
                              onChanged: (val) {
                                if (val != null) setState(() => _stage = val);
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: DropdownButtonFormField<DiagnosisClinicalStatus>(
                              isExpanded: true,
                              initialValue: _status,
                              decoration: const InputDecoration(labelText: 'Clinical Status'),
                              items: DiagnosisClinicalStatus.values.map((cs) {
                                return DropdownMenuItem(
                                  value: cs,
                                  child: Row(
                                    children: [
                                      Container(width: 8, height: 8, decoration: BoxDecoration(color: cs.color, shape: BoxShape.circle)),
                                      const SizedBox(width: 8),
                                      Flexible(child: Text(cs.displayName, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis)),
                                    ],
                                  ),
                                );
                              }).toList(),
                              onChanged: (val) {
                                if (val != null) setState(() => _status = val);
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: DropdownButtonFormField<DiagnosisPriority>(
                              isExpanded: true,
                              initialValue: _priority,
                              decoration: const InputDecoration(labelText: 'Priority'),
                              items: DiagnosisPriority.values.map((p) {
                                return DropdownMenuItem(
                                  value: p,
                                  child: Text(p.displayName, style: const TextStyle(fontSize: 12)),
                                );
                              }).toList(),
                              onChanged: (val) {
                                if (val != null) setState(() => _priority = val);
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Severity, Certainty, Laterality Row
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<DiagnosisSeverity>(
                              isExpanded: true,
                              initialValue: _severity,
                              decoration: const InputDecoration(labelText: 'Severity'),
                              items: DiagnosisSeverity.values.map((sv) {
                                return DropdownMenuItem(
                                  value: sv,
                                  child: Text(sv.displayName, style: const TextStyle(fontSize: 12)),
                                );
                              }).toList(),
                              onChanged: (val) {
                                if (val != null) setState(() => _severity = val);
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: DropdownButtonFormField<DiagnosisCertainty>(
                              isExpanded: true,
                              initialValue: _certainty,
                              decoration: const InputDecoration(labelText: 'Certainty'),
                              items: DiagnosisCertainty.values.map((ct) {
                                return DropdownMenuItem(
                                  value: ct,
                                  child: Text(ct.displayName, style: const TextStyle(fontSize: 12)),
                                );
                              }).toList(),
                              onChanged: (val) {
                                if (val != null) setState(() => _certainty = val);
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              isExpanded: true,
                              initialValue: _laterality,
                              decoration: const InputDecoration(labelText: 'Laterality'),
                              items: const [
                                DropdownMenuItem(value: 'unspecified', child: Text('Unspecified', style: TextStyle(fontSize: 12))),
                                DropdownMenuItem(value: 'left', child: Text('Left', style: TextStyle(fontSize: 12))),
                                DropdownMenuItem(value: 'right', child: Text('Right', style: TextStyle(fontSize: 12))),
                                DropdownMenuItem(value: 'bilateral', child: Text('Bilateral', style: TextStyle(fontSize: 12))),
                              ],
                              onChanged: (val) {
                                if (val != null) setState(() => _laterality = val);
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Associated Symptoms Section with Quick Chips
                      const Text(
                        'Associated Clinical Symptoms',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          'Right Iliac Fossa Pain',
                          'Chest Pain',
                          'Fever',
                          'Dyspnea',
                          'Nausea/Vomiting',
                          'Anorexia',
                          'Headache',
                          'Flank Pain',
                        ].map((quickSym) {
                          final isAdded = _associatedSymptoms.contains(quickSym);
                          return FilterChip(
                            label: Text(quickSym, style: const TextStyle(fontSize: 11)),
                            selected: isAdded,
                            onSelected: (selected) {
                              if (selected) {
                                _addSymptom(quickSym);
                              } else {
                                _removeSymptom(quickSym);
                              }
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _symptomInputController,
                              decoration: const InputDecoration(
                                hintText: 'Type symptom & press Enter or Add...',
                                isDense: true,
                              ),
                              onSubmitted: _addSymptom,
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton.icon(
                            onPressed: () => _addSymptom(_symptomInputController.text),
                            icon: const Icon(LucideIcons.plus, size: 14),
                            label: const Text('Add'),
                          ),
                        ],
                      ),
                      if (_associatedSymptoms.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: _associatedSymptoms.map((sym) {
                            return Chip(
                              label: Text(sym, style: const TextStyle(fontSize: 11)),
                              deleteIcon: const Icon(LucideIcons.x, size: 14),
                              onDeleted: () => _removeSymptom(sym),
                            );
                          }).toList(),
                        ),
                      ],

                      // Symptom Suggestions Engine Panel
                      if (_symptomSuggestions.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.amber.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.amber.withValues(alpha: 0.4)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(LucideIcons.lightbulb, size: 16, color: Colors.amber),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Suggested Diagnoses based on selected symptoms:',
                                    style: theme.textTheme.labelMedium?.copyWith(
                                      fontWeight: FontWeight.bold,
                                      color: Colors.amber.shade900,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: _symptomSuggestions.map((sugg) {
                                  return ActionChip(
                                    avatar: const Icon(LucideIcons.sparkles, size: 12),
                                    label: Text(sugg.diagnosisName, style: const TextStyle(fontSize: 11)),
                                    onPressed: () => _applyLibraryItem(sugg),
                                  );
                                }).toList(),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),

                      // Suspected Cause & Notes
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _suspectedCauseController,
                              decoration: const InputDecoration(
                                labelText: 'Suspected Cause / Etiology',
                                hintText: 'e.g. Lymphoid hyperplasia, Fecalith',
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _bodySiteController,
                              decoration: const InputDecoration(
                                labelText: 'Body Site / Location',
                                hintText: 'e.g. Right Lower Quadrant',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _notesController,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'Clinical Notes & Reasoning',
                          hintText: 'Enter clinical impressions, risk factors, or follow-up plans...',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Divider(height: 1),
            const SizedBox(height: 16),

            // Action Buttons
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 12),
                ElevatedButton.icon(
                  onPressed: _saveForm,
                  icon: const Icon(LucideIcons.check, size: 16),
                  label: Text(isNew ? 'Save Diagnosis' : 'Update Record'),
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
