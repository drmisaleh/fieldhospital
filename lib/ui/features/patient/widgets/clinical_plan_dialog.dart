import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:board_datetime_picker/board_datetime_picker.dart';
import '../../../../data/models/clinical_plan_model.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/services/clinical_plan_templates.dart';
import '../../../../data/services/database_service.dart';
import '../../auth/controllers/auth_controller.dart';
import '../controllers/medication_controller.dart';
import 'medication_action_dialogs.dart';
import 'unified_medication_form_dialog.dart';
import 'medication_action_trail_widget.dart';


class ClinicalPlanDialog extends StatefulWidget {
  final String patientId;
  final String encounterId;
  final Patient? patient;
  final ClinicalService? encounter;
  final List<String> activeDiagnoses;
  final bool isErEncounter;
  final ActionCategory initialCategory;

  const ClinicalPlanDialog({
    super.key,
    required this.patientId,
    required this.encounterId,
    this.patient,
    this.encounter,
    this.activeDiagnoses = const [],
    this.isErEncounter = false,
    this.initialCategory = ActionCategory.laboratory,
  });

  static Future<bool?> show(
    BuildContext context, {
    required String patientId,
    required String encounterId,
    Patient? patient,
    ClinicalService? encounter,
    List<String> activeDiagnoses = const [],
    bool isErEncounter = false,
    ActionCategory initialCategory = ActionCategory.laboratory,
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900, maxHeight: 850),
          child: ClinicalPlanDialog(
            patientId: patientId,
            encounterId: encounterId,
            patient: patient,
            encounter: encounter,
            activeDiagnoses: activeDiagnoses,
            isErEncounter: isErEncounter,
            initialCategory: initialCategory,
          ),
        ),
      ),
    );
  }

  @override
  State<ClinicalPlanDialog> createState() => _ClinicalPlanDialogState();
}

class _ClinicalPlanDialogState extends State<ClinicalPlanDialog> {
  final _titleController = TextEditingController();
  final _narrativeController = TextEditingController();
  PlanType _selectedPlanType = PlanType.initialManagement;
  bool _isSaving = false;
  bool _isNarrativeCustomized = false;

  final List<ClinicalAction> _stagedActions = [];
  ActionCategory _selectedCategory = ActionCategory.laboratory;

  // Lab form controllers
  final List<String> _selectedLabTests = [];
  final _customLabTestController = TextEditingController();
  final _labNotesController = TextEditingController();
  ActionPriority _labPriority = ActionPriority.routine;

  // Imaging form controllers
  String _imagingModality = 'X-ray';
  final _imagingBodySiteController = TextEditingController(text: 'Chest');
  final _imagingIndicationController = TextEditingController();
  bool _imagingContrast = false;
  ActionPriority _imagingPriority = ActionPriority.routine;

  // Medication form controllers
  final _medSearchController = TextEditingController();
  final _medNameController = TextEditingController(text: 'Ceftriaxone');
  final _medDoseController = TextEditingController(text: '2');
  final _medUnitController = TextEditingController(text: 'g');
  final _medRouteController = TextEditingController(text: 'IV');
  final _medFreqController = TextEditingController(text: 'Q24H');
  final _medDurationController = TextEditingController(text: '7 days');
  final _medIndicationController = TextEditingController();
  final _medInstructionsController = TextEditingController();

  final _medMinIntervalController = TextEditingController(text: '240');
  final _medMaxDailyDoseController = TextEditingController(text: '4 g / 24 hours');
  final _medRateController = TextEditingController(text: '10 mL/hr');
  final _medConcentrationController = TextEditingController(text: '100 units / 100 mL NS');
  final _medAdjustmentsController = TextEditingController();
  final _medMonitoringController = TextEditingController(text: 'Check vitals q4h');

  // Procedure form controllers
  final _procNameController = TextEditingController();
  final _procIndicationController = TextEditingController();
  bool _procConsent = false;
  final ActionPriority _procPriority = ActionPriority.routine;

  // Bedside form controllers
  final _bedsideNameController = TextEditingController();
  final _bedsideInstructionsController = TextEditingController();
  final ActionPriority _bedsidePriority = ActionPriority.routine;

  // Consult form controllers
  String _consultSpecialty = 'General Surgery';
  final _consultReasonController = TextEditingController();
  final String _consultUrgency = 'routine';

  // Surgery inline form controllers & state
  final _surgeryProcedureController = TextEditingController();
  final _surgerySurgeonController = TextEditingController();
  final _surgeryAssistantController = TextEditingController();
  final _surgeryAnesthesiaDoctorController = TextEditingController();
  final _surgeryPreOpDiagController = TextEditingController();
  final _surgeryNotesController = TextEditingController();
  String _surgeryRoom = 'OT 1 (Main)';
  String _surgeryAnesthesiaType = 'General Anesthesia';
  ActionPriority _surgeryPriority = ActionPriority.urgent;
  DateTime _surgeryScheduledDate = DateTime.now().add(const Duration(hours: 2));
  bool _surgeryConsentObtained = false;
  bool _surgeryIsTimeTBD = false;
  String? _editingSurgeryId;
  String? _leadSurgeonId;
  String? _assistantSurgeonId;
  String? _anesthesiaDoctorId;

  void _editStagedSurgery(SurgeryActionOrder surg) {
    setState(() {
      _selectedCategory = ActionCategory.surgery;
      _editingSurgeryId = surg.id;
      _surgeryProcedureController.text = surg.procedureName;
      _surgerySurgeonController.text = surg.operatingSurgeon ?? '';
      _leadSurgeonId = surg.operativeReport?.primarySurgeonId;
      _surgeryAssistantController.text = surg.assistantSurgeon ?? '';
      _assistantSurgeonId = surg.operativeReport?.assistantSurgeonId;
      _surgeryAnesthesiaDoctorController.text = surg.anesthesiaDoctor ?? '';
      _anesthesiaDoctorId = surg.anesthesiaRecord?.providerId;
      _surgeryPreOpDiagController.text = surg.preOpDiagnosis ?? '';
      _surgeryNotesController.text = surg.surgicalNotes ?? '';
      if (surg.operatingRoom != null && surg.operatingRoom!.isNotEmpty) {
        _surgeryRoom = surg.operatingRoom!;
      }
      if (surg.anesthesiaType != null && surg.anesthesiaType!.isNotEmpty) {
        _surgeryAnesthesiaType = surg.anesthesiaType!;
      }
      _surgeryPriority = surg.priority;
      _surgeryScheduledDate = surg.preferredDate ?? DateTime.now();
      _surgeryIsTimeTBD = surg.isTimeTBD;
      _surgeryConsentObtained = surg.consentObtained;
    });
  }

  // Monitoring form controllers
  final _monParamController = TextEditingController(text: 'Vital Signs');
  final _monFreqController = TextEditingController(text: 'q4h');

  // Nursing form controllers
  final _nursingInstructionController = TextEditingController(text: 'NPO');
  final _nursingNotesController = TextEditingController();

  // Follow up form controllers
  final _followUpTitleController = TextEditingController();
  DateTime? _followUpTargetDate;

