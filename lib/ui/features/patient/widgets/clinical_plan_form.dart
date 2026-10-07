import 'dart:async';
import 'dart:convert' show jsonEncode;
import 'dart:math' show Random;
import 'package:collection/collection.dart' show DeepCollectionEquality;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:board_datetime_picker/board_datetime_picker.dart';
import '../../../../data/models/clinical_plan_model.dart';
import '../../../../data/models/care_order_kind.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/lab_models.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/clinical_entry.dart';
import '../../../../data/models/outpatient_clinic.dart';
import '../../../../data/models/ward.dart';
import '../../../../data/models/care_unit_routing.dart';
import '../../dashboard/widgets/care_unit_pickers.dart';
import '../../../../data/models/user_profile.dart';
import '../../../../data/repositories/auth_repository.dart';
import '../../../../data/models/clinical_plan_template.dart';
import '../../dashboard/widgets/template_editor_dialog.dart';
import '../../../../data/services/clinical_plan_templates.dart';
import '../../../../data/models/order_presets.dart';
import 'order_set_picker.dart';
import 'lab_test_picker.dart';
import '../../../../data/services/database_service.dart';
import '../../../../data/services/service_provider.dart';
import '../../../../data/models/app_permissions.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../surgery/controllers/surgery_controller.dart';
import '../controllers/diagnosis_controller.dart';
import '../../../../data/models/diagnosis_model.dart';
import '../controllers/form_draft.dart';
import '../controllers/medication_controller.dart';
import '../../../../data/models/prescription.dart';
import 'prescription_list_widget.dart';
import '../controllers/patient_controller.dart';
import 'medication_action_dialogs.dart';
import 'prescription_form_dialog.dart';
import 'unified_medication_form_dialog.dart';
import 'medication_action_trail_widget.dart';
import '../../workspace/widgets/patient_scope.dart';
import '../../../../data/models/clinical_module.dart';
import 'allergy_plan_gate.dart';
import 'care_order_fields.dart';
import 'standing_frequency_hint.dart';
import '../../../../data/models/order_repeat.dart';
import '../../../../data/models/order_duplicates.dart';
import '../../../../data/models/clinical_action_step.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'lab_draw_timing.dart';
import '../../../../data/models/lab_draw_schedule.dart';

/// How the clinician left the plan form.
enum PlanFormExit {
  /// The plan was saved; its draft is gone.
  saved,

  /// Discarded on purpose; the draft is gone.
  discarded,

  /// Closed without saving; the draft is kept for when they come back.
  keptDraft,
}

/// The diagnoses an order form may offer for one encounter, gathered from
/// every place they are held: the shared [DiagnosisController] (only while it
/// holds this encounter, and this patient's chronic problems), the chart
/// session's clinical entries for this encounter, and any diagnoses the form
/// read from the database itself.
///
/// One controller serves every chart, so it is read through
/// [DiagnosisController.diagnosesOf]: reading its lists directly used to
/// offer, and pre-select as a pre-op diagnosis, another encounter's.
class PlanFormDiagnoses {
  /// This encounter's active diagnoses: the only ones a pre-op diagnosis is
  /// pre-selected from.
  final List<String> encounter;

  /// The patient's chronic problems, offered but never pre-selected.
  final List<String> chronic;

  /// Names handed in by the page, offered as they are.
  final List<String> passed;

  const PlanFormDiagnoses({
    this.encounter = const [],
    this.chronic = const [],
    this.passed = const [],
  });

  /// Everything that may be offered, each name once, this encounter's first.
  List<String> get offered => {...encounter, ...passed, ...chronic}.toList();

  static bool _isChronic(DiagnosisModel d) =>
      d.scope == DiagnosisScope.chronicProblem || d.stage == DiagnosisStage.chronicCondition;

  static PlanFormDiagnoses collect({
    required String patientId,
    required String encounterId,
    Iterable<String> passed = const [],
    Iterable<DiagnosisModel> streamed = const [],
  }) {
    final encounter = <String>{};
    final chronic = <String>{};
    void add(Set<String> into, String name) {
      final n = name.trim();
      if (n.isNotEmpty) into.add(n);
    }

    void consider(DiagnosisModel d) {
      if (d.patientId.isNotEmpty && d.patientId != patientId) return;
      if (d.encounterId == encounterId) {
        if (DiagnosisController.isActive(d)) add(encounter, d.diagnosisName);
      } else if (_isChronic(d) && DiagnosisController.isActive(d)) {
        add(chronic, d.diagnosisName);
      }
    }

    if (Get.isRegistered<DiagnosisController>()) {
      final dx = Get.find<DiagnosisController>();
      // Null until this encounter's have loaded: another chart's are not
      // this encounter's.
      for (final d in dx.diagnosesOf(encounterId) ?? const <DiagnosisModel>[]) {
        if (DiagnosisController.isActive(d)) add(encounter, d.diagnosisName);
      }
      if (dx.currentPatientId == patientId) {
        for (final d in dx.patientChronicProblems) {
          if (d.patientId.isEmpty || d.patientId == patientId) add(chronic, d.diagnosisName);
        }
      }
    }
    if (Get.isRegistered<PatientController>()) {
      try {
        for (final e in PatientScope.sessionFor(patientId).selectedEncounterClinicalEntries) {
          if (e.encounterId == encounterId &&
              e.type == ClinicalEntryType.diagnosis &&
              e.diagnosis != null) {
            add(encounter, e.diagnosis!.diagnosisName);
          }
        }
      } catch (_) {}
    }
    streamed.forEach(consider);
    final handed = <String>{};
    for (final n in passed) {
      add(handed, n);
    }
    return PlanFormDiagnoses(
      encounter: encounter.toList(),
      chronic: chronic.difference(encounter).toList(),
      passed: handed.difference(encounter).difference(chronic).toList(),
    );
  }
}

/// [value] as JSON can carry it: a date as UTC ISO text, an enum by name, a
/// set as a list. Anything else JSON cannot carry becomes null rather than
/// costing the whole draft (DraftPersistence drops a value it cannot encode).
Object? _draftJson(Object? value) {
  if (value == null || value is String || value is bool) return value;
  if (value is num) return value.isFinite ? value : null;
  if (value is DateTime) return value.toUtc().toIso8601String();
  if (value is Enum) return value.name;
  if (value is Map) {
    return <String, Object?>{
      for (final e in value.entries) e.key.toString(): _draftJson(e.value),
    };
  }
  if (value is Iterable) return [for (final e in value) _draftJson(e)];
  return null;
}

DateTime? _draftDate(Object? value) =>
    value is String ? DateTime.tryParse(value)?.toLocal() : null;

T? _draftEnum<T extends Enum>(List<T> values, Object? value) =>
    value is String ? values.asNameMap()[value] : null;

/// A staged order as the plan form's draft keeps it: JSON, so a refresh or a
/// restart brings it back. Its own [ClinicalAction.toMap], what every order
/// carries beside it, and the few fields a staged medicine has that its map
/// leaves out.
Map<String, Object?> stagedActionToDraft(ClinicalAction action) {
  final map = _draftJson({...action.toMap(), ...action.carriedDetails}) as Map<String, Object?>;
  if (action is MedicationActionOrder) {
    map['draft.actionChanges'] = _draftJson(action.actionChanges);
    map['draft.originStartedById'] = action.originStartedById;
    map['draft.actionLogId'] = action.actionLogId;
  }
  return map;
}

/// The order [stagedActionToDraft] wrote, or null when [raw] is not one.
ClinicalAction? stagedActionFromDraft(Object? raw) {
  if (raw is! Map) return null;
  try {
    final map = Map<String, dynamic>.from(raw);
    final action = parseClinicalActionFromMap(map);
    if (action is! MedicationActionOrder) return action;
    final changes = map['draft.actionChanges'];
    return MedicationActionOrder(
      id: action.id,
      patientId: action.patientId,
      encounterId: action.encounterId,
      planId: action.planId,
      diagnosisId: action.diagnosisId,
      requestedBy: action.requestedBy,
      requestedById: action.requestedById,
      createdAt: action.createdAt,
      updatedAt: action.updatedAt,
      priority: action.priority,
      status: action.status,
      orderType: action.orderType,
      medication: action.medication,
      dose: action.dose,
      route: action.route,
      frequency: action.frequency,
      duration: action.duration,
      indication: action.indication,
      instructions: action.instructions,
      actionLogId: map['draft.actionLogId'] as String?,
      originPlanId: action.originPlanId,
      originPlanTitle: action.originPlanTitle,
      originStartedAt: action.originStartedAt,
      originStartedBy: action.originStartedBy,
      originStartedById: map['draft.originStartedById'] as String?,
      actionReason: action.actionReason,
      actionChanges: changes is Map
          ? {
              for (final e in changes.entries)
                if (e.value is Map)
                  e.key.toString(): {
                    for (final f in (e.value as Map).entries) f.key.toString(): '${f.value}',
                  },
            }
          : null,
      therapyCategory: action.therapyCategory,
      fluidProfile: action.fluidProfile,
      underlyingOrder: action.underlyingOrder,
    );
  } catch (e) {
    // One unreadable order is dropped rather than the whole draft.
    debugPrint('A staged order in the plan draft could not be read: $e');
    return null;
  }
}

