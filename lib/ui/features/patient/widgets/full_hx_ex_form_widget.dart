import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/clinical_entry.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/diagnosis_model.dart';
import '../../../../data/models/exam_models.dart';
import '../../../../data/models/hpi_models.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/ros_models.dart';
import '../../../../data/models/user_profile.dart';
import '../../../../data/services/diagnosis_dictionary_service.dart';
import '../../../../data/services/service_provider.dart';
import '../../../widgets/allergy_selector_widget.dart';
import '../../auth/controllers/auth_controller.dart';
import '../controllers/diagnosis_controller.dart';
import '../controllers/patient_controller.dart';
import 'diagnosis_form_dialog.dart';
import 'exam_normal_by_default_widget.dart';
import 'ros_normal_by_default_widget.dart';
import '../../workspace/widgets/patient_scope.dart';

/// 6-step wizard for the Full History & Examination clinical entry.
///
/// Steps:
///   1. Chief Complaint
///   2. History of Present Illness (HPI) — chip-driven
///   3. Past History, Medications, Allergies, Family/Social
///   4. Review of Systems (ROS)
///   5. Physical Examination
///   6. Clinical Impression & Plan
class FullHxExFormWidget extends StatefulWidget {
  final ClinicalService encounter;
  final Patient patient;
  final FullHxExData? initialData;
  final ValueChanged<FullHxExData> onDataChanged;
  final ValueChanged<List<DiagnosisModel>>? onPendingDiagnosesChanged;

  const FullHxExFormWidget({
    super.key,
    required this.encounter,
    required this.patient,
    this.initialData,
    required this.onDataChanged,
    this.onPendingDiagnosesChanged,
  });

  @override
  State<FullHxExFormWidget> createState() => _FullHxExFormWidgetState();
}

