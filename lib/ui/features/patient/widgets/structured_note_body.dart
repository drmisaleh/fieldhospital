import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_entry.dart';
import '../../../../data/models/diagnosis_model.dart';
import '../../../../data/models/exam_models.dart';
import '../../../../data/models/hpi_models.dart';
import '../../../../data/models/ros_models.dart';
import '../../../../data/services/diagnosis_dictionary_service.dart';
import '../../../../data/services/service_provider.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../workspace/widgets/patient_scope.dart';
import '../controllers/clinical_note_composer_controller.dart';
import '../controllers/diagnosis_controller.dart';
import '../controllers/patient_controller.dart';
import 'diagnosis_form_dialog.dart';
import 'exam_normal_by_default_widget.dart';
import 'ros_normal_by_default_widget.dart';
import 'trauma/trauma_assessment_body.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

/// The structured editor for the note [controller] holds, or null when its
/// type is narrative only.
///
/// The composer's sections cover every string field of a payload. Two note
/// types also carry findings that are not prose — an examination, chip-driven
/// HPI details, the diagnoses this assessment reached — and those need their
/// own editors. Each writes back through the controller: the findings by
/// [ClinicalNoteComposerController.setStructured], and the sentence they
/// generate by [ClinicalNoteComposerController.applyStructuredChange], so a
/// clinician's own wording is offered the new text rather than overwritten.
///
/// Where the sentence lands on the page: under the heading that carries its
/// template title — "Review of Systems", "Physical Examination", "History
/// of Present Illness". The headings are the clinician's, so if they have
/// renamed or removed that heading the sentence is not guessed into another
/// section; the composer appends the template heading with the sentence
/// beneath it, and the clinician can move it. That is the composer's rule
/// for any section the document has no heading for, and these editors rely
/// on it rather than repeating it.
Widget? structuredNoteBodyFor(ClinicalNoteComposerController controller) {
  switch (controller.note.type) {
    case ClinicalEntryType.initialAssessment:
      return InitialAssessmentExamBody(controller: controller);
    case ClinicalEntryType.fullHxEx:
      return FullHxExStructuredBody(controller: controller);
    case ClinicalEntryType.genericNote:
      // A catalogue type with a body of its own is found by its code.
      if (controller.note.typeCode == traumaAssessmentCode) {
        return TraumaAssessmentBody(controller: controller);
      }
      return null;
    case ClinicalEntryType.diagnosis:
    case ClinicalEntryType.consultation:
    case ClinicalEntryType.planOrders:
    case ClinicalEntryType.clinicalProgress:
    case ClinicalEntryType.nurseProgress:
      return null;
  }
}