/// A new id for one save of a plan: a version 4 uuid, which
/// create_clinical_plan takes as the plan's id and answers again with the
/// plan already made when the same save is sent twice.
String newPlanSaveRequestId([Random? random]) {
  final r = random ?? Random.secure();
  // Bytes one at a time: on the web `1 << 32` is 0.
  final bytes = List<int>.generate(16, (_) => r.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')].join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-${hex.substring(20)}';
}

/// The new clinical plan form: one plan, the orders staged under it, and the
/// narrative that ties them together.
///
/// Hosted as a page (`ClinicalPlanFormView`, `/encounters/:id/plan`) rather
/// than a dialog, and route-agnostic: it reports section changes and exits,
/// and the page decides where they lead.
///
/// Everything typed or chosen is mirrored into the chart's draft store, so
/// leaving the form any way other than Save or Discard - the tab strip, the
/// sidebar, Back - loses nothing. The snapshot is plain JSON (staged orders
/// by their maps, choices by name, dates as ISO text), so the store's disk
/// copy brings it back after a browser reload or a restart too; closing the
/// chart's tab discards the draft with the chart.
class ClinicalPlanForm extends StatefulWidget {
  final String patientId;
  final String encounterId;
  final Patient? patient;
  final ClinicalService? encounter;
  final List<String> activeDiagnoses;
  final bool isErEncounter;
  /// The order section on screen. Owned by the location: see
  /// [onSectionChanged].
  final ActionCategory initialCategory;

  /// The plan type a new plan starts as. A restored draft keeps its own.
  final PlanType? initialPlanType;

  /// Called when the clinician moves to another order section, so the page can
  /// put it in the URL.
  final ValueChanged<ActionCategory>? onSectionChanged;

  /// Called when the clinician saves, discards, or closes the form.
  final ValueChanged<PlanFormExit>? onExit;

  /// Optional pre-computed flag or existing plans list to check if patient already has an initial management plan.
  final bool? hasInitialManagementPlan;
  final List<ClinicalPlan>? existingPlans;

  /// A plan to add orders to, instead of making a new one. The plan's own
  /// type, title and narrative are not asked for again; only its orders.
  final ClinicalPlan? addingTo;

  /// Orders placed outside any plan (place_orders), unless the clinician
  /// chooses an open plan to put them in. No plan type, title or narrative.
  final bool outsidePlan;

  /// Opens the order set picker over the form as it first appears: the
  /// Order menu's "Order set" is a step from the picker, not from the form.
  final bool openOrderSets;

  const ClinicalPlanForm({
    super.key,
    required this.patientId,
    required this.encounterId,
    this.patient,
    this.encounter,
    this.activeDiagnoses = const [],
    this.isErEncounter = false,
    this.initialCategory = ActionCategory.laboratory,
    this.initialPlanType,
    this.hasInitialManagementPlan,
    this.existingPlans,
    this.addingTo,
    this.outsidePlan = false,
    this.openOrderSets = false,
    this.onSectionChanged,
    this.onExit,
  });

  @override
  State<ClinicalPlanForm> createState() => _ClinicalPlanFormState();
}

class _ClinicalPlanFormState extends State<ClinicalPlanForm> {
  final _titleController = TextEditingController();
  final _narrativeController = TextEditingController();
  PlanType _selectedPlanType = PlanType.initialManagement;
  bool _hasInitialManagementPlan = false;
  StreamSubscription? _plansEncounterSub;
  bool _isSaving = false;
  bool _isNarrativeCustomized = false;

  final List<ClinicalAction> _stagedActions = [];

  /// Only orders: added to a plan, or placed outside any. The plan's type,
  /// title and narrative are not asked for.
  bool get _ordersOnly => widget.addingTo != null || widget.outsidePlan;

  /// The encounter's open plans, which orders placed from the order form may
  /// go into instead of the list of orders outside a plan.
  List<ClinicalPlan> _openPlans = const [];

  /// The open plan the clinician chose for these orders; null puts them
  /// outside any plan.
  String? _placeIntoPlanId;
  StreamSubscription? _templatesSub;
  List<ClinicalPlanTemplate> _dynamicTemplates = [];

  /// What this plan's orders wait for before they start - "On arrival from
  /// theatre" - or null when they start as saved. Medications start as
  /// written either way.
  String? _holdUntil;

  /// The orders as they are saved: a repeating lab request as one timed
  /// order per draw, numbered in its series; then held, when the plan is.
  List<ClinicalAction> get _ordersToSave {
    final now = DateTime.now();
    final orders = [
      for (final a in _stagedActions)
        if (a is LabActionOrder && (a.seriesCount ?? 1) > 1)
          ...expandLabSeries(a, seriesId: newLabSeriesId(), now: now)
        else
          a,
    ];
    return _holdUntil == null ? orders : heldUntil(orders, _holdUntil!);
  }

  bool get _hasHoldableOrders => _stagedActions.any(
      (a) => a is! MedicationActionOrder && a.actionCategory != ActionCategory.medication);

  Future<void> _chooseHold() async {
    final chosen = await showDialog<String>(
      context: context,
      builder: (_) => const _HoldUntilDialog(),
    );
    if (chosen != null && mounted) setState(() => _holdUntil = chosen);
  }
  ActionCategory _selectedCategory = ActionCategory.laboratory;

  // Lab form controllers
  final List<String> _selectedLabTests = [];
  final _labNotesController = TextEditingController();

  /// How soon each kind of order is wanted. Null until the clinician picks
  /// one: none is chosen for them, in the ER either.
  ActionPriority? _labPriority;

  /// When to draw, and whether it repeats; one draw now until chosen.
  LabDrawTiming _labTiming = LabDrawTiming.now;

  /// The hospital's round times, for "Morning round" and "Evening round".
  LabRoundTimes _roundTimes = LabRoundTimes.defaults;

  // Imaging form controllers. No modality or site until one is picked.
  String? _imagingModality;
  final _imagingBodySiteController = TextEditingController();
  final _imagingBodySiteFocus = FocusNode();
  final _imagingIndicationController = TextEditingController();
  bool _imagingContrast = false;
  ActionPriority? _imagingPriority;

  // Medication form controllers. Medicines are written in
  // UnifiedMedicationFormDialog; these only ride along in the draft, and
  // start empty: no drug or regimen is chosen for the clinician.
  final _medSearchController = TextEditingController();
  final _medNameController = TextEditingController();
  final _medDoseController = TextEditingController();
  final _medUnitController = TextEditingController();
  final _medRouteController = TextEditingController();
  final _medFreqController = TextEditingController();
  final _medDurationController = TextEditingController();
  final _medIndicationController = TextEditingController();
  final _medInstructionsController = TextEditingController();

  final _medMinIntervalController = TextEditingController();
  final _medMaxDailyDoseController = TextEditingController();
  final _medRateController = TextEditingController();
  final _medConcentrationController = TextEditingController();
  final _medAdjustmentsController = TextEditingController();
  final _medMonitoringController = TextEditingController();

  // Procedure form controllers
  final _procNameController = TextEditingController();
  final _procIndicationController = TextEditingController();
  final _procNameFocus = FocusNode();
  bool _procConsent = false;
  ActionPriority? _procPriority;

  // Bedside form controllers
  final _bedsideNameController = TextEditingController();
  final _bedsideInstructionsController = TextEditingController();
  final _bedsideNameFocus = FocusNode();
  final _surgeryProcedureFocus = FocusNode();
  final _monParamFocus = FocusNode();
  final _nursingInstructionFocus = FocusNode();
  ActionPriority? _bedsidePriority;

  // Consult form controllers. No specialty until one is picked.
  String? _consultSpecialty;

  /// The hospital's service lines a consult may be sent to: every active
  /// one but the team that already owns this patient.
  List<ConsultSpecialty> _consultTeams() {
    if (!Get.isRegistered<PatientController>()) return const [];
    final own = widget.encounter?.serviceLineId;
    final lines = Get.find<PatientController>()
        .serviceLines
        .where((l) => l.isActive && l.id != own && l.code.trim().isNotEmpty)
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return [for (final l in lines) ConsultSpecialty.forLine(l.code, l.name)];
  }
  final _consultReasonController = TextEditingController();

  /// The teams an operation may be done by, to suggest for its specialty:
  /// the hospital's own active service lines.
  List<String> _surgicalSpecialtyOptions() {
    if (!Get.isRegistered<PatientController>()) return const [];
    final lines = Get.find<PatientController>()
        .serviceLines
        .where((l) => l.isActive && l.name.trim().isNotEmpty)
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return [for (final l in lines) l.name.trim()];
  }

  /// How soon the consult is wanted. Its urgency is this priority's name.
  ActionPriority? _consultPriority;

  // Surgery inline form controllers & state. Nothing clinical is chosen for
  // the clinician: no urgency, region, surgeon, day or time until picked.
  final _surgeryProcedureController = TextEditingController();
  final _surgerySurgeonController = TextEditingController();
  final _surgeryAssistantSurgeonController = TextEditingController();
  final _surgeryPreOpDiagController = TextEditingController();
  final _surgeryNotesController = TextEditingController();
  final _surgerySpecialtyController = TextEditingController();
  final _surgerySpecialtyFocus = FocusNode();
  String _surgeryRoom = 'TBD';
  String? _surgeryUrgency;

  /// Where on the body the operation is: the procedure's region.
  AnatomicalRegion? _surgeryRegion;

  /// The day of the operation, as a date; null until chosen.
  DateTime? _surgeryScheduledDate;

  /// The time on that day; null until a session or a time is chosen, or
  /// while it is queued ([_surgeryIsTimeTBD]).
  TimeOfDay? _surgeryTime;
  bool _surgeryConsentObtained = false;
  bool _surgeryIsTimeTBD = false;
  int? _editingActionIndex;
  String? _editingSurgeryId;
  String? _leadSurgeonId;
  String? _assistantSurgeonId;
  bool _showAssistantSurgeonField = false;
  final Set<String> _selectedSurgeryDiagnoses = {};
  bool _hasInitialSurgeryDiagnosisPopulated = false;


  void _clearCategoryInputs(ActionCategory category) {
    switch (category) {
      case ActionCategory.laboratory:
        _selectedLabTests.clear();
        _labNotesController.clear();
        _labTiming = LabDrawTiming.now;
        break;
      case ActionCategory.radiology:
        _imagingIndicationController.clear();
        _imagingBodySiteController.clear();
        break;
      case ActionCategory.procedure:
        _procNameController.clear();
        _procIndicationController.clear();
        break;
      case ActionCategory.bedsideIntervention:
        _bedsideNameController.clear();
        _bedsideInstructionsController.clear();
        break;
      case ActionCategory.consultation:
        _consultReasonController.clear();
        break;
      case ActionCategory.monitoring:
        _monParamController.clear();
        _monFreqController.clear();
        break;
      case ActionCategory.nursingInstruction:
        _nursingInstructionController.clear();
        _nursingNotesController.clear();
        _nursingFreqController.clear();
        _careSpec = _careKind == null ? null : CareSpec(_careKind!);
        break;
      case ActionCategory.followUp:
        _followUpTitleController.clear();
        _followUpTargetDate = null;
        break;
      case ActionCategory.surgery:
        _surgeryProcedureController.clear();
        _surgeryAssistantSurgeonController.clear();
        _assistantSurgeonId = null;
        _showAssistantSurgeonField = false;
        _surgeryNotesController.clear();
        break;
      case ActionCategory.disposition:
      case ActionCategory.referral:
        _dispositionInstructionsCtrl.clear();
        _dispositionSummaryCtrl.clear();
        _dispositionHospitalCtrl.clear();
        _dispositionDeptCtrl.clear();
        _dispositionReasonCtrl.clear();
        _dispositionTransferReasonCtrl.clear();
        _dispositionBedCtrl.clear();
        _takeHomeMeds.clear();
        break;
      case ActionCategory.medication:
        break;
    }
  }

  void _cancelEditingAction() {
    setState(() {
      _clearAddError();
      final cat = _selectedCategory;
      _editingActionIndex = null;
      _editingSurgeryId = null;
      _clearCategoryInputs(cat);
    });
  }

  void _editStagedMedication(MedicationActionOrder medAct, int idx) {
    final staged = medAct.toMedicationOrder();
    if (staged.isPrescription) {
      showDialog(
        context: context,
        builder: (ctx) => PrescriptionFormDialog(
          patientId: widget.patientId,
          encounterId: widget.encounterId,
          planId: '',
          originalOrder: staged,
          submitLabel: 'Update prescription',
          onSubmit: (order) {
            String? note;
            setState(() {
              note = _stageAction(
                MedicationActionOrder.fromMedicationOrder(
                  order,
                  originPlanTitle: medAct.originPlanTitle,
                  requestedBy: medAct.requestedBy,
                  requestedById: medAct.requestedById,
                ),
                editingIndex: idx,
              );
            });
            _toldAboutStaging(note);
          },
        ),
      );
      return;
    }
    showDialog(
      context: context,
      builder: (ctx) => UnifiedMedicationFormDialog(
        patientId: widget.patientId,
        encounterId: widget.encounterId,
        planId: '',
        isErEncounter: widget.isErEncounter,
        mode: UnifiedMedicationFormMode.plan,
        originalOrder: medAct.toMedicationOrder(),
        onSubmit: (order, {changes, adjustmentReason}) {
          String? note;
          setState(() {
            note = _stageAction(
              MedicationActionOrder.fromMedicationOrder(
                order,
                originPlanTitle: medAct.originPlanTitle,
                requestedBy: medAct.requestedBy,
                requestedById: medAct.requestedById,
                actionReason: adjustmentReason ?? medAct.actionReason,
                actionChanges: changes ?? medAct.actionChanges,
              ),
              editingIndex: idx,
            );
          });
          if (_toldAboutStaging(note)) return;
          AppToast.snackbar(
            'Medication Updated',
            'Updated: ${order.formattedRegimen}',
            backgroundColor: const Color(0xFF065F46),
            colorText: Colors.white,
          );
        },
      ),
    );
  }

  void _editStagedAction(int idx) {
    if (idx < 0 || idx >= _stagedActions.length) return;
    final act = _stagedActions[idx];

    if (act is MedicationActionOrder) {
      _editStagedMedication(act, idx);
      return;
    }

    setState(() {
      _clearAddError();
      _editingActionIndex = idx;
      _selectedCategory = act.actionCategory;
      if (act is DispositionActionOrder) {
        _autoSelectDispositionPlan();
      }

      if (act is LabActionOrder) {
        _labPriority = act.priority;
        _selectedLabTests.clear();
        _selectedLabTests.addAll(act.tests);
        _labNotesController.text = act.clinicalNotes ?? '';
        _labTiming = LabDrawTiming.of(act);
      } else if (act is RadiologyActionOrder) {
        _imagingPriority = act.priority;
        _imagingModality = act.modality;
        _imagingBodySiteController.text = act.bodySite;
        _imagingIndicationController.text = act.clinicalIndication ?? '';
        _imagingContrast = act.contrast;
      } else if (act is ProcedureActionOrder) {
        _procPriority = act.priority;
        _procNameController.text = act.procedureName;
        _procIndicationController.text = act.indication ?? '';
        _procConsent = act.consentObtained;
      } else if (act is BedsideActionOrder) {
        _bedsidePriority = act.priority;
        _bedsideNameController.text = act.interventionName;
        _bedsideInstructionsController.text = act.instructions ?? '';
      } else if (act is ConsultationActionOrder) {
        _consultSpecialty = act.specialty;
        _consultPriority = act.priority;
        _consultReasonController.text = act.reason;
      } else if (act is SurgeryActionOrder) {
        _editingSurgeryId = act.id;
        _surgeryProcedureController.text = act.procedureName;
        _surgerySurgeonController.text =
            act.operatingSurgeon ?? act.surgeonName;
        _surgeryAssistantSurgeonController.text =
            act.assistantSurgeon ??
            (act.operativeReport?.assistantSurgeon ?? '');
        _leadSurgeonId = act.operativeReport?.primarySurgeonId;
        _assistantSurgeonId = act.operativeReport?.assistantSurgeonId;
        _showAssistantSurgeonField = _surgeryAssistantSurgeonController.text
            .trim()
            .isNotEmpty;
        _surgeryNotesController.text = act.surgicalNotes ?? '';
        _surgeryRoom =
            (act.operatingRoom != null && act.operatingRoom!.isNotEmpty)
            ? act.operatingRoom!
            : 'TBD';
        _surgeryUrgency = act.urgency.isNotEmpty ? act.urgency.toLowerCase() : null;
        final when = act.preferredDate;
        _surgeryScheduledDate = when == null ? null : DateTime(when.year, when.month, when.day);
        _surgeryIsTimeTBD = act.isTimeTBD;
        _surgeryTime = when == null || act.isTimeTBD ? null : TimeOfDay.fromDateTime(when);
        final primary = act.procedures.firstWhereOrNull((p) => p.isPrimary) ??
            act.procedures.firstOrNull;
        _surgeryRegion = primary?.anatomicalRegion;
        _surgerySpecialtyController.text = primary?.specialty ?? '';
        _surgeryConsentObtained = act.consentObtained;
        _selectedSurgeryDiagnoses.clear();
        // The order's own diagnoses, not the encounter's on top of them.
        _hasInitialSurgeryDiagnosisPopulated = true;
        if (act.preOpDiagnosis != null && act.preOpDiagnosis!.isNotEmpty) {
          final split = act.preOpDiagnosis!.split(RegExp(r'[,;]\s*'));
          for (final s in split) {
            if (s.trim().isNotEmpty) {
              _selectedSurgeryDiagnoses.add(s.trim());
            }
          }
        }
      } else if (act is MonitoringActionOrder) {
        _monParamController.text = act.parameter;
        _monFreqController.text = act.frequency;
      } else if (act is NursingInstructionActionOrder) {
        _nursingInstructionController.text = act.instruction;
        _nursingNotesController.text = act.notes ?? '';
        _nursingFreqController.text = act.frequency ?? '';
        _careKind = act.careKind;
        _careSpec = act.careSpec;
      } else if (act is FollowUpActionOrder) {
        _followUpTitleController.text = act.followUpTitle;
        _followUpTargetDate = act.targetDate;
      } else if (act is DispositionActionOrder) {
        _selectedDisposition = act.disposition;
        _dispositionCondition = act.conditionAtDisposition;
        _dispositionIsImmediate = act.isImmediate;
        _dispositionIsDaycare = act.isDaycare ?? false;
        if (act.scheduledDate != null) {
          _dispositionScheduledAdmDate = act.scheduledDate!;
          _dispositionOpdDate = act.scheduledDate!;
        }
        _dispositionWardId = act.targetWardId;
        if (act.targetClinicId != null && Get.isRegistered<PatientController>()) {
          _dispositionClinic = Get.find<PatientController>()
              .outpatientClinics
              .firstWhereOrNull((c) => c.id == act.targetClinicId);
        }
        _dispositionBedCtrl.text = act.bedNumber ?? '';
        _dispositionInstructionsCtrl.text = act.instructions ?? '';
        _dispositionSummaryCtrl.text = act.dischargeSummary ?? '';
        _dispositionHospitalCtrl.text = act.receivingFacility ?? '';
        _dispositionDeptCtrl.text = act.targetDepartment ?? '';
        _dispositionReasonCtrl.text = act.transferReason ?? '';
        _dispositionTransferReasonCtrl.text = act.transferReason ?? '';
        _dispositionTransportMode = act.transportMode;
        _dispositionEscort = act.escortPersonnel;
        _dispositionEnRouteSupportCtrl.text = act.enRouteSupport ?? '';
        _dispositionReceivingDoctorCtrl.text = act.receivingPhysician ?? '';
        _dispositionReceivingPhoneCtrl.text = act.receivingContact ?? '';
        _takeHomeMeds.clear();
        if (act.takeHomeMedications != null) {
          // Lines the prescriptions wrote are shown by the prescriptions themselves.
          final prescribed = _currentPrescriptionLines().toSet();
          _takeHomeMeds.addAll(act.takeHomeMedications!.where((m) => !prescribed.contains(m)));
        }
        _chkDischargeVitalsStable =
            act.checklistItems?.contains('Vitals Stable (<2h)') ?? false;
        _chkDischargeLinesRemoved =
            act.checklistItems?.contains('Lines / Cannulas Removed') ?? false;
        _chkDischargeMedsExplained =
            act.checklistItems?.contains('Take-Home Meds Explained') ?? false;
        _chkDischargeFollowUpCommunicated =
            act.checklistItems?.contains('Follow-up Plan Communicated') ?? false;
      }
    });
  }

  // Monitoring and nursing form controllers: empty until the clinician
  // says what to monitor or do - they used to start as vital signs q4h and
  // NPO.
  final _monParamController = TextEditingController();
  final _monFreqController = TextEditingController();
  final _nursingInstructionController = TextEditingController();
  final _nursingNotesController = TextEditingController();

  /// The care order being written - code status, diet, a device - or null
  /// for a plain instruction, and what it says so far.
  CareOrderKind? _careKind;
  CareSpec? _careSpec;

  /// How often a repeated instruction is carried out ("q2h"); empty for one
  /// that is simply kept to ("NPO").
  final _nursingFreqController = TextEditingController();

  // Follow up form controllers
  final _followUpTitleController = TextEditingController();
  DateTime? _followUpTargetDate;

  // Rich Disposition form controllers & state. External referral is a
  // disposition to referToHospital, so its fields live here too.
  //
  // None is chosen for the clinician: the outcome, the condition, whether
  // an admission is now or later, the clinic and the dates are all picked.
  EncounterDisposition? _selectedDisposition;
  bool? _dispositionIsImmediate;
  String? _dispositionCondition;
  final _dispositionInstructionsCtrl = TextEditingController();
  final _dispositionSummaryCtrl = TextEditingController();
  final _dispositionHospitalCtrl = TextEditingController();
  final _dispositionDeptCtrl = TextEditingController();
  final _dispositionReasonCtrl = TextEditingController();
  final _dispositionTransferReasonCtrl = TextEditingController();
  OutpatientClinic? _dispositionClinic;
  DateTime? _dispositionOpdDate;
  final _dispositionOpdReasonCtrl = TextEditingController();
  Ward? _dispositionWard;
  String? _dispositionWardId;
  final _dispositionBedCtrl = TextEditingController();
  DateTime? _dispositionScheduledAdmDate;
  bool _dispositionIsDaycare = false;

  // Take-Home Prescriptions state: medicines are the visit's prescriptions;
  // [_takeHomeMeds] is anything else to take (a dressing kit, say).
  final List<String> _takeHomeMeds = [];

  /// The visit's current prescriptions, as the lines a disposition keeps.
  Iterable<String> _currentPrescriptionLines() => PatientScope.medicationsFor(widget.patientId)
      .orders
      .where((o) => o.encounterId == widget.encounterId && o.isPrescription && o.isLive)
      .map(Prescriptions.takeHomeLine);
  final _takeHomeMedInputCtrl = TextEditingController();

  // Referral Transport & Escort Logistics state
  String? _dispositionTransportMode;
  String? _dispositionEscort;
  final _dispositionEnRouteSupportCtrl = TextEditingController();
  final _dispositionReceivingDoctorCtrl = TextEditingController();
  final _dispositionReceivingPhoneCtrl = TextEditingController();

  // Pre-Discharge Safety Checklist state. Unticked to start: ticking an item
  // is the clinician saying it was done, and only ticked items are saved.
  bool _chkDischargeVitalsStable = false;
  bool _chkDischargeLinesRemoved = false;
  bool _chkDischargeMedsExplained = false;
  bool _chkDischargeFollowUpCommunicated = false;

  // Stream subscriptions for live diagnoses: this encounter's, and the
  // patient's (of which only chronic problems are offered).
  StreamSubscription? _dxEncounterSub;
  StreamSubscription? _dxPatientSub;
  List<DiagnosisModel> _encounterStreamDiagnoses = const [];
  List<DiagnosisModel> _patientStreamDiagnoses = const [];

  /// The diagnoses this form may offer, from every source it has.
  PlanFormDiagnoses _diagnoses() => PlanFormDiagnoses.collect(
        patientId: widget.patientId,
        encounterId: widget.encounterId,
        passed: widget.activeDiagnoses,
        streamed: [..._encounterStreamDiagnoses, ..._patientStreamDiagnoses],
      );


  // --- Draft -----------------------------------------------------------------
  //
  // The whole form is mirrored into the chart's draft store as one snapshot,
  // text fields and choices alike, so everything comes back as it was left.

  /// This form's slice of the chart's drafts - one per encounter, so two
  /// encounters open in one chart do not share a plan, and one per plan
  /// being added to, so orders half-added to one plan are not taken for a
  /// new plan's, or another's.
  late final FormDraft _draft = PatientScope.sessionFor(
    widget.patientId,
  ).drafts.form(
        widget.outsidePlan
            ? 'plan:${widget.encounterId}:orders'
            : widget.addingTo == null
                ? 'plan:${widget.encounterId}'
                : 'plan:${widget.encounterId}:add:${widget.addingTo!.id}',
      );

  /// The form as it stood before the clinician touched it. Only a difference
  /// from this is kept as a draft, so opening the form and leaving does not
  /// mark the chart as holding unsaved work.
  late Map<String, Object?> _pristine;

  /// Set once the plan is saved or discarded; the draft must not come back.
  bool _finished = false;

  Map<String, Object?>? _pendingDraft;
  bool _draftWriteScheduled = false;

  Map<String, TextEditingController> get _textFields => {
        'title': _titleController,
        'narrative': _narrativeController,
        'labNotes': _labNotesController,
        'imagingBodySite': _imagingBodySiteController,
        'imagingIndication': _imagingIndicationController,
        'medSearch': _medSearchController,
        'medName': _medNameController,
        'medDose': _medDoseController,
        'medUnit': _medUnitController,
        'medRoute': _medRouteController,
        'medFreq': _medFreqController,
        'medDuration': _medDurationController,
        'medIndication': _medIndicationController,
        'medInstructions': _medInstructionsController,
        'medMinInterval': _medMinIntervalController,
        'medMaxDailyDose': _medMaxDailyDoseController,
        'medRate': _medRateController,
        'medConcentration': _medConcentrationController,
        'medAdjustments': _medAdjustmentsController,
        'medMonitoring': _medMonitoringController,
        'procName': _procNameController,
        'procIndication': _procIndicationController,
        'bedsideName': _bedsideNameController,
        'bedsideInstructions': _bedsideInstructionsController,
        'consultReason': _consultReasonController,
        'surgeryProcedure': _surgeryProcedureController,
        'surgerySurgeon': _surgerySurgeonController,
        'surgeryAssistantSurgeon': _surgeryAssistantSurgeonController,
        'surgeryPreOpDiag': _surgeryPreOpDiagController,
        'surgeryNotes': _surgeryNotesController,
        'surgerySpecialty': _surgerySpecialtyController,
        'monParam': _monParamController,
        'monFreq': _monFreqController,
        'nursingInstruction': _nursingInstructionController,
        'nursingNotes': _nursingNotesController,
        'nursingFreq': _nursingFreqController,
        'followUpTitle': _followUpTitleController,
        'dispositionInstructions': _dispositionInstructionsCtrl,
        'dispositionSummary': _dispositionSummaryCtrl,
        'dispositionHospital': _dispositionHospitalCtrl,
        'dispositionDept': _dispositionDeptCtrl,
        'dispositionReason': _dispositionReasonCtrl,
        'dispositionTransferReason': _dispositionTransferReasonCtrl,
        'dispositionOpdReason': _dispositionOpdReasonCtrl,
        'dispositionBed': _dispositionBedCtrl,
        'takeHomeMedInput': _takeHomeMedInputCtrl,
        'dispositionEnRouteSupport': _dispositionEnRouteSupportCtrl,
        'dispositionReceivingDoctor': _dispositionReceivingDoctorCtrl,
        'dispositionReceivingPhone': _dispositionReceivingPhoneCtrl,
      };

  /// Everything the clinician can change, except the section (the URL's), as
  /// plain JSON: the store's disk copy keeps only what JSON carries, and a
  /// value it cannot carry was dropped there without a word - every staged
  /// order lost to a refresh.
  Map<String, Object?> _snapshot() => {
        for (final field in _textFields.entries)
          'text.${field.key}': field.value.text,
        'planType': _selectedPlanType.name,
        'narrativeCustomized': _isNarrativeCustomized,
        'stagedActions': [for (final a in _stagedActions) stagedActionToDraft(a)],
        'holdUntil': _holdUntil,
        'placeIntoPlanId': _placeIntoPlanId,
        'labTests': List.of(_selectedLabTests),
        'labPriority': _labPriority?.name,
        'labTiming': {
          'choice': _labTiming.choice,
          'drawAt': _draftJson(_labTiming.drawAt),
          'everyHours': _labTiming.everyHours,
          'count': _labTiming.count,
        },
        'imagingModality': _imagingModality,
        'imagingContrast': _imagingContrast,
        'imagingPriority': _imagingPriority?.name,
        'procPriority': _procPriority?.name,
        'bedsidePriority': _bedsidePriority?.name,
        'procConsent': _procConsent,
        'consultSpecialty': _consultSpecialty,
        'consultPriority': _consultPriority?.name,
        'surgeryRoom': _surgeryRoom,
        'surgeryUrgency': _surgeryUrgency,
        'surgeryScheduledDate': _draftJson(_surgeryScheduledDate),
        'surgeryTime': _surgeryTime == null
            ? null
            : {'hour': _surgeryTime!.hour, 'minute': _surgeryTime!.minute},
        'surgeryRegion': _surgeryRegion?.name,
        'surgeryConsentObtained': _surgeryConsentObtained,
        'surgeryIsTimeTBD': _surgeryIsTimeTBD,
        'editingActionIndex': _editingActionIndex,
        'editingSurgeryId': _editingSurgeryId,
        'leadSurgeonId': _leadSurgeonId,
        'assistantSurgeonId': _assistantSurgeonId,
        'showAssistantSurgeonField': _showAssistantSurgeonField,
        'surgeryDiagnoses': List.of(_selectedSurgeryDiagnoses),
        'surgeryDiagnosesPopulated': _hasInitialSurgeryDiagnosisPopulated,
        'careKind': _careKind?.name,
        'careSpec': _careSpec == null ? null : _draftJson(_careSpec!.toMap()),
        'followUpTargetDate': _draftJson(_followUpTargetDate),
        'disposition': _selectedDisposition?.name,
        'dispositionIsImmediate': _dispositionIsImmediate,
        'dispositionCondition': _dispositionCondition,
        'dispositionClinicId': _dispositionClinic?.id,
        'dispositionOpdDate': _draftJson(_dispositionOpdDate),
        'dispositionWardId': _dispositionWard?.id ?? _dispositionWardId,
        'dispositionScheduledAdmDate': _draftJson(_dispositionScheduledAdmDate),
        'dispositionIsDaycare': _dispositionIsDaycare,
        'takeHomeMeds': List.of(_takeHomeMeds),
        'transportMode': _dispositionTransportMode,
        'escort': _dispositionEscort,
        'chkVitalsStable': _chkDischargeVitalsStable,
        'chkLinesRemoved': _chkDischargeLinesRemoved,
        'chkMedsExplained': _chkDischargeMedsExplained,
        'chkFollowUpCommunicated': _chkDischargeFollowUpCommunicated,
      };

  /// Puts back what [_snapshot] wrote. A key that is missing, or holds
  /// something else, leaves its field as it is.
  void _apply(Map<String, Object?> draft) {
    T read<T>(String key, T current) {
      if (!draft.containsKey(key)) return current;
      final value = draft[key];
      return value is T ? value : current;
    }

    List<String> strings(String key, List<String> current) {
      final value = draft[key];
      return value is List ? [for (final s in value) if (s is String) s] : current;
    }

    // A nullable choice, by name: present and null is "not chosen".
    T? choice<T extends Enum>(String key, List<T> values, T? current) =>
        draft.containsKey(key) ? _draftEnum(values, draft[key]) : current;

    DateTime? date(String key, DateTime? current) =>
        draft.containsKey(key) ? _draftDate(draft[key]) : current;

    for (final field in _textFields.entries) {
      field.value.text = read('text.${field.key}', field.value.text);
    }
    _selectedPlanType = _draftEnum(PlanType.values, draft['planType']) ?? _selectedPlanType;
    if (_hasInitialManagementPlan &&
        _selectedPlanType == PlanType.initialManagement) {
      final oldDefaultTitle = PlanType.initialManagement.displayName;
      _selectedPlanType = PlanType.custom;
      if (_titleController.text.isEmpty ||
          _titleController.text == oldDefaultTitle) {
        _titleController.text = PlanType.custom.displayName;
      }
    }
    _isNarrativeCustomized = read('narrativeCustomized', _isNarrativeCustomized);
    final staged = draft['stagedActions'];
    if (staged is List) {
      _stagedActions
        ..clear()
        ..addAll([for (final raw in staged) ?stagedActionFromDraft(raw)]);
    }
    _holdUntil = read<String?>('holdUntil', _holdUntil);
    _placeIntoPlanId = read<String?>('placeIntoPlanId', _placeIntoPlanId);
    final labTests = strings('labTests', List.of(_selectedLabTests));
    _selectedLabTests
      ..clear()
      ..addAll(labTests);
    _labPriority = choice('labPriority', ActionPriority.values, _labPriority);
    final timing = draft['labTiming'];
    if (timing is Map) {
      _labTiming = LabDrawTiming(
        choice: timing['choice'] is String ? timing['choice'] as String : 'now',
        drawAt: _draftDate(timing['drawAt']),
        everyHours: (timing['everyHours'] as num?)?.toInt(),
        count: (timing['count'] as num?)?.toInt() ?? LabDrawTiming.now.count,
      );
    }
    _imagingModality = read<String?>('imagingModality', _imagingModality);
    _imagingContrast = read('imagingContrast', _imagingContrast);
    _imagingPriority = choice('imagingPriority', ActionPriority.values, _imagingPriority);
    _procPriority = choice('procPriority', ActionPriority.values, _procPriority);
    _bedsidePriority = choice('bedsidePriority', ActionPriority.values, _bedsidePriority);
    _procConsent = read('procConsent', _procConsent);
    _consultSpecialty = read<String?>('consultSpecialty', _consultSpecialty);
    _consultPriority = choice('consultPriority', ActionPriority.values, _consultPriority);
    _surgeryRoom = read('surgeryRoom', _surgeryRoom);
    _surgeryUrgency = read<String?>('surgeryUrgency', _surgeryUrgency);
    _surgeryScheduledDate = date('surgeryScheduledDate', _surgeryScheduledDate);
    if (draft.containsKey('surgeryTime')) {
      final t = draft['surgeryTime'];
      _surgeryTime = t is Map && t['hour'] is num && t['minute'] is num
          ? TimeOfDay(hour: (t['hour'] as num).toInt(), minute: (t['minute'] as num).toInt())
          : null;
    }
    _surgeryRegion = choice('surgeryRegion', AnatomicalRegion.values, _surgeryRegion);
    _surgeryConsentObtained = read('surgeryConsentObtained', _surgeryConsentObtained);
    _surgeryIsTimeTBD = read('surgeryIsTimeTBD', _surgeryIsTimeTBD);
    _editingActionIndex = read<int?>('editingActionIndex', _editingActionIndex);
    _editingSurgeryId = read<String?>('editingSurgeryId', _editingSurgeryId);
    _leadSurgeonId = read<String?>('leadSurgeonId', _leadSurgeonId);
    _assistantSurgeonId = read<String?>('assistantSurgeonId', _assistantSurgeonId);
    _showAssistantSurgeonField = read('showAssistantSurgeonField', _showAssistantSurgeonField);
    final surgeryDiagnoses = strings('surgeryDiagnoses', List.of(_selectedSurgeryDiagnoses));
    _selectedSurgeryDiagnoses
      ..clear()
      ..addAll(surgeryDiagnoses);
    _hasInitialSurgeryDiagnosisPopulated = read('surgeryDiagnosesPopulated', _hasInitialSurgeryDiagnosisPopulated);
    _careKind = choice('careKind', CareOrderKind.values, _careKind);
    if (draft.containsKey('careSpec')) {
      final spec = draft['careSpec'];
      _careSpec = _careKind != null && spec is Map ? CareSpec.fromMap(_careKind!, spec) : null;
    }
    _followUpTargetDate = date('followUpTargetDate', _followUpTargetDate);
    if (draft.containsKey('disposition')) {
      final name = draft['disposition'];
      _selectedDisposition = _draftEnum(EncounterDisposition.values, name) ??
          (name is String ? EncounterDisposition.fromString(name) : null);
    }
    _dispositionIsImmediate = read<bool?>('dispositionIsImmediate', _dispositionIsImmediate);
    _dispositionCondition = read<String?>('dispositionCondition', _dispositionCondition);
    final patientCtrl = Get.isRegistered<PatientController>() ? Get.find<PatientController>() : null;
    if (draft.containsKey('dispositionClinicId')) {
      final id = draft['dispositionClinicId'];
      // The list's own instance: the clinic dropdown matches by identity.
      _dispositionClinic = id is String
          ? patientCtrl?.outpatientClinics.firstWhereOrNull((c) => c.id == id)
          : null;
    }
    _dispositionOpdDate = date('dispositionOpdDate', _dispositionOpdDate);
    if (draft.containsKey('dispositionWardId')) {
      _dispositionWardId = read<String?>('dispositionWardId', null);
      _dispositionWard = _dispositionWardId == null
          ? null
          : patientCtrl?.wards.firstWhereOrNull((w) => w.id == _dispositionWardId);
    }
    _dispositionScheduledAdmDate = date('dispositionScheduledAdmDate', _dispositionScheduledAdmDate);
    _dispositionIsDaycare = read('dispositionIsDaycare', _dispositionIsDaycare);
    final takeHome = strings('takeHomeMeds', List.of(_takeHomeMeds));
    _takeHomeMeds
      ..clear()
      ..addAll(takeHome);
    _dispositionTransportMode = read<String?>('transportMode', _dispositionTransportMode);
    _dispositionEscort = read<String?>('escort', _dispositionEscort);
    _chkDischargeVitalsStable = read('chkVitalsStable', _chkDischargeVitalsStable);
    _chkDischargeLinesRemoved = read('chkLinesRemoved', _chkDischargeLinesRemoved);
    _chkDischargeMedsExplained = read('chkMedsExplained', _chkDischargeMedsExplained);
    _chkDischargeFollowUpCommunicated = read('chkFollowUpCommunicated', _chkDischargeFollowUpCommunicated);
  }

  bool _isPristine(Map<String, Object?> snapshot) =>
      const DeepCollectionEquality().equals(snapshot, _pristine);

  /// How long the form waits after the last change before mirroring itself:
  /// a snapshot walks some fifty fields and every staged order, which is too
  /// much for every keystroke and nothing once a burst of typing stops.
  static const _draftDelay = Duration(milliseconds: 400);
  Timer? _draftTimer;
  bool _disposed = false;

  /// Mirror the form into the draft store once it has been still for
  /// [_draftDelay].
  void _scheduleDraftSync() {
    if (_finished || _disposed) return;
    _draftTimer?.cancel();
    _draftTimer = Timer(_draftDelay, _syncDraft);
  }

  /// Mirror it now: leaving, closing, and before a save.
  void _flushDraft() {
    _draftTimer?.cancel();
    _draftTimer = null;
    _syncDraft();
  }

  /// Mirror the form into the draft store.
  void _syncDraft() {
    _draftTimer = null;
    if (_finished) return;
    final snapshot = _snapshot();
    _pendingDraft = _isPristine(snapshot) ? null : snapshot;
    // The store drives the tab strip's unsaved marker through an observable.
    // Writing it mid-frame - text set by a builder, the final sync from
    // dispose during tree finalisation - would dirty widgets during build, so
    // those writes wait for the frame to end.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      if (_draftWriteScheduled) return;
      _draftWriteScheduled = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _draftWriteScheduled = false;
        if (!_finished) _draft.setValue('state', _pendingDraft);
      });
      return;
    }
    _draft.setValue('state', _pendingDraft);
  }

  /// A change the form makes by itself - diagnoses arriving from the
  /// database, a default filled in while building. It must not count as the
  /// clinician's work: on an untouched form it becomes part of the baseline.
  /// Safe to call during build; it does not write the store.
  void _autoFill(VoidCallback change) {
    final untouched = _isPristine(_snapshot());
    change();
    if (untouched) _pristine = _snapshot();
  }

  void _autoFillAndRebuild(VoidCallback change) {
    super.setState(() => _autoFill(change));
    _scheduleDraftSync();
  }

  /// Every setState is a possible edit: mirror it, and report a section
  /// change so the page can put it in the URL.
  @override
  void setState(VoidCallback fn) {
    final section = _selectedCategory;
    super.setState(fn);
    _scheduleDraftSync();
    if (_selectedCategory != section) {
      widget.onSectionChanged?.call(_selectedCategory);
    }
  }

  @override
  void didUpdateWidget(covariant ClinicalPlanForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The location owns the section: follow it when it moves on its own.
    if (widget.initialCategory != oldWidget.initialCategory) {
      _selectedCategory = widget.initialCategory;
    }
  }

  /// Whether anything is staged or filled in: what Discard would throw away.
  bool get _hasWork => _stagedActions.isNotEmpty || !_isPristine(_snapshot());

  /// Discard, after asking when there is anything to lose. It sits beside
  /// Save, and one slip used to throw away a whole plan's orders.
  Future<void> _confirmDiscard() async {
    if (_hasWork) {
      final staged = _stagedActions.length;
      final discard = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          key: const Key('discard-plan-dialog'),
          title: Text(widget.outsidePlan ? 'Discard these orders?' : 'Discard this plan?'),
          content: Text(
            staged == 0
                ? 'What you entered will be lost.'
                : '$staged staged order${staged == 1 ? '' : 's'} and what you '
                    'entered will be lost.',
          ),
          actions: [
            TextButton(
              key: const Key('discard-plan-keep'),
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Keep editing'),
            ),
            FilledButton(
              key: const Key('discard-plan-confirm'),
              style: AppButtonStyles.destructive(ctx),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Discard'),
            ),
          ],
        ),
      );
      if (discard != true || !mounted) return;
    }
    _finish(PlanFormExit.discarded);
  }

  /// Leave through the header or footer. Closing keeps the draft; Discard
  /// throws it away. Save has its own path in [_savePlan].
  void _finish(PlanFormExit exit) {
    if (exit == PlanFormExit.keptDraft) {
      _flushDraft();
    } else {
      _draftTimer?.cancel();
      _finished = true;
      _draft.discard();
    }
    widget.onExit?.call(exit);
  }

  DatabaseService? _resolveDb() {
    if (Get.isRegistered<DatabaseService>()) {
      return Get.find<DatabaseService>();
    }
    if (Get.isRegistered<ServiceProvider>()) {
      return Get.find<ServiceProvider>().db;
    }
    return null;
  }

  /// Whether [p] is this encounter's Initial Management plan: each
  /// encounter has its own, a readmission included.
  bool _isThisEncountersInitialPlan(ClinicalPlan p) =>
      p.planType == PlanType.initialManagement &&
      (p.encounterId.isEmpty || p.encounterId == widget.encounterId);

  @override
  void initState() {
    super.initState();
    _loadRoundTimes();
    _hasInitialManagementPlan = widget.hasInitialManagementPlan ??
        (widget.existingPlans?.any(_isThisEncountersInitialPlan) ?? false);

    // External referral is a disposition order to referToHospital; a link
    // naming the referral section opens that form.
    if (widget.initialCategory == ActionCategory.referral) {
      _selectedCategory = ActionCategory.disposition;
      _selectedDisposition = EncounterDisposition.referToHospital;
    } else {
      _selectedCategory = widget.initialCategory;
    }
    _selectedPlanType =
        widget.initialPlanType != null &&
                (!_hasInitialManagementPlan || widget.initialPlanType != PlanType.initialManagement)
            ? widget.initialPlanType!
            : (_selectedCategory == ActionCategory.disposition
                ? PlanType.dispositionPlan
                : (_hasInitialManagementPlan
                    ? PlanType.custom
                    : PlanType.initialManagement));
    _titleController.text = _selectedPlanType.displayName;

    final patientCtrl = Get.isRegistered<PatientController>()
        ? Get.find<PatientController>()
        : null;
    if (patientCtrl != null) {
      _dispositionWard = _suggestedDispositionWard(patientCtrl);
      _dispositionWardId = _dispositionWard?.id;
    }

    // The pre-op diagnoses start as this encounter's own, once the surgery
    // section shows them (see [_prefillSurgeryDiagnoses]); never another
    // encounter's.

    void checkPlansList(List<ClinicalPlan> list) {
      final hasInit = list.any(_isThisEncountersInitialPlan);
      if (hasInit && !_hasInitialManagementPlan) {
        if (mounted) {
          setState(() {
            _hasInitialManagementPlan = true;
            if (_selectedPlanType == PlanType.initialManagement) {
              final oldDefaultTitle = PlanType.initialManagement.displayName;
              _selectedPlanType = PlanType.custom;
              if (_titleController.text.isEmpty ||
                  _titleController.text == oldDefaultTitle) {
                _titleController.text = PlanType.custom.displayName;
              }
            }
          });
        } else {
          _hasInitialManagementPlan = true;
          if (_selectedPlanType == PlanType.initialManagement) {
            _selectedPlanType = PlanType.custom;
            if (_titleController.text.isEmpty ||
                _titleController.text == PlanType.initialManagement.displayName) {
              _titleController.text = PlanType.custom.displayName;
            }
          }
        }
      }
    }

    // Listen to DatabaseService stream for live diagnoses and clinical plans
    try {
      final db = _resolveDb();
      if (db != null) {
        // The encounter's plans only: an Initial Management plan from a past
        // admission used to hide the type from a readmission's first plan.
        if (widget.encounterId.isNotEmpty) {
          _plansEncounterSub = db
              .getPlansForEncounterStream(widget.encounterId)
              .listen((list) {
                checkPlansList(list);
                if (widget.outsidePlan && mounted) {
                  setState(() {
                    _openPlans = [
                      for (final p in list)
                        if (!p.isOrderList &&
                            (p.status == PlanStatus.active ||
                                p.status == PlanStatus.draft))
                          p,
                    ];
                    // A chosen plan that has since closed is chosen no more.
                    if (!_openPlans.any((p) => p.id == _placeIntoPlanId)) {
                      _placeIntoPlanId = null;
                    }
                  });
                }
              }, onError: (_) {});
        }
        if (widget.encounterId.isNotEmpty) {
          _dxEncounterSub = db
              .getDiagnosesForEncounterStream(widget.encounterId)
              .listen((list) {
                if (mounted) {
                  _autoFillAndRebuild(() => _encounterStreamDiagnoses = list);
                }
              }, onError: (_) {});
        }
        if (widget.patientId.isNotEmpty) {
          _dxPatientSub = db
              .getDiagnosesForPatientStream(widget.patientId)
              .listen((list) {
                if (mounted) {
                  _autoFillAndRebuild(() => _patientStreamDiagnoses = list);
                }
              }, onError: (_) {});
        }
      }
    } catch (_) {}

    // No priority, urgency or frequency is chosen for the clinician, in the
    // ER either: the ER used to start every lab and image as STAT and every
    // operation as an emergency.

    // Baseline first, then the draft on top: what differs from the untouched
    // form is exactly the clinician's work.
    _pristine = _snapshot();
    final draft = _draft.value<Map<String, Object?>>('state');
    if (draft != null) _apply(draft);
    // Typing reaches the draft without a rebuild per keystroke.
    for (final c in _textFields.values) {
      c.addListener(_scheduleDraftSync);
    }
    if (Get.isRegistered<DatabaseService>()) {
      _templatesSub = Get.find<DatabaseService>()
          .getClinicalPlanTemplatesStream()
          .listen((list) {
        if (mounted) setState(() => _dynamicTemplates = list);
        if (!_templatesLoaded.isCompleted) _templatesLoaded.complete();
      }, onError: (_) {
        if (!_templatesLoaded.isCompleted) _templatesLoaded.complete();
      });
    } else {
      _templatesLoaded.complete();
    }
    if (widget.openOrderSets) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openOrderSetsOnArrival());
    }
  }

  /// The hospital's saved order sets have arrived, or could not be read.
  final _templatesLoaded = Completer<void>();

  /// The picker, over the form as it first appears ([ClinicalPlanForm.openOrderSets]).
  /// It waits a moment for the saved sets rather than open without them.
  Future<void> _openOrderSetsOnArrival() async {
    await _templatesLoaded.future.timeout(const Duration(seconds: 2), onTimeout: () {});
    if (!mounted) return;
    await _browseOrderSets(_offeredOrderSetGroups());
  }

  @override
  void dispose() {
    _templatesSub?.cancel();
    _addErrorWatch?.removeListener(_onErroredFieldEdited);
    // Leaving by any route but Save or Discard: keep what was typed.
    _flushDraft();
    _disposed = true;
    _plansEncounterSub?.cancel();
    _dxEncounterSub?.cancel();
    _dxPatientSub?.cancel();
    _titleController.dispose();
    _narrativeController.dispose();
    _labNotesController.dispose();
    _imagingBodySiteController.dispose();
    _imagingBodySiteFocus.dispose();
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
    _procNameFocus.dispose();
    _bedsideNameController.dispose();
    _bedsideInstructionsController.dispose();
    _bedsideNameFocus.dispose();
    _surgeryProcedureFocus.dispose();
    _monParamFocus.dispose();
    _nursingInstructionFocus.dispose();
    _consultReasonController.dispose();
    _monParamController.dispose();
    _monFreqController.dispose();
    _nursingInstructionController.dispose();
    _nursingNotesController.dispose();
    _nursingFreqController.dispose();
    _followUpTitleController.dispose();
    _dispositionInstructionsCtrl.dispose();
    _dispositionSummaryCtrl.dispose();
    _dispositionHospitalCtrl.dispose();
    _dispositionDeptCtrl.dispose();
    _dispositionReasonCtrl.dispose();
    _dispositionTransferReasonCtrl.dispose();
    _dispositionOpdReasonCtrl.dispose();
    _dispositionBedCtrl.dispose();
    _takeHomeMedInputCtrl.dispose();
    _dispositionEnRouteSupportCtrl.dispose();
    _dispositionReceivingDoctorCtrl.dispose();
    _dispositionReceivingPhoneCtrl.dispose();
    _surgeryProcedureController.dispose();
    _surgerySurgeonController.dispose();
    _surgeryAssistantSurgeonController.dispose();
    _surgeryPreOpDiagController.dispose();
    _surgeryNotesController.dispose();
    _surgerySpecialtyController.dispose();
    _surgerySpecialtyFocus.dispose();
    super.dispose();
  }

  /// This patient's own drug chart, by id: the plan form is not always
  /// mounted under a PatientScope, and resolving through the focused chart
  /// instead would rebind another patient's controller to this encounter.
  MedicationController _getMedController() {
    final medController = PatientScope.medicationsFor(widget.patientId);
    medController.bindEncounter(
      patientId: widget.patientId,
      encounterId: widget.encounterId,
    );
    return medController;
  }

  /// The hospital's round times; the defaults stand if they cannot be read.
  Future<void> _loadRoundTimes() async {
    try {
      final times = await Get.find<DatabaseService>().getLabRoundTimes();
      if (mounted) setState(() => _roundTimes = times);
    } catch (_) {}
  }

  /// Stages [action] unless the form already holds it (stageOrder): an
  /// order picked twice, or one an order set repeats, is left out; a lab
  /// request keeps only its tests not yet staged; a second change to the
  /// same medicine on the chart replaces the first. Call inside setState.
  /// Returns what to tell the clinician instead of the usual "staged", or
  /// null when [action] was staged as given.
  String? _stageAction(ClinicalAction action, {int? editingIndex}) {
    final staging = stageOrder(_stagedActions, action, skipIndex: editingIndex);
    final add = staging.add;
    if (add != null) {
      if (editingIndex != null) {
        _stagedActions[editingIndex] = add;
      } else if (staging.replaces != null) {
        _stagedActions[staging.replaces!] = add;
      } else {
        _stagedActions.add(add);
      }
      _updateGeneratedNarrative();
    }
    if (staging.alreadyStaged.isEmpty) {
      return staging.replaces == null
          ? null
          : '${add!.title}: replaces the change staged for it earlier.';
    }
    final names = staging.alreadyStaged.join(', ');
    return add == null
        ? '$names ${staging.alreadyStaged.length == 1 ? 'is' : 'are'} already in this '
            '${widget.outsidePlan ? 'order' : 'plan'}, so nothing was added.'
        : '$names ${staging.alreadyStaged.length == 1 ? 'is' : 'are'} already in this '
            '${widget.outsidePlan ? 'order' : 'plan'}; added ${add.title}.';
  }

  /// Says what [_stageAction] did instead of staging as given; true when it
  /// said something, so the caller's own "staged" message is not shown too.
  bool _toldAboutStaging(String? note) {
    if (note == null) return false;
    AppToast.snackbar('Already staged', note, snackPosition: SnackPosition.BOTTOM);
    return true;
  }

  Widget _medicationStarts({required bool isOpd}) {
    final hue = ActionCategory.medication.color;
    final giveHere = (bool primary) => primary
        ? FilledButton.icon(
            key: const Key('med-action-add'),
            onPressed: _openStartMedicationAction,
            style: AppButtonStyles.filledIn(hue),
            icon: const Icon(LucideIcons.plusCircle, size: AppDimensions.iconSm),
            label: const Text('Give here'),
          )
        : OutlinedButton.icon(
            key: const Key('med-action-add'),
            onPressed: _openStartMedicationAction,
            icon: const Icon(LucideIcons.plusCircle, size: AppDimensions.iconSm),
            label: const Text('Give here'),
          );
    final prescribe = (bool primary) => primary
        ? FilledButton.icon(
            key: const Key('med-action-prescribe'),
            onPressed: _openPrescriptionAction,
            style: AppButtonStyles.filledIn(hue),
            icon: const Icon(LucideIcons.fileText, size: AppDimensions.iconSm),
            label: const Text('Prescription'),
          )
        : OutlinedButton.icon(
            key: const Key('med-action-prescribe'),
            onPressed: _openPrescriptionAction,
            icon: const Icon(LucideIcons.fileText, size: AppDimensions.iconSm),
            label: const Text('Prescription'),
          );
    final buttons = isOpd ? [prescribe(true), giveHere(false)] : [giveHere(true), prescribe(false)];
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: buttons,
    );
  }

  void _openStartMedicationAction() {
    showDialog(
      context: context,
      builder: (ctx) => UnifiedMedicationFormDialog(
        patientId: widget.patientId,
        encounterId: widget.encounterId,
        planId: '',
        isErEncounter: widget.isErEncounter,
        mode: UnifiedMedicationFormMode.plan,
        onSubmit: (order, {changes, adjustmentReason}) {
          String? note;
          setState(() => note = _stageAction(MedicationActionOrder.fromMedicationOrder(order)));
          if (_toldAboutStaging(note)) return;
          AppToast.snackbar(
            'Medication Action Staged',
            'ADD: ${order.formattedRegimen} staged in clinical plan.',
            backgroundColor: const Color(0xFF065F46),
            colorText: Colors.white,
          );
        },
      ),
    );
  }

  /// A prescription to take home, staged with the plan's other orders.
  void _openPrescriptionAction() {
    showDialog(
      context: context,
      builder: (ctx) => PrescriptionFormDialog(
        patientId: widget.patientId,
        encounterId: widget.encounterId,
        planId: '',
        submitLabel: 'Stage prescription',
        onSubmit: (order) {
          String? note;
          setState(() => note = _stageAction(MedicationActionOrder.fromMedicationOrder(order)));
          if (_toldAboutStaging(note)) return;
          AppToast.snackbar(
            'Prescription staged',
            '${Prescriptions.takeHomeLine(order)} staged in clinical plan.',
          );
        },
      ),
    );
  }

  /// The medicines given here that are live in [status]. Prescriptions are
  /// taken at home: they are not adjusted, held or resumed like the MAR's.
  List<MedicationOrder> _givenHere(MedicationOrderStatus status) => _getMedController()
      .orders
      .where((o) => !o.isPrescription && o.status == status)
      .toList();

  void _openAdjustMedicationAction() {
    final activeOrders = _givenHere(MedicationOrderStatus.active);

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
                String? note;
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
                  note = _stageAction(action);
                });
                if (_toldAboutStaging(note)) return;
                AppToast.snackbar(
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
    final activeOrders = _givenHere(MedicationOrderStatus.active);

    showDialog(
      context: context,
      builder: (ctx) => HoldMedicationDialog(
        activeOrders: activeOrders,
        onHoldConfirmed: (order, clinicianName, clinicianId, reason, instructions) {
          String? note;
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
              indication:
                  'Hold Reason: ${reason ?? "Placed on hold"} ${instructions ?? ""}'
                      .trim(),
              originPlanId: order.planId,
              originStartedAt: order.startAt,
              originStartedBy: clinicianName,
              actionReason: reason,
              underlyingOrder: order,
            );
            note = _stageAction(action);
          });
          if (_toldAboutStaging(note)) return;
          AppToast.snackbar(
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
    final heldOrders = _givenHere(MedicationOrderStatus.onHold);

    showDialog(
      context: context,
      builder: (ctx) => ResumeMedicationDialog(
        heldOrders: heldOrders,
        onResumeConfirmed: (order, clinicianName, clinicianId, notes) {
          String? note;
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
            note = _stageAction(action);
          });
          if (_toldAboutStaging(note)) return;
          AppToast.snackbar(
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
    final activeOrHeldOrders = [
      ..._givenHere(MedicationOrderStatus.active),
      ..._givenHere(MedicationOrderStatus.onHold),
    ];

    showDialog(
      context: context,
      builder: (ctx) => StopMedicationDialog(
        activeOrders: activeOrHeldOrders,
        onStopConfirmed: (order, clinicianName, clinicianId, reason) {
          String? note;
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

            note = _stageAction(action);
          });
          if (_toldAboutStaging(note)) return;
          AppToast.snackbar(
            'Medication Action Staged',
            'STOP: ${order.medicationName} staged for STOP in clinical plan.',
            backgroundColor: const Color(0xFFDC2626),
            colorText: Colors.white,
          );
        },
      ),
    );
  }

  Future<void> _showSurgeryDateDistributionSheet(BuildContext context) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surgeryCtrl = Get.isRegistered<SurgeryController>()
        ? Get.find<SurgeryController>()
        : null;

    // The sheet opens on the chosen day, or today's list, but chooses only
    // what the clinician picks in it.
    final today = DateTime.now();
    DateTime tempDate = _surgeryScheduledDate ?? DateTime(today.year, today.month, today.day);
    TimeOfDay? tempTime = _surgeryTime;

    final selectedDateResult = await showModalBottomSheet<(DateTime, TimeOfDay?)>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final allSurgeries = surgeryCtrl?.surgeries.toList() ?? [];

            final baseDay = DateTime.now();
            final days = List.generate(30, (i) {
              return DateTime(baseDay.year, baseDay.month, baseDay.day + i);
            });

            final dayCases = allSurgeries.where((s) {
              final sDate = s.preferredDate ?? s.scheduledDateTime;
              return sDate.year == tempDate.year &&
                  sDate.month == tempDate.month &&
                  sDate.day == tempDate.day;
            }).toList();

            return Container(
              height: MediaQuery.of(context).size.height * 0.85,
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0F172A) : Colors.white,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.2),
                    blurRadius: 20,
                    offset: const Offset(0, -4),
                  ),
                ],
              ),
              child: Column(
                children: [
                  // Top Drag Handle & Header
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                    child: Column(
                      children: [
                        Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: isDark ? Colors.grey[700] : Colors.grey[300],
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: const Color(
                                  0xFF7C3AED,
                                ).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(
                                LucideIcons.calendarDays,
                                color: Color(0xFF7C3AED),
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Surgical Schedule & Workload Distribution',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  Text(
                                    'Review existing scheduled cases to balance daily theater utilization',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: isDark
                                          ? Colors.grey[400]
                                          : Colors.grey[600],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: const Icon(LucideIcons.x, size: 20),
                              onPressed: () => Navigator.of(context).pop(),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),

                  // Quick Shortcut Date Buttons & Horizontal Day Strip
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    color: isDark
                        ? const Color(0xFF1E293B)
                        : const Color(0xFFF8FAFC),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Quick Date Offset Buttons
                        Padding(
                          padding: const EdgeInsets.only(
                            left: 16,
                            right: 16,
                            bottom: 10,
                          ),
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                const Text(
                                  'Quick Select:',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                ...[
                                  {'label': 'Today', 'days': 0},
                                  {'label': '+24h', 'days': 1},
                                  {'label': '+48h', 'days': 2},
                                  {'label': '+3 Days', 'days': 3},
                                  {'label': '+4 Days', 'days': 4},
                                  {'label': '+5 Days', 'days': 5},
                                ].map((preset) {
                                  final offset = preset['days'] as int;
                                  final target = DateTime(
                                    baseDay.year,
                                    baseDay.month,
                                    baseDay.day + offset,
                                  );
                                  final isMatch =
                                      target.year == tempDate.year &&
                                      target.month == tempDate.month &&
                                      target.day == tempDate.day;

                                  return Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: ActionChip(
                                      avatar: isMatch
                                          ? const Icon(
                                              LucideIcons.check,
                                              size: 12,
                                              color: Color(0xFF7C3AED),
                                            )
                                          : null,
                                      label: Text(
                                        preset['label'] as String,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: isMatch
                                              ? FontWeight.bold
                                              : FontWeight.normal,
                                          color: isMatch
                                              ? const Color(0xFF7C3AED)
                                              : (isDark
                                                    ? Colors.grey[300]
                                                    : Colors.black87),
                                        ),
                                      ),
                                      backgroundColor: isMatch
                                          ? const Color(
                                              0xFF7C3AED,
                                            ).withValues(alpha: 0.15)
                                          : (isDark
                                                ? const Color(0xFF0F172A)
                                                : Colors.white),
                                      side: BorderSide(
                                        color: isMatch
                                            ? const Color(0xFF7C3AED)
                                            : (isDark
                                                  ? const Color(0xFF334155)
                                                  : Colors.grey.shade300),
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 0,
                                      ),
                                      materialTapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                      onPressed: () {
                                        setSheetState(() {
                                          tempDate = DateTime(
                                            target.year,
                                            target.month,
                                            target.day,
                                          );
                                        });
                                      },
                                    ),
                                  );
                                }),
                              ],
                            ),
                          ),
                        ),

                        // Horizontal Day Selector Strip with Workload Badges
                        SizedBox(
                          height: 98,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            itemCount: days.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 8),
                            itemBuilder: (context, idx) {
                              final day = days[idx];
                              final isSelected =
                                  day.year == tempDate.year &&
                                  day.month == tempDate.month &&
                                  day.day == tempDate.day;
                              final isToday =
                                  day.year == baseDay.year &&
                                  day.month == baseDay.month &&
                                  day.day == baseDay.day;

                              // Count surgeries on this day
                              final count = allSurgeries.where((s) {
                                final sDate =
                                    s.preferredDate ?? s.scheduledDateTime;
                                return sDate.year == day.year &&
                                    sDate.month == day.month &&
                                    sDate.day == day.day;
                              }).length;

                              final Color loadColor;
                              final String loadLabel;
                              if (count == 0) {
                                loadColor = const Color(0xFF10B981);
                                loadLabel = 'Free';
                              } else if (count <= 2) {
                                loadColor = const Color(0xFF0EA5E9);
                                loadLabel = '$count cases';
                              } else if (count <= 4) {
                                loadColor = const Color(0xFFF59E0B);
                                loadLabel = '$count cases';
                              } else {
                                loadColor = const Color(0xFFEF4444);
                                loadLabel = '$count cases';
                              }

                              return InkWell(
                                onTap: () {
                                  setSheetState(() {
                                    tempDate = DateTime(
                                      day.year,
                                      day.month,
                                      day.day,
                                    );
                                  });
                                },
                                borderRadius: BorderRadius.circular(14),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  width: 74,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                    horizontal: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? const Color(
                                            0xFF7C3AED,
                                          ).withValues(alpha: 0.15)
                                        : (isDark
                                              ? const Color(0xFF0F172A)
                                              : Colors.white),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: isSelected
                                          ? const Color(0xFF7C3AED)
                                          : (isToday
                                                ? const Color(
                                                    0xFF7C3AED,
                                                  ).withValues(alpha: 0.5)
                                                : (isDark
                                                      ? const Color(0xFF334155)
                                                      : const Color(
                                                          0xFFE2E8F0,
                                                        ))),
                                      width: isSelected ? 2 : 1,
                                    ),
                                    boxShadow: isSelected
                                        ? [
                                            BoxShadow(
                                              color: const Color(
                                                0xFF7C3AED,
                                              ).withValues(alpha: 0.25),
                                              blurRadius: 8,
                                              offset: const Offset(0, 2),
                                            ),
                                          ]
                                        : null,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        DateFormat(
                                          'EEE',
                                        ).format(day).toUpperCase(),
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: isSelected
                                              ? const Color(0xFF7C3AED)
                                              : (isDark
                                                    ? Colors.grey[400]
                                                    : Colors.grey[600]),
                                        ),
                                      ),
                                      const SizedBox(height: 1),
                                      Text(
                                        '${day.day}',
                                        style: TextStyle(
                                          fontSize: 17,
                                          fontWeight: FontWeight.bold,
                                          color: isSelected
                                              ? const Color(0xFF7C3AED)
                                              : (isDark
                                                    ? Colors.white
                                                    : const Color(0xFF0F172A)),
                                        ),
                                      ),
                                      Text(
                                        DateFormat('MMM').format(day),
                                        style: TextStyle(
                                          fontSize: 9,
                                          color: isDark
                                              ? Colors.grey[400]
                                              : Colors.grey[600],
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                          vertical: 1.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: loadColor.withValues(
                                            alpha: 0.15,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            4,
                                          ),
                                        ),
                                        child: Text(
                                          loadLabel,
                                          style: TextStyle(
                                            fontSize: 8.5,
                                            fontWeight: FontWeight.w700,
                                            color: loadColor,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Selected Day Summary & Cases Section
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 14,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    DateFormat(
                                      'EEEE, MMMM d, yyyy',
                                    ).format(tempDate),
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  Text(
                                    '${dayCases.length} surgical ${dayCases.length == 1 ? "case" : "cases"} scheduled',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: dayCases.isEmpty
                                          ? const Color(0xFF10B981)
                                          : (isDark
                                                ? Colors.grey[400]
                                                : Colors.grey[600]),
                                      fontWeight: dayCases.isEmpty
                                          ? FontWeight.bold
                                          : FontWeight.normal,
                                    ),
                                  ),
                                ],
                              ),
                              if (!_surgeryIsTimeTBD) ...[
                                OutlinedButton.icon(
                                  onPressed: () async {
                                    final pickedTime = await showTimePicker(
                                      context: context,
                                      initialTime: tempTime ?? TimeOfDay.now(),
                                    );
                                    if (pickedTime != null) {
                                      setSheetState(() => tempTime = pickedTime);
                                    }
                                  },
                                  icon: const Icon(LucideIcons.clock, size: 14),
                                  label: Text(
                                    tempTime == null
                                        ? 'Time: not set'
                                        : 'Time: ${tempTime!.format(context)}',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: const Color(0xFF7C3AED),
                                    side: const BorderSide(
                                      color: Color(0xFF7C3AED),
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 12),

                          // Cases list or Empty State
                          Expanded(
                            child: dayCases.isEmpty
                                ? Center(
                                    child: Container(
                                      padding: const EdgeInsets.all(24),
                                      decoration: BoxDecoration(
                                        color: const Color(
                                          0xFF10B981,
                                        ).withValues(alpha: 0.06),
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(
                                          color: const Color(
                                            0xFF10B981,
                                          ).withValues(alpha: 0.2),
                                        ),
                                      ),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.all(12),
                                            decoration: BoxDecoration(
                                              color: const Color(
                                                0xFF10B981,
                                              ).withValues(alpha: 0.15),
                                              shape: BoxShape.circle,
                                            ),
                                            child: const Icon(
                                              LucideIcons.calendarCheck,
                                              color: Color(0xFF10B981),
                                              size: 28,
                                            ),
                                          ),
                                          const SizedBox(height: 12),
                                          const Text(
                                            'No Surgeries Scheduled on this Day',
                                            style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFF047857),
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            'This date has optimal OT and staff availability. Excellent choice for scheduling.',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: isDark
                                                  ? Colors.grey[400]
                                                  : Colors.grey[600],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  )
                                : ListView.separated(
                                    itemCount: dayCases.length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(height: 8),
                                    itemBuilder: (context, cIdx) {
                                      final sc = dayCases[cIdx];
                                      final roomDisplay =
                                          (sc.operatingRoom != null &&
                                              sc.operatingRoom!.isNotEmpty)
                                          ? sc.operatingRoom!
                                          : 'TBD Room';
                                      final surgeonDisplay = sc.surgeonName;
                                      final timeDisplay = sc.isTimeTBD
                                          ? 'Queue (Time TBD)'
                                          : DateFormat(
                                              'HH:mm',
                                            ).format(sc.scheduledDateTime);

                                      return Container(
                                        padding: const EdgeInsets.all(12),
                                        decoration: BoxDecoration(
                                          color: isDark
                                              ? const Color(0xFF1E293B)
                                              : Colors.white,
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          border: Border.all(
                                            color: isDark
                                                ? const Color(0xFF334155)
                                                : const Color(0xFFE2E8F0),
                                          ),
                                        ),
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 6,
                                                    vertical: 3,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: sc.priority.color
                                                    .withValues(alpha: 0.12),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                                border: Border.all(
                                                  color: sc.priority.color
                                                      .withValues(alpha: 0.4),
                                                ),
                                              ),
                                              child: Text(
                                                sc.priority.displayName
                                                    .toUpperCase(),
                                                style: TextStyle(
                                                  color: sc.priority.color,
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    sc.procedureName,
                                                    style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      fontSize: 13,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 4),
                                                  Wrap(
                                                    spacing: 12,
                                                    runSpacing: 4,
                                                    children: [
                                                      Row(
                                                        mainAxisSize:
                                                            MainAxisSize.min,
                                                        children: [
                                                          const Icon(
                                                            LucideIcons.clock,
                                                            size: 12,
                                                            color: Colors.grey,
                                                          ),
                                                          const SizedBox(
                                                            width: 4,
                                                          ),
                                                          Text(
                                                            timeDisplay,
                                                            style:
                                                                const TextStyle(
                                                                  fontSize: 11,
                                                                  color: Colors
                                                                      .grey,
                                                                ),
                                                          ),
                                                        ],
                                                      ),
                                                      Row(
                                                        mainAxisSize:
                                                            MainAxisSize.min,
                                                        children: [
                                                          const Icon(
                                                            LucideIcons
                                                                .doorOpen,
                                                            size: 12,
                                                            color: Colors.grey,
                                                          ),
                                                          const SizedBox(
                                                            width: 4,
                                                          ),
                                                          Text(
                                                            roomDisplay,
                                                            style:
                                                                const TextStyle(
                                                                  fontSize: 11,
                                                                  color: Colors
                                                                      .grey,
                                                                ),
                                                          ),
                                                        ],
                                                      ),
                                                      Row(
                                                        mainAxisSize:
                                                            MainAxisSize.min,
                                                        children: [
                                                          const Icon(
                                                            LucideIcons
                                                                .userCheck,
                                                            size: 12,
                                                            color: Colors.grey,
                                                          ),
                                                          const SizedBox(
                                                            width: 4,
                                                          ),
                                                          Text(
                                                            surgeonDisplay,
                                                            style:
                                                                const TextStyle(
                                                                  fontSize: 11,
                                                                  color: Colors
                                                                      .grey,
                                                                ),
                                                          ),
                                                        ],
                                                      ),
                                                    ],
                                                  ),
                                                ],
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
                  ),

                  // Bottom Action Bar
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF0F172A) : Colors.white,
                      border: Border(
                        top: BorderSide(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0),
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.of(context).pop(),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            child: const Text('Cancel'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: ElevatedButton.icon(
                            onPressed: () {
                              Navigator.of(context).pop((tempDate, tempTime));
                            },
                            icon: const Icon(LucideIcons.check, size: 16),
                            label: Text(
                              'Select ${DateFormat("MMM d").format(tempDate)} (${dayCases.length} cases)',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF7C3AED),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    if (selectedDateResult != null) {
      final (day, time) = selectedDateResult;
      setState(() {
        _surgeryScheduledDate = day;
        if (time != null) {
          _surgeryTime = time;
          _surgeryIsTimeTBD = false;
        }
      });
    }
  }

  Future<void> _showSurgeonSelectionSheet(
    BuildContext context, {
    bool isAssistant = false,
  }) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final authCtrl = Get.find<AuthController>();
    List<UserProfile> users = authCtrl.userCache.values.toList();
    if (users.isEmpty) {
      try {
        final fetched = await Get.find<AuthRepository>().getAllUsers();
        users = fetched;
      } catch (_) {}
    }
    if (!context.mounted) return;

    final selectedUser = await showModalBottomSheet<UserProfile>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        String searchQuery = '';
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final filtered = users.where((u) {
              if (searchQuery.trim().isEmpty) return true;
              final q = searchQuery.toLowerCase().trim();
              return u.displayName.toLowerCase().contains(q) ||
                  u.email.toLowerCase().contains(q) ||
                  u.role.displayName.toLowerCase().contains(q);
            }).toList();

            return Container(
              height: MediaQuery.of(context).size.height * 0.7,
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0F172A) : Colors.white,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(20),
                ),
              ),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                    child: Column(
                      children: [
                        Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: isDark ? Colors.grey[700] : Colors.grey[300],
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Text(
                              isAssistant
                                  ? 'Select Assistant / Co-Surgeon'
                                  : 'Select Primary Operating Surgeon',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const Spacer(),
                            IconButton(
                              icon: const Icon(LucideIcons.x, size: 20),
                              onPressed: () => Navigator.of(context).pop(),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          decoration: InputDecoration(
                            hintText: 'Search staff by name or role...',
                            prefixIcon: const Icon(
                              LucideIcons.search,
                              size: 18,
                            ),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onChanged: (val) {
                            setSheetState(() => searchQuery = val);
                          },
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: filtered.isEmpty
                        ? const Center(child: Text('No staff members found'))
                        : ListView.separated(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            itemCount: filtered.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 1),
                            itemBuilder: (context, idx) {
                              final u = filtered[idx];
                              return ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: const Color(
                                    0xFF7C3AED,
                                  ).withValues(alpha: 0.15),
                                  child: Text(
                                    u.displayName.isNotEmpty
                                        ? u.displayName[0].toUpperCase()
                                        : '?',
                                    style: const TextStyle(
                                      color: Color(0xFF7C3AED),
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                title: Text(
                                  u.displayName,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                  ),
                                ),
                                subtitle: Text(
                                  '${u.role.displayName} • ${u.email}',
                                  style: const TextStyle(fontSize: 11),
                                ),
                                onTap: () => Navigator.of(context).pop(u),
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    if (selectedUser != null) {
      setState(() {
        if (isAssistant) {
          _surgeryAssistantSurgeonController.text = selectedUser.displayName;
          _assistantSurgeonId = selectedUser.uid;
          _showAssistantSurgeonField = true;
        } else {
          _surgerySurgeonController.text = selectedUser.displayName;
          _leadSurgeonId = selectedUser.uid;
        }
      });
    }
  }

  void _updateGeneratedNarrative() {
    if (!_isNarrativeCustomized) {
      _narrativeController.text =
          ClinicalPlanTemplates.generateNarrativeSummary(_stagedActions);
    }
  }

  /// Groups a module's order sets under the module that brought them, so each
  /// group can carry that module's own name and colour.
  Map<ClinicalModule, List<OrderSetTemplate>> _templatesByModule(
      List<OrderSetTemplate> templates) {
    final grouped = <ClinicalModule, List<OrderSetTemplate>>{};
    for (final t in templates) {
      final module = t.module;
      if (module != null) (grouped[module] ??= []).add(t);
    }
    return grouped;
  }

  Future<void> _saveAsTemplate() async {
    final actionsJson = OrderSetTemplate.actionsToTemplateJson(_stagedActions);
    final initial = ClinicalPlanTemplate(
      id: '',
      title: _titleController.text.trim().isNotEmpty
          ? _titleController.text.trim()
          : 'Custom Order Set',
      description: _narrativeController.text.trim().isNotEmpty
          ? _narrativeController.text.trim()
          : null,
      planType: _selectedPlanType,
      matchingDiagnoses: widget.activeDiagnoses,
      actions: actionsJson,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    await TemplateEditorDialog.show(context, template: initial);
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

    final alreadyStaged = <String>[];
    setState(() {
      _selectedPlanType =
          (_hasInitialManagementPlan && template.planType == PlanType.initialManagement)
              ? PlanType.custom
              : template.planType;
      _titleController.text = template.title;
      for (final a in actions) {
        // An order set repeating what is staged adds only what is new.
        final staging = stageOrder(_stagedActions, a);
        if (staging.add != null) {
          if (staging.replaces != null) {
            _stagedActions[staging.replaces!] = staging.add!;
          } else {
            _stagedActions.add(staging.add!);
          }
        }
        alreadyStaged.addAll(staging.alreadyStaged);
      }
      if (actions.any((a) => a is DispositionActionOrder)) {
        _autoSelectDispositionPlan();
      }
      _updateGeneratedNarrative();
    });

    AppToast.snackbar(
      'Order Set Applied',
      alreadyStaged.isEmpty
          ? 'Loaded ${actions.length} actions from ${template.title}'
          : 'Loaded ${template.title}. Already staged, so not added again: '
              '${alreadyStaged.join(', ')}.',
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: const Color(0xFF10B981),
      colorText: Colors.white,
    );
  }

  /// What Add last found missing, shown at its field until the field is
  /// filled in, the section changes or an order is added. It used to be a
  /// "Validation Error" toast and nothing at the field.
  ({String field, String message})? _addError;

  /// The text field [_addError] is at, followed so typing in it clears it:
  /// typing does not rebuild the form.
  TextEditingController? _addErrorWatch;

  /// Says what an order still needs before it can be added: [message] at
  /// [field], when there is one, and a toast naming [what] is missing; the
  /// toast says it in full where there is no field to mark.
  void _missing(
    String message, {
    required String what,
    String? field,
    TextEditingController? watch,
  }) {
    setState(() {
      _clearAddError();
      if (field != null) _addError = (field: field, message: message);
    });
    if (field != null && watch != null) {
      _addErrorWatch = watch..addListener(_onErroredFieldEdited);
    }
    AppToast.snackbar(
      'Not added: $what missing',
      field == null ? message : 'Fill in the field marked in red, then add it again.',
    );
  }

  /// Forgets [_addError]. Call inside setState, or before one.
  void _clearAddError() {
    _addErrorWatch?.removeListener(_onErroredFieldEdited);
    _addErrorWatch = null;
    _addError = null;
  }

  void _onErroredFieldEdited() {
    if (_addErrorWatch?.text.trim().isNotEmpty ?? false) setState(_clearAddError);
  }

  /// [field]'s message for an InputDecoration's errorText, while it is
  /// [stillMissing].
  String? _errorText(String field, {bool stillMissing = true}) =>
      stillMissing && _addError?.field == field ? _addError!.message : null;

  /// [field]'s message under a group of chips, while it is [stillMissing].
  Widget _fieldError(String field, {bool stillMissing = true}) {
    final message = _errorText(field, stillMissing: stillMissing);
    if (message == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Text(message, key: Key('add-error-$field'), style: context.text.error),
    );
  }

  /// The staged list, for the footer's summary to bring into view.
  final _stagedListKey = GlobalKey();

  /// Whether the staged list sits beside the form (wide) or under it, out
  /// of sight after an Add (a phone). Set as the body is laid out.
  bool _stagedListBesideForm = true;

  void _revealStaged() {
    final target = _stagedListKey.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
    );
  }

  /// Stages the order filled in on the section on screen. [confirm] says
  /// so where the staged list is out of sight; Save, which stages what was
  /// left filled in, does not.
  void _addCurrentAction({bool confirm = true}) {
    final authCtrl = Get.find<AuthController>();
    final clinicianName = authCtrl.user.value?.name ?? 'Clinician';
    final clinicianId = authCtrl.user.value?.uid;
    final now = DateTime.now();

    final ClinicalAction newAction;

    switch (_selectedCategory) {
      case ActionCategory.laboratory:
        if (_selectedLabTests.isEmpty) {
          _missing('Choose at least one laboratory test.', what: 'test', field: 'lab-tests');
          return;
        }
        final labPriority = _labPriority;
        if (labPriority == null) {
          _missing('Choose the priority of the lab request.', what: 'priority', field: 'lab-priority');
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
          priority: labPriority,
          tests: List.from(_selectedLabTests),
          clinicalNotes: _labNotesController.text.trim().isEmpty
              ? null
              : _labNotesController.text.trim(),
          drawAt: _labTiming.drawAt,
          seriesCount: _labTiming.repeats ? _labTiming.boundedCount : null,
          seriesEveryHours: _labTiming.everyHours,
        );
        _selectedLabTests.clear();
        _labNotesController.clear();
        _labTiming = LabDrawTiming.now;
        break;

      case ActionCategory.radiology:
        final imagingPriority = _imagingPriority;
        final modality = _imagingModality;
        if (imagingPriority == null) {
          _missing('Choose the priority of the imaging request.', what: 'priority', field: 'imaging-priority');
          return;
        }
        if (modality == null) {
          _missing('Choose the imaging modality.', what: 'modality', field: 'imaging-modality');
          return;
        }
        if (_imagingBodySiteController.text.trim().isEmpty) {
          _missing(
            'Choose or type the body site to image.',
            what: 'body site',
            field: 'imaging-body-site',
            watch: _imagingBodySiteController,
          );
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
          priority: imagingPriority,
          modality: modality,
          bodySite: _imagingBodySiteController.text.trim(),
          clinicalIndication: _imagingIndicationController.text.trim().isEmpty
              ? null
              : _imagingIndicationController.text.trim(),
          contrast: _imagingContrast,
        );
        _imagingIndicationController.clear();
        break;

      case ActionCategory.medication:
        AppToast.snackbar(
          'Select Order Action',
          'Please click one of the Order Action buttons (ADD, ADJUST, HOLD, RESUME, STOP) above to add a medication action.',
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: const Color(0xFF1E293B),
          colorText: Colors.white,
        );
        return;

      case ActionCategory.procedure:
        if (_procNameController.text.trim().isEmpty) {
          _missing(
            'Choose or type the procedure.',
            what: 'procedure',
            field: 'procedure-name',
            watch: _procNameController,
          );
          return;
        }
        final procPriority = _procPriority;
        if (procPriority == null) {
          _missing('Choose the priority of the procedure.', what: 'priority', field: 'procedure-priority');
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
          priority: procPriority,
          procedureName: _procNameController.text.trim(),
          indication: _procIndicationController.text.trim().isEmpty
              ? null
              : _procIndicationController.text.trim(),
          consentObtained: _procConsent,
        );
        _procNameController.clear();
        _procIndicationController.clear();
        break;

      case ActionCategory.bedsideIntervention:
        if (_bedsideNameController.text.trim().isEmpty) {
          _missing(
            'Choose or type the intervention.',
            what: 'intervention',
            field: 'bedside-name',
            watch: _bedsideNameController,
          );
          return;
        }
        final bedsidePriority = _bedsidePriority;
        if (bedsidePriority == null) {
          _missing(
            'Choose the priority of the bedside intervention.',
            what: 'priority',
            field: 'bedside-priority',
          );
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
          priority: bedsidePriority,
          interventionName: _bedsideNameController.text.trim(),
          instructions: _bedsideInstructionsController.text.trim().isEmpty
              ? null
              : _bedsideInstructionsController.text.trim(),
        );
        _bedsideNameController.clear();
        _bedsideInstructionsController.clear();
        break;

      case ActionCategory.consultation:
        if (_consultReasonController.text.trim().isEmpty) {
          _missing(
            'Give the question for the specialist.',
            what: 'reason for consultation',
            field: 'consult-reason',
            watch: _consultReasonController,
          );
          return;
        }
        final consultPriority = _consultPriority;
        final specialty = _consultSpecialty;
        if (specialty == null) {
          _missing('Choose the specialty to consult.', what: 'specialty', field: 'consult-specialty');
          return;
        }
        if (consultPriority == null) {
          _missing('Choose how soon the consult is wanted.', what: 'priority', field: 'consult-priority');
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
          // As chosen. It used to be Urgent unless STAT, so a routine
          // consult went to the top of the orders as needing attention.
          priority: consultPriority,
          specialty: specialty,
          reason: _consultReasonController.text.trim(),
          urgency: consultPriority.name,
        );
        _consultReasonController.clear();
        break;

      case ActionCategory.monitoring:
        if (_monParamController.text.trim().isEmpty) {
          _missing(
            'Choose or type what to monitor.',
            what: 'parameter',
            field: 'monitoring-parameter',
            watch: _monParamController,
          );
          return;
        }
        if (_monFreqController.text.trim().isEmpty) {
          _missing(
            'Say how often to monitor ${_monParamController.text.trim()}.',
            what: 'frequency',
            field: 'monitoring-frequency',
            watch: _monFreqController,
          );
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
        final care = _careKind == null ? null : (_careSpec ?? CareSpec(_careKind!));
        if (care != null) {
          if (care.missing.isNotEmpty) {
            _missing(care.missing.first, what: 'detail');
            return;
          }
          newAction = careOrder(
            care,
            patientId: widget.patientId,
            encounterId: widget.encounterId,
            requestedBy: clinicianName,
            requestedById: clinicianId,
            now: now,
            notes: _nursingNotesController.text.trim().isEmpty
                ? null
                : _nursingNotesController.text.trim(),
            frequency: _nursingFreqController.text.trim().isEmpty
                ? null
                : _nursingFreqController.text.trim(),
          );
          _nursingNotesController.clear();
          _nursingFreqController.clear();
          _careSpec = CareSpec(care.kind);
          break;
        }
        if (_nursingInstructionController.text.trim().isEmpty) {
          _missing(
            'Choose or type the instruction.',
            what: 'instruction',
            field: 'nursing-instruction',
            watch: _nursingInstructionController,
          );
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
          notes: _nursingNotesController.text.trim().isEmpty
              ? null
              : _nursingNotesController.text.trim(),
          frequency: _nursingFreqController.text.trim().isEmpty
              ? null
              : _nursingFreqController.text.trim(),
        );
        _nursingNotesController.clear();
        _nursingFreqController.clear();
        break;

      case ActionCategory.followUp:
        if (_followUpTitleController.text.trim().isEmpty) {
          _missing(
            'Say what to follow up.',
            what: 'follow-up',
            field: 'followup-title',
            watch: _followUpTitleController,
          );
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

      // External referral is a disposition order to referToHospital. The
      // referral chip opens the disposition form, so the section never
      // arrives here on its own.
      case ActionCategory.referral:
      case ActionCategory.disposition:
        String? text(TextEditingController c) =>
            c.text.trim().isNotEmpty ? c.text.trim() : null;
        final disposition = _selectedDisposition;
        if (disposition == null) {
          _missing(
            'Choose the outcome: discharge, admission, transfer, clinic or referral.',
            what: 'outcome',
            field: 'disposition-outcome',
          );
          return;
        }
        final condition = _dispositionCondition;
        if (condition == null &&
            (disposition == EncounterDisposition.dischargeHome ||
                disposition == EncounterDisposition.leftAgainstMedicalAdvice)) {
          _missing(
            'Choose the condition the patient is leaving in.',
            what: 'condition',
            field: 'disposition-condition',
          );
          return;
        }
        final isReferral = disposition == EncounterDisposition.referToHospital;
        if (isReferral && text(_dispositionHospitalCtrl) == null) {
          _missing(
            'Name the receiving facility for the referral.',
            what: 'receiving facility',
            field: 'disposition-facility',
            watch: _dispositionHospitalCtrl,
          );
          return;
        }
        String? receivingFacility;
        String? transferReason;
        String? targetDepartment;
        String? wardNumber;
        String? bedNumber;
        String? clinicId;
        String? clinicName;
        DateTime? followUpDate;
        String? instructions =
            _dispositionInstructionsCtrl.text.trim().isNotEmpty
            ? _dispositionInstructionsCtrl.text.trim()
            : null;
        String? summary = _dispositionSummaryCtrl.text.trim().isNotEmpty
            ? _dispositionSummaryCtrl.text.trim()
            : null;

        switch (disposition) {
          case EncounterDisposition.dischargeHome:
          case EncounterDisposition.leftAgainstMedicalAdvice:
          case EncounterDisposition.deceased:
            break;
          case EncounterDisposition.inpatientAdmission:
            final ward = _dispositionWard?.name ?? _dispositionWardId;
            if (ward == null) {
              _missing('Choose the ward to admit to.', what: 'ward');
              return;
            }
            final immediate = _dispositionIsImmediate;
            if (immediate == null) {
              _missing('Choose whether to admit now or on a later date.', what: 'admission time');
              return;
            }
            if (!immediate && _dispositionScheduledAdmDate == null) {
              _missing('Choose the date and time of the admission.', what: 'admission date');
              return;
            }
            wardNumber = ward;
            targetDepartment = ward;
            bedNumber = _dispositionBedCtrl.text.trim().isNotEmpty
                ? _dispositionBedCtrl.text.trim()
                : null;
            followUpDate = !immediate ? _dispositionScheduledAdmDate : null;
            break;
          case EncounterDisposition.internalTransfer:
            final ward = _dispositionWard?.name ?? _dispositionWardId;
            if (ward == null) {
              _missing('Choose the ward or unit to transfer to.', what: 'ward');
              return;
            }
            wardNumber = ward;
            targetDepartment = ward;
            bedNumber = _dispositionBedCtrl.text.trim().isNotEmpty
                ? _dispositionBedCtrl.text.trim()
                : null;
            break;
          case EncounterDisposition.referToHospital:
            // Facility and department are separate fields now; the
            // department used to stand in for a missing facility.
            receivingFacility = text(_dispositionHospitalCtrl);
            targetDepartment = text(_dispositionDeptCtrl);
            transferReason = text(_dispositionReasonCtrl);
            break;
          case EncounterDisposition.scheduleOpd:
            final clinic = _dispositionClinic;
            if (clinic == null) {
              _missing('Choose the clinic for the follow-up visit.', what: 'clinic');
              return;
            }
            if (_dispositionOpdDate == null) {
              _missing('Choose the date of the clinic visit.', what: 'visit date');
              return;
            }
            clinicId = clinic.id;
            clinicName = clinic.name;
            followUpDate = _dispositionOpdDate;
            if (_dispositionOpdReasonCtrl.text.trim().isNotEmpty) {
              instructions =
                  '${instructions != null ? "$instructions\n" : ""}Follow-up Reason: ${_dispositionOpdReasonCtrl.text.trim()}';
            }
            break;
        }

        newAction = DispositionActionOrder(
          id: '',
          patientId: widget.patientId,
          encounterId: widget.encounterId,
          planId: '',
          requestedBy: clinicianName,
          requestedById: clinicianId,
          createdAt: now,
          updatedAt: now,
          disposition: disposition,
          isImmediate: disposition == EncounterDisposition.inpatientAdmission
              ? _dispositionIsImmediate
              : null,
          isDaycare: _dispositionIsDaycare,
          scheduledDate: followUpDate,
          targetDepartment: targetDepartment,
          targetWardId: _dispositionWard?.id ?? _dispositionWardId,
          targetWardName: wardNumber,
          bedNumber: bedNumber,
          transferReason:
              transferReason ?? text(_dispositionTransferReasonCtrl),
          targetClinicId: clinicId,
          targetClinicName: clinicName,
          followUpDate: followUpDate,
          instructions: instructions,
          conditionAtDisposition: condition,
          dischargeSummary: summary,
          // Only what was ticked: an unticked item was not confirmed.
          // The visit's prescriptions as lines, then anything else to take.
          takeHomeMedications: () {
            final lines = {..._currentPrescriptionLines(), ..._takeHomeMeds}.toList();
            return lines.isEmpty ? null : lines;
          }(),
          checklistItems: [
            if (_chkDischargeVitalsStable) 'Vitals Stable (<2h)',
            if (_chkDischargeLinesRemoved) 'Lines / Cannulas Removed',
            if (_chkDischargeMedsExplained) 'Take-Home Meds Explained',
            if (_chkDischargeFollowUpCommunicated) 'Follow-up Plan Communicated',
          ],
          receivingFacility: receivingFacility,
          transportMode: isReferral ? _dispositionTransportMode : null,
          escortPersonnel: isReferral ? _dispositionEscort : null,
          enRouteSupport:
              isReferral ? text(_dispositionEnRouteSupportCtrl) : null,
          receivingPhysician:
              isReferral ? text(_dispositionReceivingDoctorCtrl) : null,
          receivingContact:
              isReferral ? text(_dispositionReceivingPhoneCtrl) : null,
        );
        break;

      case ActionCategory.surgery:
        final procName = _surgeryProcedureController.text.trim();
        if (procName.isEmpty) {
          _missing(
            'Choose or type the operation.',
            what: 'procedure',
            field: 'surgery-procedure',
            watch: _surgeryProcedureController,
          );
          return;
        }
        final urgency = _surgeryUrgency;
        if (urgency == null) {
          _missing('Choose the urgency of the operation.', what: 'urgency', field: 'surgery-urgency');
          return;
        }
        final region = _surgeryRegion;
        if (region == null) {
          _missing('Choose the region being operated on.', what: 'region', field: 'surgery-region');
          return;
        }
        final day = _surgeryScheduledDate;
        if (day == null) {
          _missing('Choose the day of the operation.', what: 'day', field: 'surgery-date');
          return;
        }
        final time = _surgeryIsTimeTBD ? null : _surgeryTime;
        if (!_surgeryIsTimeTBD && time == null) {
          _missing(
            'Choose a session or a time for the operation, or queue it.',
            what: 'time',
            field: 'surgery-session',
          );
          return;
        }
        final leadSurgeon = _surgerySurgeonController.text.trim();
        if (leadSurgeon.isEmpty) {
          _missing(
            'Name the lead surgeon, or choose To be assigned.',
            what: 'lead surgeon',
            field: 'surgery-surgeon',
            watch: _surgerySurgeonController,
          );
          return;
        }
        final specialty = _surgerySpecialtyController.text.trim();
        final preferredDate = DateTime(
          day.year,
          day.month,
          day.day,
          time?.hour ?? 0,
          time?.minute ?? 0,
        );
        final assistantSurgeon =
            _surgeryAssistantSurgeonController.text.trim().isNotEmpty
            ? _surgeryAssistantSurgeonController.text.trim()
            : null;

        // Collect all selected encounter diagnoses plus any custom diagnosis entered
        final diagParts = <String>[];
        diagParts.addAll(_selectedSurgeryDiagnoses);
        if (_surgeryPreOpDiagController.text.trim().isNotEmpty &&
            !diagParts.contains(_surgeryPreOpDiagController.text.trim())) {
          diagParts.add(_surgeryPreOpDiagController.text.trim());
        }
        final preOpDiagnosis = diagParts.isNotEmpty
            ? diagParts.join(', ')
            : null;
        final surgicalNotes = _surgeryNotesController.text.trim().isNotEmpty
            ? _surgeryNotesController.text.trim()
            : null;

        final surgeryId =
            _editingSurgeryId ??
            'surg_${DateTime.now().millisecondsSinceEpoch}';

        newAction = SurgeryActionOrder(
          id: surgeryId,
          patientId: widget.patientId,
          encounterId: widget.encounterId,
          planId: '',
          // The pre-op diagnosis chosen above; none taken from elsewhere.
          diagnosisId: diagParts.isNotEmpty ? diagParts.first : null,
          requestedBy: clinicianName,
          requestedById: clinicianId,
          createdAt: now,
          updatedAt: now,
          status: 'pending',
          procedureName: procName,
          procedures: [
            SurgicalProcedure(
              id: '',
              surgeryId: surgeryId,
              patientId: widget.patientId,
              encounterId: widget.encounterId,
              procedureName: procName,
              anatomicalRegion: region,
              laterality: _lateralityOf(region),
              specialty: specialty.isEmpty ? null : specialty,
              isPrimary: true,
              surgeonName: leadSurgeon,
              surgeonId: _leadSurgeonId,
              procedureDescription: surgicalNotes,
              createdBy: clinicianName,
              createdById: clinicianId,
              createdAt: now,
              updatedAt: now,
            ),
          ],
          urgency: urgency,
          sequence: 0,
          preferredDate: preferredDate,
          isTimeTBD: _surgeryIsTimeTBD,
          operativeReport: OperativeReport(
            primarySurgeon: leadSurgeon,
            primarySurgeonId: _leadSurgeonId,
            assistantSurgeon: assistantSurgeon,
            assistantSurgeonId: _assistantSurgeonId,
            preOpDiagnosis: preOpDiagnosis,
            surgicalNotes: surgicalNotes,
          ),
          operatingRoom: _surgeryRoom,
          consentObtained: _surgeryConsentObtained,
        );

        _surgeryProcedureController.clear();
        _surgeryAssistantSurgeonController.clear();
        _assistantSurgeonId = null;
        _showAssistantSurgeonField = false;
        _surgeryNotesController.clear();
        break;
    }

    // An encounter holds one open disposition order, so a plan carries one.
    if (newAction is DispositionActionOrder &&
        _editingActionIndex == null &&
        _stagedActions.any((a) => a is DispositionActionOrder)) {
      AppToast.snackbar(
        'Disposition not added',
        'This ${widget.outsidePlan ? 'order' : 'plan'} already has a disposition. '
            'Remove it to choose another.',
      );
      return;
    }

    final editing = _editingActionIndex != null &&
            _editingActionIndex! >= 0 &&
            _editingActionIndex! < _stagedActions.length
        ? _editingActionIndex
        : null;
    // The same order is not staged twice: "CBC" picked again, a follow-up
    // typed in twice. A lab request keeps the tests not yet staged.
    final staging = stageOrder(_stagedActions, newAction, skipIndex: editing);
    if (staging.add == null) {
      _toldAboutStaging(
        '${staging.alreadyStaged.join(', ')} '
        '${staging.alreadyStaged.length == 1 ? 'is' : 'are'} already in this '
        '${widget.outsidePlan ? 'order' : 'plan'}, so nothing was added.',
      );
      return;
    }

    String? note;
    setState(() {
      note = _stageAction(newAction, editingIndex: editing);
      _clearAddError();
      if (editing != null) {
        _editingActionIndex = null;
        _editingSurgeryId = null;
        if (note == null) {
          AppToast.snackbar(
            'Action Updated',
            '${newAction.title} updated in clinical plan',
            snackPosition: SnackPosition.BOTTOM,
            backgroundColor: newAction.actionCategory.color,
            colorText: Colors.white,
          );
        }
      }
      if (newAction is DispositionActionOrder) {
        _autoSelectDispositionPlan();
      }
    });
    if (_toldAboutStaging(note)) return;
    // On a phone the staged list is under the form, out of sight: nothing
    // said the order was added.
    if (editing == null && confirm && !_stagedListBesideForm) {
      final count = _stagedActions.length;
      AppToast.success(
        'Order staged',
        'Added ${newAction.title} — $count staged',
        actionLabel: 'View',
        onAction: _revealStaged,
      );
    }
  }

  /// The side a limb region names; none for the others.
  static Laterality _lateralityOf(AnatomicalRegion region) => switch (region) {
        AnatomicalRegion.upperExtremityLeft || AnatomicalRegion.lowerExtremityLeft => Laterality.left,
        AnatomicalRegion.upperExtremityRight || AnatomicalRegion.lowerExtremityRight => Laterality.right,
        _ => Laterality.na,
      };

  Future<void> _savePlan() async {
    // Held from the first await: two quick taps used to save the plan twice,
    // both passing the duplicate check before either was written. Not
    // [_isSaving], which shows the spinner - that waits for the writing.
    if (_saveInFlight || _isSaving || _finished) return;
    // The database already refuses a plan from anyone without this permission
    // (RLS on `plans`) - but only after the whole form is filled, and with a
    // raw policy error. Refuse up front instead, and before the auto-staging
    // below, so a refused save leaves the form, and its draft, as it was.
    final authCtrl = Get.find<AuthController>();
    if (!authCtrl.can(AppPermissions.createClinicalPlan)) {
      if (!authCtrl.permissionsReady) {
        AppToast.snackbar(
          'Please wait',
          'Your permissions are still loading. Try saving again in a moment.',
        );
      } else {
        AppToast.snackbar(
          'Not permitted',
          widget.outsidePlan
              ? 'Your role cannot place orders, so nothing was placed. What '
                  'you entered is kept.'
              : 'Your role cannot create clinical plans, so this plan was not '
                  'saved. What you entered is kept.',
        );
      }
      return;
    }

    _saveInFlight = true;
    // What is on screen reaches the draft before anything is written, so a
    // save that fails leaves it there to come back to.
    _flushDraft();
    try {
      if (!await _stageWhatIsFilledIn()) return;

      if (_stagedActions.isEmpty) {
        _nothingToPlace();
        return;
      }

      await _saveStaged(authCtrl);
    } finally {
      _saveInFlight = false;
      if (mounted) setState(() => _isSaving = false);
    }
  }

  /// What is filled in on the section on screen but not added yet, by name;
  /// null when nothing is, or what is there is already staged (some fields
  /// keep their value after Add). Medication, care orders and disposition
  /// are staged by their own buttons and are not guessed at.
  String? _unaddedOrder() {
    String text(TextEditingController c) => c.text.trim();
    bool staged<T extends ClinicalAction>(bool Function(T) same) =>
        _stagedActions.whereType<T>().any(same);
    switch (_selectedCategory) {
      case ActionCategory.laboratory:
        return _selectedLabTests.isEmpty ? null : _selectedLabTests.join(', ');
      case ActionCategory.radiology:
        final site = text(_imagingBodySiteController);
        if (site.isEmpty ||
            staged<RadiologyActionOrder>((a) => a.bodySite == site && a.modality == _imagingModality)) {
          return null;
        }
        return [?_imagingModality, site].join(' ');
      case ActionCategory.procedure:
        final name = text(_procNameController);
        return name.isEmpty || staged<ProcedureActionOrder>((a) => a.procedureName == name) ? null : name;
      case ActionCategory.bedsideIntervention:
        final name = text(_bedsideNameController);
        return name.isEmpty ? null : name;
      case ActionCategory.consultation:
        return text(_consultReasonController).isEmpty
            ? null
            : '${_consultSpecialty == null ? 'A' : ConsultSpecialty.labelFor(_consultSpecialty!)} consultation';
      case ActionCategory.surgery:
        final name = text(_surgeryProcedureController);
        return name.isEmpty || staged<SurgeryActionOrder>((a) => a.procedureName == name) ? null : name;
      case ActionCategory.monitoring:
        final parameter = text(_monParamController);
        return parameter.isEmpty || staged<MonitoringActionOrder>((a) => a.parameter == parameter)
            ? null
            : parameter;
      case ActionCategory.nursingInstruction:
        if (_careKind != null) return null;
        final instruction = text(_nursingInstructionController);
        return instruction.isEmpty ||
                staged<NursingInstructionActionOrder>((a) => a.instruction == instruction)
            ? null
            : instruction;
      case ActionCategory.followUp:
        final title = text(_followUpTitleController);
        return title.isEmpty ? null : title;
      case ActionCategory.medication:
      case ActionCategory.disposition:
      case ActionCategory.referral:
        return null;
    }
  }

  /// Nothing is staged and nothing is filled in: there is no order to save.
  void _nothingToPlace() => AppToast.snackbar(
        'Nothing to place',
        widget.outsidePlan
            ? 'No order is filled in or added yet.'
            : 'No order is filled in or added to the plan yet.',
      );

  /// Adds what the clinician filled in on the section on screen but did not
  /// add: on its own when nothing else is staged, otherwise after asking -
  /// Save used to leave it out without a word. Only a section that was
  /// filled in is added, and never a disposition (it has its own Add). False
  /// when there is nothing to save, or the clinician chose to go back.
  Future<bool> _stageWhatIsFilledIn() async {
    if (_stagedActions.isEmpty) {
      if (_unaddedOrder() == null) {
        _nothingToPlace();
        return false;
      }
      _addCurrentAction(confirm: false);
      // Not added - something it needs is missing, and the toast says what.
      return _stagedActions.isNotEmpty;
    }
    final unadded = _unaddedOrder();
    if (unadded == null) return true;
    final addIt = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('unadded-order-dialog'),
        title: Text('Add $unadded too?'),
        content: Text(
          '"$unadded" is filled in under ${_selectedCategory.displayName} but '
          'was not added to the orders.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Go back'),
          ),
          OutlinedButton(
            key: const Key('unadded-leave-out'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Leave it out'),
          ),
          FilledButton(
            key: const Key('unadded-add'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Add it'),
          ),
        ],
      ),
    );
    if (addIt == null || !mounted) return false;
    if (!addIt) return true;
    final before = _stagedActions.length;
    _addCurrentAction(confirm: false);
    // Not added - something it needs is missing, and the toast says what.
    return _stagedActions.length > before;
  }

  /// A save is under way, from its first check to its last write: a second
  /// press of Save is ignored meanwhile.
  bool _saveInFlight = false;

  /// The id this plan's save goes under, made when Save is first pressed and
  /// sent again by a retry: a save whose answer was lost may have made the
  /// plan, and create_clinical_plan answers the same id with that plan
  /// instead of making a second. Cleared by a successful save.
  String? _saveRequestId;

  /// What [_saveRequestId] was made for. A retry of something else - an
  /// order added, the title changed - is a new save with a new id.
  String? _saveRequestFor;

  String _saveRequestIdFor(ClinicalPlan plan) {
    final content = jsonEncode({
      'title': plan.title,
      'type': plan.planType.name,
      'summary': plan.summary,
      'holdUntil': _holdUntil,
      'orders': [for (final a in _stagedActions) stagedActionToDraft(a)],
    });
    if (_saveRequestId == null || _saveRequestFor != content) {
      _saveRequestId = newPlanSaveRequestId();
      _saveRequestFor = content;
    }
    return _saveRequestId!;
  }

  /// The checks that ask before anything is written, then the save itself.
  Future<void> _saveStaged(AuthController authCtrl) async {
    // The encounter's orders, read once for both checks below.
    final existing = _stagedActions.isEmpty
        ? const <ClinicalAction>[]
        : await Get.find<DatabaseService>()
            .getActionsForEncounterStream(widget.encounterId)
            .first;

    // The database refuses a second open disposition order on an encounter
    // (actions_one_open_disposition); say so before anything is written.
    if (_stagedActions.any((a) => a is DispositionActionOrder)) {
      final open = existing
          .whereType<DispositionActionOrder>()
          .where((o) => o.isOpen);
      if (open.isNotEmpty) {
        AppToast.snackbar(
          'Disposition already ordered',
          '${open.first.title} is still open. Carry it out or cancel it from '
              'the Disposition tab first. What you entered is kept.',
        );
        return;
      }
    }

    // "FBC already pending": asked before a patient is bled twice for one
    // test. Never refused - a second FBC after a transfusion is often right.
    if (_stagedActions.isNotEmpty) {
      final duplicates = duplicateOrders(_stagedActions, existing, now: DateTime.now());
      if (duplicates.isNotEmpty) {
        if (!mounted) return;
        final goAhead = await showDialog<bool>(
          context: context,
          builder: (_) => _DuplicateOrdersDialog(duplicates: duplicates),
        );
        if (goAhead != true) return;
      }
    }

    if (mounted) setState(() => _isSaving = true);
    try {
      final db = Get.find<DatabaseService>();
      final user = authCtrl.user.value;
      final now = DateTime.now();

      if (widget.outsidePlan) {
        // Outside any plan, unless an open plan was chosen for them.
        if (!mounted) return;
        final into = _openPlans.where((p) => p.id == _placeIntoPlanId).firstOrNull;
        final saved = into != null
            ? await submitClinicalPlanWithAllergyGate(
                context,
                db: db,
                plan: into,
                actions: _ordersToSave,
                intoExistingPlan: true,
              )
            : await placeOrdersWithAllergyGate(
                context,
                db: db,
                patientId: widget.patientId,
                encounterId: widget.encounterId,
                actions: _ordersToSave,
              );
        if (saved == null) return;
        _finished = true;
        _draft.discard();
        if (mounted) widget.onExit?.call(PlanFormExit.saved);
        return;
      }

      if (widget.addingTo case final existing?) {
        // Into the plan as it stands: its type, title and narrative are its
        // own, and are not rewritten by what is added.
        if (!mounted) return;
        final saved = await submitClinicalPlanWithAllergyGate(
          context,
          db: db,
          plan: existing,
          actions: _ordersToSave,
          intoExistingPlan: true,
        );
        if (saved == null) return;
        _finished = true;
        _draft.discard();
        if (mounted) widget.onExit?.call(PlanFormExit.saved);
        return;
      }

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

      // Checks every new drug against the allergy record first; null when
      // the clinician chose not to go ahead, and nothing was saved.
      final saved = await submitClinicalPlanWithAllergyGate(
        context,
        db: db,
        plan: plan,
        actions: _ordersToSave,
        requestId: _saveRequestIdFor(plan),
      );
      if (saved == null) return;

      // Discard even if the clinician navigated away mid-save: the plan
      // exists now, and restoring its draft would invite a duplicate.
      _saveRequestId = null;
      _saveRequestFor = null;
      _finished = true;
      _draft.discard();
      if (mounted) widget.onExit?.call(PlanFormExit.saved);
    } catch (e) {
      AppToast.snackbar(
        'Error',
        widget.outsidePlan
            ? 'No orders were placed: ${'$e'.replaceFirst('Bad state: ', '')}'
            : widget.addingTo == null
                ? 'Failed to save clinical plan: $e'
                : 'Nothing was added to the plan: ${'$e'.replaceFirst('Bad state: ', '')}',
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
    }
  }

  void _selectCategory(ActionCategory cat) {
    setState(() {
      _clearAddError();
      _selectedCategory = cat;
      if (cat == ActionCategory.disposition) {
        _autoSelectDispositionPlan();
      }
    });
    widget.onSectionChanged?.call(cat);
  }

  void _autoSelectDispositionPlan() {
    if (_selectedPlanType != PlanType.dispositionPlan) {
      final oldDefaultTitle = _selectedPlanType.displayName;
      _selectedPlanType = PlanType.dispositionPlan;
      if (_titleController.text.isEmpty || _titleController.text == oldDefaultTitle) {
        _titleController.text = PlanType.dispositionPlan.displayName;
      }
    }
  }

  /// [iconOnly] on a phone or at a large text size: the menu's icon, which
  /// its tooltip names, leaves the category chips room beside it.
  Widget _buildActionCategoryMenuButton(bool isDark, {bool iconOnly = false}) {
    return Theme(
      data: Theme.of(context).copyWith(
        popupMenuTheme: PopupMenuThemeData(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: isDark
                  ? const Color(0xFF334155)
                  : const Color(0xFFCBD5E1),
            ),
          ),
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          elevation: 8,
        ),
      ),
      child: PopupMenuButton<ActionCategory>(
        tooltip: 'Quick Action Menu - Select any clinical action category',
        offset: const Offset(0, 46),
        onSelected: (cat) => _selectCategory(cat),
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: _selectedCategory.color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: _selectedCategory.color.withValues(alpha: 0.55),
              width: 1.5,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                LucideIcons.layoutGrid,
                size: 16,
                color: _selectedCategory.color,
              ),
              if (!iconOnly) ...[
                const SizedBox(width: 8),
                Text(
                  'Quick Select',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: _selectedCategory.color,
                  ),
                ),
              ],
              const SizedBox(width: 4),
              Icon(
                LucideIcons.chevronDown,
                size: 14,
                color: _selectedCategory.color,
              ),
            ],
          ),
        ),
        itemBuilder: (context) {
          final categories = ActionCategory.values
              .where((cat) => cat != ActionCategory.referral)
              .toList();
          return categories.map((cat) {
            final isCurrent = cat == _selectedCategory;
            final count = _stagedActions
                .where((a) => a.actionCategory == cat)
                .length;
            return PopupMenuItem<ActionCategory>(
              value: cat,
              height: 44,
              child: Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: cat.color.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(cat.icon, color: cat.color, size: 15),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      cat.displayName,
                      style: TextStyle(
                        fontWeight:
                            isCurrent ? FontWeight.bold : FontWeight.w500,
                        fontSize: 13,
                        color: isCurrent ? cat.color : null,
                      ),
                    ),
                  ),
                  if (count > 0) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: cat.color.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '$count staged',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: cat.color,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  if (isCurrent)
                    Icon(LucideIcons.check, size: 16, color: cat.color)
                  else
                    const SizedBox(width: 16),
                ],
              ),
            );
          }).toList();
        },
      ),
    );
  }

  /// Every order set this form offers, grouped by why: the chart's own
  /// specialty first - a stronger statement about the patient than any
  /// diagnosis match - then the diagnoses, the hospital's saved sets, and
  /// the rest.
  List<OrderSetGroup> _orderSetGroups(
    List<OrderSetTemplate> savedTemplates,
    List<OrderSetTemplate> moduleTemplates,
  ) {
    final colors = context.colors;
    final diagnoses = widget.activeDiagnoses;
    bool fits(OrderSetTemplate t) => ClinicalPlanTemplates.matchesDiagnoses(t, diagnoses);
    final builtIn = ClinicalPlanTemplates.getAvailableOrderSets();
    // A saved set this chart's module brings is offered under the module,
    // once, not again among the saved sets.
    final underModule = moduleTemplates.toSet();
    savedTemplates =
        savedTemplates.where((t) => !underModule.contains(t)).toList();
    return [
      for (final entry in _templatesByModule(moduleTemplates).entries)
        OrderSetGroup(
          title: 'For this chart: ${entry.key.definition.displayName}',
          icon: entry.key.definition.icon,
          hue: entry.key.definition.accent,
          sets: entry.value,
          suggested: true,
        ),
      OrderSetGroup(
        title: 'Matches the diagnoses',
        icon: LucideIcons.sparkles,
        hue: colors.accent,
        sets: [...builtIn.where(fits), ...savedTemplates.where(fits)],
        suggested: true,
      ),
      OrderSetGroup(
        title: 'Saved order sets',
        icon: LucideIcons.bookmark,
        hue: colors.accent,
        sets: savedTemplates.where((t) => !fits(t)).toList(),
      ),
      OrderSetGroup(
        title: 'Other order sets',
        icon: LucideIcons.layers,
        hue: colors.textSecondary,
        sets: builtIn.where((t) => !fits(t)).toList(),
      ),
    ].where((g) => g.sets.isNotEmpty).toList();
  }

  /// The orders [template] would add, built for the picker's preview only.
  List<ClinicalAction> _ordersOfSet(OrderSetTemplate template) => template.actionBuilder(
        patientId: widget.patientId,
        encounterId: widget.encounterId,
        planId: '',
        clinicianName: Get.isRegistered<AuthController>()
            ? Get.find<AuthController>().user.value?.name ?? 'Clinician'
            : 'Clinician',
      );

  /// The order sets offered on this chart: the hospital's saved sets, those
  /// its modules bring, and the built-in ones, grouped by why.
  List<OrderSetGroup> _offeredOrderSetGroups() {
    final saved = _dynamicTemplates.map(OrderSetTemplate.fromPlanTemplate).toList();
    // The modules attached to this chart, if there is a chart and a
    // controller: a plain read, no mutation, and the isRegistered guard keeps
    // widget tests that pump this form bare working.
    final moduleTemplates = ClinicalPlanTemplates.getModuleOrderSets(
      widget.encounter == null || !Get.isRegistered<PatientController>()
          ? const <ClinicalModule>[]
          : Get.find<PatientController>().modulesFor(widget.encounter!, widget.patient),
      saved: saved,
    );
    return _orderSetGroups(saved, moduleTemplates);
  }

  /// The order sets in one row: Browse finds any of them, and what fits this
  /// chart is one tap beside it. Null when there are none.
  Widget? _buildOrderSetRow(List<OrderSetGroup> orderSetGroups) {
    final orderSetCount = orderSetGroups.fold(0, (n, g) => n + g.sets.length);
    if (orderSetCount == 0) return null;
    // One tap for what fits this chart - its specialty, then its diagnoses -
    // and no more than three; everything else is a search away.
    final quickSets = [
      for (final g in orderSetGroups)
        if (g.suggested)
          for (final t in g.sets) (set: t, hue: g.hue),
    ].take(3).toList();
    return Wrap(
      key: const Key('order-set-row'),
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        OutlinedButton.icon(
          key: const Key('order-set-browse'),
          onPressed: () => _browseOrderSets(orderSetGroups),
          icon: const Icon(LucideIcons.libraryBig, size: AppDimensions.iconSm),
          label: Text('Order sets ($orderSetCount)'),
        ),
        if (quickSets.isNotEmpty)
          Text('Suggested:', style: context.text.caption),
        for (final q in quickSets)
          ActionChip(
            key: Key('order-set-quick-${q.set.title}'),
            avatar: Icon(LucideIcons.plus, size: AppDimensions.iconXs, color: q.hue),
            label: Text(q.set.title),
            tooltip: q.set.description,
            backgroundColor: AppColors.tint(q.hue),
            side: BorderSide(color: AppColors.tintBorder(q.hue)),
            onPressed: () => _applyOrderSet(q.set),
          ),
      ],
    );
  }

  Future<void> _browseOrderSets(List<OrderSetGroup> groups) async {
    final chosen = await OrderSetPicker.show(context, groups: groups, ordersOf: _ordersOfSet);
    if (chosen != null && mounted) _applyOrderSet(chosen);
  }

  Widget _buildPlanMetadataCard(bool isDark, Widget? orderSetRow) {
    final availablePlanTypes = PlanType.values.where((t) {
      if (_hasInitialManagementPlan && t == PlanType.initialManagement) {
        return false;
      }
      return true;
    }).toList();

    final effectivePlanType = availablePlanTypes.contains(_selectedPlanType)
        ? _selectedPlanType
        : (availablePlanTypes.contains(PlanType.custom)
            ? PlanType.custom
            : availablePlanTypes.first);

    final planTypeField = DropdownButtonFormField<PlanType>(
      key: ValueKey(effectivePlanType),
      initialValue: effectivePlanType,
      // The chosen type fits the field, however large the text.
      isExpanded: true,
      decoration: InputDecoration(
        labelText: 'Plan Type',
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      items: availablePlanTypes.map((t) {
        return DropdownMenuItem(
          value: t,
          child: Row(
            children: [
              Icon(t.icon, color: t.color, size: 18),
              const SizedBox(width: 8),
              Flexible(child: Text(t.displayName, overflow: TextOverflow.ellipsis)),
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
    );

    final titleField = TextField(
      controller: _titleController,
      decoration: InputDecoration(
        labelText: 'Plan Title',
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final isCompact = constraints.maxWidth < 600;
              if (isCompact) {
                return Column(
                  children: [
                    planTypeField,
                    const SizedBox(height: 12),
                    titleField,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(flex: 2, child: planTypeField),
                  const SizedBox(width: 16),
                  Expanded(flex: 3, child: titleField),
                ],
              );
            },
          ),
          // The order sets: one row, where they used to be a wall of chips
          // above the orders.
          if (orderSetRow != null) ...[
            const SizedBox(height: AppSpacing.md),
            orderSetRow,
          ],
        ],
      ),
    );
  }

  Widget _buildActionCategorySelector(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Flexible(
              child: Text(
                'Add Clinical Actions to Plan',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Flexible(
              child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: _selectedCategory.color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _selectedCategory.icon,
                    size: 13,
                    color: _selectedCategory.color,
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      _selectedCategory.displayName,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: _selectedCategory.color,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) => Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Fixed quick action menu button
            _buildActionCategoryMenuButton(
              isDark,
              iconOnly: constraints.maxWidth / AppDimensions.textFactor(context) < 480,
            ),
            const SizedBox(width: 10),
            // Scrollable action category chips
            Expanded(
              child: SizedBox(
                // A horizontal list needs a height; the chips' label is 14pt.
                height: AppDimensions.forText(context, 40, fontSize: 14),
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  // External referral is a disposition order to
                  // referToHospital, chosen inside the Disposition /
                  // Referral form, so it has no chip of its own.
                  children: ActionCategory.values
                      .where((cat) => cat != ActionCategory.referral)
                      .map((cat) {
                    final isSelected = cat == _selectedCategory;
                    final onCategory = context.colors.onAccent;
                    final stagedCount = _stagedActions
                        .where((a) => a.actionCategory == cat)
                        .length;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        color: AppChip.fill(context, selected: cat.color),
                        // On the category's fill the label is light, as its
                        // icon is: the theme's dark label vanished on the
                        // slate of Disposition.
                        labelStyle: isSelected
                            ? TextStyle(color: onCategory)
                            : null,
                        avatar: Icon(
                          cat.icon,
                          size: 15,
                          color: isSelected ? onCategory : cat.color,
                        ),
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(cat.displayName),
                            if (stagedCount > 0) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? onCategory.withValues(alpha: 0.3)
                                      : cat.color.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '$stagedCount',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: isSelected
                                        ? onCategory
                                        : cat.color,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        selected: isSelected,
                        onSelected: (_) => _selectCategory(cat),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
          ],
          ),
        ),
      ],
    );
  }

  Widget _buildCategoryFormContainer(bool isDark) {
    final isEditing = _editingActionIndex != null;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: _selectedCategory.color.withValues(
            alpha: isEditing ? 0.6 : 0.35,
          ),
          width: isEditing ? 2 : 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: _selectedCategory.color.withValues(
              alpha: isEditing ? 0.1 : 0.05,
            ),
            blurRadius: isEditing ? 12 : 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isEditing) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: _selectedCategory.color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: _selectedCategory.color.withValues(alpha: 0.4),
                  width: 1.5,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    LucideIcons.pencil,
                    size: 16,
                    color: _selectedCategory.color,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Editing Staged ${_selectedCategory.displayName} Action',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: _selectedCategory.color,
                          ),
                        ),
                        Text(
                          'Modify fields below and tap Update to save changes to this staged action.',
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark ? Colors.grey[400] : Colors.grey[600],
                          ),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: _cancelEditingAction,
                    icon: const Icon(LucideIcons.x, size: 14),
                    label: const Text(
                      'Cancel Edit',
                      style: TextStyle(fontSize: 12),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor:
                          isDark ? Colors.grey[300] : Colors.grey[700],
                      side: BorderSide(
                        color: isDark
                            ? Colors.grey[600]!
                            : Colors.grey[400]!,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          _buildCategoryForm(isDark),
          if (_selectedCategory != ActionCategory.medication) ...[
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (isEditing) ...[
                  TextButton(
                    onPressed: _cancelEditingAction,
                    child: const Text('Cancel Edit'),
                  ),
                  const SizedBox(width: 8),
                ],
                // Its label wraps on a phone at a large text size.
                Flexible(
                  child: ElevatedButton.icon(
                    onPressed: _addCurrentAction,
                    icon: Icon(
                      isEditing ? LucideIcons.check : LucideIcons.plus,
                      size: 16,
                    ),
                    label: Text(
                      isEditing
                          ? 'Update ${_selectedCategory.displayName} Action'
                          : 'Add ${_selectedCategory.displayName} Action',
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _selectedCategory.color,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// The order form's hue: the accent for orders, the plan type's for a plan.
  Color get _formHue =>
      widget.outsidePlan ? context.colors.accent : _selectedPlanType.color;

  /// Where orders placed from the order form go: outside any plan, or into
  /// one of the encounter's open plans. Shown only when there is a plan to
  /// choose.
  Widget _buildPlaceIntoChoice() {
    final colors = context.colors;
    final text = context.text;
    Widget option(String? planId, String label) => ChoiceChip(
          key: Key('place-into-${planId ?? 'outside'}'),
          label: Text(label),
          selected: _placeIntoPlanId == planId,
          onSelected: _isSaving
              ? null
              : (_) => setState(() => _placeIntoPlanId = planId),
        );
    return Container(
      key: const Key('place-into-choice'),
      width: double.infinity,
      padding: AppInsets.cardDense,
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: AppRadius.cardAll,
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Place into', style: text.label),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              option(null, ClinicalPlan.orderListTitle),
              for (final p in _openPlans) option(p.id, p.title),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStagedActionsList(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Row(
                  children: [
                    const Icon(LucideIcons.listChecks, size: 16),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        widget.outsidePlan
                            ? 'Orders (${_stagedActions.length})'
                            : 'Actions in this Plan (${_stagedActions.length})',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (_stagedActions.isNotEmpty)
                TextButton.icon(
                  onPressed: () => setState(() {
                    _stagedActions.clear();
                    _updateGeneratedNarrative();
                  }),
                  icon: const Icon(
                    LucideIcons.trash2,
                    size: 14,
                    color: Colors.red,
                  ),
                  label: const Text(
                    'Clear All',
                    style: TextStyle(color: Colors.red, fontSize: 12),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (_stagedActions.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF0F172A)
                    : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    LucideIcons.clipboardList,
                    size: 28,
                    color: isDark ? Colors.grey[500] : Colors.grey[400],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'No actions added yet',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.grey[300] : Colors.grey[700],
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Choose a category, fill in the order and add it, or use an order set.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? Colors.grey[400] : Colors.grey[600],
                    ),
                  ),
                ],
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _stagedActions.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, idx) {
                final act = _stagedActions[idx];
                final isMedAction = act is MedicationActionOrder;
                final isCurrentlyEditing = _editingActionIndex == idx;
                return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isCurrentlyEditing
                        ? act.actionCategory.color.withValues(
                            alpha: isDark ? 0.16 : 0.08,
                          )
                        : (isDark
                            ? const Color(0xFF0F172A)
                            : const Color(0xFFF8FAFC)),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isCurrentlyEditing
                          ? act.actionCategory.color
                          : (isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0)),
                      width: isCurrentlyEditing ? 1.5 : 1.0,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: act.actionCategory.color.withValues(
                                alpha: 0.15,
                              ),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Icon(
                              act.actionCategory.icon,
                              color: act.actionCategory.color,
                              size: 16,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment:
                                  CrossAxisAlignment.start,
                              children: [
                                Text(
                                  act.title,
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    color: isCurrentlyEditing
                                        ? act.actionCategory.color
                                        : null,
                                  ),
                                ),
                                if (act.description != null &&
                                    act.description!.isNotEmpty)
                                  Text(
                                    act.description!,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: isDark
                                          ? Colors.grey[400]
                                          : Colors.grey[600],
                                    ),
                                  ),
                                if (act is LabActionOrder && labTimingSummary(act) != null)
                                  Text(
                                    labTimingSummary(act)!,
                                    key: Key('staged-lab-timing-$idx'),
                                    style: context.text.caption.copyWith(
                                      color: ActionStanding.scheduled.color,
                                    ),
                                  ),
                                // Under the title, not beside it: beside it, with
                                // the two buttons, the title had no room left on
                                // a phone at a large text size.
                                Padding(
                                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                                  child: Wrap(
                                    spacing: AppSpacing.xsPlus,
                                    runSpacing: AppSpacing.xs,
                                    children: [
                                      if (isCurrentlyEditing)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: act.actionCategory.color.withValues(
                                              alpha: 0.2,
                                            ),
                                            borderRadius: BorderRadius.circular(4),
                                            border: Border.all(
                                              color: act.actionCategory.color,
                                              width: 0.8,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                LucideIcons.pencil,
                                                size: 10,
                                                color: act.actionCategory.color,
                                              ),
                                              const SizedBox(width: 3),
                                              Text(
                                                'Editing',
                                                style: TextStyle(
                                                  color: act.actionCategory.color,
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: act.priority.color.withValues(
                                            alpha: 0.15,
                                          ),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          act.priority.displayName,
                                          style: TextStyle(
                                            color: act.priority.color,
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            icon: Icon(
                              isCurrentlyEditing
                                  ? LucideIcons.x
                                  : LucideIcons.pencil,
                              size: 15,
                              color: isCurrentlyEditing
                                  ? Colors.orange
                                  : (isDark
                                      ? const Color(0xFF94A3B8)
                                      : const Color(0xFF64748B)),
                            ),
                            tooltip: isCurrentlyEditing
                                ? 'Cancel Edit'
                                : 'Edit ${act.actionCategory.displayName} Action',
                            onPressed: () {
                              if (isCurrentlyEditing) {
                                _cancelEditingAction();
                              } else {
                                _editStagedAction(idx);
                              }
                            },
                          ),
                          IconButton(
                            icon: const Icon(
                              LucideIcons.trash2,
                              size: 15,
                              color: Colors.grey,
                            ),
                            tooltip: 'Remove Action',
                            onPressed: () => setState(() {
                              if (_editingActionIndex == idx) {
                                _editingActionIndex = null;
                                _editingSurgeryId = null;
                                _clearCategoryInputs(_selectedCategory);
                              } else if (_editingActionIndex != null &&
                                  idx < _editingActionIndex!) {
                                _editingActionIndex = _editingActionIndex! - 1;
                              }
                              _stagedActions.removeAt(idx);
                              _updateGeneratedNarrative();
                            }),
                          ),
                        ],
                      ),
                      if (isMedAction)
                        Padding(
                          padding: const EdgeInsets.only(left: 44, top: 4),
                          child: MedicationActionTrailWidget(
                            action: act,
                            compact: true,
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildNarrativeCard(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF0F172A)
            : const Color(0xFFEFF6FF),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppTheme.actionBright.withValues(alpha: 0.3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Flexible(
                child: Row(
                  children: [
                    Icon(
                      LucideIcons.sparkles,
                      size: 15,
                      color: AppTheme.action,
                    ),
                    SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Narrative Plan Summary',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: AppTheme.action,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: () => setState(
                  () => _isNarrativeCustomized =
                      !_isNarrativeCustomized,
                ),
                child: Text(
                  _isNarrativeCustomized
                      ? 'Reset Auto-Summary'
                      : 'Edit Text',
                  style: const TextStyle(fontSize: 11),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _narrativeController,
            maxLines: 3,
            decoration: InputDecoration(
              hintText: 'Auto-generated plan summary...',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onChanged: (_) => _isNarrativeCustomized = true,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final orderSetRow = _buildOrderSetRow(_offeredOrderSetGroups());

    return Column(
      children: [
        // Workspace Header
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            border: Border(
              bottom: BorderSide(
                color: isDark
                    ? const Color(0xFF334155)
                    : const Color(0xFFE2E8F0),
              ),
            ),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: _formHue.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  widget.outsidePlan ? LucideIcons.clipboardPlus : _selectedPlanType.icon,
                  color: _formHue,
                  size: 22,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            widget.outsidePlan
                                ? 'New orders'
                                : widget.addingTo == null
                                    ? 'New Clinical Management Plan'
                                    : 'Add orders to ${widget.addingTo!.displayTitle}',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 18,
                            ),
                          ),
                        ),
                        if (widget.patient != null) ...[
                          const SizedBox(width: 12),
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(0xFF0F172A)
                                    : const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: isDark
                                      ? const Color(0xFF334155)
                                      : const Color(0xFFCBD5E1),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    LucideIcons.user,
                                    size: 13,
                                    color: Colors.grey,
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      widget.patient!.name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 12,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    '(${widget.patient!.age}y, ${widget.patient!.gender.name.toUpperCase()})',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: isDark
                                          ? Colors.grey[400]
                                          : Colors.grey[600],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    // What a plan is for, where there is room for it: on a
                    // phone or at a large text size it took several lines
                    // above the form.
                    LayoutBuilder(
                      builder: (context, constraints) =>
                          constraints.maxWidth / AppDimensions.textFactor(context) <
                                  AppBreakpoints.compact / 2
                              ? const SizedBox.shrink()
                              : Padding(
                                  key: const Key('plan-form-subtitle'),
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    'Group multiple clinical actions under one decision point',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: isDark ? Colors.grey[400] : Colors.grey[600],
                                    ),
                                  ),
                                ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(LucideIcons.x),
                tooltip: 'Close - your draft is kept',
                onPressed: () => _finish(PlanFormExit.keptDraft),
              ),
            ],
          ),
        ),

        // Body Content
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= AppBreakpoints.split;
              // Read by the Add confirmation: beside the form, the staged
              // list confirms an Add itself; under it, it is out of sight.
              _stagedListBesideForm = isWide;
              final metadataCard = _buildPlanMetadataCard(isDark, orderSetRow);
              // Orders only: no plan details card, so the order sets have a
              // card of their own above the orders.
              final orderSetCard = _ordersOnly && orderSetRow != null
                  ? AppCard(
                      key: const Key('order-set-card'),
                      padding: AppInsets.cardDense,
                      child: SizedBox(width: double.infinity, child: orderSetRow),
                    )
                  : null;
              final actionSelector = _buildActionCategorySelector(isDark);
              final categoryForm = _buildCategoryFormContainer(isDark);
              final stagedList = KeyedSubtree(
                key: _stagedListKey,
                child: _buildStagedActionsList(isDark),
              );
              final narrativeCard = _buildNarrativeCard(isDark);

              if (isWide) {
                return SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 20,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (!_ordersOnly) ...[
                        metadataCard,
                        const SizedBox(height: 20),
                      ],
                      if (orderSetCard != null) ...[
                        orderSetCard,
                        const SizedBox(height: AppSpacing.lg),
                      ],
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Left Column: Action Selection & Form
                          Expanded(
                            flex: 6,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                actionSelector,
                                const SizedBox(height: 14),
                                categoryForm,
                              ],
                            ),
                          ),
                          const SizedBox(width: 20),
                          // Right Column: Staged Actions & Narrative Plan
                          Expanded(
                            flex: 5,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (widget.outsidePlan && _openPlans.isNotEmpty) ...[
                                  _buildPlaceIntoChoice(),
                                  const SizedBox(height: AppSpacing.md),
                                ],
                                stagedList,
                                if (!_ordersOnly) ...[
                                  const SizedBox(height: 16),
                                  narrativeCard,
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              }

              // Compact View (< 960px)
              return SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!_ordersOnly) ...[
                      metadataCard,
                      const SizedBox(height: 16),
                    ],
                    if (orderSetCard != null) ...[
                      orderSetCard,
                      const SizedBox(height: AppSpacing.lg),
                    ],
                    actionSelector,
                    const SizedBox(height: 14),
                    categoryForm,
                    const SizedBox(height: 20),
                    if (widget.outsidePlan && _openPlans.isNotEmpty) ...[
                      _buildPlaceIntoChoice(),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    stagedList,
                    if (!_ordersOnly) ...[
                      const SizedBox(height: 16),
                      narrativeCard,
                    ],
                  ],
                ),
              );
            },
          ),
        ),

        // Workspace Footer Actions. As wide as the body, so it knows whether
        // the staged list sits beside the form or out of sight under it.
        LayoutBuilder(builder: (context, footer) {
          final stagedBesideForm = footer.maxWidth >= AppBreakpoints.split;
          return Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            border: Border(
              top: BorderSide(
                color: isDark
                    ? const Color(0xFF334155)
                    : const Color(0xFFE2E8F0),
              ),
            ),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              // On a phone or at a large text size the buttons go under the
              // summary and wrap, where in one row they ran off the screen.
              final narrow = constraints.maxWidth / AppDimensions.textFactor(context) < 640;
              // Tapping it brings the staged list into view: on a phone it is
              // under the form, out of sight after an Add.
              final summary = SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: InkWell(
                    key: const Key('staged-summary'),
                    onTap: _stagedActions.isEmpty ? null : _revealStaged,
                    borderRadius: AppRadius.buttonAll,
                    child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                      decoration: BoxDecoration(
                        color: _stagedActions.isEmpty
                            ? (isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFF1F5F9))
                            : _selectedPlanType.color.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: _stagedActions.isEmpty
                              ? (isDark
                                  ? const Color(0xFF475569)
                                  : const Color(0xFFCBD5E1))
                              : _selectedPlanType.color.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _stagedActions.isEmpty
                                ? LucideIcons.info
                                : LucideIcons.listChecks,
                            size: 15,
                            color: _stagedActions.isEmpty
                                ? Colors.grey
                                : _selectedPlanType.color,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _stagedActions.isEmpty
                                ? 'No actions staged yet'
                                : '${_stagedActions.length} action${_stagedActions.length == 1 ? '' : 's'} staged',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: _stagedActions.isEmpty
                                  ? (isDark
                                      ? Colors.grey[400]
                                      : Colors.grey[600])
                                  : _selectedPlanType.color,
                            ),
                          ),
                          if (_stagedActions.isNotEmpty && !stagedBesideForm) ...[
                            const SizedBox(width: AppSpacing.xs),
                            Icon(
                              LucideIcons.chevronDown,
                              size: AppDimensions.iconXs,
                              color: _selectedPlanType.color,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  );
              final actions = <Widget>[
              // Post-op orders written in theatre wait for the patient.
              if (_hasHoldableOrders)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: InputChip(
                    key: const Key('plan-hold-toggle'),
                    avatar: const Icon(LucideIcons.pauseCircle, size: 16),
                    label: Text(
                      _holdUntil == null ? 'Hold until released' : 'Held: $_holdUntil',
                      overflow: TextOverflow.ellipsis,
                    ),
                    selected: _holdUntil != null,
                    onPressed: _isSaving ? null : _chooseHold,
                    onDeleted: _holdUntil == null || _isSaving
                        ? null
                        : () => setState(() => _holdUntil = null),
                  ),
                ),
              if (_stagedActions.isNotEmpty) ...[
                OutlinedButton.icon(
                  onPressed: _isSaving ? null : _saveAsTemplate,
                  icon: const Icon(LucideIcons.bookmarkPlus, size: 16),
                  label: const Text('Save as Template'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              // Discard, not Cancel: closing already keeps the draft, so
              // this button is the one that throws it away.
              TextButton(
                key: const Key('plan-discard'),
                onPressed: _isSaving ? null : _confirmDiscard,
                child: const Text('Discard'),
              ),
              const SizedBox(width: 12),
              ElevatedButton.icon(
                onPressed: _isSaving ? null : _savePlan,
                icon: _isSaving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(LucideIcons.check, size: 18),
                label: Text(
                  widget.outsidePlan
                      ? (_isSaving ? 'Placing...' : 'Place orders')
                      : widget.addingTo == null
                          ? (_isSaving ? 'Dispatching Plan...' : 'Save & Dispatch Plan')
                          : (_isSaving ? 'Adding...' : 'Add to plan'),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _formHue,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              ];
              if (narrow) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    summary,
                    const SizedBox(height: AppSpacing.sm),
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.end,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        children: [
                          for (final w in actions)
                            if (w is! SizedBox) w,
                        ],
                      ),
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: summary),
                  ...actions,
                ],
              );
            },
          ),
          );
        }),
      ],
    );
  }

  /// One priority choice for an order: every level in view, at a size that
  /// reads, the chosen one in its colour. Laboratory and imaging each had
  /// their own small-print row of the same chips. None is chosen until the
  /// clinician picks one, and the order is not added without it.
  Widget _priorityChoice(
    String keyPrefix,
    ActionPriority? value,
    ValueChanged<ActionPriority> onChanged,
  ) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Priority *', style: context.text.label),
          // What Add found missing, in place of the hint.
          if (_errorText('$keyPrefix-priority', stillMissing: value == null) case final error?)
            Text(error, key: Key('add-error-$keyPrefix-priority'), style: context.text.error)
          else if (value == null)
            Text(
              'Choose one',
              key: Key('$keyPrefix-priority-unset'),
              style: context.text.helper,
            ),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final p in ActionPriority.values)
                ChoiceChip(
                  key: Key('$keyPrefix-priority-${p.name}'),
                  label: Text(p.displayName),
                  selected: value == p,
                  showCheckmark: false,
                  color: AppChip.fill(context, selected: AppColors.tint(p.color)),
                  side: BorderSide(color: value == p ? p.color : context.colors.borderStrong),
                  labelStyle: value == p
                      ? TextStyle(color: p.color, fontWeight: FontWeight.w600)
                      : null,
                  onSelected: (_) => onChanged(p),
                ),
            ],
          ),
        ],
      );

  static const _imagingModalities = [
    'X-ray',
    'CT',
    'Ultrasound / FAST',
    'MRI',
    'Echocardiography',
  ];

  static const _commonBodySites = [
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
  ];

  /// The body site, from the common sites or typed.
  Widget _imagingBodySiteField() => _suggestingField(
        fieldKey: const Key('imaging-body-site'),
        optionKeyPrefix: 'imaging-site',
        controller: _imagingBodySiteController,
        focusNode: _imagingBodySiteFocus,
        label: 'Body Site / Region',
        hint: 'Pick a common site or type one',
        options: _commonBodySites,
        errorText: _errorText('imaging-body-site'),
      );

  /// A field that lists [options] as it is used and narrows them as it is
  /// typed in, and keeps anything else as typed: Enter does not swap what was
  /// typed for a suggestion.
  Widget _suggestingField({
    required Key fieldKey,
    String optionKeyPrefix = 'suggestion',
    required TextEditingController controller,
    required FocusNode focusNode,
    required String label,
    required String hint,
    required List<String> options,
    ValueChanged<String>? onPicked,
    String? errorText,
  }) =>
      LayoutBuilder(
        builder: (context, constraints) => RawAutocomplete<String>(
          textEditingController: controller,
          focusNode: focusNode,
          optionsBuilder: (value) {
            final q = value.text.trim().toLowerCase();
            if (q.isEmpty) return options;
            return options.where((o) => o.toLowerCase().contains(q));
          },
          onSelected: (picked) => setState(() => onPicked?.call(picked)),
          fieldViewBuilder: (context, controller, focusNode, _) => TextField(
            key: fieldKey,
            controller: controller,
            focusNode: focusNode,
            decoration: InputDecoration(
              labelText: label,
              hintText: hint,
              errorText: errorText,
              suffixIcon: const Icon(LucideIcons.chevronDown, size: AppDimensions.iconSm),
            ),
          ),
          optionsViewBuilder: (context, onSelected, shown) => Align(
            alignment: Alignment.topLeft,
            child: Material(
              elevation: 4,
              color: context.colors.card,
              borderRadius: AppRadius.inputAll,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth,
                  maxHeight: AppDimensions.scaled(context, 280),
                ),
                child: ListView(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                  shrinkWrap: true,
                  children: [
                    for (final o in shown)
                      ListTile(
                        key: Key('$optionKeyPrefix-$o'),
                        dense: true,
                        title: Text(o),
                        onTap: () => onSelected(o),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

  /// The frequencies monitoring is ordered at most, as OrderPresets writes
  /// them.
  static const _commonMonitoringFrequencies = [
    'q15m',
    'q1h',
    'q2h',
    'q4h',
    'QDS',
    'BD',
    'daily',
    'continuous',
  ];

  /// One-tap frequencies for [controller], the chosen one in [hue]; any
  /// other is typed.
  /// The common frequencies for [controller], the one typed shown as
  /// chosen. Follows the field by itself: typing in it used to rebuild the
  /// whole form on every keystroke to keep these in step.
  Widget _frequencyChips(String keyPrefix, TextEditingController controller, Color hue) =>
      ListenableBuilder(
        listenable: controller,
        builder: (context, _) => _frequencyChipRow(keyPrefix, controller, hue),
      );

  Widget _frequencyChipRow(String keyPrefix, TextEditingController controller, Color hue) {
    final current = controller.text.trim().toLowerCase();
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        for (final f in _commonMonitoringFrequencies)
          ChoiceChip(
            key: Key('$keyPrefix-frequency-$f'),
            label: Text(f),
            selected: current == f.toLowerCase(),
            showCheckmark: false,
            color: AppChip.fill(context, selected: AppColors.tint(hue)),
            side: BorderSide(
              color: current == f.toLowerCase() ? hue : context.colors.borderStrong,
            ),
            onSelected: (_) => setState(() => controller.text = f),
          ),
      ],
    );
  }

  /// When a follow-up is commonly wanted, from now.
  static const _followUpDueChoices = [
    ('In 24 h', Duration(hours: 24)),
    ('In 48 h', Duration(hours: 48)),
    ('In 3 days', Duration(days: 3)),
    ('In 1 week', Duration(days: 7)),
    ('In 2 weeks', Duration(days: 14)),
  ];

  static const _commonSurgicalProcedures = [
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
  ];

  /// A titled group of a section's fields, set apart by space and its
  /// title rather than a bordered box of its own; [trailing] beside the
  /// title, as a Select all.
  Widget _formGroup(
    String title,
    List<Widget> children, {
    Widget? trailing,
    bool first = false,
  }) =>
      Padding(
        padding: EdgeInsets.only(top: first ? 0 : AppSpacing.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The title, and what goes with it beside it or - with no room
            // left for the title - under it.
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.sm,
                children: [Text(title, style: context.text.label), ?trailing],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            ...children,
          ],
        ),
      );

  /// Two fields side by side where they fit, one under the other on a
  /// phone or at a large text size. [besideFlex] false keeps the second at
  /// its own width - a button beside a field.
  Widget _fieldsSideBySide(Widget first, Widget second, {bool besideFlex = true}) =>
      LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth / AppDimensions.textFactor(context) < 480) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [first, const SizedBox(height: AppSpacing.sm), second],
            );
          }
          return Row(
            children: [
              Expanded(child: first),
              const SizedBox(width: AppSpacing.md),
              besideFlex ? Expanded(child: second) : second,
            ],
          );
        },
      );

  /// A field and what goes beside it - a checkbox, a chip: side by side
  /// where they fit, the second under the first on a phone or at a large
  /// text size, where beside it the field had no room left.
  Widget _fieldBeside(Widget field, Widget beside) => LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth / AppDimensions.textFactor(context) < 420) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [field, const SizedBox(height: AppSpacing.sm), beside],
            );
          }
          return Row(
            children: [
              Expanded(child: field),
              const SizedBox(width: AppSpacing.sm),
              // Bounded, so what is beside the field may wrap its own label.
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: constraints.maxWidth / 2),
                child: beside,
              ),
            ],
          );
        },
      );

  Widget _buildCategoryForm(bool isDark) {
    switch (_selectedCategory) {
      case ActionCategory.laboratory:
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

      case ActionCategory.radiology:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _priorityChoice(
              'imaging',
              _imagingPriority,
              (p) => setState(() => _imagingPriority = p),
            ),
            const SizedBox(height: AppSpacing.md),
            // What kind of image: a handful of choices, all in view.
            Text('Imaging Modality *', style: context.text.label),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final m in [
                  ..._imagingModalities,
                  if (_imagingModality != null && !_imagingModalities.contains(_imagingModality))
                    _imagingModality!,
                ])
                  ChoiceChip(
                    key: Key('imaging-modality-$m'),
                    // Wraps rather than fading, as a chip's label would.
                    label: Text(m, softWrap: true, maxLines: 2, overflow: TextOverflow.ellipsis),
                    selected: _imagingModality == m,
                    showCheckmark: false,
                    color: AppChip.fill(context, selected: AppColors.tint(ActionCategory.radiology.color)),
                    side: BorderSide(
                      color: _imagingModality == m
                          ? ActionCategory.radiology.color
                          : context.colors.borderStrong,
                    ),
                    onSelected: (_) => setState(() => _imagingModality = m),
                  ),
              ],
            ),
            _fieldError('imaging-modality', stillMissing: _imagingModality == null),
            const SizedBox(height: AppSpacing.md),
            // Where: the common sites offered as the field is used, any
            // other typed in. They were a wall of eleven chips.
            _imagingBodySiteField(),
            const SizedBox(height: AppSpacing.md),

            _fieldBeside(
              TextField(
                    controller: _imagingIndicationController,
                    decoration: InputDecoration(
                      labelText: 'Clinical Indication / Reason for Imaging',
                      hintText:
                          'e.g. Evaluate for pneumothorax, Rule out fracture',
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
              FilterChip(
                key: const Key('imaging-contrast'),
                label: const Text(
                  'IV / Oral Contrast',
                  softWrap: true,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                selected: _imagingContrast,
                onSelected: (v) => setState(() => _imagingContrast = v),
              ),
            ),
          ],
        );

      case ActionCategory.medication:
        final medController = PatientScope.medicationsFor(widget.patientId);
        // The MAR's medicines; prescriptions are not adjusted or held.
        final activeCount = medController.orders
            .where((o) => !o.isPrescription && o.status == MedicationOrderStatus.active)
            .length;
        final heldCount = medController.orders
            .where((o) => !o.isPrescription && o.status == MedicationOrderStatus.onHold)
            .length;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.isErEncounter)
              Container(
                key: const Key('med-er-stat-only'),
                margin: const EdgeInsets.only(bottom: AppSpacing.md),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                decoration: BoxDecoration(
                  color: AppColors.tint(context.colors.danger),
                  borderRadius: AppRadius.buttonAll,
                  border: Border.all(color: AppColors.tintBorder(context.colors.danger)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(LucideIcons.siren, color: context.colors.dangerStrong, size: AppDimensions.iconSm),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        'ER: STAT (immediate) medication orders only.',
                        style: context.text.bodySmall.copyWith(
                          color: context.colors.dangerStrong,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // What is on the chart already, then what may be done: start a
            // medicine - what is done most - or change one. These were five
            // fixed-width tiles in small print inside a card of their own,
            // every one offered whether or not there was anything to change.
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xxs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Medication orders', style: context.text.cardTitle),
                Text(
                  activeCount + heldCount == 0
                      ? 'none active or held'
                      : '$activeCount active · $heldCount held',
                  key: const Key('med-counts'),
                  style: context.text.caption,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            // Given here, on the MAR, or a prescription to take home: two
            // forms. An OPD visit mostly prescribes, so that one leads there.
            _medicationStarts(isOpd: widget.encounter?.type == ServiceType.opd),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                _medicationChange(
                  key: 'adjust',
                  label: 'Adjust',
                  hint: 'Modify dose / route / frequency of an active medication',
                  icon: LucideIcons.sliders,
                  count: activeCount,
                  onPressed: _openAdjustMedicationAction,
                ),
                _medicationChange(
                  key: 'hold',
                  label: 'Hold',
                  hint: 'Pause an active medication',
                  icon: LucideIcons.pauseCircle,
                  count: activeCount,
                  onPressed: _openHoldMedicationAction,
                ),
                _medicationChange(
                  key: 'resume',
                  label: 'Resume',
                  hint: 'Re-activate a held medication',
                  icon: LucideIcons.playCircle,
                  count: heldCount,
                  onPressed: _openResumeMedicationAction,
                ),
                _medicationChange(
                  key: 'stop',
                  label: 'Stop',
                  hint: 'Discontinue an active or held medication',
                  icon: LucideIcons.octagonAlert,
                  count: activeCount + heldCount,
                  onPressed: _openStopMedicationAction,
                  destructive: true,
                ),
              ],
            ),
          ],
        );

      case ActionCategory.procedure:
        // Priority, what, why, and consent, each on its own line: the name
        // had its examples crammed into its label and the consent squeezed
        // beside it, and there was no priority to choose at all.
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _priorityChoice(
              'procedure',
              _procPriority,
              (p) => setState(() => _procPriority = p),
            ),
            const SizedBox(height: AppSpacing.md),
            _suggestingField(
              fieldKey: const Key('procedure-name'),
              controller: _procNameController,
              focusNode: _procNameFocus,
              label: 'Procedure',
              hint: 'Pick a common procedure or type one',
              options: [for (final p in OrderPresets.procedures) p.text],
              errorText: _errorText('procedure-name'),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              key: const Key('procedure-indication'),
              controller: _procIndicationController,
              minLines: 1,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Indication / Notes',
                hintText: 'e.g. Left haemothorax on chest X-ray',
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            // Consent is a record, not a tick on the order (20261116100000):
            // it is asked for before the procedure is marked done.
            Text(
              'Consent is recorded on the chart\'s Consents card, and is '
              'asked for before the procedure is marked done.',
              key: const Key('procedure-consent-note'),
              style: context.text.helper,
            ),
          ],
        );

      case ActionCategory.bedsideIntervention:
        // As a procedure: a priority (there was none to choose), the
        // intervention from the common ones or typed - its examples used to
        // be crammed into its label - and the instructions.
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _priorityChoice(
              'bedside',
              _bedsidePriority,
              (p) => setState(() => _bedsidePriority = p),
            ),
            const SizedBox(height: AppSpacing.md),
            _suggestingField(
              fieldKey: const Key('bedside-name'),
              controller: _bedsideNameController,
              focusNode: _bedsideNameFocus,
              label: 'Intervention',
              hint: 'Pick a common intervention or type one',
              options: [for (final p in OrderPresets.bedside) p.text],
              errorText: _errorText('bedside-name'),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              key: const Key('bedside-instructions'),
              controller: _bedsideInstructionsController,
              minLines: 1,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Specific Instructions',
                hintText: 'e.g. 16 Fr, measure output hourly',
              ),
            ),
          ],
        );

      case ActionCategory.consultation:
        // How soon, who, and why - a priority there was none to choose,
        // with the specialty and the question at full size.
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _priorityChoice(
              'consult',
              _consultPriority,
              (p) => setState(() => _consultPriority = p),
            ),
            const SizedBox(height: AppSpacing.md),
            DropdownButtonFormField<String>(
              key: const Key('consult-specialty'),
              // Follows the state, as an edited consult's must.
              // ignore: deprecated_member_use
              value: _consultSpecialty,
              isExpanded: true,
              hint: const Text('Choose the specialty'),
              decoration: InputDecoration(
                labelText: 'Specialty *',
                errorText: _errorText('consult-specialty', stillMissing: _consultSpecialty == null),
              ),
              // The wire value is what a discipline portal filters on, so
              // this dropdown is deliberately the only thing that writes one.
              // A specialty loaded from an older order that the catalogue has
              // never heard of is appended rather than dropped: silently
              // losing it would rewrite somebody's order on edit.
              //
              // The hospital's own teams come first: a consult to one of them
              // is read back on that team's census.
              items: [
                for (final t in _consultTeams())
                  DropdownMenuItem(
                    value: t.wire,
                    child: Text(t.displayName),
                  ),
                if (_consultTeams().isNotEmpty)
                  DropdownMenuItem(
                    value: '_other-specialties',
                    enabled: false,
                    child: Text('Other specialties',
                        style: context.text.caption),
                  ),
                ...ConsultSpecialty.all.map(
                  (s) => DropdownMenuItem(
                    value: s.wire,
                    child: Text(s.displayName),
                  ),
                ),
                if (_consultSpecialty != null &&
                    !ConsultSpecialty.all
                        .any((s) => s.wire == _consultSpecialty) &&
                    !_consultTeams().any((t) => t.wire == _consultSpecialty))
                  DropdownMenuItem(
                    value: _consultSpecialty,
                    child:
                        Text(ConsultSpecialty.labelFor(_consultSpecialty!)),
                  ),
              ],
              onChanged: (v) => setState(() => _consultSpecialty = v),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              key: const Key('consult-reason'),
              controller: _consultReasonController,
              minLines: 2,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: 'Reason for Consultation',
                hintText: 'The question for the specialist',
                errorText: _errorText('consult-reason'),
              ),
            ),
          ],
        );

      case ActionCategory.surgery:
        final currentUserName = Get.isRegistered<AuthController>()
            ? Get.find<AuthController>().user.value?.name ?? ''
            : '';

        final surgeryCtrl = Get.isRegistered<SurgeryController>()
            ? Get.find<SurgeryController>()
            : null;
        final systemOTs = surgeryCtrl?.operationTheaters.toList() ?? [];

        // Build list of OT Dropdown items
        final List<DropdownMenuItem<String>> otDropdownItems = [
          const DropdownMenuItem(
            value: 'TBD',
            child: Text(
              'TBD (Unassigned)',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ];

        if (systemOTs.isNotEmpty) {
          for (final ot in systemOTs) {
            otDropdownItems.add(
              DropdownMenuItem(
                value: ot.name,
                child: Text(
                  ot.code.isNotEmpty ? '${ot.name} (${ot.code})' : ot.name,
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            );
          }
        } else {
          for (final otName in [
            'OT 1 (Main)',
            'OT 2',
            'OT 3',
            'Minor OR',
            'Emergency OR',
          ]) {
            otDropdownItems.add(
              DropdownMenuItem(
                value: otName,
                child: Text(otName, style: const TextStyle(fontSize: 13)),
              ),
            );
          }
        }

        final otItemValues = otDropdownItems.map((e) => e.value).toSet();
        final selectedOtValue = otItemValues.contains(_surgeryRoom)
            ? _surgeryRoom
            : 'TBD';

        // The encounter's diagnoses and the patient's chronic problems, to
        // choose the pre-op diagnoses from. Only this encounter's own are
        // ticked to start with.
        final diagnoses = _diagnoses();
        final List<String> availableDiagnoses = diagnoses.offered;
        if (!_hasInitialSurgeryDiagnosisPopulated &&
            diagnoses.encounter.isNotEmpty) {
          // Runs during build: pre-select, but not as the clinician's edit.
          _autoFill(() {
            _selectedSurgeryDiagnoses.addAll(diagnoses.encounter);
            _hasInitialSurgeryDiagnosisPopulated = true;
          });
        }

        bool atSession(int hour) =>
            !_surgeryIsTimeTBD &&
            _surgeryTime == TimeOfDay(hour: hour, minute: 0);
        final customTime = !_surgeryIsTimeTBD &&
            _surgeryTime != null &&
            !atSession(8) &&
            !atSession(16);
        void setSession(int hour, int minute) => setState(() {
              _surgeryIsTimeTBD = false;
              _surgeryTime = TimeOfDay(hour: hour, minute: minute);
            });
        final accent = context.colors.accent;
        ChoiceChip choice({
          required Key key,
          required String label,
          required bool selected,
          required VoidCallback onSelected,
          IconData? icon,
          Color? hue,
        }) {
          final c = hue ?? accent;
          return ChoiceChip(
            key: key,
            avatar: icon == null ? null : Icon(icon, size: AppDimensions.iconXs, color: c),
            label: Text(label, softWrap: true, maxLines: 2, overflow: TextOverflow.ellipsis),
            selected: selected,
            showCheckmark: false,
            color: AppChip.fill(context, selected: AppColors.tint(c)),
            side: BorderSide(color: selected ? c : context.colors.borderStrong),
            labelStyle: selected ? TextStyle(color: c, fontWeight: FontWeight.w600) : null,
            onSelected: (_) => onSelected(),
          );
        }
        Color urgencyColor(String u) => switch (u) {
              'emergency' => const Color(0xFFDC2626),
              'urgent' => const Color(0xFFD97706),
              _ => const Color(0xFF2563EB),
            };

        // Labelled groups, one after another: what used to be three bordered
        // cards inside this one, in 10-12pt print, with an emoji beside each
        // icon and the consent squeezed into a heading.
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _formGroup('Urgency *', first: true, [
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final (u, label) in const [
                    ('elective', 'Elective'),
                    ('urgent', 'Urgent'),
                    ('emergency', 'Emergency'),
                  ])
                    choice(
                      key: Key('surgery-urgency-$u'),
                      label: label,
                      selected: _surgeryUrgency == u,
                      hue: urgencyColor(u),
                      onSelected: () => setState(() => _surgeryUrgency = u),
                    ),
                ],
              ),
              _fieldError('surgery-urgency', stillMissing: _surgeryUrgency == null),
            ]),
            _formGroup('Procedure', [
              _suggestingField(
                fieldKey: const Key('surgery-procedure'),
                controller: _surgeryProcedureController,
                focusNode: _surgeryProcedureFocus,
                label: 'Surgical procedure',
                hint: 'Pick a common procedure or type one',
                options: _commonSurgicalProcedures,
                errorText: _errorText('surgery-procedure'),
              ),
              const SizedBox(height: AppSpacing.md),
              _fieldsSideBySide(
                DropdownButtonFormField<AnatomicalRegion>(
                  key: const Key('surgery-region'),
                  // Follows the state, as an edited operation's must.
                  // ignore: deprecated_member_use
                  value: _surgeryRegion,
                  isExpanded: true,
                  hint: const Text('Choose the region'),
                  decoration: InputDecoration(
                    labelText: 'Region *',
                    errorText: _errorText('surgery-region', stillMissing: _surgeryRegion == null),
                  ),
                  items: [
                    for (final r in AnatomicalRegion.values)
                      DropdownMenuItem(
                        value: r,
                        child: Text(r.label, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (r) => setState(() => _surgeryRegion = r),
                ),
                _suggestingField(
                  fieldKey: const Key('surgery-specialty'),
                  optionKeyPrefix: 'surgery-specialty',
                  controller: _surgerySpecialtyController,
                  focusNode: _surgerySpecialtyFocus,
                  label: 'Specialty',
                  hint: 'The operating team, if known',
                  options: _surgicalSpecialtyOptions(),
                ),
              ),
            ]),
            _formGroup('When and where *', [
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  choice(
                    key: const Key('surgery-session-morning'),
                    icon: LucideIcons.sun,
                    label: 'Morning (08:00)',
                    selected: atSession(8),
                    onSelected: () => setSession(8, 0),
                  ),
                  choice(
                    key: const Key('surgery-session-evening'),
                    icon: LucideIcons.sunset,
                    label: 'Evening (16:00)',
                    selected: atSession(16),
                    onSelected: () => setSession(16, 0),
                  ),
                  choice(
                    key: const Key('surgery-session-custom'),
                    icon: LucideIcons.clock,
                    label: customTime
                        ? 'At ${_surgeryTime!.format(context)}'
                        : 'Another time…',
                    selected: customTime,
                    onSelected: () async {
                      final picked = await showTimePicker(
                        context: context,
                        initialTime: _surgeryTime ?? TimeOfDay.now(),
                      );
                      if (picked != null && mounted) setSession(picked.hour, picked.minute);
                    },
                  ),
                  choice(
                    key: const Key('surgery-session-queue'),
                    icon: LucideIcons.listOrdered,
                    label: 'Queue (time to be set)',
                    selected: _surgeryIsTimeTBD,
                    onSelected: () => setState(() {
                      _surgeryIsTimeTBD = true;
                      _surgeryTime = null;
                    }),
                  ),
                ],
              ),
              _fieldError(
                'surgery-session',
                stillMissing: !_surgeryIsTimeTBD && _surgeryTime == null,
              ),
              const SizedBox(height: AppSpacing.md),
              _fieldsSideBySide(
                InkWell(
                  key: const Key('surgery-date'),
                  onTap: () => _showSurgeryDateDistributionSheet(context),
                  borderRadius: AppRadius.inputAll,
                  child: InputDecorator(
                    decoration: InputDecoration(
                      labelText: 'Date *',
                      errorText: _errorText('surgery-date', stillMissing: _surgeryScheduledDate == null),
                      prefixIcon: const Icon(LucideIcons.calendarDays, size: AppDimensions.iconMd),
                      suffixIcon: const Icon(LucideIcons.calendarSearch, size: AppDimensions.iconSm),
                    ),
                    child: Text(
                      _surgeryScheduledDate == null
                          ? 'Choose the day'
                          : DateFormat('EEE, MMM d, yyyy').format(_surgeryScheduledDate!),
                      style: _surgeryScheduledDate == null
                          ? context.text.body.copyWith(color: context.colors.textFaint)
                          : null,
                    ),
                  ),
                ),
                DropdownButtonFormField<String>(
                  key: const Key('surgery-theatre'),
                  initialValue: selectedOtValue,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Operating theatre',
                    prefixIcon: Icon(LucideIcons.doorOpen, size: AppDimensions.iconMd),
                  ),
                  items: otDropdownItems,
                  onChanged: (v) => setState(() => _surgeryRoom = v ?? 'TBD'),
                ),
              ),
            ]),
            _formGroup('Surgical team', [
              _fieldsSideBySide(
                TextField(
                  key: const Key('surgery-surgeon'),
                  controller: _surgerySurgeonController,
                  // A typed name is no chosen staff member. Not a rebuild
                  // per keystroke: the chips below follow the text on their
                  // own, and the draft follows the controller.
                  onChanged: (_) => _leadSurgeonId = null,
                  decoration: InputDecoration(
                    labelText: 'Lead surgeon *',
                    hintText: 'On-Duty Surgeon, or a name',
                    errorText: _errorText('surgery-surgeon'),
                    prefixIcon: const Icon(LucideIcons.userCheck, size: AppDimensions.iconMd),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () => _showSurgeonSelectionSheet(context, isAssistant: false),
                  icon: const Icon(LucideIcons.users, size: AppDimensions.iconSm),
                  label: const Text('Choose staff'),
                ),
                besideFlex: false,
              ),
              const SizedBox(height: AppSpacing.sm),
              ListenableBuilder(
                listenable: _surgerySurgeonController,
                builder: (context, _) => Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  choice(
                    key: const Key('surgery-surgeon-on-duty'),
                    icon: LucideIcons.userCheck,
                    label: 'On-Duty Surgeon',
                    selected: _surgerySurgeonController.text == 'On-Duty Surgeon',
                    onSelected: () => setState(() {
                      _surgerySurgeonController.text = 'On-Duty Surgeon';
                      _leadSurgeonId = null;
                    }),
                  ),
                  if (currentUserName.isNotEmpty)
                    choice(
                      key: const Key('surgery-surgeon-me'),
                      icon: LucideIcons.user,
                      label: '$currentUserName (me)',
                      selected: _surgerySurgeonController.text == currentUserName,
                      onSelected: () => setState(() {
                        _surgerySurgeonController.text = currentUserName;
                        _leadSurgeonId = Get.find<AuthController>().user.value?.uid;
                      }),
                    ),
                  choice(
                    key: const Key('surgery-surgeon-tbd'),
                    icon: LucideIcons.clock,
                    label: 'To be assigned',
                    selected: _surgerySurgeonController.text == 'TBD',
                    onSelected: () => setState(() {
                      _surgerySurgeonController.text = 'TBD';
                      _leadSurgeonId = null;
                    }),
                  ),
                ],
              ),
              ),
              const SizedBox(height: AppSpacing.md),
              if (_showAssistantSurgeonField)
                _fieldsSideBySide(
                  TextField(
                    key: const Key('surgery-assistant'),
                    controller: _surgeryAssistantSurgeonController,
                    onChanged: (_) => _assistantSurgeonId = null,
                    decoration: InputDecoration(
                      labelText: 'Assistant / co-surgeon',
                      hintText: 'A name',
                      prefixIcon: const Icon(LucideIcons.userPlus, size: AppDimensions.iconMd),
                      suffixIcon: IconButton(
                        icon: Icon(LucideIcons.x, size: AppDimensions.iconSm, color: context.colors.textMuted),
                        tooltip: 'Remove the assistant',
                        onPressed: () => setState(() {
                          _surgeryAssistantSurgeonController.clear();
                          _assistantSurgeonId = null;
                          _showAssistantSurgeonField = false;
                        }),
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _showSurgeonSelectionSheet(context, isAssistant: true),
                    icon: const Icon(LucideIcons.users, size: AppDimensions.iconSm),
                    label: const Text('Choose staff'),
                  ),
                  besideFlex: false,
                )
              else
                TextButton.icon(
                  key: const Key('surgery-add-assistant'),
                  onPressed: () => setState(() => _showAssistantSurgeonField = true),
                  icon: const Icon(LucideIcons.userPlus, size: AppDimensions.iconSm),
                  label: const Text('Add an assistant / co-surgeon'),
                ),
            ]),
            _formGroup(
              'Pre-op diagnoses (${_selectedSurgeryDiagnoses.length} selected)',
              trailing: availableDiagnoses.length > 1
                  ? TextButton(
                      key: const Key('surgery-diagnoses-all'),
                      onPressed: () => setState(() {
                        if (_selectedSurgeryDiagnoses.length == availableDiagnoses.length) {
                          _selectedSurgeryDiagnoses.clear();
                        } else {
                          _selectedSurgeryDiagnoses.addAll(availableDiagnoses);
                        }
                      }),
                      child: Text(
                        _selectedSurgeryDiagnoses.length == availableDiagnoses.length
                            ? 'Clear all'
                            : 'Select all',
                      ),
                    )
                  : null,
              [
                if (availableDiagnoses.isNotEmpty)
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      for (final diag in availableDiagnoses)
                        FilterChip(
                          key: Key('surgery-diagnosis-$diag'),
                          label: Text(diag, softWrap: true, maxLines: 3, overflow: TextOverflow.ellipsis),
                          selected: _selectedSurgeryDiagnoses.contains(diag),
                          color: AppChip.fill(context, selected: AppColors.tint(ActionCategory.surgery.color)),
                          checkmarkColor: ActionCategory.surgery.color,
                          onSelected: (val) => setState(() {
                            if (val) {
                              _selectedSurgeryDiagnoses.add(diag);
                            } else {
                              _selectedSurgeryDiagnoses.remove(diag);
                            }
                          }),
                        ),
                    ],
                  )
                else
                  Text(
                    'No diagnoses on this encounter yet: give the indication below.',
                    style: context.text.bodySmall,
                  ),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  key: const Key('surgery-indication'),
                  controller: _surgeryPreOpDiagController,
                  minLines: 1,
                  maxLines: 3,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Other indication (optional)',
                    hintText: 'e.g. Acute peritonitis, Open fracture grade II',
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                // Consent is a record, not a tick on the order
                // (20261116100000): theatre asks for it at check-in.
                Text(
                  'Consent is recorded on the chart\'s Consents card; '
                  'theatre asks for it before pre-op check-in.',
                  key: const Key('surgery-consent-note'),
                  style: context.text.helper,
                ),
              ],
            ),
            _formGroup('Notes', [
              TextField(
                key: const Key('surgery-notes'),
                controller: _surgeryNotesController,
                minLines: 2,
                maxLines: 5,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Special pre-op requirements / surgical notes',
                  hintText: 'e.g. NPO after midnight, crossmatch 2 units, C-arm in theatre',
                ),
              ),
            ]),
            if (_editingSurgeryId != null)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => setState(() {
                    _editingSurgeryId = null;
                    _surgeryProcedureController.clear();
                    _surgeryNotesController.clear();
                  }),
                  icon: const Icon(LucideIcons.x, size: AppDimensions.iconSm),
                  label: const Text('Cancel editing'),
                ),
              ),
          ],
        );

      case ActionCategory.monitoring:
        // What, then how often, each at full width: they were two half-width
        // fields side by side, the examples crammed into a label.
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _formGroup('What to monitor', first: true, [
              _suggestingField(
                fieldKey: const Key('monitoring-parameter'),
                controller: _monParamController,
                focusNode: _monParamFocus,
                label: 'Parameter',
                hint: 'Pick a common one or type one',
                options: [for (final p in OrderPresets.monitoring) p.text],
                errorText: _errorText('monitoring-parameter'),
                // A common one comes with how often it is usually done.
                onPicked: (picked) {
                  final usual = OrderPresets.monitoring
                      .firstWhereOrNull((p) => p.text == picked)
                      ?.frequency;
                  if (usual != null) _monFreqController.text = usual;
                },
              ),
            ]),
            _formGroup('How often', [
              TextField(
                key: const Key('monitoring-frequency-field'),
                controller: _monFreqController,
                decoration: InputDecoration(
                  labelText: 'Frequency',
                  hintText: 'e.g. q15m, q4h, daily',
                  errorText: _errorText('monitoring-frequency'),
                ),
              ),
              StandingFrequencyHint(controller: _monFreqController),
              const SizedBox(height: AppSpacing.sm),
              _frequencyChips('monitoring', _monFreqController, ActionCategory.monitoring.color),
            ]),
          ],
        );

      case ActionCategory.nursingInstruction:
        // What kind, its details, how often and any notes, each with room:
        // the first field's label ran into the chips above it, and every
        // field was dense with its examples crammed into its label.
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _formGroup('Kind of order', first: true, [
              CareKindChips(
                kind: _careKind,
                onChanged: (k) => setState(() {
                  _careKind = k;
                  _careSpec = k == null ? null : CareSpec(k);
                }),
              ),
            ]),
            if (_careKind != null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.md),
                child: CareOrderFields(
                  key: ValueKey(_careKind),
                  spec: _careSpec ?? CareSpec(_careKind!),
                  onChanged: (spec) => setState(() => _careSpec = spec),
                ),
              )
            else
              _formGroup('Instruction', [
                _suggestingField(
                  fieldKey: const Key('nursing-instruction'),
                  controller: _nursingInstructionController,
                  focusNode: _nursingInstructionFocus,
                  label: 'Nursing instruction',
                  hint: 'Pick a common one or type one',
                  options: [for (final p in OrderPresets.nursingCare) p.text],
                  errorText: _errorText('nursing-instruction'),
                  // A common one comes with how often it is usually done.
                  onPicked: (picked) {
                    final usual = OrderPresets.nursingCare
                        .firstWhereOrNull((p) => p.text == picked)
                        ?.frequency;
                    if (usual != null) _nursingFreqController.text = usual;
                  },
                ),
              ]),
            _formGroup('How often, if repeated', [
              TextField(
                key: const Key('nursing-frequency-field'),
                controller: _nursingFreqController,
                decoration: const InputDecoration(
                  labelText: 'Frequency',
                  hintText: 'e.g. q2h, BD - leave empty for once',
                ),
              ),
              StandingFrequencyHint(
                controller: _nursingFreqController,
                fallback: _careKind == null ? _nursingInstructionController : null,
              ),
              const SizedBox(height: AppSpacing.sm),
              _frequencyChips('nursing', _nursingFreqController, ActionCategory.nursingInstruction.color),
            ]),
            _formGroup('Special notes', [
              TextField(
                key: const Key('nursing-notes'),
                controller: _nursingNotesController,
                minLines: 1,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Notes (optional)'),
              ),
            ]),
          ],
        );

      case ActionCategory.followUp:
        // What, and by when: it was one dense field, its example crammed
        // into its label, and the target date the order carries could not
        // be set at all.
        final followUpNow = DateTime.now();
        bool dueIn(Duration d) =>
            _followUpTargetDate != null &&
            (_followUpTargetDate!.difference(followUpNow.add(d)).inMinutes).abs() < 30;
        final presetDue = _followUpDueChoices.any((c) => dueIn(c.$2));
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _formGroup('What to follow up', first: true, [
              TextField(
                key: const Key('followup-title'),
                controller: _followUpTitleController,
                minLines: 1,
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: 'Follow-up',
                  hintText: 'e.g. Repeat CT, review the wound, recheck Hb',
                  errorText: _errorText('followup-title'),
                ),
              ),
            ]),
            _formGroup('By when', [
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final (label, after) in _followUpDueChoices)
                    ChoiceChip(
                      key: Key('followup-due-${after.inHours}h'),
                      label: Text(label),
                      selected: dueIn(after),
                      showCheckmark: false,
                      onSelected: (_) => setState(
                        () => _followUpTargetDate = DateTime.now().add(after),
                      ),
                    ),
                  ChoiceChip(
                    key: const Key('followup-due-pick'),
                    avatar: const Icon(LucideIcons.calendarDays, size: AppDimensions.iconXs),
                    label: Text(
                      _followUpTargetDate != null && !presetDue
                          ? DateFormat('EEE d MMM').format(_followUpTargetDate!)
                          : 'Pick a date…',
                    ),
                    selected: _followUpTargetDate != null && !presetDue,
                    showCheckmark: false,
                    onSelected: (_) async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _followUpTargetDate ?? followUpNow.add(const Duration(days: 1)),
                        firstDate: DateTime(followUpNow.year, followUpNow.month, followUpNow.day),
                        lastDate: followUpNow.add(const Duration(days: 365)),
                      );
                      if (picked != null && mounted) {
                        setState(() => _followUpTargetDate = picked);
                      }
                    },
                  ),
                  ChoiceChip(
                    key: const Key('followup-due-none'),
                    label: const Text('No date'),
                    selected: _followUpTargetDate == null,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _followUpTargetDate = null),
                  ),
                ],
              ),
              if (_followUpTargetDate != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: Text(
                    'Due ${DateFormat('EEE d MMM yyyy, HH:mm').format(_followUpTargetDate!)}',
                    key: const Key('followup-due-text'),
                    style: context.text.caption,
                  ),
                ),
            ]),
          ],
        );

      // The referral chip opens the disposition form (referToHospital).
      case ActionCategory.referral:
      case ActionCategory.disposition:
        return _buildDispositionForm(isDark);
    }
  }

  /// The wards this patient may be admitted or transferred to, ranked by
  /// CareUnitRouter: their service line's wards, its overflow, then the rest.
  List<WardOption> _dispositionWardOptions(PatientController? ctrl) {
    if (ctrl == null) return const [];
    final patient = widget.patient ??
        ctrl.patients.firstWhereOrNull((p) => p.id == widget.patientId);
    return CareUnitRouter.wardOptions(
      gender: patient?.gender ?? Gender.other,
      serviceLineId: widget.encounter?.serviceLineId,
      wards: ctrl.wards,
      occupancy: CareUnitRouter.wardOccupancy(ctrl.allEncounters, ctrl.wards),
    );
  }

  /// The first ward with a free bed, else the first on offer.
  Ward? _suggestedDispositionWard(PatientController? ctrl) {
    final options = _dispositionWardOptions(ctrl);
    return (CareUnitRouter.suggestWard(options) ?? (options.isEmpty ? null : options.first))?.ward;
  }

  Widget _buildDispositionForm(bool isDark) {
    final patientCtrl = Get.isRegistered<PatientController>()
        ? Get.find<PatientController>()
        : null;
    final clinics = patientCtrl?.outpatientClinics ?? <OutpatientClinic>[];
    final wards =
        patientCtrl?.wards.where((w) => w.isActive).toList() ?? <Ward>[];
    final wardOptions = _dispositionWardOptions(patientCtrl);
    final lineName =
        patientCtrl?.serviceLineById(widget.encounter?.serviceLineId)?.name;

    final dispositionOptions = [
      (
        EncounterDisposition.dischargeHome,
        LucideIcons.home,
        'Discharge Home',
        'Discharge with home care instructions & take-home medications',
        const Color(0xFF10B981),
      ),
      (
        EncounterDisposition.inpatientAdmission,
        LucideIcons.hotel,
        'Inpatient Admission',
        'Immediate or scheduled admission (inpatient or daycare)',
        const Color(0xFF3B82F6),
      ),
      (
        EncounterDisposition.internalTransfer,
        LucideIcons.arrowRightLeft,
        'Internal Transfer',
        'Transfer between ICU, HDU, or other inpatient wards',
        const Color(0xFF6366F1),
      ),
      (
        EncounterDisposition.scheduleOpd,
        LucideIcons.clipboardList,
        'Schedule OPD',
        'Book outpatient clinic follow-up appointment',
        const Color(0xFF0D9488),
      ),
      (
        EncounterDisposition.referToHospital,
        LucideIcons.landmark,
        'Refer to Hospital',
        'Transfer care to outside specialized hospital / facility',
        const Color(0xFFD97706),
      ),
      (
        EncounterDisposition.leftAgainstMedicalAdvice,
        LucideIcons.alertOctagon,
        'LAMA',
        'Left against medical advice / refusal of care',
        const Color(0xFFEA580C),
      ),
    ];

    void chooseOutcome(EncounterDisposition outcome) => setState(() {
          _selectedDisposition = outcome;
          _autoSelectDispositionPlan();
          // The clinic is chosen, not the first on the list.
          if ((outcome == EncounterDisposition.inpatientAdmission ||
                  outcome == EncounterDisposition.internalTransfer) &&
              _dispositionWard == null &&
              wards.isNotEmpty) {
            _dispositionWard = _suggestedDispositionWard(patientCtrl);
            _dispositionWardId = _dispositionWard?.id;
          }
        });
    final chosen = dispositionOptions.firstWhereOrNull((o) => o.$1 == _selectedDisposition);
    const conditions = [
      ('Stable', Color(0xFF10B981)),
      ('Improved', Color(0xFF3B82F6)),
      ('Good', Color(0xFF0D9488)),
      ('Guarded', Color(0xFFF59E0B)),
      ('Critical', Color(0xFFEF4444)),
    ];
    final checklist = [
      ('Vitals Stable (<2h)', _chkDischargeVitalsStable,
          (bool v) => _chkDischargeVitalsStable = v),
      ('Lines / Cannulas Removed', _chkDischargeLinesRemoved,
          (bool v) => _chkDischargeLinesRemoved = v),
      ('Meds & Wound Care Explained', _chkDischargeMedsExplained,
          (bool v) => _chkDischargeMedsExplained = v),
      ('Follow-up / Alarms Communicated', _chkDischargeFollowUpCommunicated,
          (bool v) => _chkDischargeFollowUpCommunicated = v),
    ];
    void addTakeHome() {
      final val = _takeHomeMedInputCtrl.text.trim();
      if (val.isNotEmpty && !_takeHomeMeds.contains(val)) {
        setState(() {
          _takeHomeMeds.add(val);
          _takeHomeMedInputCtrl.clear();
        });
      }
    }

    // The outcome, the patient's condition, then what that outcome needs,
    // each a labelled group: these were six fixed-width cards in 10-12pt
    // print, bordered boxes inside the form's own, and dense fields - the
    // referral's transport and escort ran off the side even on a desktop.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _formGroup('Outcome', first: true, [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final opt in dispositionOptions)
                ChoiceChip(
                  key: Key('disposition-${opt.$1.name}'),
                  avatar: Icon(opt.$2, size: AppDimensions.iconSm, color: opt.$5),
                  label: Text(opt.$3),
                  tooltip: opt.$4,
                  selected: _selectedDisposition == opt.$1,
                  showCheckmark: false,
                  color: AppChip.fill(context, selected: AppColors.tint(opt.$5)),
                  side: BorderSide(
                    color: _selectedDisposition == opt.$1 ? opt.$5 : context.colors.borderStrong,
                  ),
                  labelStyle: _selectedDisposition == opt.$1
                      ? TextStyle(color: opt.$5, fontWeight: FontWeight.w600)
                      : null,
                  onSelected: (_) => chooseOutcome(opt.$1),
                ),
            ],
          ),
          _fieldError('disposition-outcome', stillMissing: _selectedDisposition == null),
          // What the chosen outcome means, in full, under the choices.
          if (chosen != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Text(chosen.$4, style: context.text.bodySmall),
            ),
        ]),
        _formGroup(
            _selectedDisposition == EncounterDisposition.dischargeHome ||
                    _selectedDisposition == EncounterDisposition.leftAgainstMedicalAdvice
                ? 'Condition at disposition *'
                : 'Condition at disposition', [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final (cond, hue) in conditions)
                ChoiceChip(
                  key: Key('disposition-condition-$cond'),
                  label: Text(cond),
                  selected: _dispositionCondition == cond,
                  showCheckmark: false,
                  color: AppChip.fill(context, selected: AppColors.tint(hue)),
                  side: BorderSide(
                    color: _dispositionCondition == cond ? hue : context.colors.borderStrong,
                  ),
                  labelStyle: _dispositionCondition == cond
                      ? TextStyle(color: hue, fontWeight: FontWeight.w600)
                      : null,
                  onSelected: (_) => setState(() => _dispositionCondition = cond),
                ),
            ],
          ),
          _fieldError('disposition-condition', stillMissing: _dispositionCondition == null),
        ]),

        if (_selectedDisposition == EncounterDisposition.dischargeHome ||
            _selectedDisposition == EncounterDisposition.scheduleOpd) ...[
          _formGroup('Take-home medicines', [
            // Medicines go home as prescriptions, which the pharmacy can
            // supply; the field below is for anything else.
            TakeHomePrescriptionsPanel(
              patientId: widget.patientId,
              encounterId: widget.encounterId,
            ),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('disposition-take-home-other'),
                    controller: _takeHomeMedInputCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Other take-home item',
                      hintText: 'Not a medicine - e.g. wound dressing kit',
                    ),
                    onSubmitted: (_) => addTakeHome(),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                IconButton.filledTonal(
                  tooltip: 'Add the item',
                  onPressed: addTakeHome,
                  icon: const Icon(LucideIcons.plus, size: AppDimensions.iconSm),
                ),
              ],
            ),
            if (_takeHomeMeds.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final med in _takeHomeMeds)
                    InputChip(
                      label: Text(med),
                      deleteButtonTooltipMessage: 'Remove $med',
                      onDeleted: () => setState(() => _takeHomeMeds.remove(med)),
                    ),
                ],
              ),
            ],
          ]),
          _formGroup('Before discharge', [
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final (label, done, set) in checklist)
                  FilterChip(
                    label: Text(label),
                    selected: done,
                    onSelected: (v) => setState(() => set(v)),
                  ),
              ],
            ),
          ]),
        ],

        if (_selectedDisposition == EncounterDisposition.dischargeHome ||
            _selectedDisposition == EncounterDisposition.leftAgainstMedicalAdvice)
          _formGroup('Summary and instructions', [
            TextField(
              controller: _dispositionSummaryCtrl,
              minLines: 2,
              maxLines: 6,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Discharge Summary / Clinical Course',
                hintText: 'e.g. Managed and stabilised. Tolerating oral intake.',
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _dispositionInstructionsCtrl,
              minLines: 2,
              maxLines: 6,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Home Care Instructions & Warning Signs for Patient',
                hintText: 'e.g. Keep the dressing dry. Return at once with redness or fever.',
              ),
            ),
          ])
        else if (_selectedDisposition == EncounterDisposition.referToHospital) ...[
          _formGroup('Receiving facility', [
            _fieldsSideBySide(
              TextField(
                controller: _dispositionHospitalCtrl,
                decoration: InputDecoration(
                  labelText: 'Receiving Facility / Hospital Name *',
                  hintText: 'e.g. ICRC Trauma Center',
                  errorText: _errorText('disposition-facility'),
                ),
              ),
              TextField(
                controller: _dispositionDeptCtrl,
                decoration: const InputDecoration(
                  labelText: 'Target Department / Specialty',
                  hintText: 'e.g. Trauma ICU',
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _dispositionReasonCtrl,
              minLines: 1,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Transfer Indication / Clinical Reason *',
                hintText: 'e.g. Needs neurosurgery not available here',
              ),
            ),
          ]),
          _formGroup('Transport and escort', [
            _fieldsSideBySide(
              DropdownButtonFormField<String>(
                key: const Key('disposition-transport'),
                // Follows the state, as an edited referral's must.
                // ignore: deprecated_member_use
                value: kReferralTransportModes.contains(_dispositionTransportMode)
                    ? _dispositionTransportMode
                    : null,
                isExpanded: true,
                hint: const Text('Choose'),
                decoration: const InputDecoration(labelText: 'Transport Mode'),
                items: [
                  for (final mode in kReferralTransportModes)
                    DropdownMenuItem(
                      value: mode,
                      child: Text(mode, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (val) => setState(() => _dispositionTransportMode = val),
              ),
              DropdownButtonFormField<String>(
                key: const Key('disposition-escort'),
                // ignore: deprecated_member_use
                value: kReferralEscorts.contains(_dispositionEscort)
                    ? _dispositionEscort
                    : null,
                isExpanded: true,
                hint: const Text('Choose'),
                decoration: const InputDecoration(labelText: 'Medical Escort'),
                items: [
                  for (final escort in kReferralEscorts)
                    DropdownMenuItem(
                      value: escort,
                      child: Text(escort, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (val) => setState(() => _dispositionEscort = val),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            _fieldsSideBySide(
              TextField(
                controller: _dispositionReceivingDoctorCtrl,
                decoration: const InputDecoration(labelText: 'Receiving Physician Name'),
              ),
              TextField(
                controller: _dispositionReceivingPhoneCtrl,
                decoration: const InputDecoration(labelText: 'Receiving Contact / Radio Frequency'),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _dispositionEnRouteSupportCtrl,
              decoration: const InputDecoration(
                labelText: 'En Route Life Support & Equipment',
                hintText: 'e.g. O2, monitor, infusions',
              ),
            ),
          ]),
        ] else if (_selectedDisposition == EncounterDisposition.scheduleOpd)
          _formGroup('Clinic appointment', [
            _fieldsSideBySide(
              DropdownButtonFormField<OutpatientClinic>(
                // ignore: deprecated_member_use
                value: _dispositionClinic,
                isExpanded: true,
                hint: const Text('Choose the clinic'),
                decoration: const InputDecoration(labelText: 'Target OPD Clinic *'),
                items: [
                  for (final c in clinics)
                    DropdownMenuItem<OutpatientClinic>(
                      value: c,
                      child: Text('${c.name} (${c.code})', overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (val) => setState(() => _dispositionClinic = val),
              ),
              InkWell(
                onTap: () async {
                  final picked = await showBoardDateTimePicker(
                    context: context,
                    pickerType: DateTimePickerType.date,
                    initialDate: _dispositionOpdDate ?? DateTime.now(),
                  );
                  if (picked != null && mounted) {
                    setState(() => _dispositionOpdDate = picked);
                  }
                },
                borderRadius: AppRadius.inputAll,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Follow-up Date *',
                    prefixIcon: Icon(LucideIcons.calendar, size: AppDimensions.iconMd),
                  ),
                  child: _dispositionOpdDate == null
                      ? Text('Choose the date', style: context.text.body.copyWith(color: context.colors.textFaint))
                      : Text(DateFormat('EEE d MMM yyyy').format(_dispositionOpdDate!)),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _dispositionOpdReasonCtrl,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Clinic Visit Purpose / Specific Task *',
                hintText: 'e.g. Wound check, suture removal, post-op X-ray',
              ),
            ),
          ])
        else if (_selectedDisposition == EncounterDisposition.inpatientAdmission)
          _formGroup('Admission', [
            // Now or later is chosen: a segmented control always shows
            // one of its sides picked.
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final (now, label, icon) in const [
                  (true, 'Admit Now (Immediate)', LucideIcons.bedSingle),
                  (false, 'Schedule for Later Date', LucideIcons.calendarDays),
                ])
                  ChoiceChip(
                    key: Key(now ? 'disposition-admit-now' : 'disposition-admit-later'),
                    avatar: Icon(icon, size: AppDimensions.iconSm),
                    label: Text(label),
                    selected: _dispositionIsImmediate == now,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _dispositionIsImmediate = now),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            // A list tile paints its ink on the Material behind it.
            Material(
              type: MaterialType.transparency,
              child: CheckboxListTile(
                title: const Text('Daycare / Ambulatory Admission'),
                subtitle: const Text('For day procedures or short-stay observation'),
                value: _dispositionIsDaycare,
                onChanged: (val) => setState(() => _dispositionIsDaycare = val ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
              ),
            ),
            if (_dispositionIsImmediate == false) ...[
              const SizedBox(height: AppSpacing.sm),
              InkWell(
                onTap: () async {
                  final picked = await showBoardDateTimePicker(
                    context: context,
                    pickerType: DateTimePickerType.datetime,
                    initialDate: _dispositionScheduledAdmDate ?? DateTime.now(),
                  );
                  if (picked != null && mounted) {
                    setState(() => _dispositionScheduledAdmDate = picked);
                  }
                },
                borderRadius: AppRadius.inputAll,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Scheduled Admission Date & Time *',
                    prefixIcon: Icon(LucideIcons.calendarCheck, size: AppDimensions.iconMd),
                  ),
                  child: _dispositionScheduledAdmDate == null
                      ? Text('Choose the date and time', style: context.text.body.copyWith(color: context.colors.textFaint))
                      : Text(DateFormat('EEE d MMM yyyy • HH:mm').format(_dispositionScheduledAdmDate!)),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            _fieldsSideBySide(
              WardPicker(
                label: 'Target Inpatient Ward *',
                options: wardOptions,
                lineName: lineName,
                value: _dispositionWard?.id ?? _dispositionWardId,
                onChanged: (val) => setState(() {
                  _dispositionWard = val;
                  _dispositionWardId = val?.id;
                }),
              ),
              TextField(
                controller: _dispositionBedCtrl,
                decoration: const InputDecoration(
                  labelText: 'Bed Number (Optional)',
                  hintText: 'e.g. Bed 04-A',
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _dispositionInstructionsCtrl,
              minLines: 2,
              maxLines: 6,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Inpatient Handover & Admission Instructions',
                hintText: 'e.g. Continuous cardiac monitoring, maintenance fluids',
              ),
            ),
          ])
        else if (_selectedDisposition == EncounterDisposition.internalTransfer)
          _formGroup('Transfer', [
            Text(
              'Moves the patient between ICU, HDU or other units; the encounter stays open.',
              style: context.text.bodySmall,
            ),
            const SizedBox(height: AppSpacing.md),
            _fieldsSideBySide(
              WardPicker(
                label: 'Destination Ward / Unit *',
                options: wardOptions,
                lineName: lineName,
                value: _dispositionWard?.id ?? _dispositionWardId,
                onChanged: (val) => setState(() {
                  _dispositionWard = val;
                  _dispositionWardId = val?.id;
                }),
              ),
              TextField(
                controller: _dispositionBedCtrl,
                decoration: const InputDecoration(labelText: 'Target Bed'),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _dispositionTransferReasonCtrl,
              minLines: 2,
              maxLines: 6,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Clinical Transfer Indication & Handover Notes *',
                hintText: 'e.g. Step-down from ICU after extubation',
              ),
            ),
          ]),
      ],
    );
  }

  /// A change to a medicine already on the chart, saying how many it may
  /// apply to - and offered only when there is one: Hold with nothing
  /// active opened a dialog with nothing in it.
  Widget _medicationChange({
    required String key,
    required String label,
    required String hint,
    required IconData icon,
    required int count,
    required VoidCallback onPressed,
    bool destructive = false,
  }) {
    final hue = destructive ? context.colors.dangerStrong : null;
    return Tooltip(
      message: count == 0 ? '$hint - there is none' : hint,
      child: OutlinedButton.icon(
        key: Key('med-action-$key'),
        onPressed: count == 0 ? null : onPressed,
        style: hue == null ? null : OutlinedButton.styleFrom(foregroundColor: hue),
        icon: Icon(icon, size: AppDimensions.iconSm),
        label: Text(count == 0 ? label : '$label ($count)'),
      ),
    );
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
}

/// Asks what a plan's orders wait for before they start. Pops the answer,
/// or null when the clinician backs out.
class _HoldUntilDialog extends StatefulWidget {
  const _HoldUntilDialog();

  @override
  State<_HoldUntilDialog> createState() => _HoldUntilDialogState();
}

class _HoldUntilDialogState extends State<_HoldUntilDialog> {
  static const _usual = [
    'On arrival from theatre',
    'On arrival on the ward',
    'On arrival from recovery',
  ];
  final _other = TextEditingController();

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final other = _other.text.trim();
    return AlertDialog(
      title: const Text('Hold these orders until released'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'They are saved now and start when the ward releases them. '
              'Medications in this plan start as written.',
            ),
            const SizedBox(height: 12),
            for (final u in _usual)
              ListTile(
                key: Key('hold-until-$u'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(LucideIcons.pauseCircle, size: 18),
                title: Text(u),
                onTap: () => Navigator.of(context).pop(u),
              ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('hold-until-other'),
              controller: _other,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Or until',
                hintText: 'e.g. After the CT',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const Key('confirm-hold-until'),
          onPressed: other.isEmpty ? null : () => Navigator.of(context).pop(other),
          child: const Text('Hold'),
        ),
      ],
    );
  }
}

/// Names each new order the patient already has - pending, under way, or
/// done in the last day - and asks whether to order it anyway.
class _DuplicateOrdersDialog extends StatelessWidget {
  final List<DuplicateOrder> duplicates;

  const _DuplicateOrdersDialog({required this.duplicates});

  String _ago(DateTime at) {
    final d = DateTime.now().difference(at);
    return d.inMinutes < 60
        ? '${d.inMinutes}m ago'
        : d.inHours < 24
            ? '${d.inHours}h ago'
            : '${d.inDays}d ago';
  }

  @override
  Widget build(BuildContext context) {
    final auth = Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;
    return AlertDialog(
      icon: const Icon(LucideIcons.copy, size: 26),
      title: Text(duplicates.length == 1
          ? 'Already ordered'
          : '${duplicates.length} of these are already ordered'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final d in duplicates)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  key: Key('duplicate-${d.existing.id}'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(d.staged.title, style: const TextStyle(fontWeight: FontWeight.bold)),
                    Text(
                      '${d.existing.title}: ${statusLabel(d.existing).toLowerCase()}, ordered '
                      '${_ago(d.existing.createdAt)} by '
                      '${auth?.getUserName(d.existing.requestedById, fallback: d.existing.requestedBy) ?? d.existing.requestedBy}',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Go back'),
        ),
        FilledButton(
          key: const Key('confirm-duplicate-orders'),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Order anyway'),
        ),
      ],
    );
  }
}
