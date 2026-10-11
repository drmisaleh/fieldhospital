import 'dart:async';
import 'dart:convert' show jsonEncode;
import 'dart:math' show Random;
import 'package:collection/collection.dart' show DeepCollectionEquality;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:get/get.dart';
import 'package:fieldhospital/app/utils/uuid_v4.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:board_datetime_picker/board_datetime_picker.dart';
import '../../../../data/models/clinical_plan_model.dart';
import '../../../../data/models/care_order_kind.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/lab_models.dart';
import '../../../../data/models/imaging_models.dart';
import '../../radiology/widgets/imaging_study_picker.dart';
import '../../radiology/widgets/imaging_findings_dialogs.dart';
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
import 'package:fieldhospital/data/services/live_feeds.dart';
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
import 'package:fieldhospital/ui/design_system/design_system.dart';
import 'lab_draw_timing.dart';
import '../../../../data/models/lab_draw_schedule.dart';

part 'plan_form/care_orders_section.dart';
part 'plan_form/categories.dart';
part 'plan_form/consult_section.dart';
part 'plan_form/diagnoses.dart';
part 'plan_form/disposition_section.dart';
part 'plan_form/draft.dart';
part 'plan_form/form_fields.dart';
part 'plan_form/imaging_section.dart';
part 'plan_form/laboratory_section.dart';
part 'plan_form/medication_section.dart';
part 'plan_form/plan_details.dart';
part 'plan_form/procedure_surgery_section.dart';
part 'plan_form/save.dart';
part 'plan_form/staged_list.dart';
part 'plan_form/staging.dart';
part 'plan_form/surgery_pickers.dart';

/// How the clinician left the plan form.
enum PlanFormExit {
  /// The plan was saved; its draft is gone.
  saved,

  /// Discarded on purpose; the draft is gone.
  discarded,

  /// Closed without saving; the draft is kept for when they come back.
  keptDraft,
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
  /// The catalog study chosen, and the choices it still needs.
  ImagingStudy? _imagingStudy;
  String? _imagingSide;
  bool _imagingPortable = false;
  final _imagingFacilityController = TextEditingController();
  // The study search field's text.
  final _imagingBodySiteController = TextEditingController();
  final _imagingBodySiteFocus = FocusNode();
  final _imagingIndicationController = TextEditingController();
  bool _imagingContrast = false;
  ActionPriority? _imagingPriority;

  // Procedure form controllers
  final _procNameController = TextEditingController();
  final _procIndicationController = TextEditingController();
  final _procNameFocus = FocusNode();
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

  final _consultReasonController = TextEditingController();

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
  bool _surgeryIsTimeTBD = false;
  int? _editingActionIndex;
  String? _editingSurgeryId;
  String? _leadSurgeonId;
  String? _assistantSurgeonId;
  bool _showAssistantSurgeonField = false;
  final Set<String> _selectedSurgeryDiagnoses = {};
  bool _hasInitialSurgeryDiagnosisPopulated = false;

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

  /// An admission by way of theatre (DispositionActionOrder.viaTheatre).
  bool _dispositionViaTheatre = false;

  // Take-Home Prescriptions state: medicines are the visit's prescriptions;
  // [_takeHomeMeds] is anything else to take (a dressing kit, say).
  final List<String> _takeHomeMeds = [];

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