Map<String, dynamic>? _mapValue(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : null;

// ─────────────────────────────────────────────────────────────────────────────
// INITIAL ASSESSMENT — physical examination by system
// ─────────────────────────────────────────────────────────────────────────────

/// The examination of an initial assessment: a general appearance, a vitals
/// reference, and a line per system. Short findings, so plain fields.
class InitialAssessmentExamBody extends StatefulWidget {
  final ClinicalNoteComposerController controller;

  const InitialAssessmentExamBody({super.key, required this.controller});

  @override
  State<InitialAssessmentExamBody> createState() =>
      _InitialAssessmentExamBodyState();
}

class _InitialAssessmentExamBodyState extends State<InitialAssessmentExamBody> {
  static const List<String> _defaultSystems = [
    'Cardiovascular',
    'Respiratory',
    'Abdominal',
    'Neurological',
    'Other',
  ];

  late final TextEditingController _generalAppearance;
  late final TextEditingController _vitalsReference;
  late final Map<String, TextEditingController> _systems;

  @override
  void initState() {
    super.initState();
    final exam = PhysicalExamData.fromMap(
      _mapValue(widget.controller.structuredValue('physicalExam')) ?? const {},
    );
    _generalAppearance = TextEditingController(text: exam.generalAppearance);
    _vitalsReference = TextEditingController(text: exam.vitalsReference ?? '');
    // The five the form always offered, then anything else this note holds —
    // a system written under another build's name must stay editable.
    _systems = {
      for (final name in _defaultSystems)
        name: TextEditingController(text: exam.systemExam[name] ?? ''),
      for (final entry in exam.systemExam.entries)
        if (!_defaultSystems.contains(entry.key))
          entry.key: TextEditingController(text: entry.value),
    };
  }

  @override
  void dispose() {
    _generalAppearance.dispose();
    _vitalsReference.dispose();
    for (final c in _systems.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _write() {
    final vitals = _vitalsReference.text.trim();
    widget.controller.setStructured(
      'physicalExam',
      PhysicalExamData(
        generalAppearance: _generalAppearance.text.trim(),
        vitalsReference: vitals.isEmpty ? null : vitals,
        systemExam: {
          for (final entry in _systems.entries)
            if (entry.value.text.trim().isNotEmpty)
              entry.key: entry.value.text.trim(),
        },
      ).toMap(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final enabled = widget.controller.isEditable;
    return _BodyCard(
      icon: LucideIcons.stethoscope,
      title: 'Physical Examination',
      subtitle: 'General appearance and findings by system',
      color: const Color(0xFF2563EB),
      child: Column(
        children: [
          _examField(
            _generalAppearance,
            'General Appearance',
            'e.g. Alert, oriented, in mild distress',
            isDark,
            enabled,
          ),
          const SizedBox(height: 10),
          _examField(
            _vitalsReference,
            'Vital Signs Reference',
            'e.g. BP 120/80, HR 88, Temp 37.2',
            isDark,
            enabled,
          ),
          for (final entry in _systems.entries) ...[
            const SizedBox(height: 10),
            _examField(
              entry.value,
              entry.key,
              'Findings, or leave blank if not examined',
              isDark,
              enabled,
            ),
          ],
        ],
      ),
    );
  }

  Widget _examField(
    TextEditingController controller,
    String label,
    String hint,
    bool isDark,
    bool enabled,
  ) {
    return TextField(
      controller: controller,
      enabled: enabled,
      maxLines: 2,
      minLines: 1,
      style: const TextStyle(fontSize: 13),
      decoration: _inputDecoration(label, hint, isDark),
      onChanged: (_) => _write(),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// FULL HX & EX — HPI chips, review of systems, examination, diagnoses
// ─────────────────────────────────────────────────────────────────────────────

/// The structured half of a Full History & Examination.
///
/// The chief complaint is a section above this body, typed by the clinician;
/// it is read from the controller so the HPI template and the suggested
/// systems follow what they wrote.
class FullHxExStructuredBody extends StatefulWidget {
  final ClinicalNoteComposerController controller;

  const FullHxExStructuredBody({super.key, required this.controller});

  @override
  State<FullHxExStructuredBody> createState() => _FullHxExStructuredBodyState();
}

class _FullHxExStructuredBodyState extends State<FullHxExStructuredBody> {
  ClinicalNoteComposerController get _c => widget.controller;

  late HpiData _hpi;
  String _chiefComplaint = '';
  ComplaintTemplate _template = ComplaintTemplate.all.last;
  Worker? _sectionsWorker;

  Map<String, dynamic> _rosStructured = const {};
  Map<String, ExamSystemState> _examStates = const {};
  Map<String, dynamic> _examStructured = const {};

  /// The ROS and exam widgets report their state once on mount, before
  /// anything was touched. That report is what the note already holds and
  /// must not mark it dirty: a note opened and closed unchanged would
  /// otherwise be saved, and a signed one would be told it was edited.
  bool _rosPrimed = false;
  bool _examPrimed = false;

  final List<DiagnosisModel> _linked = [];
  final TextEditingController _diagSearch = TextEditingController();
  final DiagnosisDictionaryService _diagDictionary =
      DiagnosisDictionaryService();
  List<DiagnosisLibraryItem> _diagSearchResults = const [];

  Map<String, dynamic>? _map(String key) => _mapValue(_c.structuredValue(key));

  @override
  void initState() {
    super.initState();
    _hpi = HpiData.fromMap(_map('hpiStructuredData') ?? const {});
    _chiefComplaint = _chiefComplaintNow();
    _template = ComplaintTemplate.match(_chiefComplaint);
    _sectionsWorker = ever(_c.sections, (_) => _onSectionsChanged());
    _resolveLinkedDiagnoses();
  }

  @override
  void dispose() {
    _sectionsWorker?.dispose();
    _diagSearch.dispose();
    super.dispose();
  }

  String _chiefComplaintNow() =>
      _c.sections['chiefComplaint']?.narrative.trim() ?? '';

  void _onSectionsChanged() {
    final cc = _chiefComplaintNow();
    if (!mounted || cc == _chiefComplaint) return;
    setState(() {
      _chiefComplaint = cc;
      _template = ComplaintTemplate.match(cc);
    });
    // The HPI sentence opens with the complaint, so it moves with it — but
    // only once there are findings to make a sentence of. Regenerating from
    // nothing would write "The patient presented with a" as they type.
    if (_hpiHasSelections) _regenerateHpi();
  }

  // ── HPI ────────────────────────────────────────────────────────────────────

  bool get _hpiHasSelections =>
      _hpi.onset != null ||
      _hpi.duration != null ||
      _hpi.character.isNotEmpty ||
      _hpi.severity > 0 ||
      _hpi.course != null ||
      _hpi.radiation != null ||
      _hpi.associatedSymptomIds.isNotEmpty ||
      _hpi.aggravatingFactorIds.isNotEmpty ||
      _hpi.relievingFactorIds.isNotEmpty;

  /// A detached copy: the section keeps the map it was given, and the chips
  /// go on mutating [_hpi].
  Map<String, dynamic> _hpiSnapshot() => HpiData.fromMap(_hpi.toMap()).toMap();

  String _generateHpi(Map<String, dynamic> structured) =>
      HpiNarrativeGenerator.generate(
        chiefComplaint: _chiefComplaint,
        data: HpiData.fromMap(structured),
        template: _template,
      );

  void _regenerateHpi() {
    final structured = _hpiSnapshot();
    _c.setStructured('hpiStructuredData', structured);
    _c.applyStructuredChange(
      sectionKey: 'hpi',
      structured: structured,
      generate: _generateHpi,
    );
  }

  void _hpiChanged(VoidCallback mutate) {
    setState(mutate);
    _regenerateHpi();
  }

  // ── ROS / exam ────────────────────────────────────────────────────────────

  static String _generateRos(Map<String, dynamic> structured) =>
      RosNarrativeGenerator.generateNarrative({
        for (final entry in structured.entries)
          entry.key: RosSystemState.fromMap(
            Map<String, dynamic>.from(entry.value as Map),
          ),
      });

  static String _generateExam(Map<String, dynamic> structured) =>
      ExamNarrativeGenerator.generate({
        for (final entry in structured.entries)
          entry.key: ExamSystemState.fromMap(
            Map<String, dynamic>.from(entry.value as Map),
          ),
      });

  void _rosChanged() {
    if (!_rosPrimed) {
      _rosPrimed = true;
      return;
    }
    _c.setStructured('rosStructuredData', _rosStructured);
    _c.applyStructuredChange(
      sectionKey: 'rosNarrative',
      structured: _rosStructured,
      generate: _generateRos,
    );
  }

  void _examChanged() {
    if (!_examPrimed) {
      _examPrimed = true;
      return;
    }
    _c.setStructured('physicalExamStructuredData', _examStructured);
    // The by-system text map is the older shape of the same examination,
    // kept in step so a reader of the plain payload sees the same findings.
    final systemMap = ExamNarrativeGenerator.toSystemExamMap(_examStates);
    final existing = PhysicalExamData.fromMap(_map('physicalExam') ?? const {});
    _c.setStructured(
      'physicalExam',
      PhysicalExamData(
        generalAppearance:
            systemMap['General Appearance'] ?? existing.generalAppearance,
        vitalsReference: existing.vitalsReference,
        systemExam: systemMap,
      ).toMap(),
    );
    _c.applyStructuredChange(
      sectionKey: 'physicalExamNarrative',
      structured: _examStructured,
      generate: _generateExam,
    );
  }

  // ── Linked diagnoses ──────────────────────────────────────────────────────

  List<String> get _linkedIds {
    final value = _c.structuredValue('linkedDiagnosisIds');
    return value is List ? [for (final id in value) id.toString()] : [];
  }

  /// A diagnosis entry on the encounter, seen as a diagnosis record.
  DiagnosisModel? _fromEntry(ClinicalEntry entry) {
    final data = entry.diagnosis;
    if (data == null) return null;
    return DiagnosisModel(
      id: entry.id,
      patientId: entry.patientId,
      encounterId: entry.encounterId,
      scope: DiagnosisScope.encounter,
      diagnosisName: data.diagnosisName,
      icd10Code: data.icd10Code,
      stage: DiagnosisStage.fromString(data.status.name),
      status: DiagnosisClinicalStatus.active,
      priority: data.priority,
      isPrimary: data.priority == DiagnosisPriority.primary,
      diagnosedById: entry.authorId,
      diagnosedByName: entry.authorName,
      diagnosedByRole: entry.authorRole,
      createdAt: entry.createdAt,
      updatedAt: entry.createdAt,
      notes: data.notes,
    );
  }

  void _resolveLinkedDiagnoses() {
    _linked.clear();
    final patientId = _c.note.patientId;
    for (final id in _linkedIds) {
      DiagnosisModel? found;
      try {
        if (Get.isRegistered<PatientController>()) {
          final entry = PatientScope.sessionFor(patientId)
              .selectedEncounterClinicalEntries
              .firstWhereOrNull((e) => e.id == id);
          if (entry != null) found = _fromEntry(entry);
        }
        if (found == null && Get.isRegistered<DiagnosisController>()) {
          // The note's own encounter and patient: the controller may hold
          // another chart's while this note floats.
          final dxCtrl = Get.find<DiagnosisController>();
          found =
              dxCtrl.diagnosesOf(_c.note.encounterId)?.firstWhereOrNull((d) => d.id == id) ??
              dxCtrl.chronicProblemsOf(patientId)?.firstWhereOrNull((d) => d.id == id);
        }
      } catch (_) {
        // A diagnosis that cannot be shown is still linked; the card says so.
      }
      if (found != null) _linked.add(found);
    }
  }

  Future<List<DiagnosisModel>> _candidateDiagnoses() async {
    final candidates = <DiagnosisModel>[];
    final note = _c.note;
    if (Get.isRegistered<PatientController>()) {
      for (final entry in PatientScope.sessionFor(
        note.patientId,
      ).selectedEncounterClinicalEntries) {
        final dx = _fromEntry(entry);
        if (dx != null) candidates.add(dx);
      }
    }
    if (Get.isRegistered<DiagnosisController>()) {
      // Only when the controller holds this note's encounter and patient:
      // another chart's diagnoses are not this note's to link.
      final dxCtrl = Get.find<DiagnosisController>();
      candidates
        ..addAll(dxCtrl.diagnosesOf(note.encounterId) ?? const <DiagnosisModel>[])
        ..addAll(dxCtrl.chronicProblemsOf(note.patientId) ?? const <DiagnosisModel>[]);
    }
    try {
      if (Get.isRegistered<ServiceProvider>()) {
        final db = Get.find<ServiceProvider>().db;
        final results = await Future.wait([
          db
              .getDiagnosesForEncounterStream(note.encounterId)
              .first
              .timeout(const Duration(milliseconds: 100), onTimeout: () => []),
          db
              .getDiagnosesForPatientStream(note.patientId)
              .first
              .timeout(const Duration(milliseconds: 100), onTimeout: () => []),
        ]);
        candidates
          ..addAll(results[0])
          ..addAll(results[1]);
      }
    } catch (_) {
      // What is already in memory is offered; the store was a bonus.
    }
    final unique = <String, DiagnosisModel>{};
    for (final dx in candidates) {
      final key = dx.id.isNotEmpty
          ? dx.id
          : '${dx.diagnosisName.toLowerCase()}_${dx.icd10Code ?? ''}';
      unique.putIfAbsent(key, () => dx);
    }
    return unique.values.toList();
  }

  /// Saves [dx] if it has never been stored, then links it to the note.
  ///
  /// Saved on the spot rather than when the note is signed: the composer
  /// checkpoints continuously and has no "submit" to defer to, and a
  /// diagnosis reached during an assessment is a record in its own right.
  Future<void> _link(DiagnosisModel dx) async {
    var model = dx;
    if (model.id.isEmpty || model.id.startsWith('dx_temp_')) {
      final user = Get.isRegistered<AuthController>()
          ? Get.find<AuthController>().user.value
          : null;
      final note = _c.note;
      model = model.copyWith(
        patientId: note.patientId,
        encounterId: note.encounterId,
        diagnosedById: model.diagnosedById.isNotEmpty
            ? model.diagnosedById
            : (user?.uid ?? note.authorId),
        diagnosedByName: model.diagnosedByName.isNotEmpty
            ? model.diagnosedByName
            : (user?.name ?? note.authorName),
        diagnosedByRole: model.diagnosedByRole ?? note.authorRole,
      );
      try {
        final id = await Get.find<ServiceProvider>().db.addDiagnosis(model);
        model = model.copyWith(id: id);
      } catch (e) {
        AppToast.error('Diagnosis not saved', '$e');
        return;
      }
    }
    if (!mounted) return;
    final ids = _linkedIds;
    if (!ids.contains(model.id)) {
      ids.add(model.id);
      _c.setStructured('linkedDiagnosisIds', ids);
    }
    setState(() {
      _linked.removeWhere((d) => d.id == model.id);
      _linked.add(model);
      _diagSearch.clear();
      _diagSearchResults = const [];
    });
  }

  void _unlink(String id) {
    _c.setStructured(
      'linkedDiagnosisIds',
      _linkedIds.where((linked) => linked != id).toList(),
    );
    setState(() => _linked.removeWhere((d) => d.id == id));
  }

  Future<void> _edit(DiagnosisModel dx) async {
    final updated = await DiagnosisFormDialog.show(
      context,
      patientId: _c.note.patientId,
      encounterId: _c.note.encounterId,
      existingDiagnosis: dx,
    );
    if (updated == null || !mounted) return;
    try {
      await Get.find<ServiceProvider>().db.updateDiagnosis(updated);
    } catch (e) {
      AppToast.error('Diagnosis not updated', '$e');
      return;
    }
    if (!mounted) return;
    setState(() {
      final i = _linked.indexWhere((d) => d.id == dx.id);
      if (i >= 0) _linked[i] = updated;
    });
  }

  Future<void> _addFromBuilder() async {
    final dx = await DiagnosisFormDialog.show(
      context,
      patientId: _c.note.patientId,
      encounterId: _c.note.encounterId,
    );
    if (dx != null) await _link(dx);
  }

  void _addFromLibrary(DiagnosisLibraryItem item) {
    final now = DateTime.now();
    _link(
      DiagnosisModel(
        id: '',
        patientId: _c.note.patientId,
        encounterId: _c.note.encounterId,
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
        priority: _linkedIds.isEmpty
            ? DiagnosisPriority.primary
            : DiagnosisPriority.secondary,
        isPrimary: _linkedIds.isEmpty,
        associatedSymptoms: List.from(item.commonSymptoms),
        differentialDiagnoses: List.from(item.commonDifferentials),
        diagnosedById: '',
        diagnosedByName: '',
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  Future<void> _linkSaved() async {
    final candidates = await _candidateDiagnoses();
    if (!mounted) return;
    final chosen = await showDialog<DiagnosisModel>(
      context: context,
      builder: (_) => _LinkSavedDiagnosisDialog(
        candidates: candidates,
        linkedIds: _linkedIds.toSet(),
      ),
    );
    if (chosen != null) await _link(chosen);
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // A signed note is read: the cards stay visible, and nothing in them
    // responds. The controller refuses writes too; this spares the tap.
    return AbsorbPointer(
      absorbing: !_c.isEditable,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _hpiCard(isDark),
          const SizedBox(height: 12),
          _rosCard(),
          const SizedBox(height: 12),
          _examCard(),
          const SizedBox(height: 12),
          _diagnosesCard(isDark),
        ],
      ),
    );
  }

  Widget _rosCard() {
    return _BodyCard(
      icon: LucideIcons.listCheck,
      title: 'Review of Systems',
      subtitle:
          'Negative for normal, Positive to expand symptoms. '
          'The sentence lands in the section above.',
      color: const Color(0xFF6366F1),
      child: RosNormalByDefaultWidget(
        chiefComplaint: _chiefComplaint,
        initialStructuredData: _map('rosStructuredData'),
        initialNarrative: _c.sections['rosNarrative']?.narrative,
        onChanged: (states) {
          _rosStructured = {
            for (final entry in states.entries) entry.key: entry.value.toMap(),
          };
        },
        onNarrativeGenerated: (_) => _rosChanged(),
      ),
    );
  }

  Widget _examCard() {
    return _BodyCard(
      icon: LucideIcons.stethoscope,
      title: 'Physical Examination',
      subtitle:
          'One tap for normal; abnormal reveals structured findings. '
          'The sentence lands in the section above.',
      color: AppTheme.action,
      child: ExamNormalByDefaultWidget(
        chiefComplaint: _chiefComplaint,
        initialStructuredData: _map('physicalExamStructuredData'),
        onChanged: (states) {
          _examStates = states;
          _examStructured = {
            for (final entry in states.entries) entry.key: entry.value.toMap(),
          };
        },
        onNarrativeGenerated: (_) => _examChanged(),
      ),
    );
  }

  Widget _hpiCard(bool isDark) {
    final template = _template;
    return _BodyCard(
      icon: LucideIcons.clipboardList,
      title: 'HPI Details',
      subtitle: template.id == 'other'
          ? 'Chips build the History of Present Illness above'
          : 'Chips build the History of Present Illness above · '
                'template: ${template.label}',
      color: AppTheme.action,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _HpiChipRow(
            label: 'Onset',
            options: HpiDefinitions.onsetOptions,
            selectedId: _hpi.onset,
            isDark: isDark,
            onSelected: (id) =>
                _hpiChanged(() => _hpi.onset = _hpi.onset == id ? null : id),
          ),
          const SizedBox(height: 14),
          _HpiChipRow(
            label: 'Duration',
            options: HpiDefinitions.durationOptions,
            selectedId: _hpi.duration,
            isDark: isDark,
            onSelected: (id) => _hpiChanged(
              () => _hpi.duration = _hpi.duration == id ? null : id,
            ),
          ),
          if (template.showPainCharacter) ...[
            const SizedBox(height: 14),
            _HpiMultiChipRow(
              label: 'Pain Character',
              options: HpiDefinitions.painCharacterOptions,
              selectedIds: _hpi.character.toSet(),
              isDark: isDark,
              onToggle: (id) => _hpiChanged(() {
                if (!_hpi.character.remove(id)) _hpi.character.add(id);
              }),
            ),
          ],
          if (template.showSeveritySlider) ...[
            const SizedBox(height: 14),
            _SeveritySlider(
              value: _hpi.severity.toDouble(),
              isDark: isDark,
              onChanged: (v) => _hpiChanged(() => _hpi.severity = v.round()),
            ),
          ],
          const SizedBox(height: 14),
          _HpiChipRow(
            label: 'Course',
            options: HpiDefinitions.courseOptions,
            selectedId: _hpi.course,
            isDark: isDark,
            onSelected: (id) =>
                _hpiChanged(() => _hpi.course = _hpi.course == id ? null : id),
          ),
          if (template.radiationOptions.isNotEmpty) ...[
            const SizedBox(height: 14),
            _HpiChipRowDynamic(
              label: 'Radiation',
              options: template.radiationOptions,
              selectedLabel: _hpi.radiation,
              isDark: isDark,
              onSelected: (label) => _hpiChanged(
                () => _hpi.radiation = _hpi.radiation == label ? null : label,
              ),
            ),
          ],
          const SizedBox(height: 14),
          _chipRowLabel('Associated Symptoms', isDark),
          const SizedBox(height: 4),
          Text(
            'Tap a symptom to add it. Tap again to expand details.',
            style: TextStyle(
              fontSize: 11,
              color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 8),
          _associatedSymptomChips(template, isDark),
          const SizedBox(height: 14),
          _HpiMultiChipRow(
            label: 'Aggravating Factors',
            options: HpiDefinitions.aggravatingOptions,
            selectedIds: _hpi.aggravatingFactorIds.toSet(),
            isDark: isDark,
            onToggle: (id) => _hpiChanged(() {
              if (!_hpi.aggravatingFactorIds.remove(id)) {
                _hpi.aggravatingFactorIds.add(id);
              }
            }),
          ),
          const SizedBox(height: 14),
          _HpiMultiChipRow(
            label: 'Relieving Factors',
            options: HpiDefinitions.relievingOptions,
            selectedIds: _hpi.relievingFactorIds.toSet(),
            isDark: isDark,
            onToggle: (id) => _hpiChanged(() {
              if (!_hpi.relievingFactorIds.remove(id)) {
                _hpi.relievingFactorIds.add(id);
              }
            }),
          ),
        ],
      ),
    );
  }

  Widget _associatedSymptomChips(ComplaintTemplate template, bool isDark) {
    final suggested = template.suggestedAssociatedSymptomIds.toSet();
    final all = HpiDefinitions.generalAssociatedSymptoms;
    final sorted = [
      ...all.where((s) => suggested.contains(s.id)),
      ...all.where((s) => !suggested.contains(s.id)),
    ];
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final sym in sorted)
          _symptomChip(sym, suggested.contains(sym.id), isDark),
      ],
    );
  }

  Widget _symptomChip(HpiAssociatedSymptom sym, bool isSuggested, bool isDark) {
    final isSelected = _hpi.associatedSymptomIds.contains(sym.id);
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
                        : AppTheme.action,
                  ),
                ),
              Text(
                sym.label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                  color: isSelected
                      ? Colors.white
                      : (isDark ? Colors.grey[300] : const Color(0xFF334155)),
                ),
              ),
              if (hasDetails && isSelected) ...[
                const SizedBox(width: 4),
                const Icon(
                  LucideIcons.chevronDown,
                  size: 11,
                  color: Colors.white70,
                ),
              ],
            ],
          ),
          selected: isSelected,
          color: AppChip.fill(context, selected: AppTheme.action, unselected: isDark ? const Color(0xFF1E293B) : Colors.white),
          side: BorderSide(
            color: isSelected
                ? AppTheme.action
                : isSuggested
                ? AppTheme.action.withValues(alpha: 0.4)
                : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
          ),
          visualDensity: VisualDensity.compact,
          onSelected: (_) => _hpiChanged(() {
            if (isSelected) {
              _hpi.associatedSymptomIds.remove(sym.id);
              _hpi.symptomDetailIds.remove(sym.id);
            } else {
              _hpi.associatedSymptomIds.add(sym.id);
            }
          }),
        ),
        if (isSelected && hasDetails)
          Padding(
            padding: const EdgeInsets.only(left: 8, top: 4, bottom: 4),
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final d in sym.details)
                  _symptomDetailChip(sym.id, d, isDark),
              ],
            ),
          ),
      ],
    );
  }

  Widget _symptomDetailChip(String symptomId, HpiSymptomDetail d, bool isDark) {
    final selected = _hpi.symptomDetailIds[symptomId]?.contains(d.id) ?? false;
    return FilterChip(
      label: Text(
        d.label,
        style: TextStyle(
          fontSize: 10,
          color: selected ? Colors.white : null,
          fontWeight: selected ? FontWeight.bold : FontWeight.w400,
        ),
      ),
      selected: selected,
      color: AppChip.fill(context, selected: const Color(0xFF1D4ED8), unselected: isDark
          ? const Color(0xFF0F172A)
          : const Color(0xFFEFF6FF)),
      side: BorderSide(
        color: selected ? const Color(0xFF1D4ED8) : const Color(0xFF93C5FD),
      ),
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      onSelected: (_) => _hpiChanged(() {
        final set = _hpi.symptomDetailIds.putIfAbsent(symptomId, () => {});
        if (!set.remove(d.id)) set.add(d.id);
      }),
    );
  }

  Widget _diagnosesCard(bool isDark) {
    final ids = _linkedIds;
    return _BodyCard(
      icon: LucideIcons.tag,
      title: 'Diagnoses from this Assessment',
      subtitle:
          'Search the dictionary, link one already on the chart, '
          'or open the full builder',
      color: const Color(0xFF8B5CF6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (ids.isEmpty)
            Text(
              'No diagnoses attached to this assessment yet.',
              style: TextStyle(
                fontSize: 12,
                color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
              ),
            )
          else
            for (final id in ids) ...[
              _diagnosisTile(
                id,
                _linked.firstWhereOrNull((d) => d.id == id),
                isDark,
              ),
              const SizedBox(height: 8),
            ],
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                key: const Key('fhx-link-saved-diagnosis'),
                onPressed: _linkSaved,
                icon: const Icon(LucideIcons.bookmarkPlus, size: 15),
                label: const Text('Link saved diagnosis'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF0284C7),
                  side: const BorderSide(color: Color(0xFF0284C7)),
                ),
              ),
              FilledButton.icon(
                key: const Key('fhx-diagnosis-builder'),
                onPressed: _addFromBuilder,
                icon: const Icon(LucideIcons.plus, size: 15),
                label: const Text('Diagnosis builder'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF8B5CF6),
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('fhx-diagnosis-search'),
            controller: _diagSearch,
            decoration:
                _inputDecoration(
                  'Quick search ICD-10 / diagnosis dictionary',
                  'e.g. Appendicitis, Hypertension, K35',
                  isDark,
                ).copyWith(
                  prefixIcon: const Icon(LucideIcons.search, size: 18),
                  suffixIcon: _diagSearch.text.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(LucideIcons.x, size: 16),
                          onPressed: () => setState(() {
                            _diagSearch.clear();
                            _diagSearchResults = const [];
                          }),
                        ),
                ),
            onChanged: (value) {
              final q = value.trim();
              setState(() {
                _diagSearchResults = q.length >= 2
                    ? _diagDictionary.search(q)
                    : const [];
              });
            },
          ),
          if (_diagSearchResults.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              constraints: const BoxConstraints(maxHeight: 200),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0F172A) : Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFCBD5E1),
                ),
              ),
              // ListTile paints its ink on the nearest Material; without this
              // it would be hidden under the decorated container.
              child: Material(
                type: MaterialType.transparency,
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _diagSearchResults.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, i) {
                    final item = _diagSearchResults[i];
                    return ListTile(
                      dense: true,
                      title: Text(
                        item.diagnosisName,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      subtitle: Text(
                        '${item.icd10Code} · ${item.bodySystem}',
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark ? Colors.grey[400] : Colors.grey[600],
                        ),
                      ),
                      trailing: const Icon(
                        LucideIcons.plusCircle,
                        size: 16,
                        color: Color(0xFF8B5CF6),
                      ),
                      onTap: () => _addFromLibrary(item),
                    );
                  },
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _diagnosisTile(String id, DiagnosisModel? dx, bool isDark) {
    final border = dx?.stage.color ?? Colors.grey;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: border.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: Icon(LucideIcons.activity, size: 14, color: border),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: dx == null
                ? Text(
                    'Linked diagnosis (not loaded on this device)',
                    style: TextStyle(
                      fontSize: 12,
                      fontStyle: FontStyle.italic,
                      color: isDark ? Colors.grey[400] : Colors.grey[700],
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        dx.icd10Code == null || dx.icd10Code!.isEmpty
                            ? dx.diagnosisName
                            : '${dx.diagnosisName}  ·  ${dx.icd10Code}',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${dx.stage.displayName} · ${dx.status.displayName} · '
                        '${dx.priority.displayName} · '
                        '${dx.certainty.displayName}',
                        style: TextStyle(
                          fontSize: 10,
                          color: isDark ? Colors.grey[400] : Colors.grey[600],
                        ),
                      ),
                    ],
                  ),
          ),
          if (dx != null)
            IconButton(
              icon: const Icon(
                LucideIcons.edit2,
                size: 15,
                color: Color(0xFF0284C7),
              ),
              tooltip: 'Edit diagnosis',
              visualDensity: VisualDensity.compact,
              onPressed: () => _edit(dx),
            ),
          IconButton(
            icon: const Icon(
              LucideIcons.unlink,
              size: 15,
              color: Colors.redAccent,
            ),
            tooltip: 'Unlink from this assessment',
            visualDensity: VisualDensity.compact,
            onPressed: () => _unlink(id),
          ),
        ],
      ),
    );
  }
}