  // Disposition form controllers
  String _dispositionType = 'Admit';
  final _dispositionDestinationController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _selectedCategory = widget.initialCategory;
    _titleController.text = _selectedPlanType.displayName;
    if (Get.isRegistered<AuthController>()) {
      final user = Get.find<AuthController>().user.value;
      if (user != null && user.name.isNotEmpty) {
        _surgerySurgeonController.text = user.name;
        _leadSurgeonId = user.uid;
      }
    }
    if (widget.activeDiagnoses.isNotEmpty) {
      _surgeryPreOpDiagController.text = widget.activeDiagnoses.first;
    }
    if (widget.isErEncounter) {
      _medFreqController.text = 'STAT';
      _labPriority = ActionPriority.stat;
      _imagingPriority = ActionPriority.stat;
      _surgeryPriority = ActionPriority.stat;
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _narrativeController.dispose();
    _customLabTestController.dispose();
    _labNotesController.dispose();
    _imagingBodySiteController.dispose();
    _imagingIndicationController.dispose();
    _medSearchController.dispose();
    _medNameController.dispose();
    _medDoseController.dispose();
    _medUnitController.dispose();
    _medRouteController.dispose();
    _medFreqController.dispose();
    _medDurationController.dispose();
    _medIndicationController.dispose();
    _medInstructionsController.dispose();
    _medMinIntervalController.dispose();
    _medMaxDailyDoseController.dispose();
    _medRateController.dispose();
    _medConcentrationController.dispose();
    _medAdjustmentsController.dispose();
    _medMonitoringController.dispose();
    _procNameController.dispose();
    _procIndicationController.dispose();
    _bedsideNameController.dispose();
    _bedsideInstructionsController.dispose();
    _consultReasonController.dispose();
    _monParamController.dispose();
    _monFreqController.dispose();
    _nursingInstructionController.dispose();
    _nursingNotesController.dispose();
    _followUpTitleController.dispose();
    _dispositionDestinationController.dispose();
    _surgeryProcedureController.dispose();
    _surgerySurgeonController.dispose();
    _surgeryAssistantController.dispose();
    _surgeryAnesthesiaDoctorController.dispose();
    _surgeryPreOpDiagController.dispose();
    _surgeryNotesController.dispose();
    super.dispose();
  }

  MedicationController _getMedController() {
    final medController = Get.isRegistered<MedicationController>()
        ? Get.find<MedicationController>()
        : Get.put(MedicationController());
    medController.bindEncounter(
      patientId: widget.patientId,
      encounterId: widget.encounterId,
    );
    return medController;
  }

  void _openStartMedicationAction() {
    showDialog(
      context: context,
      builder: (ctx) => UnifiedMedicationFormDialog(
        patientId: widget.patientId,
        encounterId: widget.encounterId,
        planId: '',
        isErEncounter: widget.isErEncounter,
        mode: UnifiedMedicationFormMode.start,
        onSubmit: (order, {changes, adjustmentReason}) {
          setState(() {
            _stagedActions.add(MedicationActionOrder.fromMedicationOrder(order));
            _updateGeneratedNarrative();
          });
          Get.snackbar(
            'Medication Action Staged',
            'START: ${order.formattedRegimen} staged in clinical plan.',
            backgroundColor: const Color(0xFF065F46),
            colorText: Colors.white,
          );
        },
      ),
    );
  }

  void _openAdjustMedicationAction() {
    final medController = _getMedController();
    final activeOrders = medController.orders
        .where((o) => o.status == MedicationOrderStatus.active)
        .toList();

    showDialog(
      context: context,
      builder: (ctx) => SelectMedicationToAdjustDialog(
        activeOrders: activeOrders,
        onSelected: (selectedOrder) {
          showDialog(
            context: context,
            builder: (ctx2) => UnifiedMedicationFormDialog(
              patientId: widget.patientId,
              encounterId: widget.encounterId,
              planId: '',
              isErEncounter: widget.isErEncounter,
              mode: UnifiedMedicationFormMode.adjust,
              originalOrder: selectedOrder,
              onSubmit: (newOrder, {changes, adjustmentReason}) {
                setState(() {
                  final action = MedicationActionOrder(
                    id: selectedOrder.id,
                    patientId: widget.patientId,
                    encounterId: widget.encounterId,
                    planId: '',
                    diagnosisId: newOrder.diagnosisId,
                    requestedBy: 'Clinician',
                    createdAt: DateTime.now(),
                    updatedAt: DateTime.now(),
                    priority: newOrder.priority,
                    orderType: 'adjust',
                    medication: newOrder.medicationName,
                    dose: '${newOrder.dose} ${newOrder.unit}'.trim(),
                    route: newOrder.route,
                    frequency: newOrder.frequency,
                    duration: newOrder.duration,
                    indication: adjustmentReason ?? 'Adjusted regimen',
                    originPlanId: selectedOrder.planId,
                    originStartedAt: selectedOrder.startAt,
                    originStartedBy: 'Clinician',
                    actionReason: adjustmentReason,
                    actionChanges: changes,
                    underlyingOrder: newOrder,
                  );
                  _stagedActions.add(action);
                  _updateGeneratedNarrative();
                });
                Get.snackbar(
                  'Medication Action Staged',
                  'ADJUST: ${newOrder.medicationName} (v${newOrder.version}) staged in clinical plan.',
                  backgroundColor: Colors.amber.shade800,
                  colorText: Colors.white,
                );
              },
            ),
          );
        },
      ),
    );
  }

  void _openHoldMedicationAction() {
    final medController = _getMedController();
    final activeOrders = medController.orders
        .where((o) => o.status == MedicationOrderStatus.active)
        .toList();

    showDialog(
      context: context,
      builder: (ctx) => HoldMedicationDialog(
        activeOrders: activeOrders,
        onHoldConfirmed: (order, clinicianName, clinicianId, reason, instructions) {
          setState(() {
            final action = MedicationActionOrder(
              id: order.id,
              patientId: widget.patientId,
              encounterId: widget.encounterId,
              planId: '',
              diagnosisId: order.diagnosisId,
              requestedBy: clinicianName,
              requestedById: clinicianId,
              createdAt: DateTime.now(),
              updatedAt: DateTime.now(),
              priority: order.priority,
              orderType: 'hold',
              medication: order.medicationName,
              dose: '${order.dose} ${order.unit}'.trim(),
              route: order.route,
              frequency: order.frequency,
              duration: order.duration,
              indication: 'Hold Reason: ${reason ?? "Placed on hold"} ${instructions ?? ""}'.trim(),
              originPlanId: order.planId,
              originStartedAt: order.startAt,
              originStartedBy: clinicianName,
              actionReason: reason,
              underlyingOrder: order,
            );
            _stagedActions.add(action);
            _updateGeneratedNarrative();
          });
          Get.snackbar(
            'Medication Action Staged',
            'HOLD: ${order.medicationName} staged for HOLD in clinical plan.',
            backgroundColor: const Color(0xFFD97706),
            colorText: Colors.white,
          );
        },
      ),
    );
  }

  void _openResumeMedicationAction() {
    final medController = _getMedController();
    final heldOrders = medController.orders
        .where((o) => o.status == MedicationOrderStatus.onHold)
        .toList();

    showDialog(
      context: context,
      builder: (ctx) => ResumeMedicationDialog(
        heldOrders: heldOrders,
        onResumeConfirmed: (order, clinicianName, clinicianId, notes) {
          setState(() {
            final action = MedicationActionOrder(
              id: order.id,
              patientId: widget.patientId,
              encounterId: widget.encounterId,
              planId: '',
              diagnosisId: order.diagnosisId,
              requestedBy: clinicianName,
              requestedById: clinicianId,
              createdAt: DateTime.now(),
              updatedAt: DateTime.now(),
              priority: order.priority,
              orderType: 'resume',
              medication: order.medicationName,
              dose: '${order.dose} ${order.unit}'.trim(),
              route: order.route,
              frequency: order.frequency,
              duration: order.duration,
              indication: 'Resume Notes: ${notes ?? "Resumed"}'.trim(),
              originPlanId: order.planId,
              originStartedAt: order.startAt,
              originStartedBy: clinicianName,
              actionReason: notes,
              underlyingOrder: order,
            );
            _stagedActions.add(action);
            _updateGeneratedNarrative();
          });
          Get.snackbar(
            'Medication Action Staged',
            'RESUME: ${order.medicationName} staged for RESUME in clinical plan.',
            backgroundColor: const Color(0xFF059669),
            colorText: Colors.white,
          );
        },
      ),
    );
  }