class _FullHxExFormWidgetState extends State<FullHxExFormWidget>
    with TickerProviderStateMixin {
  // ── Step Navigation ───────────────────────────────────────────────────────
  int _currentStep = 0;

  static const _stepLabels = [
    'Chief Complaint',
    'HPI',
    'History',
    'ROS',
    'Exam',
    'Impression',
  ];

  static const _stepIcons = [
    LucideIcons.messageSquare,
    LucideIcons.clipboardList,
    LucideIcons.bookOpen,
    LucideIcons.listCheck,
    LucideIcons.stethoscope,
    LucideIcons.brain,
  ];

  // Tracks which steps have been visited (for done badge)
  final Set<int> _visitedSteps = {0};

  // ── Step 1: Chief Complaint ───────────────────────────────────────────────
  final _ccCtrl = TextEditingController();
  ComplaintTemplate _activeTemplate = ComplaintTemplate.all.last;

  // ── Step 2: HPI ──────────────────────────────────────────────────────────
  final HpiData _hpiData = HpiData();
  final _hpiNarrativeCtrl = TextEditingController();
  bool _hpiNarrativeManuallyEdited = false;

  // ── Step 3: History ───────────────────────────────────────────────────────
  final _pastHistoryCtrl = TextEditingController();
  final _allergiesCtrl = TextEditingController();
  final _medicationsCtrl = TextEditingController();
  final _familySocialCtrl = TextEditingController();

  // Quick-select PMH chips
  final Set<String> _selectedPmhChips = {};
  static const _pmhOptions = [
    'Hypertension', 'Diabetes Mellitus', 'Ischaemic Heart Disease',
    'Heart Failure', 'Asthma / COPD', 'CKD / Renal Disease',
    'Epilepsy', 'Stroke / TIA', 'Malignancy', 'Tuberculosis',
    'HIV / AIDS', 'Hepatitis', 'Thyroid Disease', 'No Known PMH',
    'Previous Surgery',
  ];

  // Quick-select Social chips
  final Set<String> _selectedSocialChips = {};
  static const _socialOptions = [
    'Smoker', 'Ex-Smoker', 'Alcohol Use', 'IV Drug Use',
    'Lives Alone', 'Family Support', 'IDP / Displaced', 'Refugee',
    'Occupational Exposure',
  ];

  // ── Step 4: ROS ───────────────────────────────────────────────────────────
  Map<String, RosSystemState> _rosSystemStates = {};
  String _rosNarrative = '';

  // ── Step 5: Exam ─────────────────────────────────────────────────────────
  Map<String, ExamSystemState> _examSystemStates = {};
  String _examNarrative = '';

  // ── Step 6: Impression ────────────────────────────────────────────────────
  final _impressionCtrl = TextEditingController();
  final _differentialCtrl = TextEditingController();
  final _assessmentPlanCtrl = TextEditingController();
  final _vitalsRefCtrl = TextEditingController();

  // ── Step 6: Linked Diagnoses ──────────────────────────────────────────────
  final List<DiagnosisModel> _linkedDiagnoses = [];
  final _diagSearchCtrl = TextEditingController();
  final DiagnosisDictionaryService _diagDictionary = DiagnosisDictionaryService();
  List<DiagnosisLibraryItem> _diagSearchResults = [];
  bool _showDiagSearchResults = false;

  // ── Animation ─────────────────────────────────────────────────────────────
  late final AnimationController _stepAnim;

  @override
  void initState() {
    super.initState();
    _stepAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
    );

    _populateFromInitialData();
  }

  void _populateFromInitialData() {
    final d = widget.initialData;
    if (d == null) {
      // Fresh entry: pre-populate from encounter
      _ccCtrl.text = '';
      _vitalsRefCtrl.text = _formatVitals(widget.encounter);
      _allergiesCtrl.text = widget.patient.allergies?.trim() ?? '';
    } else {
      _ccCtrl.text = d.chiefComplaint;
      _hpiNarrativeCtrl.text = d.hpi;
      _pastHistoryCtrl.text = d.pastMedicalHistory;
      _familySocialCtrl.text = d.familySocialHistory ?? '';
      _allergiesCtrl.text = d.allergies ?? widget.patient.allergies?.trim() ?? '';
      _medicationsCtrl.text = d.currentMedications ?? '';
      _rosNarrative = d.rosNarrative ?? '';
      _impressionCtrl.text = d.clinicalImpression ?? '';
      _differentialCtrl.text = d.differentialDiagnosis ?? '';
      _assessmentPlanCtrl.text = d.assessmentAndPlan ?? '';
      _vitalsRefCtrl.text = d.physicalExam.vitalsReference ?? '';
      _linkedDiagnoses.clear();
      if (d.linkedDiagnosisIds.isNotEmpty) {
        try {
          if (Get.isRegistered<PatientController>()) {
            final patientCtrl = Get.find<PatientController>();
            for (final id in d.linkedDiagnosisIds) {
              final dxEntry = PatientScope.sessionFor(widget.patient.id).selectedEncounterClinicalEntries
                  .firstWhereOrNull((e) => e.id == id);
              if (dxEntry?.diagnosis != null) {
                final old = dxEntry!.diagnosis!;
                _linkedDiagnoses.add(DiagnosisModel(
                  id: id,
                  patientId: widget.patient.id,
                  encounterId: widget.encounter.id,
                  scope: DiagnosisScope.encounter,
                  diagnosisName: old.diagnosisName,
                  icd10Code: old.icd10Code,
                  stage: DiagnosisStage.fromString(old.status.name),
                  status: DiagnosisClinicalStatus.active,
                  priority: old.priority,
                  isPrimary: old.priority == DiagnosisPriority.primary,
                  diagnosedById: 'staff_1',
                  diagnosedByName: 'Clinician',
                  createdAt: DateTime.now(),
                  updatedAt: DateTime.now(),
                ));
              }
            }
          }
          if (Get.isRegistered<DiagnosisController>()) {
            final dxCtrl = Get.find<DiagnosisController>();
            for (final id in d.linkedDiagnosisIds) {
              if (_linkedDiagnoses.any((dx) => dx.id == id)) continue;
              final saved = dxCtrl.encounterDiagnoses.firstWhereOrNull((dx) => dx.id == id) ??
                  dxCtrl.patientChronicProblems.firstWhereOrNull((dx) => dx.id == id);
              if (saved != null) {
                _linkedDiagnoses.add(saved);
              }
            }
          }
        } catch (_) {}
      }

      // Restore HPI structured data
      if (d.hpiStructuredData != null) {
        final hpi = HpiData.fromMap(d.hpiStructuredData!);
        _hpiData.onset = hpi.onset;
        _hpiData.duration = hpi.duration;
        _hpiData.character.addAll(hpi.character);
        _hpiData.severity = hpi.severity;
        _hpiData.course = hpi.course;
        _hpiData.radiation = hpi.radiation;
        _hpiData.associatedSymptomIds.addAll(hpi.associatedSymptomIds);
        _hpiData.symptomDetailIds.addAll(hpi.symptomDetailIds);
        _hpiData.aggravatingFactorIds.addAll(hpi.aggravatingFactorIds);
        _hpiData.relievingFactorIds.addAll(hpi.relievingFactorIds);
        _hpiNarrativeCtrl.text = d.hpi;
      }

      // Restore ROS structured data
      if (d.rosStructuredData != null) {
        _rosSystemStates = d.rosStructuredData!.map((k, v) {
          return MapEntry(
            k,
            RosSystemState.fromMap(Map<String, dynamic>.from(v)),
          );
        });
      }

      // Restore Physical Exam structured data
      if (d.physicalExamStructuredData != null) {
        _examSystemStates = d.physicalExamStructuredData!.map((k, v) {
          return MapEntry(
            k,
            ExamSystemState.fromMap(Map<String, dynamic>.from(v)),
          );
        });
      }
    }

    _activeTemplate = ComplaintTemplate.match(_ccCtrl.text);
    _updateHpiNarrative();
  }

  List<DiagnosisModel> getPendingDiagnoses() => List.from(_linkedDiagnoses);

  String _formatVitals(ClinicalService enc) {
    final patientCtrl = Get.find<PatientController>();
    final vitals = PatientScope.sessionFor(widget.patient.id).selectedEncounterVitals;
    if (vitals.isEmpty) return '';
    final v = vitals.first;
    final parts = <String>[];
    if (v.bloodPressure?.isNotEmpty == true) parts.add('BP: ${v.bloodPressure}');
    if (v.heartRate != null) parts.add('HR: ${v.heartRate} bpm');
    if (v.temperature != null) parts.add('Temp: ${v.temperature}°C');
    if (v.weight != null) parts.add('Wt: ${v.weight} kg');
    return parts.join(', ');
  }

  @override
  void dispose() {
    _stepAnim.dispose();
    _ccCtrl.dispose();
    _hpiNarrativeCtrl.dispose();
    _pastHistoryCtrl.dispose();
    _allergiesCtrl.dispose();
    _medicationsCtrl.dispose();
    _familySocialCtrl.dispose();
    _impressionCtrl.dispose();
    _differentialCtrl.dispose();
    _assessmentPlanCtrl.dispose();
    _vitalsRefCtrl.dispose();
    _diagSearchCtrl.dispose();
    super.dispose();
  }

  // ── Data Assembly ─────────────────────────────────────────────────────────

  void _updateHpiNarrative() {
    if (_hpiNarrativeManuallyEdited) return;
    final generated = HpiNarrativeGenerator.generate(
      chiefComplaint: _ccCtrl.text.trim(),
      data: _hpiData,
      template: _activeTemplate,
    );
    _hpiNarrativeCtrl.text = generated;
    _notifyParent();
  }

  void _notifyParent([List<String>? linkedDiagnosisIds]) {
    final effectiveIds = linkedDiagnosisIds ?? _linkedDiagnoses.map((d) => d.id).toList();

    // Compile PMH chips + free text
    final pmhChipText = _selectedPmhChips.join(', ');
    final pastHistory = [
      if (_pastHistoryCtrl.text.trim().isNotEmpty) _pastHistoryCtrl.text.trim(),
      if (pmhChipText.isNotEmpty) pmhChipText,
    ].join('\n').trim();

    final socialChipText = _selectedSocialChips.join(', ');
    final familySocial = [
      if (_familySocialCtrl.text.trim().isNotEmpty) _familySocialCtrl.text.trim(),
      if (socialChipText.isNotEmpty) socialChipText,
    ].join('\n').trim();

    final examSystemMap = ExamNarrativeGenerator.toSystemExamMap(_examSystemStates);

    widget.onDataChanged(FullHxExData(
      chiefComplaint: _ccCtrl.text.trim(),
      hpi: _hpiNarrativeCtrl.text.trim(),
      pastMedicalHistory: pastHistory,
      familySocialHistory: familySocial.isNotEmpty ? familySocial : null,
      allergies: null, // managed at patient level
      currentMedications: _medicationsCtrl.text.trim().isNotEmpty
          ? _medicationsCtrl.text.trim()
          : null,
      rosNarrative: _rosNarrative.trim().isNotEmpty ? _rosNarrative.trim() : null,
      rosStructuredData: _rosSystemStates.isNotEmpty
          ? _rosSystemStates.map((k, v) => MapEntry(k, v.toMap()))
          : null,
      hpiStructuredData: _hpiData.toMap(),
      physicalExamStructuredData: _examSystemStates.isNotEmpty
          ? _examSystemStates.map((k, v) => MapEntry(k, v.toMap()))
          : null,
      physicalExamNarrative: _examNarrative.trim().isNotEmpty
          ? _examNarrative.trim()
          : null,
      physicalExam: PhysicalExamData(
        generalAppearance: examSystemMap['General Appearance'] ??
            'Alert, awake, and oriented. In no acute distress.',
        vitalsReference: _vitalsRefCtrl.text.trim().isNotEmpty
            ? _vitalsRefCtrl.text.trim()
            : null,
        systemExam: examSystemMap,
      ),
      clinicalImpression: _impressionCtrl.text.trim().isNotEmpty
          ? _impressionCtrl.text.trim()
          : null,
      differentialDiagnosis: _differentialCtrl.text.trim().isNotEmpty
          ? _differentialCtrl.text.trim()
          : null,
      assessmentAndPlan: _assessmentPlanCtrl.text.trim().isNotEmpty
          ? _assessmentPlanCtrl.text.trim()
          : null,
      linkedDiagnosisIds: effectiveIds,
    ));
    widget.onPendingDiagnosesChanged?.call(List.from(_linkedDiagnoses));
  }

  Future<void> _showLinkSavedDiagnosesDialog(BuildContext context) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    List<DiagnosisModel> candidates = [];

    // 1. Check PatientController selectedEncounterClinicalEntries
    if (Get.isRegistered<PatientController>()) {
      final patientCtrl = Get.find<PatientController>();
      for (final entry in PatientScope.sessionFor(widget.patient.id).selectedEncounterClinicalEntries) {
        if (entry.diagnosis != null) {
          final dData = entry.diagnosis!;
          candidates.add(DiagnosisModel(
            id: entry.id,
            patientId: entry.patientId,
            encounterId: entry.encounterId,
            scope: DiagnosisScope.encounter,
            diagnosisName: dData.diagnosisName,
            icd10Code: dData.icd10Code,
            stage: DiagnosisStage.fromString(dData.status.name),
            status: DiagnosisClinicalStatus.active,
            priority: dData.priority,
            isPrimary: dData.priority == DiagnosisPriority.primary,
            diagnosedById: entry.authorId,
            diagnosedByName: entry.authorName,
            diagnosedByRole: entry.authorRole,
            createdAt: entry.createdAt,
            updatedAt: entry.createdAt,
            notes: dData.notes,
          ));
        }
      }
    }

    // 2. Check DiagnosisController
    if (Get.isRegistered<DiagnosisController>()) {
      final dxCtrl = Get.find<DiagnosisController>();
      candidates.addAll(dxCtrl.encounterDiagnoses);
      candidates.addAll(dxCtrl.patientChronicProblems);
      candidates.addAll(dxCtrl.activeDiagnoses);
    }

    // 3. Query DatabaseService if available concurrently
    try {
      if (Get.isRegistered<ServiceProvider>()) {
        final db = Get.find<ServiceProvider>().db;
        final results = await Future.wait([
          db
              .getDiagnosesForEncounterStream(widget.encounter.id)
              .first
              .timeout(const Duration(milliseconds: 100), onTimeout: () => []),
          db
              .getDiagnosesForPatientStream(widget.patient.id)
              .first
              .timeout(const Duration(milliseconds: 100), onTimeout: () => []),
        ]);
        candidates.addAll(results[0]);
        candidates.addAll(results[1]);
      }
    } catch (_) {}

    // Deduplicate candidates
    final Map<String, DiagnosisModel> uniqueCandidatesMap = {};
    for (final dx in candidates) {
      final key = dx.id.isNotEmpty
          ? dx.id
          : '${dx.diagnosisName.toLowerCase()}_${dx.icd10Code ?? ''}';
      if (!uniqueCandidatesMap.containsKey(key)) {
        uniqueCandidatesMap[key] = dx;
      }
    }
    final allCandidates = uniqueCandidatesMap.values.toList();

    if (!mounted) return;

    showDialog(
      context: this.context,
      builder: (ctx) {
        String filterQuery = '';
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            final filtered = allCandidates.where((dx) {
              if (filterQuery.trim().isEmpty) return true;
              final q = filterQuery.toLowerCase();
              final nameMatch = dx.diagnosisName.toLowerCase().contains(q);
              final codeMatch = dx.icd10Code?.toLowerCase().contains(q) ?? false;
              return nameMatch || codeMatch;
            }).toList();

            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              backgroundColor: isDark ? const Color(0xFF0F172A) : Colors.white,
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0284C7).withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(LucideIcons.bookmarkPlus, size: 20, color: Color(0xFF0284C7)),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Link Previously Saved Diagnosis',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                        Text(
                          'Select an existing diagnosis to attach to this assessment',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 550,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      decoration: InputDecoration(
                        hintText: 'Filter saved diagnoses by name or ICD-10...',
                        prefixIcon: const Icon(LucideIcons.search, size: 18),
                        isDense: true,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      onChanged: (val) {
                        setDialogState(() {
                          filterQuery = val;
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 380),
                      child: filtered.isEmpty
                          ? Container(
                              padding: const EdgeInsets.all(24),
                              alignment: Alignment.center,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(LucideIcons.info, size: 32, color: Colors.amber[700]),
                                  const SizedBox(height: 8),
                                  Text(
                                    allCandidates.isEmpty
                                        ? 'No previously saved diagnoses found for this patient or encounter.'
                                        : 'No diagnoses matching "$filterQuery".',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : ListView.separated(
                              shrinkWrap: true,
                              itemCount: filtered.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 8),
                              itemBuilder: (context, idx) {
                                final dx = filtered[idx];
                                final isLinked = _linkedDiagnoses.any((existing) =>
                                    existing.id == dx.id ||
                                    (existing.diagnosisName.toLowerCase() == dx.diagnosisName.toLowerCase() &&
                                        existing.icd10Code == dx.icd10Code));

                                return Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: isLinked
                                          ? const Color(0xFF10B981)
                                          : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Flexible(
                                                  child: Text(
                                                    dx.diagnosisName,
                                                    style: const TextStyle(
                                                      fontWeight: FontWeight.bold,
                                                      fontSize: 13,
                                                    ),
                                                  ),
                                                ),
                                                if (dx.icd10Code != null && dx.icd10Code!.isNotEmpty) ...[
                                                  const SizedBox(width: 6),
                                                  Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                    decoration: BoxDecoration(
                                                      color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                                                      borderRadius: BorderRadius.circular(4),
                                                    ),
                                                    child: Text(
                                                      dx.icd10Code!,
                                                      style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              'Stage: ${dx.stage.displayName} • Status: ${dx.status.displayName} • Priority: ${dx.priority.displayName}',
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      if (isLinked)
                                        OutlinedButton.icon(
                                          onPressed: () {
                                            setState(() {
                                              _linkedDiagnoses.removeWhere((existing) =>
                                                  existing.id == dx.id ||
                                                  (existing.diagnosisName.toLowerCase() == dx.diagnosisName.toLowerCase() &&
                                                      existing.icd10Code == dx.icd10Code));
                                            });
                                            _notifyParent();
                                            setDialogState(() {});
                                          },
                                          icon: const Icon(LucideIcons.check, size: 14, color: Color(0xFF10B981)),
                                          label: const Text('Linked'),
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: const Color(0xFF10B981),
                                            side: const BorderSide(color: Color(0xFF10B981)),
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                            visualDensity: VisualDensity.compact,
                                          ),
                                        )
                                      else
                                        ElevatedButton.icon(
                                          onPressed: () {
                                            setState(() {
                                              _linkedDiagnoses.add(dx);
                                            });
                                            _notifyParent();
                                            setDialogState(() {});
                                          },
                                          icon: const Icon(LucideIcons.plus, size: 14),
                                          label: const Text('Link'),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: const Color(0xFF0284C7),
                                            foregroundColor: Colors.white,
                                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                            visualDensity: VisualDensity.compact,
                                          ),
                                        ),
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Done'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // ── Navigation ────────────────────────────────────────────────────────────

  void _goToStep(int step) {
    if (step < 0 || step >= _stepLabels.length) return;
    setState(() {
      _currentStep = step;
      _visitedSteps.add(step);
    });
    _stepAnim.forward(from: 0);
  }

  // ── BUILD ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── STEP INDICATOR ────────────────────────────────────────────────
        _buildStepIndicator(isDark),
        const SizedBox(height: 20),

        // ── STEP CONTENT (IndexedStack keeps state across steps) ──────────
        IndexedStack(
          index: _currentStep,
          children: [
            _buildStep1ChiefComplaint(isDark),
            _buildStep2Hpi(isDark),
            _buildStep3History(isDark),
            _buildStep4Ros(isDark),
            _buildStep5Exam(isDark),
            _buildStep6Impression(isDark),
          ],
        ),

        const SizedBox(height: 20),

        // ── NAV BUTTONS ───────────────────────────────────────────────────
        _buildNavButtons(isDark),
      ],
    );
  }

  // ── STEP INDICATOR ─────────────────────────────────────────────────────────

  Widget _buildStepIndicator(bool isDark) {
    return SizedBox(
      height: 68,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _stepLabels.length,
        separatorBuilder: (_, __) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Icon(LucideIcons.chevronRight,
              size: 14,
              color: isDark
                  ? const Color(0xFF475569)
                  : const Color(0xFFCBD5E1)),
        ),
        itemBuilder: (context, i) {
          final isActive = i == _currentStep;
          final isDone = _visitedSteps.contains(i) && i < _currentStep;
          Color stepColor;
          if (isActive) {
            stepColor = const Color(0xFF2563EB);
          } else if (isDone) {
            stepColor = const Color(0xFF10B981);
          } else {
            stepColor = isDark
                ? const Color(0xFF475569)
                : const Color(0xFFCBD5E1);
          }

          return GestureDetector(
            onTap: () => _goToStep(i),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: isActive
                    ? const Color(0xFF2563EB).withValues(alpha: isDark ? 0.3 : 0.1)
                    : isDone
                        ? const Color(0xFF10B981).withValues(alpha: isDark ? 0.2 : 0.08)
                        : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isActive
                      ? const Color(0xFF2563EB)
                      : isDone
                          ? const Color(0xFF10B981)
                          : (isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0)),
                  width: isActive ? 2 : 1,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isDone ? LucideIcons.checkCircle : _stepIcons[i],
                    size: 16,
                    color: stepColor,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _stepLabels[i],
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: isActive
                          ? FontWeight.bold
                          : FontWeight.w500,
                      color: isActive
                          ? const Color(0xFF2563EB)
                          : isDone
                              ? const Color(0xFF10B981)
                              : (isDark
                                  ? Colors.grey[400]
                                  : const Color(0xFF64748B)),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // ── NAV BUTTONS ────────────────────────────────────────────────────────────

  Widget _buildNavButtons(bool isDark) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        if (_currentStep > 0)
          OutlinedButton.icon(
            onPressed: () => _goToStep(_currentStep - 1),
            icon: const Icon(LucideIcons.arrowLeft, size: 16),
            label: Text('Back to ${_stepLabels[_currentStep - 1]}'),
            style: OutlinedButton.styleFrom(
              foregroundColor:
                  isDark ? Colors.grey[300] : const Color(0xFF334155),
            ),
          )
        else
          const SizedBox(),
        if (_currentStep < _stepLabels.length - 1)
          ElevatedButton.icon(
            onPressed: () => _goToStep(_currentStep + 1),
            icon: const Icon(LucideIcons.arrowRight, size: 16),
            label: Text('Next: ${_stepLabels[_currentStep + 1]}'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF2563EB),
              foregroundColor: Colors.white,
              padding:
                  const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
          )
        else
          const SizedBox(),
      ],
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // STEP 1 — CHIEF COMPLAINT
  // ─────────────────────────────────────────────────────────────────────────

  Widget _buildStep1ChiefComplaint(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(
          icon: LucideIcons.messageSquare,
          title: 'Chief Complaint',
          subtitle: 'What brings the patient in today?',
          color: const Color(0xFF2563EB),
        ),
        const SizedBox(height: 16),

        // Main input
        TextFormField(
          controller: _ccCtrl,
          autofocus: true,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
          decoration: _inputDecoration(
            'Chief Complaint *',
            'e.g. Abdominal pain, Chest pain, Shortness of breath',
            isDark,
          ).copyWith(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          ),
          onChanged: (val) {
            setState(() {
              _activeTemplate = ComplaintTemplate.match(val);
            });
            _updateHpiNarrative();
          },
          validator: (v) => v == null || v.trim().isEmpty
              ? 'Chief complaint is required'
              : null,
        ),

        const SizedBox(height: 16),

        // Quick select complaint templates
        Text(
          'Quick Select Templates',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color:
                isDark ? Colors.grey[400] : const Color(0xFF64748B),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: ComplaintTemplate.all.map((t) {
            final isActive = _activeTemplate.id == t.id;
            return ChoiceChip(
              label: Text(t.label,
                  style: TextStyle(
                      fontSize: 12,
                      color: isActive ? Colors.white : null,
                      fontWeight: isActive
                          ? FontWeight.bold
                          : FontWeight.w500)),
              selected: isActive,
              selectedColor: const Color(0xFF2563EB),
              side: BorderSide(
                color: isActive
                    ? const Color(0xFF2563EB)
                    : (isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0)),
              ),
              backgroundColor:
                  isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
              onSelected: (_) {
                setState(() {
                  _activeTemplate = t;
                  if (t.id != 'other') {
                    _ccCtrl.text = t.label;
                  }
                });
                _updateHpiNarrative();
              },
            );
          }).toList(),
        ),

        const SizedBox(height: 16),

        // Vitals reference
        TextFormField(
          controller: _vitalsRefCtrl,
          decoration: _inputDecoration(
            'Vital Signs Reference',
            'Auto-populated from encounter vitals',
            isDark,
          ),
          onChanged: (_) => _notifyParent(),
        ),

        const SizedBox(height: 16),

        // Context hint banner
        if (_activeTemplate.id != 'other')
          _InfoBanner(
            icon: LucideIcons.sparkles,
            color: const Color(0xFF2563EB),
            isDark: isDark,
            text:
                'Template: ${_activeTemplate.label} — HPI chips and exam sections will adapt automatically.',
          ),
      ],
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // STEP 2 — HPI
  // ─────────────────────────────────────────────────────────────────────────

  Widget _buildStep2Hpi(bool isDark) {
    final template = _activeTemplate;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(
          icon: LucideIcons.clipboardList,
          title: 'History of Present Illness',
          subtitle: 'Select chips to build the HPI narrative',
          color: const Color(0xFF2563EB),
        ),
        const SizedBox(height: 16),

        // ── ONSET ────────────────────────────────────────────────────────
        _HpiChipRow(
          label: 'Onset',
          options: HpiDefinitions.onsetOptions,
          selectedId: _hpiData.onset,
          multiSelect: false,
          isDark: isDark,
          onSelected: (id) {
            setState(() => _hpiData.onset = _hpiData.onset == id ? null : id);
            _updateHpiNarrative();
          },
        ),

        const SizedBox(height: 16),

        // ── DURATION ──────────────────────────────────────────────────────
        _HpiChipRow(
          label: 'Duration',
          options: HpiDefinitions.durationOptions,
          selectedId: _hpiData.duration,
          multiSelect: false,
          isDark: isDark,
          onSelected: (id) {
            setState(
                () => _hpiData.duration = _hpiData.duration == id ? null : id);
            _updateHpiNarrative();
          },
        ),

        // ── PAIN CHARACTER (only for relevant templates) ──────────────────
        if (template.showPainCharacter) ...[
          const SizedBox(height: 16),
          _HpiMultiChipRow(
            label: 'Pain Character',
            options: HpiDefinitions.painCharacterOptions,
            selectedIds: _hpiData.character.toSet(),
            isDark: isDark,
            onToggle: (id) {
              setState(() {
                if (_hpiData.character.contains(id)) {
                  _hpiData.character.remove(id);
                } else {
                  _hpiData.character.add(id);
                }
              });
              _updateHpiNarrative();
            },
          ),
        ],

        // ── SEVERITY SLIDER ───────────────────────────────────────────────
        if (template.showSeveritySlider) ...[
          const SizedBox(height: 16),
          _SeveritySlider(
            value: _hpiData.severity.toDouble(),
            isDark: isDark,
            onChanged: (val) {
              setState(() => _hpiData.severity = val.round());
              _updateHpiNarrative();
            },
          ),
        ],

        // ── COURSE ───────────────────────────────────────────────────────
        const SizedBox(height: 16),
        _HpiChipRow(
          label: 'Course',
          options: HpiDefinitions.courseOptions,
          selectedId: _hpiData.course,
          multiSelect: false,
          isDark: isDark,
          onSelected: (id) {
            setState(
                () => _hpiData.course = _hpiData.course == id ? null : id);
            _updateHpiNarrative();
          },
        ),

        // ── RADIATION ─────────────────────────────────────────────────────
        if (template.radiationOptions.isNotEmpty) ...[
          const SizedBox(height: 16),
          _HpiChipRowDynamic(
            label: 'Radiation',
            options: template.radiationOptions,
            selectedLabel: _hpiData.radiation,
            isDark: isDark,
            onSelected: (label) {
              setState(() => _hpiData.radiation =
                  _hpiData.radiation == label ? null : label);
              _updateHpiNarrative();
            },
          ),
        ],

        // ── ASSOCIATED SYMPTOMS ───────────────────────────────────────────
        const SizedBox(height: 16),
        Text(
          'Associated Symptoms',
          style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color:
                  isDark ? Colors.grey[200] : const Color(0xFF1E293B)),
        ),
        const SizedBox(height: 4),
        Text(
          'Tap a symptom to add it. Tap again to expand details.',
          style: TextStyle(
              fontSize: 11,
              color:
                  isDark ? Colors.grey[400] : const Color(0xFF64748B)),
        ),
        const SizedBox(height: 8),

        // Show suggested symptoms first
        _buildAssociatedSymptomChips(
          template: template,
          isDark: isDark,
        ),

        // ── AGGRAVATING FACTORS ───────────────────────────────────────────
        const SizedBox(height: 16),
        _HpiMultiChipRow(
          label: 'Aggravating Factors',
          options: HpiDefinitions.aggravatingOptions,
          selectedIds: _hpiData.aggravatingFactorIds.toSet(),
          isDark: isDark,
          onToggle: (id) {
            setState(() {
              if (_hpiData.aggravatingFactorIds.contains(id)) {
                _hpiData.aggravatingFactorIds.remove(id);
              } else {
                _hpiData.aggravatingFactorIds.add(id);
              }
            });
            _updateHpiNarrative();
          },
        ),

        // ── RELIEVING FACTORS ─────────────────────────────────────────────
        const SizedBox(height: 16),
        _HpiMultiChipRow(
          label: 'Relieving Factors',
          options: HpiDefinitions.relievingOptions,
          selectedIds: _hpiData.relievingFactorIds.toSet(),
          isDark: isDark,
          onToggle: (id) {
            setState(() {
              if (_hpiData.relievingFactorIds.contains(id)) {
                _hpiData.relievingFactorIds.remove(id);
              } else {
                _hpiData.relievingFactorIds.add(id);
              }
            });
            _updateHpiNarrative();
          },
        ),

        const SizedBox(height: 20),

        // ── LIVE NARRATIVE ────────────────────────────────────────────────
        _NarrativePreviewCard(
          title: 'Auto-Generated HPI Narrative',
          color: const Color(0xFF2563EB),
          isDark: isDark,
          child: Column(
            children: [
              TextFormField(
                controller: _hpiNarrativeCtrl,
                maxLines: 4,
                style: const TextStyle(fontSize: 12, height: 1.5),
                decoration: InputDecoration(
                  hintText:
                      'HPI narrative (auto-generated from chips above, or type manually)...',
                  hintStyle: TextStyle(
                      fontSize: 11,
                      color: isDark
                          ? Colors.grey[600]
                          : const Color(0xFF94A3B8)),
                  isDense: true,
                  contentPadding: const EdgeInsets.all(10),
                  filled: true,
                  fillColor: isDark
                      ? const Color(0xFF0F172A)
                      : const Color(0xFFF1F5F9),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onChanged: (val) {
                  _hpiNarrativeManuallyEdited = val.isNotEmpty;
                  _notifyParent();
                },
              ),
              if (_hpiNarrativeManuallyEdited)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () {
                      setState(() {
                        _hpiNarrativeManuallyEdited = false;
                      });
                      _updateHpiNarrative();
                    },
                    icon: const Icon(LucideIcons.rotateCcw, size: 14),
                    label: const Text('Regenerate from chips',
                        style: TextStyle(fontSize: 11)),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAssociatedSymptomChips({
    required ComplaintTemplate template,
    required bool isDark,
  }) {
    // Build sorted list: suggested first, then rest
    final suggested = template.suggestedAssociatedSymptomIds.toSet();
    final allSymptoms = HpiDefinitions.generalAssociatedSymptoms;
    final sorted = [
      ...allSymptoms.where((s) => suggested.contains(s.id)),
      ...allSymptoms.where((s) => !suggested.contains(s.id)),
    ];

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: sorted.map((sym) {
        final isSelected = _hpiData.associatedSymptomIds.contains(sym.id);
        final isSuggested = suggested.contains(sym.id);
        final hasDetails = sym.details.isNotEmpty;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            FilterChip(
              label: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isSuggested)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Icon(
                        LucideIcons.star,
                        size: 10,
                        color: isSelected
                            ? Colors.white70
                            : const Color(0xFF2563EB),
                      ),
                    ),
                  Text(
                    sym.label,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight:
                          isSelected ? FontWeight.bold : FontWeight.w500,
                      color: isSelected
                          ? Colors.white
                          : (isDark
                              ? Colors.grey[300]
                              : const Color(0xFF334155)),
                    ),
                  ),
                  if (hasDetails && isSelected) ...[
                    const SizedBox(width: 4),
                    Icon(
                      LucideIcons.chevronDown,
                      size: 11,
                      color: Colors.white70,
                    ),
                  ],
                ],
              ),
              selected: isSelected,
              selectedColor: const Color(0xFF2563EB),
              backgroundColor:
                  isDark ? const Color(0xFF1E293B) : Colors.white,
              side: BorderSide(
                color: isSelected
                    ? const Color(0xFF2563EB)
                    : isSuggested
                        ? const Color(0xFF2563EB).withValues(alpha: 0.4)
                        : (isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFCBD5E1)),
              ),
              visualDensity: VisualDensity.compact,
              onSelected: (_) {
                setState(() {
                  if (isSelected) {
                    _hpiData.associatedSymptomIds.remove(sym.id);
                    _hpiData.symptomDetailIds.remove(sym.id);
                  } else {
                    _hpiData.associatedSymptomIds.add(sym.id);
                  }
                });
                _updateHpiNarrative();
              },
            ),
            // Sub-details if selected + has details
            if (isSelected && hasDetails)
              Padding(
                padding:
                    const EdgeInsets.only(left: 8, top: 4, bottom: 4),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: sym.details.map((d) {
                    final detSelected = _hpiData.symptomDetailIds[sym.id]
                            ?.contains(d.id) ??
                        false;
                    return FilterChip(
                      label: Text(d.label,
                          style: TextStyle(
                              fontSize: 10,
                              color: detSelected
                                  ? Colors.white
                                  : null,
                              fontWeight: detSelected
                                  ? FontWeight.bold
                                  : FontWeight.w400)),
                      selected: detSelected,
                      selectedColor: const Color(0xFF1D4ED8),
                      backgroundColor:
                          isDark ? const Color(0xFF0F172A) : const Color(0xFFEFF6FF),
                      side: BorderSide(
                        color: detSelected
                            ? const Color(0xFF1D4ED8)
                            : const Color(0xFF93C5FD),
                      ),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize:
                          MaterialTapTargetSize.shrinkWrap,
                      onSelected: (_) {
                        setState(() {
                          final set = _hpiData.symptomDetailIds
                              .putIfAbsent(sym.id, () => {});
                          if (detSelected) {
                            set.remove(d.id);
                          } else {
                            set.add(d.id);
                          }
                        });
                        _updateHpiNarrative();
                      },
                    );
                  }).toList(),
                ),
              ),
          ],
        );
      }).toList(),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // STEP 3 — HISTORY
  // ─────────────────────────────────────────────────────────────────────────

  Widget _buildStep3History(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(
          icon: LucideIcons.bookOpen,
          title: 'Medical & Social History',
          subtitle: 'Past history, medications, allergies, and social background',
          color: const Color(0xFF2563EB),
        ),
        const SizedBox(height: 16),

        // ── PMH Quick Chips ───────────────────────────────────────────────
        Text('Past Medical & Surgical History',
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: isDark
                    ? Colors.grey[200]
                    : const Color(0xFF1E293B))),
        const SizedBox(height: 6),
        Text('Select conditions, then add details below',
            style: TextStyle(
                fontSize: 11,
                color: isDark
                    ? Colors.grey[400]
                    : const Color(0xFF64748B))),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: _pmhOptions.map((label) {
            final isSelected = _selectedPmhChips.contains(label);
            return FilterChip(
              label: Text(label,
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.w500,
                      color: isSelected ? Colors.white : null)),
              selected: isSelected,
              selectedColor: const Color(0xFF7C3AED),
              side: BorderSide(
                color: isSelected
                    ? const Color(0xFF7C3AED)
                    : (isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0)),
              ),
              backgroundColor:
                  isDark ? const Color(0xFF1E293B) : Colors.white,
              visualDensity: VisualDensity.compact,
              onSelected: (_) {
                setState(() {
                  if (isSelected) {
                    _selectedPmhChips.remove(label);
                  } else {
                    _selectedPmhChips.add(label);
                    if (label == 'No Known PMH') {
                      _selectedPmhChips.removeWhere((c) => c != 'No Known PMH');
                    } else {
                      _selectedPmhChips.remove('No Known PMH');
                    }
                  }
                });
                _notifyParent();
              },
            );
          }).toList(),
        ),
        const SizedBox(height: 10),
        TextFormField(
          controller: _pastHistoryCtrl,
          maxLines: 2,
          decoration: _inputDecoration(
            'Additional PMH Details',
            'Hospitalisations, surgical procedures, chronic conditions...',
            isDark,
          ),
          onChanged: (_) => _notifyParent(),
        ),

        const SizedBox(height: 20),

        // ── Allergies ─────────────────────────────────────────────────────
        AllergySelectorWidget(
            controller: _allergiesCtrl, isDark: isDark),

        const SizedBox(height: 16),

        // ── Current Medications ───────────────────────────────────────────
        TextFormField(
          controller: _medicationsCtrl,
          decoration: _inputDecoration(
            'Current Home Medications',
            'e.g. Metformin 500mg BD, Lisinopril 10mg OD',
            isDark,
          ),
          onChanged: (_) => _notifyParent(),
        ),

        const SizedBox(height: 20),

        // ── Family & Social History ───────────────────────────────────────
        Text('Family & Social History',
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: isDark
                    ? Colors.grey[200]
                    : const Color(0xFF1E293B))),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: _socialOptions.map((label) {
            final isSelected = _selectedSocialChips.contains(label);
            return FilterChip(
              label: Text(label,
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.w500,
                      color: isSelected ? Colors.white : null)),
              selected: isSelected,
              selectedColor: const Color(0xFF0D9488),
              side: BorderSide(
                color: isSelected
                    ? const Color(0xFF0D9488)
                    : (isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0)),
              ),
              backgroundColor:
                  isDark ? const Color(0xFF1E293B) : Colors.white,
              visualDensity: VisualDensity.compact,
              onSelected: (_) {
                setState(() {
                  if (isSelected) {
                    _selectedSocialChips.remove(label);
                  } else {
                    _selectedSocialChips.add(label);
                  }
                });
                _notifyParent();
              },
            );
          }).toList(),
        ),
        const SizedBox(height: 10),
        TextFormField(
          controller: _familySocialCtrl,
          maxLines: 2,
          decoration: _inputDecoration(
            'Additional Social / Family History',
            'Hereditary conditions, occupation, living situation...',
            isDark,
          ),
          onChanged: (_) => _notifyParent(),
        ),
      ],
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // STEP 4 — ROS
  // ─────────────────────────────────────────────────────────────────────────

  Widget _buildStep4Ros(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(
          icon: LucideIcons.listCheck,
          title: 'Review of Systems',
          subtitle: 'Tap Negative for normal — Tap Positive to expand symptoms',
          color: const Color(0xFF6366F1),
        ),
        const SizedBox(height: 16),
        RosNormalByDefaultWidget(
          chiefComplaint: _ccCtrl.text,
          departmentSpecialty: widget.encounter.type.displayName,
          initialStructuredData: widget.initialData?.rosStructuredData,
          initialNarrative: widget.initialData?.rosNarrative,
          onChanged: (states) {
            _rosSystemStates = states;
            _notifyParent();
          },
          onNarrativeGenerated: (narrative) {
            _rosNarrative = narrative;
            _notifyParent();
          },
        ),
      ],
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // STEP 5 — PHYSICAL EXAMINATION
  // ─────────────────────────────────────────────────────────────────────────

  Widget _buildStep5Exam(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(
          icon: LucideIcons.stethoscope,
          title: 'Physical Examination',
          subtitle: 'One tap = Normal — Abnormal reveals structured findings',
          color: const Color(0xFF2563EB),
        ),
        const SizedBox(height: 16),

        // ── Exam System Cards ─────────────────────────────────────────────
        ExamNormalByDefaultWidget(
          chiefComplaint: _ccCtrl.text,
          departmentSpecialty: widget.encounter.type.displayName,
          initialStructuredData: widget.initialData?.physicalExamStructuredData,
          onChanged: (states) {
            _examSystemStates = states;
            _notifyParent();
          },
          onNarrativeGenerated: (narrative) {
            _examNarrative = narrative;
            _notifyParent();
          },
        ),
      ],
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // STEP 6 — CLINICAL IMPRESSION
  // ─────────────────────────────────────────────────────────────────────────

  Widget _buildStep6Impression(bool isDark) {
    final fullNarrative = _buildFullNarrative();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(
          icon: LucideIcons.brain,
          title: 'Clinical Impression & Plan',
          subtitle: 'Assessment, differential diagnosis, and management plan',
          color: const Color(0xFF8B5CF6),
        ),
        const SizedBox(height: 16),

        // ── Clinical Impression ───────────────────────────────────────────
        TextFormField(
          controller: _impressionCtrl,
          maxLines: 2,
          decoration: _inputDecoration(
            'Clinical Impression / Working Diagnosis',
            'e.g. Acute Appendicitis, query Mesenteric Lymphadenitis',
            isDark,
          ),
          onChanged: (_) => _notifyParent(),
        ),

        const SizedBox(height: 14),

        // ── Differential Diagnosis ────────────────────────────────────────
        TextFormField(
          controller: _differentialCtrl,
          maxLines: 2,
          decoration: _inputDecoration(
            'Differential Diagnosis',
            'List alternative diagnoses under consideration',
            isDark,
          ),
          onChanged: (_) => _notifyParent(),
        ),

        const SizedBox(height: 14),

        // ── Assessment & Plan ─────────────────────────────────────────────
        TextFormField(
          controller: _assessmentPlanCtrl,
          maxLines: 3,
          decoration: _inputDecoration(
            'Assessment & Management Plan',
            'Problem list, investigations, treatments, disposition...',
            isDark,
          ),
          onChanged: (_) => _notifyParent(),
        ),

        const SizedBox(height: 24),

        // ── Diagnoses (Modern Module) ──────────────────────────────────────
        _SectionHeader(
          icon: LucideIcons.tag,
          title: 'Diagnoses from this Encounter',
          subtitle: 'Add working, differential, or confirmed diagnoses using ICD-10 search or launch the full Diagnosis Builder',
          color: const Color(0xFF8B5CF6),
        ),
        const SizedBox(height: 12),

        if (_linkedDiagnoses.isEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0)),
            ),
            child: Row(
              children: [
                Icon(LucideIcons.info, size: 20, color: Colors.amber[700]),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'No diagnoses attached to this assessment yet. Link a previously saved diagnosis below, search ICD-10, or launch the Diagnosis Builder.',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          ...List.generate(_linkedDiagnoses.length, (i) {
            final dx = _linkedDiagnoses[i];
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0F172A) : Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: dx.stage.color.withValues(alpha: 0.5)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.03),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: dx.stage.color.withValues(alpha: 0.15),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(LucideIcons.activity, size: 14, color: dx.stage.color),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    dx.diagnosisName,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                                if (dx.icd10Code != null && dx.icd10Code!.isNotEmpty) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      dx.icd10Code!,
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        color: isDark ? Colors.grey[300] : const Color(0xFF475569),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: dx.stage.color.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    dx.stage.displayName,
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: dx.stage.color,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: dx.status.color.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    dx.status.displayName,
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: dx.status.color,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '${dx.priority.displayName} • ${dx.certainty.displayName}',
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: isDark ? Colors.grey[400] : Colors.grey[600],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(LucideIcons.edit2, size: 15, color: Color(0xFF0284C7)),
                        tooltip: 'Edit Diagnosis Details',
                        visualDensity: VisualDensity.compact,
                        onPressed: () async {
                          final updated = await DiagnosisFormDialog.show(
                            context,
                            patientId: widget.patient.id,
                            encounterId: widget.encounter.id,
                            existingDiagnosis: dx,
                          );
                          if (updated != null) {
                            setState(() {
                              _linkedDiagnoses[i] = updated;
                            });
                            _notifyParent();
                          }
                        },
                      ),
                      IconButton(
                        icon: const Icon(LucideIcons.trash2, size: 15, color: Colors.redAccent),
                        tooltip: 'Remove diagnosis',
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          setState(() => _linkedDiagnoses.removeAt(i));
                          _notifyParent();
                        },
                      ),
                    ],
                  ),
                  if (dx.associatedSymptoms.isNotEmpty || (dx.notes != null && dx.notes!.isNotEmpty)) ...[
                    const SizedBox(height: 8),
                    const Divider(height: 1),
                    const SizedBox(height: 6),
                    if (dx.associatedSymptoms.isNotEmpty)
                      Wrap(
                        spacing: 4,
                        children: dx.associatedSymptoms.map((s) => Chip(
                          label: Text(s, style: const TextStyle(fontSize: 10)),
                          padding: EdgeInsets.zero,
                          visualDensity: VisualDensity.compact,
                        )).toList(),
                      ),
                    if (dx.notes != null && dx.notes!.isNotEmpty)
                      Text(
                        'Note: ${dx.notes}',
                        style: TextStyle(
                          fontSize: 11,
                          fontStyle: FontStyle.italic,
                          color: isDark ? Colors.grey[400] : Colors.grey[700],
                        ),
                      ),
                  ],
                ],
              ),
            );
          }),

        const SizedBox(height: 14),

        // ── Controls: Quick Search Autocomplete + Comprehensive Dialog Launch ──────
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  Text(
                    'Add / Link Diagnosis',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.grey[200] : const Color(0xFF334155),
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => _showLinkSavedDiagnosesDialog(context),
                        icon: const Icon(LucideIcons.bookmarkPlus, size: 15, color: Color(0xFF0284C7)),
                        label: const Text('Link Previously Saved Diagnosis'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF0284C7),
                          side: const BorderSide(color: Color(0xFF0284C7)),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                      ElevatedButton.icon(
                        onPressed: () async {
                          final dx = await DiagnosisFormDialog.show(
                            context,
                            patientId: widget.patient.id,
                            encounterId: widget.encounter.id,
                          );
                          if (dx != null) {
                            setState(() {
                              _linkedDiagnoses.add(dx);
                            });
                            _notifyParent();
                          }
                        },
                        icon: const Icon(LucideIcons.plus, size: 15),
                        label: const Text('Detailed Diagnosis Builder'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF8B5CF6),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              // Search Autocomplete field
              TextFormField(
                controller: _diagSearchCtrl,
                decoration: InputDecoration(
                  labelText: 'Quick Search ICD-10 / Diagnosis Dictionary',
                  hintText: 'Type e.g. Appendicitis, Hypertension, K35...',
                  prefixIcon: const Icon(LucideIcons.search, size: 18),
                  suffixIcon: _diagSearchCtrl.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(LucideIcons.x, size: 16),
                          onPressed: () {
                            setState(() {
                              _diagSearchCtrl.clear();
                              _diagSearchResults = [];
                              _showDiagSearchResults = false;
                            });
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: isDark ? const Color(0xFF0F172A) : Colors.white,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                ),
                onChanged: (val) {
                  final q = val.trim();
                  if (q.length >= 2) {
                    setState(() {
                      _diagSearchResults = _diagDictionary.search(q);
                      _showDiagSearchResults = true;
                    });
                  } else {
                    setState(() {
                      _diagSearchResults = [];
                      _showDiagSearchResults = false;
                    });
                  }
                },
              ),
              if (_showDiagSearchResults && _diagSearchResults.isNotEmpty) ...[
                const SizedBox(height: 8),
                Material(
                  color: isDark ? const Color(0xFF0F172A) : Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  clipBehavior: Clip.antiAlias,
                  child: Container(
                    constraints: const BoxConstraints(maxHeight: 200),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFCBD5E1),
                      ),
                    ),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: _diagSearchResults.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (context, idx) {
                        final item = _diagSearchResults[idx];
                        return ListTile(
                        dense: true,
                        title: Text(
                          item.diagnosisName,
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                        ),
                        subtitle: Text(
                          '${item.icd10Code} • ${item.bodySystem}',
                          style: TextStyle(fontSize: 11, color: isDark ? Colors.grey[400] : Colors.grey[600]),
                        ),
                        trailing: const Icon(LucideIcons.plusCircle, size: 16, color: Color(0xFF8B5CF6)),
                        onTap: () {
                          final authController = Get.isRegistered<AuthController>()
                              ? Get.find<AuthController>()
                              : null;
                          final currentUser = authController?.user.value;
                          final now = DateTime.now();

                          final dx = DiagnosisModel(
                            id: 'dx_temp_${now.millisecondsSinceEpoch}',
                            patientId: widget.patient.id,
                            encounterId: widget.encounter.id,
                            scope: DiagnosisScope.encounter,
                            diagnosisName: item.diagnosisName,
                            icd10Code: item.icd10Code,
                            icd10Title: item.diagnosisName,
                            snomedCode: item.snomedCode,
                            bodySystem: item.bodySystem,
                            severity: DiagnosisSeverity.moderate,
                            certainty: DiagnosisCertainty.confirmed,
                            stage: DiagnosisStage.working,
                            status: DiagnosisClinicalStatus.active,
                            priority: _linkedDiagnoses.isEmpty ? DiagnosisPriority.primary : DiagnosisPriority.secondary,
                            isPrimary: _linkedDiagnoses.isEmpty,
                            associatedSymptoms: List.from(item.commonSymptoms),
                            differentialDiagnoses: List.from(item.commonDifferentials),
                            diagnosedById: currentUser?.uid ?? 'staff_1',
                            diagnosedByName: currentUser?.name ?? 'Clinician',
                            diagnosedByRole: currentUser?.role.displayName,
                            createdAt: now,
                            updatedAt: now,
                          );

                          setState(() {
                            _linkedDiagnoses.add(dx);
                            _diagSearchCtrl.clear();
                            _diagSearchResults = [];
                            _showDiagSearchResults = false;
                          });
                          _notifyParent();
                        },
                      );
                    },
                  ),
                ),
              ),
            ],
          ],
        ),
      ),

        const SizedBox(height: 24),

        // ── Complete Note Preview ─────────────────────────────────────────
        _NarrativePreviewCard(
          title: 'Complete Clinical Note Preview',
          color: const Color(0xFF8B5CF6),
          isDark: isDark,
          child: SelectableText(
            fullNarrative,
            style: TextStyle(
              fontSize: 12,
              fontFamily: 'monospace',
              height: 1.5,
              color: isDark
                  ? const Color(0xFFE2E8F0)
                  : const Color(0xFF334155),
            ),
          ),
        ),
      ],
    );
  }

  String _buildFullNarrative() {
    final parts = <String>[];

    if (_ccCtrl.text.trim().isNotEmpty) {
      parts.add('CHIEF COMPLAINT:\n${_ccCtrl.text.trim()}');
    }

    if (_hpiNarrativeCtrl.text.trim().isNotEmpty) {
      parts.add('HISTORY OF PRESENT ILLNESS:\n${_hpiNarrativeCtrl.text.trim()}');
    }

    final pmh = [
      ..._selectedPmhChips,
      if (_pastHistoryCtrl.text.trim().isNotEmpty) _pastHistoryCtrl.text.trim(),
    ].join(', ');
    if (pmh.isNotEmpty) {
      parts.add('PAST MEDICAL HISTORY:\n$pmh');
    }

    if (_allergiesCtrl.text.trim().isNotEmpty) {
      parts.add('ALLERGIES:\n${_allergiesCtrl.text.trim()}');
    }

    if (_medicationsCtrl.text.trim().isNotEmpty) {
      parts.add('CURRENT MEDICATIONS:\n${_medicationsCtrl.text.trim()}');
    }

    if (_rosNarrative.trim().isNotEmpty) {
      parts.add(_rosNarrative.trim());
    }

    if (_examNarrative.trim().isNotEmpty) {
      parts.add(_examNarrative.trim());
    }

    if (_impressionCtrl.text.trim().isNotEmpty) {
      parts.add('CLINICAL IMPRESSION:\n${_impressionCtrl.text.trim()}');
    }

    if (_differentialCtrl.text.trim().isNotEmpty) {
      parts.add('DIFFERENTIAL DIAGNOSIS:\n${_differentialCtrl.text.trim()}');
    }

    if (_assessmentPlanCtrl.text.trim().isNotEmpty) {
      parts.add('ASSESSMENT & PLAN:\n${_assessmentPlanCtrl.text.trim()}');
    }

    if (parts.isEmpty) return 'Complete the form steps above to preview the clinical note.';

    return parts.join('\n\n───────────────────────────────\n\n');
  }

  // ── INPUT DECORATION ──────────────────────────────────────────────────────

  InputDecoration _inputDecoration(
      String label, String hint, bool isDark) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      filled: true,
      fillColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// SHARED SUB-WIDGETS