/// Picks one diagnosis already on the chart to link. Returns it, or null.
class _LinkSavedDiagnosisDialog extends StatefulWidget {
  final List<DiagnosisModel> candidates;
  final Set<String> linkedIds;

  const _LinkSavedDiagnosisDialog({
    required this.candidates,
    required this.linkedIds,
  });

  @override
  State<_LinkSavedDiagnosisDialog> createState() =>
      _LinkSavedDiagnosisDialogState();
}

class _LinkSavedDiagnosisDialogState extends State<_LinkSavedDiagnosisDialog> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final q = _query.trim().toLowerCase();
    final filtered = [
      for (final dx in widget.candidates)
        if (q.isEmpty ||
            dx.diagnosisName.toLowerCase().contains(q) ||
            (dx.icd10Code?.toLowerCase().contains(q) ?? false))
          dx,
    ];
    return AlertDialog(
      title: const Text('Link a saved diagnosis'),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              autofocus: true,
              decoration: InputDecoration(
                hintText: 'Filter by name or ICD-10',
                prefixIcon: const Icon(LucideIcons.search, size: 18),
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 360),
              child: filtered.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        widget.candidates.isEmpty
                            ? 'No saved diagnoses found for this patient '
                                  'or encounter.'
                            : 'Nothing matches "$_query".',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          color: isDark
                              ? Colors.grey[400]
                              : const Color(0xFF64748B),
                        ),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, i) {
                        final dx = filtered[i];
                        final linked = widget.linkedIds.contains(dx.id);
                        return ListTile(
                          dense: true,
                          enabled: !linked,
                          title: Text(dx.diagnosisName),
                          subtitle: Text(
                            [
                              if (dx.icd10Code != null &&
                                  dx.icd10Code!.isNotEmpty)
                                dx.icd10Code!,
                              dx.stage.displayName,
                            ].join(' · '),
                          ),
                          trailing: linked
                              ? const Text(
                                  'Linked',
                                  style: TextStyle(fontSize: 11),
                                )
                              : const Icon(LucideIcons.link, size: 16),
                          onTap: linked
                              ? null
                              : () => Navigator.of(context).pop(dx),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// SHARED PIECES
// ─────────────────────────────────────────────────────────────────────────────

InputDecoration _inputDecoration(String label, String hint, bool isDark) {
  return InputDecoration(
    labelText: label,
    hintText: hint,
    hintStyle: TextStyle(
      fontSize: 12,
      color: isDark ? Colors.grey[600] : const Color(0xFF94A3B8),
    ),
    isDense: true,
    filled: true,
    fillColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(
        color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
      ),
    ),
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
  );
}

Widget _chipRowLabel(String label, bool isDark) => Text(
  label,
  style: TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w700,
    color: isDark ? Colors.grey[200] : const Color(0xFF1E293B),
  ),
);