  void _openStopMedicationAction() {
    final medController = _getMedController();
    final activeOrHeldOrders = medController.orders
        .where((o) => o.status == MedicationOrderStatus.active || o.status == MedicationOrderStatus.onHold)
        .toList();

    showDialog(
      context: context,
      builder: (ctx) => StopMedicationDialog(
        activeOrders: activeOrHeldOrders,
        onStopConfirmed: (order, clinicianName, clinicianId, reason) {
          setState(() {
            final action = MedicationActionOrder(
              id: order.id,
              patientId: widget.patientId,
              encounterId: widget.encounterId,
              planId: '',
              diagnosisId: order.diagnosisId,
              requestedBy: clinicianName,
              requestedById: clinicianId,
              createdAt: DateTime.now(),
              updatedAt: DateTime.now(),
              priority: order.priority,
              orderType: 'stop',
              medication: order.medicationName,
              dose: '${order.dose} ${order.unit}'.trim(),
              route: order.route,
              frequency: order.frequency,
              duration: order.duration,
              indication: 'Stop Reason: ${reason ?? "Discontinued"}'.trim(),
              originPlanId: order.planId,
              originStartedAt: order.startAt,
              originStartedBy: clinicianName,
              actionReason: reason,
              underlyingOrder: order,
            );

            _stagedActions.add(action);
            _updateGeneratedNarrative();
          });
          Get.snackbar(
            'Medication Action Staged',
            'STOP: ${order.medicationName} staged for STOP in clinical plan.',
            backgroundColor: const Color(0xFFDC2626),
            colorText: Colors.white,
          );
        },
      ),
    );
  }


  void _updateGeneratedNarrative() {
    if (!_isNarrativeCustomized) {
      _narrativeController.text =
          ClinicalPlanTemplates.generateNarrativeSummary(_stagedActions);
    }
  }

  void _applyOrderSet(OrderSetTemplate template) {
    final authCtrl = Get.find<AuthController>();
    final clinicianName = authCtrl.user.value?.name ?? 'Clinician';

    final actions = template.actionBuilder(
      patientId: widget.patientId,
      encounterId: widget.encounterId,
      planId: '',
      clinicianName: clinicianName,
    );

    setState(() {
      _selectedPlanType = template.planType;
      _titleController.text = template.title;
      _stagedActions.addAll(actions);
      _updateGeneratedNarrative();
    });

    Get.snackbar(
      'Order Set Applied',
      'Loaded ${actions.length} actions from ${template.title}',
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: const Color(0xFF10B981),
      colorText: Colors.white,
    );
  }

  void _addCurrentAction() {
    final authCtrl = Get.find<AuthController>();
    final clinicianName = authCtrl.user.value?.name ?? 'Clinician';
    final clinicianId = authCtrl.user.value?.uid;
    final now = DateTime.now();

    final ClinicalAction newAction;

    switch (_selectedCategory) {
      case ActionCategory.laboratory:
        if (_selectedLabTests.isEmpty) {
          Get.snackbar('Validation Error', 'Select at least one laboratory test');
          return;
        }
        newAction = LabActionOrder(
          id: '',
          patientId: widget.patientId,
          encounterId: widget.encounterId,
          planId: '',
          requestedBy: clinicianName,
          requestedById: clinicianId,
          createdAt: now,
          updatedAt: now,
          priority: _labPriority,
          tests: List.from(_selectedLabTests),
          clinicalNotes: _labNotesController.text.trim().isEmpty ? null : _labNotesController.text.trim(),
        );
        _selectedLabTests.clear();
        _labNotesController.clear();
        break;

      case ActionCategory.radiology:
        if (_imagingBodySiteController.text.trim().isEmpty) {
          Get.snackbar('Validation Error', 'Body site is required for imaging');
          return;
        }
        newAction = RadiologyActionOrder(
          id: '',
          patientId: widget.patientId,
          encounterId: widget.encounterId,
          planId: '',
          requestedBy: clinicianName,
          requestedById: clinicianId,
          createdAt: now,
          updatedAt: now,
          priority: _imagingPriority,
          modality: _imagingModality,
          bodySite: _imagingBodySiteController.text.trim(),
          clinicalIndication: _imagingIndicationController.text.trim().isEmpty ? null : _imagingIndicationController.text.trim(),
          contrast: _imagingContrast,
        );
        _imagingIndicationController.clear();
        break;

      case ActionCategory.medication:
        Get.snackbar(
          'Select Order Action',
          'Please click one of the Order Action buttons (START, ADJUST, HOLD, RESUME, STOP) above to add a medication action.',
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: const Color(0xFF1E293B),
          colorText: Colors.white,
        );
        return;


      case ActionCategory.procedure:
        if (_procNameController.text.trim().isEmpty) {
          Get.snackbar('Validation Error', 'Procedure name is required');
          return;
        }
        newAction = ProcedureActionOrder(
          id: '',
          patientId: widget.patientId,
          encounterId: widget.encounterId,
          planId: '',
          requestedBy: clinicianName,
          requestedById: clinicianId,
          createdAt: now,
          updatedAt: now,
          priority: _procPriority,
          procedureName: _procNameController.text.trim(),
          indication: _procIndicationController.text.trim().isEmpty ? null : _procIndicationController.text.trim(),
          consentObtained: _procConsent,
        );
        _procNameController.clear();
        _procIndicationController.clear();
        break;

      case ActionCategory.bedsideIntervention:
        if (_bedsideNameController.text.trim().isEmpty) {
          Get.snackbar('Validation Error', 'Intervention name is required');
          return;
        }
        newAction = BedsideActionOrder(
          id: '',
          patientId: widget.patientId,
          encounterId: widget.encounterId,
          planId: '',
          requestedBy: clinicianName,
          requestedById: clinicianId,
          createdAt: now,
          updatedAt: now,
          priority: _bedsidePriority,
          interventionName: _bedsideNameController.text.trim(),
          instructions: _bedsideInstructionsController.text.trim().isEmpty ? null : _bedsideInstructionsController.text.trim(),
        );
        _bedsideNameController.clear();
        _bedsideInstructionsController.clear();
        break;

      case ActionCategory.consultation:
        if (_consultReasonController.text.trim().isEmpty) {
          Get.snackbar('Validation Error', 'Reason for consultation is required');
          return;
        }
        newAction = ConsultationActionOrder(
          id: '',
          patientId: widget.patientId,
          encounterId: widget.encounterId,
          planId: '',
          requestedBy: clinicianName,
          requestedById: clinicianId,
          createdAt: now,
          updatedAt: now,
          priority: _consultUrgency == 'stat' ? ActionPriority.stat : ActionPriority.urgent,
          specialty: _consultSpecialty,
          reason: _consultReasonController.text.trim(),
          urgency: _consultUrgency,
        );
        _consultReasonController.clear();
        break;

      case ActionCategory.monitoring:
        if (_monParamController.text.trim().isEmpty) {
          Get.snackbar('Validation Error', 'Monitoring parameter is required');
          return;
        }
        newAction = MonitoringActionOrder(
          id: '',
          patientId: widget.patientId,
          encounterId: widget.encounterId,
          planId: '',
          requestedBy: clinicianName,
          requestedById: clinicianId,
          createdAt: now,
          updatedAt: now,
          parameter: _monParamController.text.trim(),
          frequency: _monFreqController.text.trim(),
        );
        break;

      case ActionCategory.nursingInstruction:
        if (_nursingInstructionController.text.trim().isEmpty) {
          Get.snackbar('Validation Error', 'Instruction is required');
          return;
        }
        newAction = NursingInstructionActionOrder(
          id: '',
          patientId: widget.patientId,
          encounterId: widget.encounterId,
          planId: '',
          requestedBy: clinicianName,
          requestedById: clinicianId,
          createdAt: now,
          updatedAt: now,
          instruction: _nursingInstructionController.text.trim(),
          notes: _nursingNotesController.text.trim().isEmpty ? null : _nursingNotesController.text.trim(),
        );
        _nursingNotesController.clear();
        break;

      case ActionCategory.followUp:
        if (_followUpTitleController.text.trim().isEmpty) {
          Get.snackbar('Validation Error', 'Follow-up title is required');
          return;
        }
        newAction = FollowUpActionOrder(
          id: '',
          patientId: widget.patientId,
          encounterId: widget.encounterId,
          planId: '',
          requestedBy: clinicianName,
          requestedById: clinicianId,
          createdAt: now,
          updatedAt: now,
          followUpTitle: _followUpTitleController.text.trim(),
          targetDate: _followUpTargetDate,
        );
        _followUpTitleController.clear();
        break;

      case ActionCategory.referral:
        newAction = ReferralActionOrder(
          id: '',
          patientId: widget.patientId,
          encounterId: widget.encounterId,
          planId: '',
          requestedBy: clinicianName,
          requestedById: clinicianId,
          createdAt: now,
          updatedAt: now,
          targetFacility: 'Specialized Hospital',
          targetDepartment: 'Surgery',
          clinicalSummary: 'Transferred for higher level of care',
          reason: 'Specialized surgical management',
        );
        break;

      case ActionCategory.disposition:
        newAction = DispositionActionOrder(
          id: '',
          patientId: widget.patientId,
          encounterId: widget.encounterId,
          planId: '',
          requestedBy: clinicianName,
          requestedById: clinicianId,
          createdAt: now,
          updatedAt: now,
          dispositionType: _dispositionType,
          destination: _dispositionDestinationController.text.trim().isEmpty ? null : _dispositionDestinationController.text.trim(),
        );
        break;
      case ActionCategory.surgery:
        final procName = _surgeryProcedureController.text.trim();
        if (procName.isEmpty) {
          Get.snackbar('Required Field', 'Please enter a surgical procedure name');
          return;
        }
        final leadSurgeon = _surgerySurgeonController.text.trim().isNotEmpty
            ? _surgerySurgeonController.text.trim()
            : null;
        final assistantSurgeon = _surgeryAssistantController.text.trim().isNotEmpty
            ? _surgeryAssistantController.text.trim()
            : null;
        final anesthesiaDoctor = _surgeryAnesthesiaDoctorController.text.trim().isNotEmpty
            ? _surgeryAnesthesiaDoctorController.text.trim()
            : null;
        final preOpDiagnosis = _surgeryPreOpDiagController.text.trim().isNotEmpty
            ? _surgeryPreOpDiagController.text.trim()
            : (widget.activeDiagnoses.isNotEmpty ? widget.activeDiagnoses.first : null);
        final surgicalNotes = _surgeryNotesController.text.trim().isNotEmpty
            ? _surgeryNotesController.text.trim()
            : null;

        final surgeryId = _editingSurgeryId ?? 'surg_${DateTime.now().millisecondsSinceEpoch}';

        newAction = SurgeryActionOrder(
          id: surgeryId,
          patientId: widget.patientId,
          encounterId: widget.encounterId,
          planId: '',
          diagnosisId: widget.activeDiagnoses.isNotEmpty ? widget.activeDiagnoses.first : null,
          requestedBy: clinicianName,
          requestedById: clinicianId,
          createdAt: now,
          updatedAt: now,
          priority: _surgeryPriority,
          status: 'pending',
          procedureName: procName,
          urgency: _surgeryPriority == ActionPriority.stat
              ? 'emergency'
              : (_surgeryPriority == ActionPriority.urgent ? 'urgent' : 'elective'),
          preferredDate: _surgeryScheduledDate,
          isTimeTBD: _surgeryIsTimeTBD,
          // operativeReport/anesthesiaRecord are the actual storage for
          // surgeon/assistant/anesthesiologist — the constructor's bare
          // operatingSurgeon/assistantSurgeon/anesthesiaDoctor params only
          // feed the auto-generated description string, they are never
          // persisted into a sub-record, so building these explicitly here
          // is required for the names (and ids) to actually be saved.
          operativeReport: (leadSurgeon != null || assistantSurgeon != null || preOpDiagnosis != null || surgicalNotes != null)
              ? OperativeReport(
                  primarySurgeon: leadSurgeon,
                  primarySurgeonId: _leadSurgeonId,
                  assistantSurgeon: assistantSurgeon,
                  assistantSurgeonId: _assistantSurgeonId,
                  preOpDiagnosis: preOpDiagnosis,
                  surgicalNotes: surgicalNotes,
                )
              : null,
          anesthesiaRecord: anesthesiaDoctor != null
              ? AnesthesiaRecord(
                  providerName: anesthesiaDoctor,
                  providerId: _anesthesiaDoctorId,
                  anesthesiaType: _surgeryAnesthesiaType,
                )
              : null,
          operatingRoom: _surgeryRoom,
          anesthesiaType: _surgeryAnesthesiaType,
          consentObtained: _surgeryConsentObtained,
        );

        if (_editingSurgeryId != null) {
          final idx = _stagedActions.indexWhere((a) => a.id == _editingSurgeryId);
          if (idx >= 0) {
            setState(() {
              _stagedActions[idx] = newAction;
              _editingSurgeryId = null;
              _surgeryProcedureController.clear();
              _surgeryNotesController.clear();
              _updateGeneratedNarrative();
            });
            Get.snackbar(
              'Surgery Updated',
              'Surgical schedule for "$procName" updated',
              snackPosition: SnackPosition.BOTTOM,
              backgroundColor: const Color(0xFF7C3AED),
              colorText: Colors.white,
            );
            return;
          }
        }

        _surgeryProcedureController.clear();
        _surgeryNotesController.clear();
        break;
    }

    setState(() {
      _stagedActions.add(newAction);
      _updateGeneratedNarrative();
    });
  }