// ─────────────────────────────────────────────────────────────────────────────

class _SectionHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;

  const _SectionHeader({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: color.withValues(alpha: isDark ? 0.25 : 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: color, size: 22),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : const Color(0xFF0F172A))),
              Text(subtitle,
                  style: TextStyle(
                      fontSize: 12,
                      color: isDark
                          ? Colors.grey[400]
                          : const Color(0xFF64748B))),
            ],
          ),
        ),
      ],
    );
  }
}

class _HpiChipRow extends StatelessWidget {
  final String label;
  final List<HpiChipOption> options;
  final String? selectedId;
  final bool multiSelect;
  final bool isDark;
  final ValueChanged<String> onSelected;

  const _HpiChipRow({
    required this.label,
    required this.options,
    required this.selectedId,
    required this.multiSelect,
    required this.isDark,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: isDark ? Colors.grey[200] : const Color(0xFF1E293B))),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: options.map((opt) {
            final isSelected = selectedId == opt.id;
            return ChoiceChip(
              label: Text(opt.label,
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                      color: isSelected ? Colors.white : null)),
              selected: isSelected,
              selectedColor: const Color(0xFF2563EB),
              backgroundColor:
                  isDark ? const Color(0xFF1E293B) : Colors.white,
              side: BorderSide(
                color: isSelected
                    ? const Color(0xFF2563EB)
                    : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
              ),
              visualDensity: VisualDensity.compact,
              onSelected: (_) => onSelected(opt.id),
            );
          }).toList(),
        ),
      ],
    );
  }
}