/// One card of the structured body: a header and its editor.
class _BodyCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final Widget child;

  const _BodyCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: isDark ? 0.25 : 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: color, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark
                            ? Colors.grey[400]
                            : const Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Divider(height: 20),
          child,
        ],
      ),
    );
  }
}

class _HpiChipRow extends StatelessWidget {
  final String label;
  final List<HpiChipOption> options;
  final String? selectedId;
  final bool isDark;
  final ValueChanged<String> onSelected;

  const _HpiChipRow({
    required this.label,
    required this.options,
    required this.selectedId,
    required this.isDark,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _chipRowLabel(label, isDark),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final opt in options)
              _choiceChip(
                context,
                opt.label,
                selectedId == opt.id,
                isDark,
                () => onSelected(opt.id),
              ),
          ],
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
        _chipRowLabel(label, isDark),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final opt in options)
              _choiceChip(
                context,
                opt,
                selectedLabel == opt,
                isDark,
                () => onSelected(opt),
              ),
          ],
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
        _chipRowLabel(label, isDark),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final opt in options)
              FilterChip(
                label: Text(
                  opt.label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: selectedIds.contains(opt.id)
                        ? FontWeight.bold
                        : FontWeight.w500,
                    color: selectedIds.contains(opt.id) ? Colors.white : null,
                  ),
                ),
                selected: selectedIds.contains(opt.id),
                color: AppChip.fill(context, selected: AppTheme.action, unselected: isDark
                    ? const Color(0xFF1E293B)
                    : Colors.white),
                side: BorderSide(
                  color: selectedIds.contains(opt.id)
                      ? AppTheme.action
                      : (isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFCBD5E1)),
                ),
                visualDensity: VisualDensity.compact,
                onSelected: (_) => onToggle(opt.id),
              ),
          ],
        ),
      ],
    );
  }
}