  Future<void> _savePlan() async {
    if (_stagedActions.isEmpty) {
      // Auto-stage active category action if user filled the form
      if (_selectedCategory == ActionCategory.laboratory && _selectedLabTests.isNotEmpty) {
        _addCurrentAction();
      } else if (_selectedCategory == ActionCategory.radiology && _imagingBodySiteController.text.trim().isNotEmpty) {
        _addCurrentAction();
      } else if (_selectedCategory == ActionCategory.procedure && _procNameController.text.trim().isNotEmpty) {
        _addCurrentAction();
      } else if (_selectedCategory == ActionCategory.bedsideIntervention && _bedsideNameController.text.trim().isNotEmpty) {
        _addCurrentAction();
      } else if (_selectedCategory == ActionCategory.consultation && _consultReasonController.text.trim().isNotEmpty) {
        _addCurrentAction();
      } else if (_selectedCategory == ActionCategory.surgery && _surgeryProcedureController.text.trim().isNotEmpty) {
        _addCurrentAction();
      }
    }

    if (_stagedActions.isEmpty) {
      Get.snackbar('Validation Error', 'Please select or add at least one clinical action to the plan');
      return;
    }

    setState(() => _isSaving = true);

    try {
      final db = Get.find<DatabaseService>();
      final authCtrl = Get.find<AuthController>();
      final user = authCtrl.user.value;
      final now = DateTime.now();

      final plan = ClinicalPlan(
        id: '',
        patientId: widget.patientId,
        encounterId: widget.encounterId,
        title: _titleController.text.trim().isEmpty
            ? _selectedPlanType.displayName
            : _titleController.text.trim(),
        planType: _selectedPlanType,
        summary: _narrativeController.text.trim(),
        createdById: user?.uid,
        createdAt: now,
        updatedAt: now,
        status: PlanStatus.active,
      );

      await db.createClinicalPlanWithActions(
        plan: plan,
        actions: _stagedActions,
      );

      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      Get.snackbar('Error', 'Failed to save clinical plan: $e', backgroundColor: Colors.red, colorText: Colors.white);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final suggestedTemplates = ClinicalPlanTemplates.getSuggestedOrderSets(widget.activeDiagnoses);

    return Column(
      children: [
        // Dialog Header
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            border: Border(bottom: BorderSide(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0))),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: _selectedPlanType.color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(_selectedPlanType.icon, color: _selectedPlanType.color, size: 24),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('New Clinical Management Plan', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                    Text(
                      'Group multiple clinical actions under one decision point',
                      style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[400] : Colors.grey[600]),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(LucideIcons.x),
                onPressed: () => Navigator.of(context).pop(false),
              ),
            ],
          ),
        ),