class _HpiMultiChipRow extends StatelessWidget {
  final String label;
  final List<HpiChipOption> options;
  final Set<String> selectedIds;
  final bool isDark;
  final ValueChanged<String> onToggle;

  const _HpiMultiChipRow({
    required this.label,
    required this.options,
    required this.selectedIds,
    required this.isDark,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: isDark ? Colors.grey[200] : const Color(0xFF1E293B))),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: options.map((opt) {
            final isSelected = selectedIds.contains(opt.id);
            return FilterChip(
              label: Text(opt.label,
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                      color: isSelected ? Colors.white : null)),
              selected: isSelected,
              selectedColor: const Color(0xFF2563EB),
              backgroundColor:
                  isDark ? const Color(0xFF1E293B) : Colors.white,
              side: BorderSide(
                color: isSelected
                    ? const Color(0xFF2563EB)
                    : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
              ),
              visualDensity: VisualDensity.compact,
              onSelected: (_) => onToggle(opt.id),
            );
          }).toList(),
        ),
      ],
    );
  }
}

class _HpiChipRowDynamic extends StatelessWidget {
  final String label;
  final List<String> options;
  final String? selectedLabel;
  final bool isDark;
  final ValueChanged<String> onSelected;

  const _HpiChipRowDynamic({
    required this.label,
    required this.options,
    required this.selectedLabel,
    required this.isDark,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: isDark ? Colors.grey[200] : const Color(0xFF1E293B))),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: options.map((opt) {
            final isSelected = selectedLabel == opt;
            return ChoiceChip(
              label: Text(opt,
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                      color: isSelected ? Colors.white : null)),
              selected: isSelected,
              selectedColor: const Color(0xFF2563EB),
              backgroundColor:
                  isDark ? const Color(0xFF1E293B) : Colors.white,
              side: BorderSide(
                color: isSelected
                    ? const Color(0xFF2563EB)
                    : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
              ),
              visualDensity: VisualDensity.compact,
              onSelected: (_) => onSelected(opt),
            );
          }).toList(),
        ),
      ],
    );
  }
}

