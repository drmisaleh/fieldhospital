import 'package:flutter/material.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/clinical_entry.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/diagnosis_model.dart' hide DiagnosisPriority;
import '../../../../data/services/service_provider.dart';
import '../../../widgets/allergy_selector_widget.dart';
import '../../../widgets/attachment_section.dart';
import '../../../../data/models/user_profile.dart';
import '../../auth/controllers/auth_controller.dart';
import '../controllers/patient_controller.dart';
import 'full_hx_ex_form_widget.dart';
import '../../workspace/widgets/patient_scope.dart';

class ClinicalEntryFormDialog extends StatefulWidget {
  final ClinicalService encounter;
  final Patient patient;
  final ClinicalEntryType entryType;
  final ClinicalEntry? existingEntry;
  final bool isDedicatedView;

  const ClinicalEntryFormDialog({
    super.key,
    required this.encounter,
    required this.patient,
    required this.entryType,
    this.existingEntry,
    this.isDedicatedView = true,
  });

  static Future<void> show({
    required BuildContext context,
    required ClinicalService encounter,
    required Patient patient,
    required ClinicalEntryType entryType,
    ClinicalEntry? existingEntry,
  }) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => ClinicalEntryFormDialog(
          encounter: encounter,
          patient: patient,
          entryType: entryType,
          existingEntry: existingEntry,
          isDedicatedView: true,
        ),
      ),
    );
  }

  @override
  State<ClinicalEntryFormDialog> createState() =>
      _ClinicalEntryFormDialogState();
}

class _ClinicalEntryFormDialogState extends State<ClinicalEntryFormDialog> {
  final _formKey = GlobalKey<FormState>();
  final PatientController _patientCtrl = Get.find<PatientController>();
  final AuthController _authCtrl = Get.find<AuthController>();

  bool _isSaving = false;

  // --- Initial Assessment Controllers ---
  final _chiefComplaintCtrl = TextEditingController();
  final _hpiCtrl = TextEditingController();
  final _pastHistoryCtrl = TextEditingController();
  final _allergiesCtrl = TextEditingController();
  final _medicationsCtrl = TextEditingController();
  final _generalAppearanceCtrl = TextEditingController();

  // --- Full Hx & Ex — managed by FullHxExFormWidget ---
  FullHxExData? _fullHxExData;
  List<DiagnosisModel> _pendingFullHxExDiagnoses = [];

  static const List<String> _generalAppearanceOptions = [
    'Alert & Oriented',
    'No Acute Distress',
    'Mild Acute Distress',
    'Moderate Acute Distress',
    'Severe Acute Distress',
    'Well-Nourished',
    'Ill-Appearing',
    'Lethargic / Somnolent',
    'Pale / Pallor',
    'Diaphoretic',
    'Cyanotic',
    'Jaundiced',
    'Cachectic',
    'Restless / Anxious',
    'Unresponsive',
  ];