        // Body Content
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Plan Metadata (Type & Title)
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: DropdownButtonFormField<PlanType>(
                        value: _selectedPlanType,
                        decoration: InputDecoration(
                          labelText: 'Plan Type',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        items: PlanType.values.map((t) {
                          return DropdownMenuItem(
                            value: t,
                            child: Row(
                              children: [
                                Icon(t.icon, color: t.color, size: 18),
                                const SizedBox(width: 8),
                                Text(t.displayName),
                              ],
                            ),
                          );
                        }).toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setState(() {
                              _selectedPlanType = val;
                              _titleController.text = val.displayName;
                            });
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: _titleController,
                        decoration: InputDecoration(
                          labelText: 'Plan Title',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 20),

                // Diagnosis-aware Order Sets / Suggestions Bar
                if (suggestedTemplates.isNotEmpty) ...[
                  Row(
                    children: [
                      const Icon(LucideIcons.sparkles, size: 16, color: Color(0xFF8B5CF6)),
                      const SizedBox(width: 6),
                      const Text(
                        'Diagnosis-Aware Order Sets',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF8B5CF6)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: suggestedTemplates.map((tmpl) {
                      return ActionChip(
                        avatar: const Icon(LucideIcons.plus, size: 14, color: Color(0xFF7C3AED)),
                        label: Text(tmpl.title),
                        backgroundColor: const Color(0xFF7C3AED).withValues(alpha: 0.1),
                        side: const BorderSide(color: Color(0xFF8B5CF6)),
                        onPressed: () => _applyOrderSet(tmpl),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 24),
                ],

                // Action Category Selector Bar
                const Text('Add Clinical Actions to Plan', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                SizedBox(
                  height: 40,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: ActionCategory.values.map((cat) {
                      final isSelected = cat == _selectedCategory;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          avatar: Icon(cat.icon, size: 16, color: isSelected ? Colors.white : cat.color),
                          label: Text(cat.displayName),
                          selected: isSelected,
                          selectedColor: cat.color,
                          onSelected: (_) => setState(() => _selectedCategory = cat),
                        ),
                      );
                    }).toList(),
                  ),
                ),

                const SizedBox(height: 16),

                // Inline Specialized Action Form Box
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: _selectedCategory.color.withValues(alpha: 0.3)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildCategoryForm(isDark),
                      if (_selectedCategory != ActionCategory.medication) ...[
                        const SizedBox(height: 12),
                        Align(
                          alignment: Alignment.centerRight,
                          child: ElevatedButton.icon(
                            onPressed: _addCurrentAction,
                            icon: Icon(_editingSurgeryId != null && _selectedCategory == ActionCategory.surgery ? LucideIcons.check : LucideIcons.plus, size: 16),
                            label: Text(_editingSurgeryId != null && _selectedCategory == ActionCategory.surgery ? 'Update Surgery Action' : 'Add ${_selectedCategory.displayName} Action'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _selectedCategory.color,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ),
                      ],

                    ],
                  ),
                ),

                const SizedBox(height: 24),

                // Staged Actions Accordion / List
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Actions in this Plan (${_stagedActions.length})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                    if (_stagedActions.isNotEmpty)
                      TextButton.icon(
                        onPressed: () => setState(() {
                          _stagedActions.clear();
                          _updateGeneratedNarrative();
                        }),
                        icon: const Icon(LucideIcons.trash2, size: 14, color: Colors.red),
                        label: const Text('Clear All', style: TextStyle(color: Colors.red, fontSize: 12)),
                      ),
                  ],
                ),
                const SizedBox(height: 8),

                if (_stagedActions.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Center(
                      child: Text(
                        'No actions added yet. Select a category above or click an Order Set.',
                        style: TextStyle(color: isDark ? Colors.grey[400] : Colors.grey[600]),
                      ),
                    ),
                  )
                else
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _stagedActions.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, idx) {
                      final act = _stagedActions[idx];
                      final isMedAction = act is MedicationActionOrder;
                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF1E293B) : Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: act.actionCategory.color.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Icon(act.actionCategory.icon, color: act.actionCategory.color, size: 18),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(act.title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                      if (act.description != null)
                                        Text(act.description!, style: TextStyle(fontSize: 11, color: isDark ? Colors.grey[400] : Colors.grey[600])),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: act.priority.color.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(act.priority.displayName, style: TextStyle(color: act.priority.color, fontSize: 10, fontWeight: FontWeight.bold)),
                                ),
                                if (act is SurgeryActionOrder) ...[
                                  const SizedBox(width: 4),
                                  IconButton(
                                    icon: const Icon(LucideIcons.pencil, size: 15, color: Color(0xFF7C3AED)),
                                    tooltip: 'Edit Surgery Schedule',
                                    onPressed: () => _editStagedSurgery(act),
                                  ),
                                ],
                                IconButton(
                                  icon: const Icon(LucideIcons.x, size: 16, color: Colors.grey),
                                  onPressed: () => setState(() {
                                    _stagedActions.removeAt(idx);
                                    _updateGeneratedNarrative();
                                  }),
                                ),
                              ],
                            ),
                            if (isMedAction)
                              Padding(
                                padding: const EdgeInsets.only(left: 44),
                                child: MedicationActionTrailWidget(action: act, compact: true),
                              ),
                          ],
                        ),
                      );
                    },
                  ),

                const SizedBox(height: 24),

                // Narrative Summary Card (Auto-generated & Editable)
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF0F172A) : const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFF3B82F6).withValues(alpha: 0.3)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Row(
                            children: [
                              Icon(LucideIcons.sparkles, size: 16, color: Color(0xFF2563EB)),
                              SizedBox(width: 6),
                              Text('Narrative Plan Summary', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF2563EB))),
                            ],
                          ),
                          TextButton(
                            onPressed: () => setState(() => _isNarrativeCustomized = !_isNarrativeCustomized),
                            child: Text(_isNarrativeCustomized ? 'Reset Auto-Summary' : 'Edit Text', style: const TextStyle(fontSize: 11)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _narrativeController,
                        maxLines: 3,
                        decoration: InputDecoration(
                          hintText: 'Auto-generated plan summary...',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        onChanged: (_) => _isNarrativeCustomized = true,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),

        // Footer Actions
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: const BorderRadius.vertical(bottom: Radius.circular(20)),
            border: Border(top: BorderSide(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0))),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: _isSaving ? null : () => Navigator.of(context).pop(false),
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 12),
              ElevatedButton.icon(
                onPressed: _isSaving ? null : _savePlan,
                icon: _isSaving
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(LucideIcons.check, size: 18),
                label: Text(_isSaving ? 'Dispatching Plan...' : 'Save & Dispatch Plan'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _selectedPlanType.color,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCategoryForm(bool isDark) {
    switch (_selectedCategory) {
      case ActionCategory.laboratory:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Priority Selector
            Row(
              children: [
                const Text(
                  'Order Priority:',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                ),
                const SizedBox(width: 8),
                ...ActionPriority.values.map((p) {
                  final isSelected = _labPriority == p;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(
                        p.displayName,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                      selected: isSelected,
                      selectedColor: p.color.withValues(alpha: 0.2),
                      side: BorderSide(color: isSelected ? p.color : Colors.grey.shade300),
                      labelStyle: TextStyle(color: isSelected ? p.color : (isDark ? Colors.grey[300] : Colors.black87)),
                      onSelected: (val) {
                        if (val) setState(() => _labPriority = p);
                      },
                    ),
                  );
                }),
              ],
            ),
            const SizedBox(height: 12),

            // Hematology Panel
            const Text('Hematology & Coagulation:', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 11, color: Color(0xFF64748B))),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                'CBC',
                'Coagulation (PT/INR, PTT)',
                'D-Dimer',
                'Blood Group & Crossmatch',
                'Blood Smear',
              ].map((test) => _buildLabTestFilterChip(test)).toList(),
            ),
            const SizedBox(height: 10),

            // Biochemistry & Organ Function Panel
            const Text('Biochemistry & Organ Panels:', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 11, color: Color(0xFF64748B))),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                'RFT / BMP (Creat, Urea, Lytes)',
                'LFT (Liver Enzymes)',
                'Electrolytes (Na, K, Cl)',
                'CRP',
                'Troponin / Cardiac',
                'Lactate',
                'Blood Glucose',
                'ABG / VBG',
                'Lipase',
              ].map((test) => _buildLabTestFilterChip(test)).toList(),
            ),
            const SizedBox(height: 10),

            // Microbiology & Urinalysis Panel
            const Text('Microbiology & Urinalysis:', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 11, color: Color(0xFF64748B))),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                'Blood Culture x2',
                'Urine Culture & Sensitivity',
                'Urinalysis (Dipstick)',
                'Sputum Culture',
                'Wound Swab Culture',
                'Malaria Rapid / Smear',
              ].map((test) => _buildLabTestFilterChip(test)).toList(),
            ),
            const SizedBox(height: 12),

            // Custom Test Input Field
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _customLabTestController,
                    decoration: InputDecoration(
                      labelText: 'Add Custom / Other Lab Test',
                      hintText: 'e.g. Ferritin, Procalcitonin, Amylase',
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    onSubmitted: (_) => _addCustomLabTest(),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: _addCustomLabTest,
                  icon: const Icon(LucideIcons.plus, size: 14),
                  label: const Text('Add Test', style: TextStyle(fontSize: 12)),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Clinical Notes / Indication
            TextField(
              controller: _labNotesController,
              decoration: InputDecoration(
                labelText: 'Clinical Notes / Specimen Site / Special Instructions',
                hintText: 'e.g. Pre-antibiotic draw, stat draw from central line',
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
              ),
            ),
          ],
        );

      case ActionCategory.radiology:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Priority Selector
            Row(
              children: [
                const Text(
                  'Order Priority:',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                ),
                const SizedBox(width: 8),
                ...ActionPriority.values.map((p) {
                  final isSelected = _imagingPriority == p;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(
                        p.displayName,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                      selected: isSelected,
                      selectedColor: p.color.withValues(alpha: 0.2),
                      side: BorderSide(color: isSelected ? p.color : Colors.grey.shade300),
                      labelStyle: TextStyle(color: isSelected ? p.color : (isDark ? Colors.grey[300] : Colors.black87)),
                      onSelected: (val) {
                        if (val) setState(() => _imagingPriority = p);
                      },
                    ),
                  );
                }),
              ],
            ),
            const SizedBox(height: 12),

            // Modality & Body site
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<String>(
                    value: _imagingModality,
                    decoration: InputDecoration(
                      labelText: 'Imaging Modality',
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    items: ['X-ray', 'CT', 'Ultrasound / FAST', 'MRI', 'Echocardiography'].map((m) {
                      return DropdownMenuItem(value: m, child: Text(m));
                    }).toList(),
                    onChanged: (v) => setState(() => _imagingModality = v!),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _imagingBodySiteController,
                    decoration: InputDecoration(
                      labelText: 'Body Site / Region',
                      hintText: 'e.g. Chest (AP/PA), Abdomen, Right Knee',
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),

            // Quick Body Site Chips
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                'Chest (AP/Lat)',
                'Abdomen Acute',
                'Pelvis',
                'Head / Brain',
                'Cervical Spine',
                'T/L Spine',
                'Right Upper Extremity',
                'Left Upper Extremity',
                'Right Lower Extremity',
                'Left Lower Extremity',
                'FAST Protocol',
              ].map((site) {
                final isSelected = _imagingBodySiteController.text.trim().toLowerCase() == site.toLowerCase();
                return ActionChip(
                  label: Text(site, style: const TextStyle(fontSize: 11)),
                  backgroundColor: isSelected ? const Color(0xFF0284C7).withValues(alpha: 0.15) : null,
                  side: BorderSide(color: isSelected ? const Color(0xFF0284C7) : Colors.grey.shade300),
                  onPressed: () => setState(() => _imagingBodySiteController.text = site),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),

            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _imagingIndicationController,
                    decoration: InputDecoration(
                      labelText: 'Clinical Indication / Reason for Imaging',
                      hintText: 'e.g. Evaluate for pneumothorax, Rule out fracture',
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilterChip(
                  label: const Text('IV / Oral Contrast', style: TextStyle(fontSize: 11)),
                  selected: _imagingContrast,
                  onSelected: (v) => setState(() => _imagingContrast = v),
                ),
              ],
            ),
          ],
        );

      case ActionCategory.medication:
        final medController = Get.isRegistered<MedicationController>()
            ? Get.find<MedicationController>()
            : null;
        final activeCount = medController?.orders.where((o) => o.status == MedicationOrderStatus.active).length ?? 0;
        final heldCount = medController?.orders.where((o) => o.status == MedicationOrderStatus.onHold).length ?? 0;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.isErEncounter)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.4)),
                ),
                child: const Row(
                  children: [
                    Icon(LucideIcons.siren, color: Color(0xFFDC2626), size: 16),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'ER Encounter Restriction: Only STAT (Immediate) medication orders are permitted in Emergency care.',
                        style: TextStyle(color: Color(0xFF991B1B), fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),

            // Revamped Prominent Order Action Starting Points Bar
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.03),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFF059669).withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(LucideIcons.pill, color: Color(0xFF059669), size: 18),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Medication Order Actions',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                letterSpacing: 0.2,
                              ),
                            ),
                            Text(
                              'Select an action starting point to configure or modify a prescription',
                              style: TextStyle(
                                fontSize: 11,
                                color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (activeCount > 0 || heldCount > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFFECFDF5),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFA7F3D0)),
                          ),
                          child: Text(
                            '$activeCount Active • $heldCount Held',
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF065F46),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // 5 Order Action Cards Grid
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      _buildPlanOrderActionCard(
                        title: 'START',
                        subtitle: 'Prescribe new regimen',
                        icon: LucideIcons.plusCircle,
                        color: const Color(0xFF059669),
                        bgColor: isDark ? const Color(0xFF064E3B).withValues(alpha: 0.3) : const Color(0xFFECFDF5),
                        borderColor: const Color(0xFFA7F3D0),
                        onTap: _openStartMedicationAction,
                      ),
                      _buildPlanOrderActionCard(
                        title: 'ADJUST',
                        subtitle: 'Modify dose / route / freq',
                        icon: LucideIcons.sliders,
                        color: Colors.amber.shade900,
                        bgColor: isDark ? const Color(0xFF78350F).withValues(alpha: 0.3) : const Color(0xFFFFFBEB),
                        borderColor: const Color(0xFFFDE68A),
                        onTap: _openAdjustMedicationAction,
                      ),
                      _buildPlanOrderActionCard(
                        title: 'HOLD',
                        subtitle: 'Pause administration',
                        icon: LucideIcons.pauseCircle,
                        color: const Color(0xFFD97706),
                        bgColor: isDark ? const Color(0xFF7C2D12).withValues(alpha: 0.3) : const Color(0xFFFFF7ED),
                        borderColor: const Color(0xFFFED7AA),
                        onTap: _openHoldMedicationAction,
                      ),
                      _buildPlanOrderActionCard(
                        title: 'RESUME',
                        subtitle: 'Re-activate held order',
                        icon: LucideIcons.playCircle,
                        color: const Color(0xFF2563EB),
                        bgColor: isDark ? const Color(0xFF1E3A8A).withValues(alpha: 0.3) : const Color(0xFFEFF6FF),
                        borderColor: const Color(0xFFBFDBFE),
                        onTap: _openResumeMedicationAction,
                      ),
                      _buildPlanOrderActionCard(
                        title: 'STOP',
                        subtitle: 'Discontinue active order',
                        icon: LucideIcons.octagonAlert,
                        color: const Color(0xFFDC2626),
                        bgColor: isDark ? const Color(0xFF7F1D1D).withValues(alpha: 0.3) : const Color(0xFFFEF2F2),
                        borderColor: const Color(0xFFFCA5A5),
                        onTap: _openStopMedicationAction,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        );



      case ActionCategory.procedure:
        return Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _procNameController,
                    decoration: const InputDecoration(labelText: 'Procedure Name (e.g. Chest Tube, Suturing)', isDense: true),
                  ),
                ),
                CheckboxMenuButton(
                  value: _procConsent,
                  onChanged: (v) => setState(() => _procConsent = v ?? false),
                  child: const Text('Consent Obtained'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _procIndicationController,
              decoration: const InputDecoration(labelText: 'Indication / Notes', isDense: true),
            ),
          ],
        );

      case ActionCategory.bedsideIntervention:
        return Column(
          children: [
            TextField(
              controller: _bedsideNameController,
              decoration: const InputDecoration(labelText: 'Intervention (Foley, NGT, ECG, Oxygen, Nebulization)', isDense: true),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _bedsideInstructionsController,
              decoration: const InputDecoration(labelText: 'Specific Instructions', isDense: true),
            ),
          ],
        );

      case ActionCategory.consultation:
        return Column(
          children: [
            DropdownButtonFormField<String>(
              value: _consultSpecialty,
              decoration: const InputDecoration(labelText: 'Specialty', isDense: true),
              items: ['General Surgery', 'Cardiology', 'ICU', 'Orthopedics', 'Neurology', 'Nephrology', 'Infectious Disease']
                  .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                  .toList(),
              onChanged: (v) => setState(() => _consultSpecialty = v!),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _consultReasonController,
              decoration: const InputDecoration(labelText: 'Reason for Consultation', isDense: true),
            ),
          ],
        );

      case ActionCategory.surgery:
        final currentUserName = Get.isRegistered<AuthController>()
            ? Get.find<AuthController>().user.value?.name ?? ''
            : '';

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Surgical Priority Selector Chips
            Row(
              children: [
                const Text(
                  'Surgical Priority:',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                ),
                const SizedBox(width: 8),
                ...[ActionPriority.stat, ActionPriority.urgent, ActionPriority.routine].map((p) {
                  final isSelected = _surgeryPriority == p;
                  final label = p == ActionPriority.stat
                      ? 'Emergency (STAT)'
                      : (p == ActionPriority.urgent ? 'Urgent' : 'Elective / Routine');
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(
                        label,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                      selected: isSelected,
                      selectedColor: p.color.withValues(alpha: 0.2),
                      side: BorderSide(color: isSelected ? p.color : (isDark ? const Color(0xFF334155) : Colors.grey.shade300)),
                      labelStyle: TextStyle(
                        color: isSelected ? p.color : (isDark ? Colors.grey[300] : Colors.black87),
                      ),
                      onSelected: (val) {
                        if (val) setState(() => _surgeryPriority = p);
                      },
                    ),
                  );
                }),
              ],
            ),
            const SizedBox(height: 12),

            // Procedure Name Input
            TextField(
              controller: _surgeryProcedureController,
              decoration: InputDecoration(
                labelText: 'Surgical Procedure Name',
                hintText: 'e.g. Exploratory Laparotomy, Appendectomy, ORIF Femur',
                prefixIcon: const Icon(LucideIcons.scissors, size: 18, color: Color(0xFF7C3AED)),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
            const SizedBox(height: 8),

            // Quick Common Procedure Chips
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                'Exploratory Laparotomy',
                'Appendectomy',
                'Debridement & Irrigation',
                'ORIF / Fracture Fixation',
                'Cesarean Section',
                'Chest Tube Insertion',
                'Wound Debridement',
                'External Fixation',
                'Hernia Repair',
                'Amputation',
              ].map((proc) {
                final isSelected = _surgeryProcedureController.text.trim().toLowerCase() == proc.toLowerCase();
                return ActionChip(
                  label: Text(proc, style: const TextStyle(fontSize: 11)),
                  backgroundColor: isSelected ? const Color(0xFF7C3AED).withValues(alpha: 0.15) : null,
                  side: BorderSide(
                    color: isSelected ? const Color(0xFF7C3AED) : (isDark ? const Color(0xFF334155) : Colors.grey.shade300),
                  ),
                  onPressed: () => setState(() => _surgeryProcedureController.text = proc),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),

            // Timing & Schedule Card with Exact Time vs Date Only (Time TBD)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0F172A) : Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text(
                        'Scheduling Mode:',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                      ),
                      const SizedBox(width: 8),
                      ChoiceChip(
                        avatar: Icon(
                          _surgeryIsTimeTBD ? LucideIcons.calendar : LucideIcons.clock,
                          size: 14,
                          color: !_surgeryIsTimeTBD ? const Color(0xFF7C3AED) : Colors.grey,
                        ),
                        label: const Text('Exact Date & Time', style: TextStyle(fontSize: 11)),
                        selected: !_surgeryIsTimeTBD,
                        selectedColor: const Color(0xFF7C3AED).withValues(alpha: 0.15),
                        onSelected: (val) {
                          if (val) setState(() => _surgeryIsTimeTBD = false);
                        },
                      ),
                      const SizedBox(width: 6),
                      ChoiceChip(
                        avatar: Icon(
                          LucideIcons.calendarDays,
                          size: 14,
                          color: _surgeryIsTimeTBD ? const Color(0xFF7C3AED) : Colors.grey,
                        ),
                        label: const Text('Date Only (Time TBD / Queue)', style: TextStyle(fontSize: 11)),
                        selected: _surgeryIsTimeTBD,
                        selectedColor: const Color(0xFF7C3AED).withValues(alpha: 0.15),
                        onSelected: (val) {
                          if (val) setState(() => _surgeryIsTimeTBD = true);
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: DropdownButtonFormField<String>(
                          value: _surgeryRoom,
                          decoration: InputDecoration(
                            labelText: 'Operating Theater (OT)',
                            prefixIcon: const Icon(LucideIcons.doorOpen, size: 18, color: Color(0xFF7C3AED)),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          items: ['OT 1 (Main)', 'OT 2', 'OT 3', 'Minor OR', 'Emergency OR', 'To Be Assigned'].map((ot) {
                            return DropdownMenuItem(value: ot, child: Text(ot, style: const TextStyle(fontSize: 13)));
                          }).toList(),
                          onChanged: (v) => setState(() => _surgeryRoom = v ?? 'OT 1 (Main)'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 3,
                        child: InkWell(
                          onTap: () async {
                            final picked = await showBoardDateTimePicker(
                              context: context,
                              pickerType: _surgeryIsTimeTBD
                                  ? DateTimePickerType.date
                                  : DateTimePickerType.datetime,
                              initialDate: _surgeryScheduledDate,
                            );
                            if (picked != null) {
                              setState(() => _surgeryScheduledDate = picked);
                            }
                          },
                          borderRadius: BorderRadius.circular(10),
                          child: InputDecorator(
                            decoration: InputDecoration(
                              labelText: _surgeryIsTimeTBD ? 'Scheduled Surgery Date' : 'Scheduled Date & Time',
                              prefixIcon: Icon(
                                _surgeryIsTimeTBD ? LucideIcons.calendarDays : LucideIcons.calendarClock,
                                size: 18,
                                color: const Color(0xFF7C3AED),
                              ),
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            child: Text(
                              _surgeryIsTimeTBD
                                  ? '${DateFormat("EEE, MMM d, yyyy").format(_surgeryScheduledDate)}  •  Time: TBD (Queue)'
                                  : DateFormat('EEE, MMM d, yyyy • HH:mm').format(_surgeryScheduledDate),
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Lead Surgeon & Assistant Surgeon
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _surgerySurgeonController,
                        onChanged: (_) => _leadSurgeonId = null,
                        decoration: InputDecoration(
                          labelText: 'Lead Surgeon (Optional / TBD)',
                          hintText: 'e.g. Dr. Jane Smith or select TBD',
                          prefixIcon: const Icon(LucideIcons.userCheck, size: 18, color: Color(0xFF7C3AED)),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: _surgeryAssistantController,
                        onChanged: (_) => _assistantSurgeonId = null,
                        decoration: InputDecoration(
                          labelText: 'Assistant Surgeon (Optional)',
                          hintText: 'e.g. Dr. Alex Doe',
                          prefixIcon: const Icon(LucideIcons.userPlus, size: 18),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: [
                    ActionChip(
                      avatar: const Icon(LucideIcons.clock, size: 12, color: Color(0xFFD97706)),
                      label: const Text('TBD (Day of Surgery)', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                      backgroundColor: const Color(0xFFFEF3C7),
                      side: const BorderSide(color: Color(0xFFFDE68A)),
                      onPressed: () => setState(() {
                        _surgerySurgeonController.text = 'TBD (Day of Surgery)';
                        _leadSurgeonId = null;
                      }),
                    ),
                    ActionChip(
                      avatar: const Icon(LucideIcons.userCheck, size: 12, color: Color(0xFF2563EB)),
                      label: const Text('On-Duty Surgeon', style: TextStyle(fontSize: 10)),
                      backgroundColor: const Color(0xFFEFF6FF),
                      side: const BorderSide(color: Color(0xFFBFDBFE)),
                      onPressed: () => setState(() {
                        _surgerySurgeonController.text = 'On-Duty Surgeon';
                        _leadSurgeonId = null;
                      }),
                    ),
                    if (currentUserName.isNotEmpty)
                      ActionChip(
                        avatar: const Icon(LucideIcons.user, size: 12, color: Color(0xFF7C3AED)),
                        label: Text(currentUserName, style: const TextStyle(fontSize: 10)),
                        backgroundColor: const Color(0xFF7C3AED).withValues(alpha: 0.1),
                        side: const BorderSide(color: Color(0xFFC4B5FD)),
                        onPressed: () => setState(() {
                          _surgerySurgeonController.text = currentUserName;
                          _leadSurgeonId = Get.find<AuthController>().user.value?.uid;
                        }),
                      ),
                    if (_surgerySurgeonController.text.isNotEmpty)
                      ActionChip(
                        avatar: const Icon(LucideIcons.x, size: 12, color: Colors.grey),
                        label: const Text('Clear', style: TextStyle(fontSize: 10, color: Colors.grey)),
                        onPressed: () => setState(() {
                          _surgerySurgeonController.clear();
                          _leadSurgeonId = null;
                        }),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Anesthesia Type & Anesthesiologist Row
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<String>(
                    value: _surgeryAnesthesiaType,
                    decoration: InputDecoration(
                      labelText: 'Anesthesia Type',
                      prefixIcon: const Icon(LucideIcons.syringe, size: 18, color: Color(0xFF7C3AED)),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    items: [
                      'General Anesthesia',
                      'Spinal / Epidural',
                      'Regional Block',
                      'Local / Infiltration',
                      'Procedural Sedation / MAC',
                      'TIVA',
                    ].map((anes) {
                      return DropdownMenuItem(value: anes, child: Text(anes, style: const TextStyle(fontSize: 12)));
                    }).toList(),
                    onChanged: (v) => setState(() => _surgeryAnesthesiaType = v ?? 'General Anesthesia'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _surgeryAnesthesiaDoctorController,
                    onChanged: (_) => _anesthesiaDoctorId = null,
                    decoration: InputDecoration(
                      labelText: 'Anesthesiologist (Optional)',
                      hintText: 'e.g. Dr. Robert Lee',
                      prefixIcon: const Icon(LucideIcons.stethoscope, size: 18),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Pre-op Diagnosis & Consent Row
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _surgeryPreOpDiagController,
                    decoration: InputDecoration(
                      labelText: 'Pre-op Diagnosis / Indication',
                      hintText: 'e.g. Acute peritonitis, Tibial shaft fracture',
                      prefixIcon: const Icon(LucideIcons.activity, size: 18),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                FilterChip(
                  avatar: Icon(
                    _surgeryConsentObtained ? LucideIcons.circleCheck : LucideIcons.circle,
                    size: 16,
                    color: _surgeryConsentObtained ? Colors.green : Colors.grey,
                  ),
                  label: const Text('Consent Signed', style: TextStyle(fontSize: 11)),
                  selected: _surgeryConsentObtained,
                  selectedColor: Colors.green.withValues(alpha: 0.15),
                  side: BorderSide(
                    color: _surgeryConsentObtained ? Colors.green : (isDark ? const Color(0xFF334155) : Colors.grey.shade300),
                  ),
                  onSelected: (v) => setState(() => _surgeryConsentObtained = v),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Surgical Notes / Special Pre-op Requirements
            TextField(
              controller: _surgeryNotesController,
              decoration: InputDecoration(
                labelText: 'Special Pre-Op Requirements / Surgical Notes',
                hintText: 'e.g. NPO after midnight, crossmatch 2 units PRBC on hold, C-arm required in OT',
                prefixIcon: const Icon(LucideIcons.fileText, size: 18),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),

            if (_editingSurgeryId != null) ...[
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton.icon(
                    onPressed: () {
                      setState(() {
                        _editingSurgeryId = null;
                        _surgeryProcedureController.clear();
                        _surgeryNotesController.clear();
                      });
                    },
                    icon: const Icon(LucideIcons.x, size: 14),
                    label: const Text('Cancel Editing', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ],
          ],
        );

      case ActionCategory.monitoring:
        return Row(
          children: [
            Expanded(
              child: TextField(
                controller: _monParamController,
                decoration: const InputDecoration(labelText: 'Monitoring Parameter', isDense: true),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _monFreqController,
                decoration: const InputDecoration(labelText: 'Frequency (e.g. q15m, q4h)', isDense: true),
              ),
            ),
          ],
        );

      case ActionCategory.nursingInstruction:
        return Column(
          children: [
            TextField(
              controller: _nursingInstructionController,
              decoration: const InputDecoration(labelText: 'Nursing Instruction (NPO, Strict I/O, Fall Precautions)', isDense: true),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _nursingNotesController,
              decoration: const InputDecoration(labelText: 'Special Notes', isDense: true),
            ),
          ],
        );

      case ActionCategory.followUp:
        return Column(
          children: [
            TextField(
              controller: _followUpTitleController,
              decoration: const InputDecoration(labelText: 'Follow-up Task / Target (e.g. Repeat CT in 48h)', isDense: true),
            ),
          ],
        );

      case ActionCategory.referral:
        return const Text('Referral Action configured with default transfer protocol.');

      case ActionCategory.disposition:
        return Column(
          children: [
            DropdownButtonFormField<String>(
              value: _dispositionType,
              decoration: const InputDecoration(labelText: 'Disposition Type', isDense: true),
              items: ['Admit', 'Transfer ICU', 'Transfer Ward', 'Discharge', 'Referral']
                  .map((d) => DropdownMenuItem(value: d, child: Text(d)))
                  .toList(),
              onChanged: (v) => setState(() => _dispositionType = v!),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _dispositionDestinationController,
              decoration: const InputDecoration(labelText: 'Destination Unit / Discharge Notes', isDense: true),
            ),
          ],
        );
    }
  }


  Widget _buildPlanOrderActionCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required Color bgColor,
    required Color borderColor,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 142,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: borderColor, width: 1.5),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, color: color, size: 16),
                  ),
                  Icon(LucideIcons.arrowUpRight, color: color.withValues(alpha: 0.6), size: 14),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                title,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: color,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 10,
                  color: color.withValues(alpha: 0.8),
                  height: 1.2,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }



  Widget _buildLabTestFilterChip(String test) {
    final isSelected = _selectedLabTests.contains(test);
    return FilterChip(
      label: Text(test, style: const TextStyle(fontSize: 11)),
      selected: isSelected,
      selectedColor: const Color(0xFF8B5CF6).withValues(alpha: 0.2),
      checkmarkColor: const Color(0xFF8B5CF6),
      side: BorderSide(
        color: isSelected ? const Color(0xFF8B5CF6) : Colors.grey.shade300,
      ),
      onSelected: (val) {
        setState(() {
          if (val) {
            _selectedLabTests.add(test);
          } else {
            _selectedLabTests.remove(test);
          }
        });
      },
    );
  }

  void _addCustomLabTest() {
    final text = _customLabTestController.text.trim();
    if (text.isNotEmpty) {
      setState(() {
        if (!_selectedLabTests.contains(text)) {
          _selectedLabTests.add(text);
        }
        _customLabTestController.clear();
      });
    }
  }
}