class _SeveritySlider extends StatelessWidget {
  final double value;
  final bool isDark;
  final ValueChanged<double> onChanged;

  const _SeveritySlider({
    required this.value,
    required this.isDark,
    required this.onChanged,
  });

  String get _emoji {
    if (value == 0) return '😐';
    if (value <= 3) return '🙁';
    if (value <= 6) return '😣';
    if (value <= 8) return '😰';
    return '😭';
  }

  Color get _sliderColor {
    if (value <= 3) return const Color(0xFF10B981);
    if (value <= 6) return const Color(0xFFF59E0B);
    return const Color(0xFFEF4444);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('Pain Severity',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: isDark
                        ? Colors.grey[200]
                        : const Color(0xFF1E293B))),
            const Spacer(),
            Text(_emoji, style: const TextStyle(fontSize: 22)),
            const SizedBox(width: 8),
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: _sliderColor.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                    color: _sliderColor.withValues(alpha: 0.5)),
              ),
              child: Text(
                '${value.round()}/10',
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: _sliderColor),
              ),
            ),
          ],
        ),
        Slider(
          value: value,
          min: 0,
          max: 10,
          divisions: 10,
          activeColor: _sliderColor,
          onChanged: onChanged,
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('0 — No Pain',
                style: TextStyle(
                    fontSize: 10,
                    color: isDark
                        ? Colors.grey[400]
                        : const Color(0xFF94A3B8))),
            Text('10 — Worst Pain',
                style: TextStyle(
                    fontSize: 10,
                    color: isDark
                        ? Colors.grey[400]
                        : const Color(0xFF94A3B8))),
          ],
        ),
      ],
    );
  }
}