  void _toggleGeneralAppearanceOption(String option) {
    final currentText = _generalAppearanceCtrl.text.trim();
    if (currentText.isEmpty) {
      _generalAppearanceCtrl.text = option;
      return;
    }

    List<String> parts = currentText
        .split(RegExp(r'[,;]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    final index = parts.indexWhere(
      (e) => e.toLowerCase() == option.toLowerCase(),
    );
    if (index >= 0) {
      parts.removeAt(index);
    } else {
      parts.add(option);
    }
    _generalAppearanceCtrl.text = parts.join(', ');
  }

  final _vitalsRefCtrl = TextEditingController();
  final _cardiovascularCtrl = TextEditingController();
  final _respiratoryCtrl = TextEditingController();
  final _abdominalCtrl = TextEditingController();
  final _neurologicalCtrl = TextEditingController();
  final _otherSystemCtrl = TextEditingController();
  final _initialImpressionCtrl = TextEditingController();
  final _differentialDiagCtrl = TextEditingController();

  // --- Diagnosis Controllers ---
  final _diagNameCtrl = TextEditingController();
  final _icd10Ctrl = TextEditingController();
  final _diagNotesCtrl = TextEditingController();
  DiagnosisStatus _diagStatus = DiagnosisStatus.working;
  DiagnosisPriority _diagPriority = DiagnosisPriority.primary;

  // --- Consultation Controllers ---
  final _specialtyCtrl = TextEditingController();
  final _consultantNameCtrl = TextEditingController();
  final _reasonForConsultCtrl = TextEditingController();
  final _consultAssessmentCtrl = TextEditingController();
  final _recommendationsCtrl = TextEditingController();
  final _consultFollowUpDetailsCtrl = TextEditingController();
  bool _consultFollowUpRequired = false;
  ConsultationStatus _consultStatus = ConsultationStatus.requested;

  // --- Clinical Progress Controllers ---
  final _cpSubjectiveCtrl = TextEditingController();
  final _cpObjectiveCtrl = TextEditingController();
  final _cpAssessmentCtrl = TextEditingController();
  final _cpPlanCtrl = TextEditingController();
  String _cpPatientCondition = 'Stable';

  // --- Nurse Progress Controllers ---
  final _npShiftCtrl = TextEditingController(text: 'Morning Shift');
  final _npNursingAssessmentCtrl = TextEditingController();
  final _npInterventionsCtrl = TextEditingController();
  final _npVitalsSummaryCtrl = TextEditingController();
  final _npHandoverCtrl = TextEditingController();
  String _npPatientCondition = 'Stable';

  // --- Generic Note Controllers ---
  final _gnTitleCtrl = TextEditingController();
  final _gnContentCtrl = TextEditingController();
  String _gnCategory = 'General Note';
  List<String> _gnAttachments = [];

  @override
  void initState() {
    super.initState();
    _populateExistingData();
  }

  void _populateExistingData() {
    final existing = widget.existingEntry;

    if (existing != null) {
      if (existing.type == ClinicalEntryType.initialAssessment &&
          existing.initialAssessment != null) {
        final data = existing.initialAssessment!;
        _chiefComplaintCtrl.text = data.chiefComplaint;
        _hpiCtrl.text = data.hpi;
        _pastHistoryCtrl.text = data.pastMedicalHistory;
        _allergiesCtrl.text =
            (data.allergies != null && data.allergies!.isNotEmpty)
            ? data.allergies!
            : (widget.patient.allergies?.trim() ?? '');
        _medicationsCtrl.text = data.currentMedications ?? '';
        _generalAppearanceCtrl.text = data.physicalExam.generalAppearance;
        _vitalsRefCtrl.text = data.physicalExam.vitalsReference ?? '';
        _cardiovascularCtrl.text =
            data.physicalExam.systemExam['Cardiovascular'] ?? '';
        _respiratoryCtrl.text =
            data.physicalExam.systemExam['Respiratory'] ?? '';
        _abdominalCtrl.text = data.physicalExam.systemExam['Abdominal'] ?? '';
        _neurologicalCtrl.text =
            data.physicalExam.systemExam['Neurological'] ?? '';
        _otherSystemCtrl.text = data.physicalExam.systemExam['Other'] ?? '';
        _initialImpressionCtrl.text = data.initialImpression ?? '';
        _differentialDiagCtrl.text = data.differentialDiagnosis ?? '';
      } else if (existing.type == ClinicalEntryType.fullHxEx &&
          existing.fullHxEx != null) {
        _fullHxExData = existing.fullHxEx;
      } else if (existing.type == ClinicalEntryType.diagnosis &&
          existing.diagnosis != null) {
        final data = existing.diagnosis!;
        _diagNameCtrl.text = data.diagnosisName;
        _icd10Ctrl.text = data.icd10Code ?? '';
        _diagNotesCtrl.text = data.notes ?? '';
        _diagStatus = data.status;
        _diagPriority = data.priority;
      } else if (existing.type == ClinicalEntryType.consultation &&
          existing.consultation != null) {
        final data = existing.consultation!;
        _specialtyCtrl.text = data.specialty;
        _consultantNameCtrl.text = data.consultantName;
        _reasonForConsultCtrl.text = data.reasonForConsultation;
        _consultAssessmentCtrl.text = data.assessment ?? '';
        _recommendationsCtrl.text = data.recommendations ?? '';
        _consultFollowUpRequired = data.followUpRequired;
        _consultFollowUpDetailsCtrl.text = data.followUpDetails ?? '';
        _consultStatus = data.status;
      } else if (existing.type == ClinicalEntryType.clinicalProgress &&
          existing.clinicalProgress != null) {
        final data = existing.clinicalProgress!;
        _cpSubjectiveCtrl.text = data.subjective;
        _cpObjectiveCtrl.text = data.objective;
        _cpAssessmentCtrl.text = data.assessment;
        _cpPlanCtrl.text = data.plan;
        if (data.patientCondition != null &&
            data.patientCondition!.isNotEmpty) {
          _cpPatientCondition = data.patientCondition!;
        }
      } else if (existing.type == ClinicalEntryType.nurseProgress &&
          existing.nurseProgress != null) {
        final data = existing.nurseProgress!;
        _npShiftCtrl.text = data.shift;
        _npNursingAssessmentCtrl.text = data.nursingAssessment;
        _npInterventionsCtrl.text = data.interventions;
        _npVitalsSummaryCtrl.text = data.vitalSignsSummary ?? '';
        _npHandoverCtrl.text = data.nursingPlanHandover;
        if (data.patientCondition != null &&
            data.patientCondition!.isNotEmpty) {
          _npPatientCondition = data.patientCondition!;
        }
      } else if (existing.type == ClinicalEntryType.genericNote &&
          existing.genericNote != null) {
        final data = existing.genericNote!;
        _gnTitleCtrl.text = data.title;
        _gnContentCtrl.text = data.content;
        _gnAttachments = List<String>.from(data.attachments);
        if (data.category != null && data.category!.isNotEmpty) {
          _gnCategory = data.category!;
        }
      }
    } else {
      // Default prepopulation for initial assessment / progress notes
      if (widget.entryType == ClinicalEntryType.initialAssessment) {
        final initAssessment = PatientScope.sessionFor(widget.patient.id).selectedEncounterClinicalEntries
            .firstWhereOrNull(
              (e) => e.type == ClinicalEntryType.initialAssessment,
            )
            ?.initialAssessment;
        _chiefComplaintCtrl.text = initAssessment?.chiefComplaint ?? '';
        _vitalsRefCtrl.text = _formatEncounterVitals(widget.encounter);
        final storedAllergies = widget.patient.allergies?.trim();
        if (storedAllergies != null && storedAllergies.isNotEmpty) {
          _allergiesCtrl.text = storedAllergies;
        }
      } else if (widget.entryType == ClinicalEntryType.clinicalProgress) {
        _cpObjectiveCtrl.text =
            'Vitals: ${_formatEncounterVitals(widget.encounter)}';
      } else if (widget.entryType == ClinicalEntryType.nurseProgress) {
        _npVitalsSummaryCtrl.text = _formatEncounterVitals(widget.encounter);
      }
    }
  }

  String _formatEncounterVitals(ClinicalService enc) {
    final vitals = PatientScope.sessionFor(widget.patient.id).selectedEncounterVitals;
    if (vitals.isEmpty) return 'No recent vitals recorded.';
    final v = vitals.first;
    final parts = <String>[];
    if (v.bloodPressure != null && v.bloodPressure!.isNotEmpty) {
      parts.add('BP: ${v.bloodPressure}');
    }
    if (v.heartRate != null) {
      parts.add('HR: ${v.heartRate} bpm');
    }
    if (v.temperature != null) {
      parts.add('Temp: ${v.temperature}°C');
    }
    if (v.weight != null) {
      parts.add('Weight: ${v.weight} kg');
    }
    return parts.isEmpty ? 'No recent vitals recorded.' : parts.join(', ');
  }

  @override
  void dispose() {
    _chiefComplaintCtrl.dispose();
    _hpiCtrl.dispose();
    _pastHistoryCtrl.dispose();
    _allergiesCtrl.dispose();
    _medicationsCtrl.dispose();
    _generalAppearanceCtrl.dispose();
    _vitalsRefCtrl.dispose();
    _cardiovascularCtrl.dispose();
    _respiratoryCtrl.dispose();
    _abdominalCtrl.dispose();
    _neurologicalCtrl.dispose();
    _otherSystemCtrl.dispose();
    _initialImpressionCtrl.dispose();
    _differentialDiagCtrl.dispose();

    // Full Hx & Ex controllers are managed by FullHxExFormWidget

    _diagNameCtrl.dispose();
    _icd10Ctrl.dispose();
    _diagNotesCtrl.dispose();

    _specialtyCtrl.dispose();
    _consultantNameCtrl.dispose();
    _reasonForConsultCtrl.dispose();
    _consultAssessmentCtrl.dispose();
    _recommendationsCtrl.dispose();
    _consultFollowUpDetailsCtrl.dispose();

    _cpSubjectiveCtrl.dispose();
    _cpObjectiveCtrl.dispose();
    _cpAssessmentCtrl.dispose();
    _cpPlanCtrl.dispose();

    _npShiftCtrl.dispose();
    _npNursingAssessmentCtrl.dispose();
    _npInterventionsCtrl.dispose();
    _npVitalsSummaryCtrl.dispose();
    _npHandoverCtrl.dispose();

    _gnTitleCtrl.dispose();
    _gnContentCtrl.dispose();

    super.dispose();
  }

  Future<void> _saveEntry() async {
    if (!_formKey.currentState!.validate()) return;
    if (_isSaving) return;

    setState(() => _isSaving = true);

    try {
      final user = _authCtrl.user.value;
      final authorId = user?.uid ?? 'unknown_user';
      final authorName = user?.name ?? 'Dr. Provider';
      final authorRole = user?.role.displayName ?? 'Medical Doctor';
      final authorDept = widget.encounter.type.displayName;

      ClinicalEntry entry;

      switch (widget.entryType) {
        case ClinicalEntryType.initialAssessment:
          final sysMap = <String, String>{};
          if (_cardiovascularCtrl.text.trim().isNotEmpty) {
            sysMap['Cardiovascular'] = _cardiovascularCtrl.text.trim();
          }
          if (_respiratoryCtrl.text.trim().isNotEmpty) {
            sysMap['Respiratory'] = _respiratoryCtrl.text.trim();
          }
          if (_abdominalCtrl.text.trim().isNotEmpty) {
            sysMap['Abdominal'] = _abdominalCtrl.text.trim();
          }
          if (_neurologicalCtrl.text.trim().isNotEmpty) {
            sysMap['Neurological'] = _neurologicalCtrl.text.trim();
          }
          if (_otherSystemCtrl.text.trim().isNotEmpty) {
            sysMap['Other'] = _otherSystemCtrl.text.trim();
          }

          entry = ClinicalEntry(
            id: widget.existingEntry?.id ?? '',
            encounterId: widget.encounter.id,
            patientId: widget.patient.id,
            type: ClinicalEntryType.initialAssessment,
            authorId: authorId,
            authorName: authorName,
            authorRole: authorRole,
            authorDepartment: authorDept,
            createdAt: widget.existingEntry?.createdAt ?? DateTime.now(),
            initialAssessment: InitialAssessmentData(
              chiefComplaint: _chiefComplaintCtrl.text.trim(),
              hpi: _hpiCtrl.text.trim(),
              pastMedicalHistory: _pastHistoryCtrl.text.trim(),
              allergies:
                  null, // Allergies referenced strictly from global Patient profile
              currentMedications: _medicationsCtrl.text.trim().isNotEmpty
                  ? _medicationsCtrl.text.trim()
                  : null,
              physicalExam: PhysicalExamData(
                generalAppearance: _generalAppearanceCtrl.text.trim(),
                vitalsReference: _vitalsRefCtrl.text.trim().isNotEmpty
                    ? _vitalsRefCtrl.text.trim()
                    : null,
                systemExam: sysMap,
              ),
              initialImpression: _initialImpressionCtrl.text.trim().isNotEmpty
                  ? _initialImpressionCtrl.text.trim()
                  : null,
              differentialDiagnosis:
                  _differentialDiagCtrl.text.trim().isNotEmpty
                  ? _differentialDiagCtrl.text.trim()
                  : null,
            ),
          );

          // Synchronize updated allergies with global Patient profile record
          final newAllergiesText = _allergiesCtrl.text.trim();
          final newAllergies = newAllergiesText.isNotEmpty
              ? newAllergiesText
              : null;
          if (newAllergies != widget.patient.allergies) {
            final updatedPatient = widget.patient.copyWith(
              allergies: newAllergies,
            );
            await _patientCtrl.updatePatient(updatedPatient);
          }
          break;

        case ClinicalEntryType.fullHxEx:
          final linkedIds = <String>[];
          final db = Get.find<ServiceProvider>().db;
          for (final dx in _pendingFullHxExDiagnoses) {
            final updatedModel = dx.copyWith(
              patientId: widget.patient.id,
              encounterId: widget.encounter.id,
              diagnosedById: dx.diagnosedById.isNotEmpty
                  ? dx.diagnosedById
                  : authorId,
              diagnosedByName: dx.diagnosedByName.isNotEmpty
                  ? dx.diagnosedByName
                  : authorName,
              diagnosedByRole: dx.diagnosedByRole ?? authorRole,
            );
            final newId = await db.addDiagnosis(updatedModel);
            linkedIds.add(newId);
          }

          final baseFhxData =
              _fullHxExData ??
              FullHxExData(
                chiefComplaint: '',
                hpi: '',
                pastMedicalHistory: '',
                physicalExam: PhysicalExamData(generalAppearance: ''),
              );

          final fhxData = baseFhxData.copyWith(linkedDiagnosisIds: linkedIds);

          entry = ClinicalEntry(
            id: widget.existingEntry?.id ?? '',
            encounterId: widget.encounter.id,
            patientId: widget.patient.id,
            type: ClinicalEntryType.fullHxEx,
            authorId: authorId,
            authorName: authorName,
            authorRole: authorRole,
            authorDepartment: authorDept,
            createdAt: widget.existingEntry?.createdAt ?? DateTime.now(),
            fullHxEx: fhxData,
          );
          break;

        case ClinicalEntryType.diagnosis:
          entry = ClinicalEntry(
            id: widget.existingEntry?.id ?? '',
            encounterId: widget.encounter.id,
            patientId: widget.patient.id,
            type: ClinicalEntryType.diagnosis,
            authorId: authorId,
            authorName: authorName,
            authorRole: authorRole,
            authorDepartment: authorDept,
            createdAt: widget.existingEntry?.createdAt ?? DateTime.now(),
            diagnosis: DiagnosisData(
              diagnosisName: _diagNameCtrl.text.trim(),
              icd10Code: _icd10Ctrl.text.trim().isNotEmpty
                  ? _icd10Ctrl.text.trim()
                  : null,
              status: _diagStatus,
              priority: _diagPriority,
              notes: _diagNotesCtrl.text.trim().isNotEmpty
                  ? _diagNotesCtrl.text.trim()
                  : null,
            ),
          );
          break;

        case ClinicalEntryType.consultation:
          entry = ClinicalEntry(
            id: widget.existingEntry?.id ?? '',
            encounterId: widget.encounter.id,
            patientId: widget.patient.id,
            type: ClinicalEntryType.consultation,
            authorId: authorId,
            authorName: authorName,
            authorRole: authorRole,
            authorDepartment: authorDept,
            createdAt: widget.existingEntry?.createdAt ?? DateTime.now(),
            consultation: ConsultationData(
              specialty: _specialtyCtrl.text.trim(),
              consultantName: _consultantNameCtrl.text.trim(),
              reasonForConsultation: _reasonForConsultCtrl.text.trim(),
              assessment: _consultAssessmentCtrl.text.trim().isNotEmpty
                  ? _consultAssessmentCtrl.text.trim()
                  : null,
              recommendations: _recommendationsCtrl.text.trim().isNotEmpty
                  ? _recommendationsCtrl.text.trim()
                  : null,
              followUpRequired: _consultFollowUpRequired,
              followUpDetails:
                  _consultFollowUpDetailsCtrl.text.trim().isNotEmpty
                  ? _consultFollowUpDetailsCtrl.text.trim()
                  : null,
              status: _consultStatus,
            ),
          );
          break;

        case ClinicalEntryType.planOrders:
          entry = ClinicalEntry(
            id: widget.existingEntry?.id ?? '',
            encounterId: widget.encounter.id,
            patientId: widget.patient.id,
            type: ClinicalEntryType.planOrders,
            authorId: authorId,
            authorName: authorName,
            authorRole: authorRole,
            authorDepartment: authorDept,
            createdAt: widget.existingEntry?.createdAt ?? DateTime.now(),
            planOrders: widget.existingEntry?.planOrders ??
                PlanOrdersData(
                  investigations: InvestigationOrdersData(),
                  procedures: ProcedureOrdersData(),
                ),
          );
          break;

        case ClinicalEntryType.clinicalProgress:
          entry = ClinicalEntry(
            id: widget.existingEntry?.id ?? '',
            encounterId: widget.encounter.id,
            patientId: widget.patient.id,
            type: ClinicalEntryType.clinicalProgress,
            authorId: authorId,
            authorName: authorName,
            authorRole: authorRole,
            authorDepartment: authorDept,
            createdAt: widget.existingEntry?.createdAt ?? DateTime.now(),
            clinicalProgress: ClinicalProgressNoteData(
              subjective: _cpSubjectiveCtrl.text.trim(),
              objective: _cpObjectiveCtrl.text.trim(),
              assessment: _cpAssessmentCtrl.text.trim(),
              plan: _cpPlanCtrl.text.trim(),
              patientCondition: _cpPatientCondition,
            ),
          );
          break;

        case ClinicalEntryType.nurseProgress:
          entry = ClinicalEntry(
            id: widget.existingEntry?.id ?? '',
            encounterId: widget.encounter.id,
            patientId: widget.patient.id,
            type: ClinicalEntryType.nurseProgress,
            authorId: authorId,
            authorName: authorName,
            authorRole: authorRole,
            authorDepartment: authorDept,
            createdAt: widget.existingEntry?.createdAt ?? DateTime.now(),
            nurseProgress: NurseProgressNoteData(
              shift: _npShiftCtrl.text.trim(),
              nursingAssessment: _npNursingAssessmentCtrl.text.trim(),
              interventions: _npInterventionsCtrl.text.trim(),
              vitalSignsSummary: _npVitalsSummaryCtrl.text.trim().isNotEmpty
                  ? _npVitalsSummaryCtrl.text.trim()
                  : null,
              nursingPlanHandover: _npHandoverCtrl.text.trim(),
              patientCondition: _npPatientCondition,
            ),
          );
          break;

        case ClinicalEntryType.genericNote:
          entry = ClinicalEntry(
            id: widget.existingEntry?.id ?? '',
            encounterId: widget.encounter.id,
            patientId: widget.patient.id,
            type: ClinicalEntryType.genericNote,
            authorId: authorId,
            authorName: authorName,
            authorRole: authorRole,
            authorDepartment: authorDept,
            createdAt: widget.existingEntry?.createdAt ?? DateTime.now(),
            genericNote: GenericNoteData(
              title: _gnTitleCtrl.text.trim().isNotEmpty
                  ? _gnTitleCtrl.text.trim()
                  : 'Clinical Note',
              content: _gnContentCtrl.text.trim(),
              attachments: _gnAttachments,
              category: _gnCategory,
            ),
          );
          break;
      }

      // Dismiss dialog immediately for instant UI feedback
      if (mounted) {
        Navigator.of(context).pop();
      }

      if (widget.existingEntry == null) {
        await _patientCtrl.addClinicalEntry(entry);
      } else {
        await _patientCtrl.updateClinicalEntry(entry);
      }
    } catch (e) {
      AppToast.snackbar('Error', 'Failed to save entry: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final typeColor = widget.entryType.color;
    final isEdit = widget.existingEntry != null;

    final titleText = isEdit
        ? 'Edit ${widget.existingEntry!.entryTitle} (v${widget.existingEntry!.version})'
        : 'Add ${widget.entryType.displayName}';

    return Scaffold(
      backgroundColor: isDark
          ? const Color(0xFF0F172A)
          : const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
        elevation: 0.5,
        leading: IconButton(
          icon: const Icon(LucideIcons.arrowLeft),
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
          tooltip: 'Back',
        ),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: typeColor.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: Icon(widget.entryType.icon, color: typeColor, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    titleText,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                  ),
                  Text(
                    '${widget.patient.name} • Encounter #${widget.encounter.id}',
                    style: TextStyle(
                      fontSize: 12,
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
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: ElevatedButton.icon(
              onPressed: _isSaving ? null : _saveEntry,
              icon: _isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Icon(
                      isEdit ? LucideIcons.history : LucideIcons.check,
                      size: 16,
                    ),
              label: Text(isEdit ? 'Save New Version' : 'Save Entry'),
              style: ElevatedButton.styleFrom(
                backgroundColor: typeColor,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: widget.entryType == ClinicalEntryType.fullHxEx
                ? 1050
                : 850,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Card(
              elevation: isDark ? 0 : 1,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0),
                ),
              ),
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Form(
                  key: _formKey,
                  child: _buildFormContent(context, isDark),
                ),
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          border: Border(
            top: BorderSide(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
            ),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            OutlinedButton(
              onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: const Text('Cancel'),
            ),
            const SizedBox(width: 12),
            ElevatedButton.icon(
              onPressed: _isSaving ? null : _saveEntry,
              icon: _isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Icon(
                      isEdit ? LucideIcons.history : LucideIcons.check,
                      size: 18,
                    ),
              label: Text(isEdit ? 'Save New Version' : 'Save Entry'),
              style: ElevatedButton.styleFrom(
                backgroundColor: typeColor,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFormContent(BuildContext context, bool isDark) {
    switch (widget.entryType) {
      case ClinicalEntryType.initialAssessment:
        return _buildInitialAssessmentForm(context, isDark);
      case ClinicalEntryType.fullHxEx:
        return _buildFullHxExForm(context, isDark);
      case ClinicalEntryType.diagnosis:
        return _buildDiagnosisForm(context, isDark);
      case ClinicalEntryType.consultation:
        return _buildConsultationForm(context, isDark);
      case ClinicalEntryType.planOrders:
        return const SizedBox.shrink();
      case ClinicalEntryType.clinicalProgress:
        return _buildClinicalProgressForm(context, isDark);
      case ClinicalEntryType.nurseProgress:
        return _buildNurseProgressForm(context, isDark);
      case ClinicalEntryType.genericNote:
        return _buildGenericNoteForm(context, isDark);
    }
  }

  // --- INITIAL ASSESSMENT FORM BUILDER ---
  Widget _buildInitialAssessmentForm(BuildContext context, bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionTitle('1. Subjective History', LucideIcons.user),
        const SizedBox(height: 12),
        TextFormField(
          controller: _chiefComplaintCtrl,
          decoration: _inputDecoration(
            'Chief Complaint *',
            'Primary reason for visit',
            isDark,
          ),
          validator: (v) => v == null || v.trim().isEmpty
              ? 'Chief complaint is required'
              : null,
        ),
        const SizedBox(height: 14),
        TextFormField(
          controller: _hpiCtrl,
          maxLines: 3,
          decoration: _inputDecoration(
            'History of Present Illness (HPI) *',
            'Detailed onset, duration, characteristics',
            isDark,
          ),
          validator: (v) =>
              v == null || v.trim().isEmpty ? 'HPI is required' : null,
        ),
        const SizedBox(height: 14),
        TextFormField(
          controller: _pastHistoryCtrl,
          maxLines: 2,
          decoration: _inputDecoration(
            'Past Medical & Surgical History',
            'Previous conditions, surgeries, chronic illnesses',
            isDark,
          ),
        ),
        const SizedBox(height: 14),
        AllergySelectorWidget(controller: _allergiesCtrl, isDark: isDark),
        const SizedBox(height: 14),
        TextFormField(
          controller: _medicationsCtrl,
          decoration: _inputDecoration(
            'Current Home Medications',
            'e.g. Metformin 500mg, Lisinopril 10mg',
            isDark,
          ),
        ),

        const SizedBox(height: 24),
        _buildSectionTitle('2. Physical Examination', LucideIcons.stethoscope),
        const SizedBox(height: 12),
        TextFormField(
          controller: _generalAppearanceCtrl,
          decoration: _inputDecoration(
            'General Appearance *',
            'e.g. Well-nourished, distressed, pale, diaphoretic',
            isDark,
          ),
          validator: (v) => v == null || v.trim().isEmpty
              ? 'General appearance is required'
              : null,
        ),
        const SizedBox(height: 8),
        Text(
          'Quick Select General Appearance Descriptors:',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: _generalAppearanceOptions.map((option) {
            final currentText = _generalAppearanceCtrl.text.toLowerCase();
            final isSelected = currentText.contains(option.toLowerCase());
            return ChoiceChip(
              label: Text(
                option,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                  color: isSelected
                      ? Colors.white
                      : (isDark ? Colors.grey[300] : const Color(0xFF334155)),
                ),
              ),
              selected: isSelected,
              selectedColor: const Color(0xFF0D9488),
              backgroundColor: isDark
                  ? const Color(0xFF1E293B)
                  : const Color(0xFFF1F5F9),
              side: BorderSide(
                color: isSelected
                    ? const Color(0xFF0D9488)
                    : (isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFE2E8F0)),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              visualDensity: VisualDensity.compact,
              onSelected: (_) {
                setState(() {
                  _toggleGeneralAppearanceOption(option);
                });
              },
            );
          }).toList(),
        ),
        const SizedBox(height: 14),
        TextFormField(
          controller: _vitalsRefCtrl,
          decoration: _inputDecoration(
            'Vital Signs Reference',
            'Recorded vitals summary',
            isDark,
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'System-Based Examination',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: isDark ? Colors.grey[300] : const Color(0xFF334155),
          ),
        ),
        const SizedBox(height: 8),
        TextFormField(
          controller: _cardiovascularCtrl,
          decoration: _inputDecoration(
            'Cardiovascular System',
            'Heart sounds, pulse quality, peripheral perfusion',
            isDark,
          ),
        ),
        const SizedBox(height: 10),
        TextFormField(
          controller: _respiratoryCtrl,
          decoration: _inputDecoration(
            'Respiratory System',
            'Breath sounds, air entry, work of breathing',
            isDark,
          ),
        ),
        const SizedBox(height: 10),
        TextFormField(
          controller: _abdominalCtrl,
          decoration: _inputDecoration(
            'Abdominal System',
            'Soft, tenderness, organomegaly, bowel sounds',
            isDark,
          ),
        ),
        const SizedBox(height: 10),
        TextFormField(
          controller: _neurologicalCtrl,
          decoration: _inputDecoration(
            'Neurological System',
            'GCS/AVPU, cranial nerves, motor, sensory',
            isDark,
          ),
        ),
        const SizedBox(height: 10),
        TextFormField(
          controller: _otherSystemCtrl,
          decoration: _inputDecoration(
            'Other Systems (ENT, Musculoskeletal, Skin)',
            'Additional findings',
            isDark,
          ),
        ),

        const SizedBox(height: 24),
        _buildSectionTitle(
          '3. Clinical Impression & Differential',
          LucideIcons.brain,
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _initialImpressionCtrl,
          maxLines: 2,
          decoration: _inputDecoration(
            'Initial Clinical Impression',
            'Primary physician diagnostic impression',
            isDark,
          ),
        ),
        const SizedBox(height: 14),
        TextFormField(
          controller: _differentialDiagCtrl,
          maxLines: 2,
          decoration: _inputDecoration(
            'Differential Diagnosis',
            'List potential alternate diagnoses',
            isDark,
          ),
        ),
      ],
    );
  }

  // --- FULL HX & EX FORM BUILDER — delegates to FullHxExFormWidget ---
  Widget _buildFullHxExForm(BuildContext context, bool isDark) {
    return FullHxExFormWidget(
      encounter: widget.encounter,
      patient: widget.patient,
      initialData: widget.existingEntry?.fullHxEx,
      onDataChanged: (data) {
        _fullHxExData = data;
      },
      onPendingDiagnosesChanged: (diagnoses) {
        _pendingFullHxExDiagnoses = diagnoses;
      },
    );
  }

  // --- DIAGNOSIS FORM BUILDER ---
  Widget _buildDiagnosisForm(BuildContext context, bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextFormField(
          controller: _diagNameCtrl,
          decoration: _inputDecoration(
            'Diagnosis Name *',
            'e.g. Acute Appendicitis, Type II Diabetes',
            isDark,
          ),
          validator: (v) => v == null || v.trim().isEmpty
              ? 'Diagnosis name is required'
              : null,
        ),
        const SizedBox(height: 14),
        TextFormField(
          controller: _icd10Ctrl,
          decoration: _inputDecoration(
            'ICD-10 Code (Optional)',
            'e.g. K35.80, E11.9',
            isDark,
          ),
        ),
        const SizedBox(height: 18),

        Text(
          'Diagnosis Status *',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: isDark ? Colors.grey[300] : const Color(0xFF334155),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: DiagnosisStatus.values.map((status) {
            final isSelected = _diagStatus == status;
            return Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _diagStatus = status),
                child: Container(
                  margin: const EdgeInsets.only(right: 8),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? status.color.withValues(alpha: isDark ? 0.3 : 0.15)
                        : (isDark
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFF1F5F9)),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isSelected
                          ? status.color
                          : (isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFCBD5E1)),
                      width: isSelected ? 2 : 1,
                    ),
                  ),
                  child: Center(
                    child: Text(
                      status.displayName,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: isSelected
                            ? FontWeight.bold
                            : FontWeight.w500,
                        color: isSelected
                            ? status.color
                            : (isDark ? Colors.white : Colors.black87),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),

        const SizedBox(height: 18),
        Text(
          'Priority *',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: isDark ? Colors.grey[300] : const Color(0xFF334155),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: DiagnosisPriority.values.map((priority) {
            final isSelected = _diagPriority == priority;
            return Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _diagPriority = priority),
                child: Container(
                  margin: const EdgeInsets.only(right: 8),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? const Color(
                            0xFF6366F1,
                          ).withValues(alpha: isDark ? 0.3 : 0.15)
                        : (isDark
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFF1F5F9)),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isSelected
                          ? const Color(0xFF6366F1)
                          : (isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFCBD5E1)),
                      width: isSelected ? 2 : 1,
                    ),
                  ),
                  child: Center(
                    child: Text(
                      priority.displayName,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: isSelected
                            ? FontWeight.bold
                            : FontWeight.w500,
                        color: isSelected
                            ? const Color(0xFF6366F1)
                            : (isDark ? Colors.white : Colors.black87),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),

        const SizedBox(height: 18),
        TextFormField(
          controller: _diagNotesCtrl,
          maxLines: 3,
          decoration: _inputDecoration(
            'Diagnostic Clinical Notes',
            'Supporting details, staging, or etiology notes',
            isDark,
          ),
        ),
      ],
    );
  }

  // --- CONSULTATION FORM BUILDER ---
  Widget _buildConsultationForm(BuildContext context, bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextFormField(
                controller: _specialtyCtrl,
                decoration: _inputDecoration(
                  'Consult Specialty *',
                  'e.g. General Surgery, Cardiology',
                  isDark,
                ),
                validator: (v) => v == null || v.trim().isEmpty
                    ? 'Specialty is required'
                    : null,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextFormField(
                controller: _consultantNameCtrl,
                decoration: _inputDecoration(
                  'Consultant Name *',
                  'e.g. Dr. Ahmad',
                  isDark,
                ),
                validator: (v) => v == null || v.trim().isEmpty
                    ? 'Consultant name is required'
                    : null,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        TextFormField(
          controller: _reasonForConsultCtrl,
          maxLines: 2,
          decoration: _inputDecoration(
            'Reason for Consultation *',
            'Clinical query and purpose of consult',
            isDark,
          ),
          validator: (v) =>
              v == null || v.trim().isEmpty ? 'Reason is required' : null,
        ),
        const SizedBox(height: 18),

        Text(
          'Consultation Status *',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: isDark ? Colors.grey[300] : const Color(0xFF334155),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: ConsultationStatus.values.map((status) {
            final isSelected = _consultStatus == status;
            return Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _consultStatus = status),
                child: Container(
                  margin: const EdgeInsets.only(right: 8),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? status.color.withValues(alpha: isDark ? 0.3 : 0.15)
                        : (isDark
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFF1F5F9)),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isSelected
                          ? status.color
                          : (isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFCBD5E1)),
                      width: isSelected ? 2 : 1,
                    ),
                  ),
                  child: Center(
                    child: Text(
                      status.displayName,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: isSelected
                            ? FontWeight.bold
                            : FontWeight.w500,
                        color: isSelected
                            ? status.color
                            : (isDark ? Colors.white : Colors.black87),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),

        const SizedBox(height: 18),
        TextFormField(
          controller: _consultAssessmentCtrl,
          maxLines: 2,
          decoration: _inputDecoration(
            'Consultant Assessment',
            'Consultant clinical findings and impression',
            isDark,
          ),
        ),
        const SizedBox(height: 14),
        TextFormField(
          controller: _recommendationsCtrl,
          maxLines: 2,
          decoration: _inputDecoration(
            'Recommendations',
            'Recommended management, investigations, procedures',
            isDark,
          ),
        ),
        const SizedBox(height: 14),

        SwitchListTile(
          value: _consultFollowUpRequired,
          onChanged: (val) => setState(() => _consultFollowUpRequired = val),
          title: const Text('Follow-up Required by Consultant'),
          subtitle: const Text('Check if specialist will re-evaluate patient'),
          contentPadding: EdgeInsets.zero,
        ),
        if (_consultFollowUpRequired) ...[
          const SizedBox(height: 8),
          TextFormField(
            controller: _consultFollowUpDetailsCtrl,
            decoration: _inputDecoration(
              'Follow-up Details',
              'e.g. Re-evaluate post-op in morning rounds',
              isDark,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSectionTitle(String title, IconData icon) {
    return Row(
      children: [
        Icon(icon, size: 18, color: widget.entryType.color),
        const SizedBox(width: 8),
        Text(
          title,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.bold,
            color: widget.entryType.color,
          ),
        ),
      ],
    );
  }

  // --- CLINICAL PROGRESS NOTE FORM BUILDER ---
  Widget _buildClinicalProgressForm(BuildContext context, bool isDark) {
    const cpConditions = [
      'Stable',
      'Improving',
      'Guarded',
      'Critical',
      'Deteriorating',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Overall Patient Condition / Status
        _buildSectionTitle('Overall Patient Condition', LucideIcons.activity),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: cpConditions.map((cond) {
            final isSelected = _cpPatientCondition == cond;
            return ChoiceChip(
              label: Text(cond),
              selected: isSelected,
              selectedColor: const Color(0xFF3B82F6).withValues(alpha: 0.2),
              side: BorderSide(
                color: isSelected
                    ? const Color(0xFF3B82F6)
                    : (isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFE2E8F0)),
              ),
              labelStyle: TextStyle(
                color: isSelected
                    ? const Color(0xFF3B82F6)
                    : (isDark ? Colors.white : const Color(0xFF0F172A)),
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
              ),
              onSelected: (val) {
                if (val) setState(() => _cpPatientCondition = cond);
              },
            );
          }).toList(),
        ),
        const SizedBox(height: 20),

        // Subjective (S)
        _buildSectionTitle(
          '1. Subjective (S) - Patient Complaints & Interval History',
          LucideIcons.userCheck,
        ),
        const SizedBox(height: 8),
        TextFormField(
          controller: _cpSubjectiveCtrl,
          maxLines: 3,
          decoration: _inputDecoration(
            'Subjective Notes *',
            'Patient symptoms, progress report, overnight developments, pain rating...',
            isDark,
          ),
          validator: (v) => v == null || v.trim().isEmpty
              ? 'Subjective note is required'
              : null,
        ),
        const SizedBox(height: 8),
        _buildQuickChips([
          'Patient reports feeling better',
          'Denies acute pain',
          'Mild pain controlled by medication',
          'Tolerating oral fluids',
          'Nausea / vomiting resolved',
        ], _cpSubjectiveCtrl),
        const SizedBox(height: 20),

        // Objective (O)
        _buildSectionTitle(
          '2. Objective (O) - Physical Exam, Vitals & Lab/Rad Findings',
          LucideIcons.stethoscope,
        ),
        const SizedBox(height: 8),
        TextFormField(
          controller: _cpObjectiveCtrl,
          maxLines: 3,
          decoration: _inputDecoration(
            'Objective Notes *',
            'Physical exam findings, current vitals, lab & radiology results review...',
            isDark,
          ),
          validator: (v) => v == null || v.trim().isEmpty
              ? 'Objective note is required'
              : null,
        ),
        const SizedBox(height: 8),
        _buildQuickChips([
          'Vitals stable',
          'Afebrile',
          'Chest clear to auscultation',
          'Abdomen soft, non-tender',
          'Surgical wound clean and dry',
        ], _cpObjectiveCtrl),
        const SizedBox(height: 20),

        // Assessment (A)
        _buildSectionTitle(
          '3. Assessment (A) - Clinical Evaluation & Progress Status',
          LucideIcons.brain,
        ),
        const SizedBox(height: 8),
        TextFormField(
          controller: _cpAssessmentCtrl,
          maxLines: 3,
          decoration: _inputDecoration(
            'Assessment *',
            'Clinical impression, diagnosis response, disease progression...',
            isDark,
          ),
          validator: (v) =>
              v == null || v.trim().isEmpty ? 'Assessment is required' : null,
        ),
        const SizedBox(height: 8),
        _buildQuickChips([
          'Condition improving as expected',
          'Stable on current medical management',
          'Post-operative recovery progressing smoothly',
          'Infection responding to IV antibiotics',
        ], _cpAssessmentCtrl),
        const SizedBox(height: 20),

        // Plan (P)
        _buildSectionTitle(
          '4. Plan (P) - Updated Management, Orders & Disposition',
          LucideIcons.clipboardList,
        ),
        const SizedBox(height: 8),
        TextFormField(
          controller: _cpPlanCtrl,
          maxLines: 3,
          decoration: _inputDecoration(
            'Plan *',
            'Medication adjustments, pending investigations, care goals, discharge timeline...',
            isDark,
          ),
          validator: (v) =>
              v == null || v.trim().isEmpty ? 'Plan is required' : null,
        ),
        const SizedBox(height: 8),
        _buildQuickChips([
          'Continue current medication regimen',
          'Taper IV antibiotics to oral',
          'Repeat CBC in morning',
          'Plan for discharge in 24-48 hours',
        ], _cpPlanCtrl),
      ],
    );
  }

  // --- NURSE PROGRESS NOTE FORM BUILDER ---
  Widget _buildNurseProgressForm(BuildContext context, bool isDark) {
    const shifts = ['Morning Shift', 'Evening Shift', 'Night Shift'];
    const npConditions = ['Stable', 'Satisfactory', 'Unstable', 'Critical'];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Shift & Patient Condition
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildSectionTitle('Duty Shift', LucideIcons.clock),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: shifts.map((s) {
                      final isSelected = _npShiftCtrl.text == s;
                      return ChoiceChip(
                        label: Text(s, style: const TextStyle(fontSize: 12)),
                        selected: isSelected,
                        selectedColor: const Color(
                          0xFFEC4899,
                        ).withValues(alpha: 0.2),
                        side: BorderSide(
                          color: isSelected
                              ? const Color(0xFFEC4899)
                              : (isDark
                                    ? const Color(0xFF334155)
                                    : const Color(0xFFE2E8F0)),
                        ),
                        labelStyle: TextStyle(
                          color: isSelected
                              ? const Color(0xFFEC4899)
                              : (isDark
                                    ? Colors.white
                                    : const Color(0xFF0F172A)),
                          fontWeight: isSelected
                              ? FontWeight.bold
                              : FontWeight.normal,
                        ),
                        onSelected: (val) {
                          if (val) setState(() => _npShiftCtrl.text = s);
                        },
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildSectionTitle('Patient Condition', LucideIcons.activity),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: npConditions.map((cond) {
                      final isSelected = _npPatientCondition == cond;
                      return ChoiceChip(
                        label: Text(cond, style: const TextStyle(fontSize: 12)),
                        selected: isSelected,
                        selectedColor: const Color(
                          0xFFEC4899,
                        ).withValues(alpha: 0.2),
                        side: BorderSide(
                          color: isSelected
                              ? const Color(0xFFEC4899)
                              : (isDark
                                    ? const Color(0xFF334155)
                                    : const Color(0xFFE2E8F0)),
                        ),
                        labelStyle: TextStyle(
                          color: isSelected
                              ? const Color(0xFFEC4899)
                              : (isDark
                                    ? Colors.white
                                    : const Color(0xFF0F172A)),
                          fontWeight: isSelected
                              ? FontWeight.bold
                              : FontWeight.normal,
                        ),
                        onSelected: (val) {
                          if (val) setState(() => _npPatientCondition = cond);
                        },
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),

        // Nursing Assessment
        _buildSectionTitle(
          '1. Nursing Assessment & Status',
          LucideIcons.userCheck,
        ),
        const SizedBox(height: 8),
        TextFormField(
          controller: _npNursingAssessmentCtrl,
          maxLines: 3,
          decoration: _inputDecoration(
            'Nursing Assessment *',
            'Mental status, pain level (0-10), mobility, skin condition, oral intake...',
            isDark,
          ),
          validator: (v) => v == null || v.trim().isEmpty
              ? 'Nursing assessment is required'
              : null,
        ),
        const SizedBox(height: 8),
        _buildQuickChips([
          'Alert & Oriented x3',
          'Pain score 2/10 (Mild)',
          'Pain score 5/10 (Moderate)',
          'Ambulating with assistance',
          'Tolerating oral diet',
        ], _npNursingAssessmentCtrl),
        const SizedBox(height: 20),

        // Interventions & Care Provided
        _buildSectionTitle(
          '2. Nursing Care & Interventions Performed',
          LucideIcons.heartPulse,
        ),
        const SizedBox(height: 8),
        TextFormField(
          controller: _npInterventionsCtrl,
          maxLines: 3,
          decoration: _inputDecoration(
            'Care & Interventions *',
            'Wound dressing, IV line maintenance, medications administered, hygiene, drain care...',
            isDark,
          ),
          validator: (v) => v == null || v.trim().isEmpty
              ? 'Interventions record is required'
              : null,
        ),
        const SizedBox(height: 8),
        _buildQuickChips([
          'Wound dressing changed under aseptic technique',
          'IV line patent, site clean without redness',
          'Medications administered as per MAR',
          'Foley catheter & bag care completed',
          'Positioned q2h, skin intact',
        ], _npInterventionsCtrl),
        const SizedBox(height: 20),

        // Vital Signs & Intake / Output Summary
        _buildSectionTitle(
          '3. Vital Signs & Intake / Output Summary',
          LucideIcons.stethoscope,
        ),
        const SizedBox(height: 8),
        TextFormField(
          controller: _npVitalsSummaryCtrl,
          maxLines: 2,
          decoration: _inputDecoration(
            'Vitals & I/O Summary',
            'Summary of shift vitals, fluid intake (mL) & urine/drain output (mL)',
            isDark,
          ),
        ),
        const SizedBox(height: 20),

        // Nursing Plan & Handover
        _buildSectionTitle(
          '4. Shift Handover Notes & Care Plan',
          LucideIcons.clipboardCheck,
        ),
        const SizedBox(height: 8),
        TextFormField(
          controller: _npHandoverCtrl,
          maxLines: 3,
          decoration: _inputDecoration(
            'Shift Handover Notes *',
            'Precautions, pending nursing tasks, alerts for next shift team...',
            isDark,
          ),
          validator: (v) => v == null || v.trim().isEmpty
              ? 'Handover notes are required'
              : null,
        ),
        const SizedBox(height: 8),
        _buildQuickChips([
          'Fall risk precautions in place',
          'NPO after midnight for surgery',
          'Monitor urine output q2h',
          'Strict intake & output monitoring',
        ], _npHandoverCtrl),
      ],
    );
  }

  // --- GENERIC NOTE FORM BUILDER ---
  Widget _buildGenericNoteForm(BuildContext context, bool isDark) {
    const categories = [
      'General Note',
      'External Record / Document',
      'Administrative Note',
      'Social Work Note',
      'Special Instruction',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Category Selection Chips
        _buildSectionTitle('Note Category', LucideIcons.tag),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: categories.map((cat) {
            final isSelected = _gnCategory == cat;
            return ChoiceChip(
              label: Text(cat),
              selected: isSelected,
              selectedColor: const Color(0xFFF59E0B).withValues(alpha: 0.2),
              side: BorderSide(
                color: isSelected
                    ? const Color(0xFFF59E0B)
                    : (isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFE2E8F0)),
              ),
              labelStyle: TextStyle(
                color: isSelected
                    ? const Color(0xFFF59E0B)
                    : (isDark ? Colors.white : const Color(0xFF0F172A)),
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
              ),
              onSelected: (val) {
                if (val) setState(() => _gnCategory = cat);
              },
            );
          }).toList(),
        ),
        const SizedBox(height: 20),

        // Title Input
        _buildSectionTitle('Note Title', LucideIcons.heading),
        const SizedBox(height: 8),
        TextFormField(
          controller: _gnTitleCtrl,
          decoration: _inputDecoration(
            'Note Title',
            'e.g. Discharged Summary from Foreign Hospital / MDT Meeting Notes',
            isDark,
          ),
        ),
        const SizedBox(height: 20),

        // Note Content (Body) Textarea
        _buildSectionTitle('Note Content *', LucideIcons.fileText),
        const SizedBox(height: 8),
        TextFormField(
          controller: _gnContentCtrl,
          maxLines: 5,
          decoration: _inputDecoration(
            'Note Details & Clinical Narrative *',
            'Write the full note details here...',
            isDark,
          ),
          validator: (v) =>
              v == null || v.trim().isEmpty ? 'Note content is required' : null,
        ),
        const SizedBox(height: 24),

        // Attachments Section
        AttachmentSection(
          attachments: _gnAttachments,
          title: 'Note Attachments & Documents',
          isEditable: true,
          onAttachmentsChanged: (updated) {
            setState(() {
              _gnAttachments = updated;
            });
          },
        ),
      ],
    );
  }

  Widget _buildQuickChips(
    List<String> options,
    TextEditingController controller,
  ) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: options.map((opt) {
        return ActionChip(
          label: Text(opt, style: const TextStyle(fontSize: 11)),
          padding: EdgeInsets.zero,
          visualDensity: VisualDensity.compact,
          onPressed: () {
            final current = controller.text.trim();
            if (current.isEmpty) {
              controller.text = opt;
            } else {
              controller.text = '$current. $opt';
            }
          },
        );
      }).toList(),
    );
  }

  InputDecoration _inputDecoration(String label, String hint, bool isDark) {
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
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    );
  }
}