  /// This encounter has its Initial Management plan already: a form still
  /// set to that type becomes a Clinical Management Plan, its title with it
  /// unless the clinician wrote their own.
  void _leaveInitialPlanType() {
    if (_selectedPlanType != PlanType.initialManagement) return;
    _selectedPlanType = PlanType.custom;
    if (_titleController.text.isEmpty ||
        _titleController.text == PlanType.initialManagement.displayName) {
      _titleController.text = PlanType.custom.displayName;
    }
  }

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
            _leaveInitialPlanType();
          });
        } else {
          _hasInitialManagementPlan = true;
          _leaveInitialPlanType();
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
          _plansEncounterSub = LiveSubscription('Plans', () => db
              .getPlansForEncounterStream(widget.encounterId), (list) {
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
              });
        }
        if (widget.encounterId.isNotEmpty) {
          _dxEncounterSub = LiveSubscription('Diagnoses', () => db
              .getDiagnosesForEncounterStream(widget.encounterId), (list) {
                if (mounted) {
                  _autoFillAndRebuild(() => _encounterStreamDiagnoses = list);
                }
              });
        }
        if (widget.patientId.isNotEmpty) {
          _dxPatientSub = LiveSubscription('Diagnoses', () => db
              .getDiagnosesForPatientStream(widget.patientId), (list) {
                if (mounted) {
                  _autoFillAndRebuild(() => _patientStreamDiagnoses = list);
                }
              });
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
    _imagingFacilityController.dispose();
    _imagingBodySiteFocus.dispose();
    _imagingIndicationController.dispose();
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

  /// What Add last found missing, shown at its field until the field is
  /// filled in, the section changes or an order is added. It used to be a
  /// "Validation Error" toast and nothing at the field.
  ({String field, String message})? _addError;

  /// The text field [_addError] is at, followed so typing in it clears it:
  /// typing does not rebuild the form.
  TextEditingController? _addErrorWatch;

  void _onErroredFieldEdited() {
    if (_addErrorWatch?.text.trim().isNotEmpty ?? false) setState(_clearAddError);
  }

  /// The staged list, for the footer's summary to bring into view.
  final _stagedListKey = GlobalKey();

  /// Whether the staged list sits beside the form (wide) or under it, out
  /// of sight after an Add (a phone). Set as the body is laid out.
  bool _stagedListBesideForm = true;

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

  @override
  Widget build(BuildContext context) {
    final orderSetRow = _buildOrderSetRow(_offeredOrderSetGroups());

    return Column(
      children: [
        // Workspace Header
        _buildHeader(),

        // Body Content
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= AppBreakpoints.split;
              // Read by the Add confirmation: beside the form, the staged
              // list confirms an Add itself; under it, it is out of sight.
              _stagedListBesideForm = isWide;
              final metadataCard = _buildPlanMetadataCard(orderSetRow);
              // Orders only: no plan details card, so the order sets have a
              // card of their own above the orders.
              final orderSetCard = _ordersOnly && orderSetRow != null
                  ? AppCard(
                      key: const Key('order-set-card'),
                      padding: AppInsets.cardDense,
                      child: SizedBox(width: double.infinity, child: orderSetRow),
                    )
                  : null;
              final actionSelector = _buildActionCategorySelector();
              final categoryForm = _buildCategoryFormContainer();
              final stagedList = KeyedSubtree(
                key: _stagedListKey,
                child: _buildStagedActionsList(),
              );
              final narrativeCard = _buildNarrativeCard();

              if (isWide) {
                return SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.page,
                    vertical: AppSpacing.lgPlus,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (!_ordersOnly) ...[
                        metadataCard,
                        const SizedBox(height: AppSpacing.lgPlus),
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
                                const SizedBox(height: AppSpacing.mdPlus),
                                categoryForm,
                              ],
                            ),
                          ),
                          const SizedBox(width: AppSpacing.lgPlus),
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
                                  const SizedBox(height: AppSpacing.lg),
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
                padding: AppInsets.pageCompact,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!_ordersOnly) ...[
                      metadataCard,
                      const SizedBox(height: AppSpacing.lg),
                    ],
                    if (orderSetCard != null) ...[
                      orderSetCard,
                      const SizedBox(height: AppSpacing.lg),
                    ],
                    actionSelector,
                    const SizedBox(height: AppSpacing.mdPlus),
                    categoryForm,
                    const SizedBox(height: AppSpacing.lgPlus),
                    if (widget.outsidePlan && _openPlans.isNotEmpty) ...[
                      _buildPlaceIntoChoice(),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    stagedList,
                    if (!_ordersOnly) ...[
                      const SizedBox(height: AppSpacing.lg),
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
        _buildFooter(),
      ],
    );
  }
}