class _NarrativePreviewCard extends StatefulWidget {
  final String title;
  final Color color;
  final bool isDark;
  final Widget child;

  const _NarrativePreviewCard({
    required this.title,
    required this.color,
    required this.isDark,
    required this.child,
  });

  @override
  State<_NarrativePreviewCard> createState() =>
      _NarrativePreviewCardState();
}

class _NarrativePreviewCardState extends State<_NarrativePreviewCard> {
  bool _expanded = true;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: widget.isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: widget.color.withValues(alpha: 0.3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Row(
              children: [
                Icon(LucideIcons.fileText, color: widget.color, size: 16),
                const SizedBox(width: 8),
                Text(widget.title,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: widget.color)),
                const Spacer(),
                Icon(
                  _expanded
                      ? LucideIcons.chevronUp
                      : LucideIcons.chevronDown,
                  size: 16,
                  color: widget.color,
                ),
              ],
            ),
          ),
          if (_expanded) ...[
            const Divider(height: 16),
            widget.child,
          ],
        ],
      ),
    );
  }
}

class _InfoBanner extends StatelessWidget {
  final IconData icon;
  final Color color;
  final bool isDark;
  final String text;

  const _InfoBanner({
    required this.icon,
    required this.color,
    required this.isDark,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.15 : 0.06),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 15),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text,
                style: TextStyle(
                    fontSize: 12,
                    color: isDark ? color.withValues(alpha: 0.9) : color,
                    fontWeight: FontWeight.w500)),
          ),
        ],
      ),
    );
  }
}