Widget _choiceChip(
  BuildContext context,
  String label,
  bool selected,
  bool isDark,
  VoidCallback onTap,
) {
  return ChoiceChip(
    label: Text(
      label,
      style: TextStyle(
        fontSize: 11,
        fontWeight: selected ? FontWeight.bold : FontWeight.w500,
        color: selected ? Colors.white : null,
      ),
    ),
    selected: selected,
    color: AppChip.fill(context, selected: AppTheme.action, unselected: isDark ? const Color(0xFF1E293B) : Colors.white),
    side: BorderSide(
      color: selected
          ? AppTheme.action
          : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
    ),
    visualDensity: VisualDensity.compact,
    onSelected: (_) => onTap(),
  );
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

  Color get _color {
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
            _chipRowLabel('Pain Severity', isDark),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: _color.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: _color.withValues(alpha: 0.5)),
              ),
              child: Text(
                '${value.round()}/10',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: _color,
                ),
              ),
            ),
          ],
        ),
        Slider(
          value: value,
          min: 0,
          max: 10,
          divisions: 10,
          activeColor: _color,
          onChanged: onChanged,
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '0 — No pain',
              style: TextStyle(
                fontSize: 10,
                color: isDark ? Colors.grey[400] : const Color(0xFF94A3B8),
              ),
            ),
            Text(
              '10 — Worst pain',
              style: TextStyle(
                fontSize: 10,
                color: isDark ? Colors.grey[400] : const Color(0xFF94A3B8),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
