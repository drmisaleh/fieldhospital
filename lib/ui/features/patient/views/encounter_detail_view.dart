import 'package:flutter/material.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:go_router/go_router.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:board_datetime_picker/board_datetime_picker.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/surgical_record.dart';
import '../../../../data/models/user_profile.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/diagnosis_model.dart';
import '../../surgery/controllers/surgery_controller.dart';
import '../../../../data/models/anthropometric_measurement.dart';
import '../controllers/patient_controller.dart';
import '../controllers/diagnosis_controller.dart';
import '../controllers/medication_controller.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../dashboard/controllers/dashboard_controller.dart';
import '../../../widgets/vitals_trend_chart.dart';
import '../../../widgets/anthropometric_trend_chart.dart';
import '../../../widgets/attachment_section.dart';
import '../../../widgets/edit_allergies_dialog.dart';
import '../../../widgets/edit_triage_dialog.dart';
import '../../../widgets/edit_anthropometrics_dialog.dart';
import '../../../../data/models/clinical_entry.dart';
import '../widgets/clinical_entry_form_dialog.dart';
import '../widgets/clinical_entry_history_dialog.dart';
import '../widgets/generate_document_dialog.dart';
import '../widgets/diagnosis_management_widget.dart';
import '../widgets/clinical_action_center_widget.dart';
import 'clinical_plan_form_view.dart';
import '../widgets/medication_chart_widget.dart';
import '../widgets/prescription_list_widget.dart';
import '../../../../data/models/clinical_plan_model.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../widgets/charts/charts_tab_widget.dart';
import '../widgets/printable_disposition_dialog.dart';
import '../widgets/discharge_encounter_dialog.dart';
import '../widgets/triage_audit_timeline.dart';
import '../../workspace/widgets/patient_scope.dart';
import '../../../../app/routes/app_links.dart';
import '../../../../app/routes/app_routes.dart';
import '../widgets/maternity/maternity_tab.dart';
import '../widgets/burns_tab.dart';
import '../../../../data/models/clinical_module.dart';
import '../../dashboard/widgets/care_unit_config_panels.dart';
import '../widgets/pathways/stoma_pathway_tab.dart';
import '../widgets/pathways/stump_pathway_tab.dart';
import '../widgets/pathways/physio_pathway_tab.dart';
import '../widgets/pathways/mhpss_pathway_tab.dart';
import '../widgets/trauma_tab.dart';
import '../widgets/pediatrics_tab.dart';
import '../../mci/widgets/mci_encounter_resuscitation_tab.dart';
import '../../mci/widgets/mci_encounter_orders_disposition_tab.dart';

enum TimelineEventType {
  encounterStarted,
  initialAssessment,
  vitalSigns,
  diagnosis,
  medicationOrdered,
  medicationAdministered,
  labOrdered,
  labResult,
  imaging,
  consultation,
  procedure,
  progressNote,
  plan,
  discharge,
  // legacy fallbacks
  lab,
  radiology,
  surgery,
  clinicalEntry,
  action,
}

class EncounterEventItem {
  final String id;
  final DateTime date;
  final TimelineEventType type;
  final String? title;
  final String? subtitle;
  final String? authorName;
  final String? statusText;
  final LabActionOrder? lab;
  final RadiologyActionOrder? radiology;
  final SurgeryActionOrder? surgery;
  final ClinicalEntry? clinicalEntry;
  final ClinicalAction? action;
  final ClinicalPlan? plan;
  final MedicationOrder? medOrder;
  final MedicationAdministrationRecord? medAdminLog;
  final VitalEntry? vitals;
  final EncounterDiagnosisDisplayItem? diagnosisItem;

  EncounterEventItem({
    required this.id,
    required this.date,
    required this.type,
    this.title,
    this.subtitle,
    this.authorName,
    this.statusText,
    this.lab,
    this.radiology,
    this.surgery,
    this.clinicalEntry,
    this.action,
    this.plan,
    this.medOrder,
    this.medAdminLog,
    this.vitals,
    this.diagnosisItem,
  });
}

class EncounterDiagnosisDisplayItem {
  final String id;
  final String diagnosisName;
  final String? icd10Code;
  final DiagnosisStatus status;
  final DiagnosisPriority priority;
  final String? notes;
  final DateTime addedAt;
  final String authorId; // Staff ID
  final String authorName;
  final String? authorRole;
  final String? sourceEntryId;
  final ClinicalEntryType? sourceEntryType;
  final ClinicalEntry? sourceEntry;

  EncounterDiagnosisDisplayItem({
    required this.id,
    required this.diagnosisName,
    this.icd10Code,
    required this.status,
    required this.priority,
    this.notes,
    required this.addedAt,
    required this.authorId,
    required this.authorName,
    this.authorRole,
    this.sourceEntryId,
    this.sourceEntryType,
    this.sourceEntry,
  });
}

class EncounterDetailView extends StatefulWidget {
  final String? encounterId;

  /// The tab the location names. The URL owns it: picking a tab rewrites the
  /// location, and a new location moves the tab.
  final EncounterTab tab;

  const EncounterDetailView({
    super.key,
    this.encounterId,
    this.tab = EncounterTab.overview,
  });

  @override
  State<EncounterDetailView> createState() => _EncounterDetailViewState();
}

class _EncounterDetailViewState extends State<EncounterDetailView>
    with TickerProviderStateMixin {
  late TabController _tabController;
  String? _boundEncounterId;

  // The chart's three live queries, opened once per encounter. Built inline
  // they handed each StreamBuilder a new stream on every rebuild - and the
  // chart rebuilds whenever any encounter or patient in the hospital changes -
  // so every rebuild re-subscribed, opening fresh realtime channels and
  // replaying a first emission that could lack the disposition order: the
  // Disposition tab vanished and came back.
  String? _streamsEncounterId;
  late Stream<List<ClinicalPlan>> _plansStream;
  late Stream<List<ClinicalAction>> _actionsStream;
  late Stream<List<MedicationAdministrationRecord>> _marStream;

  void _bindChartStreams(PatientController patientCtrl, String encounterId) {
    if (_streamsEncounterId == encounterId) return;
    _streamsEncounterId = encounterId;
    final db = patientCtrl.patientRepo.db;
    _plansStream = db.getPlansForEncounterStream(encounterId);
    _actionsStream = db.getActionsForEncounterStream(encounterId);
    _marStream = db.getMedicationAdministrationsForEncounterStream(encounterId);
  }

  final RxBool showTrendChart = false.obs;
  final RxBool showAnthropometricChart = false.obs;
  final RxString selectedTimelineFilter = 'all'.obs;
  final RxString selectedDiagnosisFilter = 'all'.obs;

  @override
  void initState() {
    super.initState();
    _tabController = _newTabController();
  }

  /// A controller on the tab the location names, or on the first tab when
  /// that one is not on screen yet: Disposition only appears once there is a
  /// disposition order, which may still be loading.
  TabController _newTabController() {
    final requested = _visibleTabs.indexOf(widget.tab);
    return TabController(
      length: _visibleTabs.length,
      vsync: this,
      initialIndex: requested >= 0 ? requested : 0,
    )..addListener(_onTabSelected);
  }

  /// The tabs on screen, in order. Disposition and the module tabs come and
  /// go, so a tab's position is looked up here rather than taken from its
  /// enum index.
  ///
  /// The invariant every reader depends on: the fixed six come first, and
  /// every conditional tab after them. Break it and the enum index and the
  /// screen index stop agreeing, which is why nothing may use the former.
  List<EncounterTab> _visibleTabs = EncounterTab.values.take(6).toList();
  bool? _userMciModeOverride;

  /// Writes the tab the clinician picked into the location.
  ///
  /// `Router.neglect` replaces the browser history entry instead of adding
  /// one. A tab is a view of the chart, not a place: Back should leave the
  /// chart, not replay every tab that was looked at.
  void _onTabSelected() {
    if (!mounted || _tabController.indexIsChanging) return;
    final selected = _visibleTabs[_tabController.index];
    // Also true when the move came from the location (didUpdateWidget below),
    // which is what stops the URL and the controller chasing each other.
    if (selected == widget.tab) return;
    final state = GoRouterState.of(context);
    final encId = widget.encounterId ?? state.pathParameters['encounterId'];
    final isMciPath = state.uri.path.startsWith('/mci-portal');
    final link = isMciPath
        ? AppLinks.mciEncounter(encId, tab: selected)
        : AppLinks.encounter(
            encId,
            tab: selected,
            parentEncounterId: state.uri.queryParameters['parentEncounterId'],
          );
    // Carry `extra` over: the chart falls back to the encounter it was handed
    // while the shared encounter list is still loading.
    Router.neglect(context, () => context.go(link, extra: state.extra));
  }

  @override
  void didUpdateWidget(covariant EncounterDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Back/forward, a deep link, or a workspace tab restoring its chart.
    final index = _visibleTabs.indexOf(widget.tab);
    if (widget.tab != oldWidget.tab &&
        index >= 0 &&
        index != _tabController.index) {
      _tabController.animateTo(index);
    }
  }

  /// The page a module's tab shows. Only modules whose definition names a tab
  /// reach here, so anything without one is a bug rather than a blank page -
  /// but return an empty box rather than throwing in a clinician's face.
  Widget _buildModuleTab(
      ClinicalModule module, Patient patient, ClinicalService encounter) {
    switch (module) {
      case ClinicalModule.maternity:
        return MaternityTab(patient: patient, encounter: encounter);
      case ClinicalModule.stomaClosure:
        return StomaPathwayTab(patient: patient, encounter: encounter);
      case ClinicalModule.stumpRevision:
        return StumpPathwayTab(patient: patient, encounter: encounter);
      case ClinicalModule.burns:
        return BurnsTab(patient: patient, encounter: encounter);
      case ClinicalModule.trauma:
        return TraumaTab(patient: patient, encounter: encounter);
      case ClinicalModule.pediatrics:
        return PediatricsTab(patient: patient, encounter: encounter);
      case ClinicalModule.physiotherapy:
        return PhysioPathwayTab(patient: patient, encounter: encounter);
      case ClinicalModule.mhpss:
        return MhpssPathwayTab(patient: patient, encounter: encounter);
    }
  }

  /// Moves to [tab] by its position on screen, not its enum index: the tabs
  /// after the fixed six come and go, so the two are not the same number.
  /// Silently does nothing when the tab is not on screen - a module tab can
  /// be detached while something still holds a jump to it.
  void _goToTab(EncounterTab tab) {
    final index = _visibleTabs.indexOf(tab);
    if (index < 0 || index == _tabController.index) return;
    _tabController.animateTo(index);
  }

  void _ensureTabController(List<EncounterTab> tabs) {
    final changed = tabs.length != _visibleTabs.length ||
        Iterable<int>.generate(tabs.length).any((i) => tabs[i] != _visibleTabs[i]);
    if (changed) {
      _visibleTabs = tabs;
      final old = _tabController;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        old.dispose();
      });
      // From the location, not the old controller: a chart opened on
      // `/disposition` starts with six tabs and should land on the seventh
      // when the disposition order that adds it arrives.
      _tabController = _newTabController();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _checkAndBindStreams();
  }

  void _checkAndBindStreams() {
    final routerState = GoRouterState.of(context);
    final routerExtra = routerState.extra as Map<String, dynamic>?;
    final navArgs =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    final rawArgs = Get.arguments;
    final Map<String, dynamic>? args =
        routerExtra ??
        navArgs ??
        ((rawArgs is Map<String, dynamic>) ? rawArgs : null);

    final pathEncId = routerState.pathParameters['encounterId'];
    final queryEncId = routerState.uri.queryParameters['encounterId'];
    final staticEncounter = args?['encounter'] as ClinicalService?;
    final targetId =
        widget.encounterId ?? pathEncId ?? queryEncId ?? staticEncounter?.id;

    if (targetId != null &&
        targetId.isNotEmpty &&
        _boundEncounterId != targetId) {
      _boundEncounterId = targetId;
      PatientScope.sessionOrFocused(context).bindEncounterClinicalEntries(targetId);
      PatientScope.sessionOrFocused(context).bindEncounterVitals(targetId);
      PatientScope.sessionOrFocused(context).bindEncounterFluidRecords(targetId);

      final dashCtrl = Get.isRegistered<DashboardController>()
          ? Get.find<DashboardController>()
          : Get.put(DashboardController(), permanent: true);
      final foundEnc =
          dashCtrl.allEncounters.firstWhereOrNull((e) => e.id == targetId) ??
          staticEncounter;
      final targetPatientId =
          foundEnc?.patientId ??
          (args?['patient'] as Patient?)?.id ??
          PatientScope.sessionOrFocused(context).selectedPatient.value?.id;

      if (targetPatientId != null && targetPatientId.isNotEmpty) {
        final diagCtrl = Get.isRegistered<DiagnosisController>()
            ? Get.find<DiagnosisController>()
            : Get.put(DiagnosisController());
        diagCtrl.initEncounter(targetId, targetPatientId);

        final medCtrl = Get.isRegistered<MedicationController>()
            ? Get.find<MedicationController>()
            : Get.put(MedicationController());
        medCtrl.bindEncounter(
          patientId: targetPatientId,
          encounterId: targetId,
        );
      }
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _navigateToPatientProfile(
    BuildContext context,
    Patient patient,
    ClinicalService? encounter,
  ) {
    PatientScope.sessionOrFocused(context).selectedPatient.value = patient;

    final routerState = GoRouterState.of(context);
    final encId =
        widget.encounterId ??
        routerState.pathParameters['encounterId'] ??
        routerState.uri.queryParameters['encounterId'] ??
        encounter?.id;

    // The chart being left is the one the patient's encounter list should
    // highlight when the clinician lands there.
    context.go(AppLinks.patient(patient.id, parentEncounterId: encId));
  }

  @override
  Widget build(BuildContext context) {
    final dashCtrl = Get.isRegistered<DashboardController>()
        ? Get.find<DashboardController>()
        : Get.put(DashboardController(), permanent: true);
    final patientCtrl = Get.find<PatientController>();
    final authCtrl = Get.find<AuthController>();
    final canEdit = authCtrl.can(AppPermissions.editEncounter);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final routerState = GoRouterState.of(context);
    final routerExtra = routerState.extra as Map<String, dynamic>?;
    final navArgs =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    final rawArgs = Get.arguments;
    final Map<String, dynamic>? args =
        routerExtra ??
        navArgs ??
        ((rawArgs is Map<String, dynamic>) ? rawArgs : null);

    final pathEncId = routerState.pathParameters['encounterId'];
    final queryEncId = routerState.uri.queryParameters['encounterId'];
    final staticEncounter = args?['encounter'] as ClinicalService?;
    final targetId =
        widget.encounterId ?? pathEncId ?? queryEncId ?? staticEncounter?.id;

    // The chart has one location now, and it is not under `/patients`, so
    // only an explicit hand-off says the clinician came from the profile.
    final bool isFromPatientProfile = args?['isFromPatientProfile'] == true;

    return Obx(() {
      final encounter =
          (targetId != null
              ? dashCtrl.allEncounters.firstWhereOrNull((e) => e.id == targetId)
              : null) ??
          staticEncounter;

      final targetPatientId =
          encounter?.patientId ?? (args?['patient'] as Patient?)?.id;
      Patient? patient;
      if (targetPatientId != null) {
        patient = patientCtrl.patients.firstWhereOrNull(
          (p) => p.id == targetPatientId,
        );
      }
      patient ??= args?['patient'] as Patient?;

      if (encounter == null || patient == null) {
        // The StreamBuilders unmount here. Some streams can only be listened
        // to once, so the next mount opens its own.
        _streamsEncounterId = null;
        return Scaffold(
          backgroundColor: isDark
              ? const Color(0xFF0F172A)
              : const Color(0xFFF8FAFC),
          appBar: AppBar(
            title: const Text('Encounter Record'),
            leading: IconButton(
              icon: const Icon(LucideIcons.arrowLeft),
              onPressed: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go('/dashboard');
                }
              },
            ),
          ),
          body: const Center(child: CircularProgressIndicator()),
        );
      }
      final activePatient = patient;
      final surgeryCtrl = Get.find<SurgeryController>();

      final title =
          encounter.type == ServiceType.admission && encounter.isDaycare == true
          ? 'Daycare Admission'
          : '${encounter.type.displayName} Record';

      final accentColor = _getEncounterColor(encounter);

      _bindChartStreams(patientCtrl, encounter.id);

      return StreamBuilder<List<ClinicalPlan>>(
        stream: _plansStream,
        builder: (context, plansSnapshot) {
          final plans = plansSnapshot.data ?? [];

          return StreamBuilder<List<ClinicalAction>>(
            stream: _actionsStream,
            builder: (context, actionsSnapshot) {
              final actions = actionsSnapshot.data ?? [];

              return StreamBuilder<List<MedicationAdministrationRecord>>(
                stream: _marStream,
                builder: (context, marSnapshot) {
                  final administrations = marSnapshot.data ?? [];

                  // Collect all events for chronological timeline
                  final List<EncounterEventItem> timelineEvents =
                      _getTimelineEvents(
                        encounter,
                        activePatient,
                        surgeryCtrl,
                        patientCtrl,
                        actions,
                        plans,
                        administrations,
                      );

                  final hasDispositionAction =
                      actions.any(
                        (a) =>
                            a.actionCategory == ActionCategory.disposition ||
                            a is DispositionActionOrder ||
                            a is ReferralActionOrder,
                      ) ||
                      encounter.dischargeDateTime != null ||
                      encounter.disposition != null;

                  // One list, read three times below - the TabBar's tabs and
                  // the TabBarView's children must stay in lockstep with what
                  // the controller was built for.
                  final modules =
                      patientCtrl.modulesFor(encounter, activePatient);
                  final moduleTabs = [
                    for (final m in modules)
                      if (m.definition.tab != null) m.definition.tab!,
                  ];

                  final isMciEncounter = encounter.mciIncidentId != null ||
                      (encounter.casualtyTag != null &&
                          encounter.casualtyTag!.trim().isNotEmpty) ||
                      activePatient.isUnidentified;
                  final isDeepLinkedToOtherTab =
                      widget.tab != EncounterTab.overview &&
                          widget.tab != EncounterTab.orders;
                  final showMciMode = isMciEncounter &&
                      (_userMciModeOverride ?? !isDeepLinkedToOtherTab);

                  if (showMciMode) {
                    _ensureTabController([
                      EncounterTab.overview,
                      EncounterTab.orders,
                    ]);
                  } else {
                    _ensureTabController([
                      ...EncounterTab.values.take(6),
                      if (hasDispositionAction) EncounterTab.disposition,
                      ...moduleTabs,
                    ]);
                  }

                  return Scaffold(
                    backgroundColor: isDark
                        ? const Color(0xFF0F172A)
                        : const Color(0xFFF8FAFC),
                    appBar: AppBar(
                      title: Text(
                        title,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                        ),
                      ),
                      centerTitle: false,
                      elevation: 0,
                      leading: IconButton(
                        icon: const Icon(LucideIcons.arrowLeft),
                        onPressed: () {
                          if (context.canPop()) {
                            context.pop();
                          } else if (encounter.mciIncidentId != null) {
                            context.go(Routes.MCI_PORTAL);
                          } else if (encounter.type == ServiceType.er) {
                            context.go(Routes.ER_PORTAL);
                          } else if (patient != null) {
                            context.go(AppLinks.patient(patient.id));
                          } else {
                            context.go(AppLinks.dashboard);
                          }
                        },
                      ),
                      actions: [
                        if (isMciEncounter)
                          Container(
                            margin: const EdgeInsets.only(right: 8),
                            child: Tooltip(
                              message: showMciMode
                                  ? 'Switch to comprehensive inpatient chart with all tabs'
                                  : 'Switch to rapid 2-tab trauma resuscitation mode',
                              child: showMciMode
                                  ? OutlinedButton.icon(
                                      icon: const Icon(
                                        LucideIcons.fileSpreadsheet,
                                        size: 14,
                                      ),
                                      label: const Text('Full Chart'),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: isDark
                                            ? Colors.white
                                            : Colors.black87,
                                        side: BorderSide(
                                          color: isDark
                                              ? Colors.white24
                                              : Colors.black26,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 6,
                                        ),
                                      ),
                                      onPressed: () => setState(
                                        () => _userMciModeOverride = false,
                                      ),
                                    )
                                  : ElevatedButton.icon(
                                      icon: const Icon(
                                        LucideIcons.zap,
                                        size: 14,
                                      ),
                                      label: const Text('MCI Rapid Mode (2 Tabs)'),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor:
                                            const Color(0xFFDC2626),
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 6,
                                        ),
                                      ),
                                      onPressed: () => setState(
                                        () => _userMciModeOverride = true,
                                      ),
                                    ),
                            ),
                          ),
                        if (encounter.type == ServiceType.er)
                          Container(
                            margin: const EdgeInsets.only(right: 8),
                            child: ElevatedButton.icon(
                              key: const ValueKey('return-to-er-canvas-btn'),
                              icon: const Icon(LucideIcons.activity, size: 14),
                              label: const Text('ER Action Canvas'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFFDC2626),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                              ),
                              onPressed: () =>
                                  context.go(AppLinks.encounter(encounter.id)),
                            ),
                          ),
                        if (encounter.type == ServiceType.opd)
                          Container(
                            margin: const EdgeInsets.only(right: 8),
                            child: ElevatedButton.icon(
                              key: const ValueKey('return-to-opd-canvas-btn'),
                              icon: const Icon(LucideIcons.stethoscope, size: 14),
                              label: const Text('OPD SOAP Canvas'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF0D9488),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                              ),
                              onPressed: () =>
                                  context.go(AppLinks.encounter(encounter.id)),
                            ),
                          ),
                        if (!isFromPatientProfile)
                          Container(
                            margin: const EdgeInsets.only(right: 8),
                            child: Tooltip(
                              message: 'View Patient Profile & Timeline',
                              child: TextButton.icon(
                                onPressed: () => _navigateToPatientProfile(
                                  context,
                                  activePatient,
                                  encounter,
                                ),
                                icon: const Icon(
                                  LucideIcons.userCheck,
                                  size: 16,
                                ),
                                label: const Text('Patient Profile'),
                                style: TextButton.styleFrom(
                                  foregroundColor: accentColor,
                                  backgroundColor: accentColor.withValues(
                                    alpha: 0.1,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (canEdit)
                          Container(
                            margin: const EdgeInsets.only(right: 16),
                            child: IconButton(
                              icon: const Icon(LucideIcons.pencil, size: 18),
                              tooltip: 'Edit Encounter Details',
                              style: IconButton.styleFrom(
                                backgroundColor: isDark
                                    ? const Color(0xFF1E293B)
                                    : const Color(0xFFE2E8F0),
                              ),
                              onPressed: () => context.push(
                                AppLinks.newEncounter(activePatient.id),
                                extra: {
                                  'patientId': activePatient.id,
                                  'type': encounter.type,
                                  'existingEncounter': encounter,
                                },
                              ),
                            ),
                          ),
                      ],
                    ),
                    body: Column(
                      children: [
                        // 1. PINNED HERO PATIENT BANNER
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                          child: _buildHeroHeader(
                            context,
                            activePatient,
                            encounter,
                            accentColor,
                            canEdit: canEdit,
                          ),
                        ),

                        // 2. PRIMARY TAB BAR
                        Container(
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF1E293B)
                                : Colors.white,
                            border: Border(
                              bottom: BorderSide(
                                color: isDark
                                    ? const Color(0xFF334155)
                                    : const Color(0xFFE2E8F0),
                              ),
                            ),
                          ),
                          child: TabBar(
                            controller: _tabController,
                            isScrollable: !showMciMode,
                            tabAlignment: showMciMode
                                ? TabAlignment.center
                                : TabAlignment.start,
                            labelColor: showMciMode
                                ? const Color(0xFFDC2626)
                                : accentColor,
                            unselectedLabelColor: isDark
                                ? Colors.grey[400]
                                : const Color(0xFF64748B),
                            indicatorColor: showMciMode
                                ? const Color(0xFFDC2626)
                                : accentColor,
                            indicatorWeight: 3,
                            labelStyle: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                            tabs: showMciMode
                                ? const [
                                    Tab(
                                      icon: Icon(
                                        LucideIcons.activity,
                                        size: 18,
                                      ),
                                      text: 'Assessment & Resuscitation',
                                    ),
                                    Tab(
                                      icon: Icon(
                                        LucideIcons.clipboardList,
                                        size: 18,
                                      ),
                                      text: 'Orders & Fast Disposition',
                                    ),
                                  ]
                                : [
                                    const Tab(
                                      icon: Icon(
                                        LucideIcons.layoutDashboard,
                                        size: 18,
                                      ),
                                      text: 'Overview',
                                    ),
                                    const Tab(
                                      icon: Icon(LucideIcons.history, size: 18),
                                      text: 'Timeline',
                                    ),
                                    const Tab(
                                      icon: Icon(LucideIcons.chartLine, size: 18),
                                      text: 'Charts',
                                    ),
                                    const Tab(
                                      icon: Icon(LucideIcons.pill, size: 18),
                                      text: 'Medications',
                                    ),
                                    const Tab(
                                      icon: Icon(LucideIcons.stethoscope, size: 18),
                                      text: 'Diagnoses',
                                    ),
                                    const Tab(
                                      icon: Icon(LucideIcons.clipboardList, size: 18),
                                      text: 'Orders & Plan',
                                    ),
                                    if (hasDispositionAction)
                                      const Tab(
                                        icon: Icon(LucideIcons.share2, size: 18),
                                        text: 'Disposition / Referral',
                                      ),
                                    for (final m in modules)
                                      if (m.definition.tab != null)
                                        Tab(
                                          icon: Icon(m.definition.icon, size: 18),
                                          text: m.definition.displayName,
                                        ),
                                  ],
                          ),
                        ),

                        // 3. TAB BAR VIEW (TAKES 100% SCREEN WIDTH)
                        Expanded(
                          child: TabBarView(
                            physics: const NeverScrollableScrollPhysics(),
                            controller: _tabController,
                            children: showMciMode
                                ? [
                                    MciEncounterResuscitationTab(
                                      encounter: encounter,
                                      patient: activePatient,
                                      canEdit: canEdit,
                                    ),
                                    MciEncounterOrdersDispositionTab(
                                      encounter: encounter,
                                      patient: activePatient,
                                      actions: actions,
                                      plans: plans,
                                      canEdit: canEdit,
                                    ),
                                  ]
                                : [
                                    // TAB 0: OVERVIEW TAB (TRUE CLINICAL DASHBOARD)
                                    SingleChildScrollView(
                                padding: const EdgeInsets.all(16),
                                child: Center(
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 1400,
                                    ),
                                    child: _buildOverviewTabContent(
                                      context,
                                      activePatient,
                                      encounter,
                                      canEdit,
                                      patientCtrl,
                                      authCtrl,
                                      timelineEvents,
                                      actions: actions,
                                      plans: plans,
                                    ),
                                  ),
                                ),
                              ),

                              // TAB 1: TIMELINE TAB
                              SingleChildScrollView(
                                padding: const EdgeInsets.all(16),
                                child: Center(
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 1400,
                                    ),
                                    child:
                                        _buildUnifiedEncounterTimelineSection(
                                          context,
                                          activePatient,
                                          encounter,
                                          timelineEvents,
                                          canEdit,
                                          patientCtrl,
                                          authCtrl,
                                        ),
                                  ),
                                ),
                              ),

                              // TAB 2: CHARTS TAB
                              ChartsTabWidget(
                                patient: activePatient,
                                encounter: encounter,
                                canEdit: canEdit,
                                patientCtrl: patientCtrl,
                                modules: modules,
                              ),

                              // TAB 3: MEDICATIONS TAB
                              SingleChildScrollView(
                                padding: const EdgeInsets.all(16),
                                child: Center(
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 1400,
                                    ),
                                    child: _buildMedicationChartSection(
                                      context,
                                      activePatient,
                                      encounter,
                                      canEdit,
                                      patientCtrl,
                                    ),
                                  ),
                                ),
                              ),

                              // TAB 4: DIAGNOSES TAB
                              SingleChildScrollView(
                                padding: const EdgeInsets.all(16),
                                child: Center(
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 1400,
                                    ),
                                    child: _buildEncounterDiagnosesSection(
                                      context,
                                      activePatient,
                                      encounter,
                                      canEdit,
                                      patientCtrl,
                                      authCtrl,
                                    ),
                                  ),
                                ),
                              ),

                              // TAB 5: ORDERS & PLAN TAB
                              SingleChildScrollView(
                                padding: const EdgeInsets.all(16),
                                child: Center(
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 1400,
                                    ),
                                    child:
                                        _buildClinicalPlanActionCenterSection(
                                          context,
                                          activePatient,
                                          encounter,
                                          canEdit,
                                          patientCtrl,
                                        ),
                                  ),
                                ),
                              ),

                              // TAB 6: DISPOSITION / REFERRAL TAB
                              if (hasDispositionAction)
                                SingleChildScrollView(
                                  padding: const EdgeInsets.all(16),
                                  child: Center(
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 1400,
                                      ),
                                      child: _buildDispositionTabContent(
                                        context,
                                        activePatient,
                                        encounter,
                                        canEdit,
                                        patientCtrl,
                                        authCtrl,
                                        actions: actions,
                                        plans: plans,
                                      ),
                                    ),
                                  ),
                                ),

                              // MODULE TABS: one per attached module that
                              // brings a page of its own.
                              for (final m in modules)
                                if (m.definition.tab != null)
                                  _buildModuleTab(m, activePatient, encounter),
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
        },
      );
    });
  }

  // --- HELPER: SECTION HEADER WITH BADGE ICON ---
  Widget _buildSectionHeader(
    BuildContext context, {
    required String title,
    required IconData icon,
    required Color color,
    Widget? trailing,
  }) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 18, color: color),
        ),
        const SizedBox(width: 10),
        Text(
          title,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
        if (trailing != null) ...[const Spacer(), trailing],
      ],
    );
  }


  // --- UNIFIED ENCOUNTER TIMELINE SECTION ---
  Widget _buildUnifiedEncounterTimelineSection(
    BuildContext context,
    Patient patient,
    ClinicalService encounter,
    List<EncounterEventItem> events,
    bool canEdit,
    PatientController patientCtrl,
    AuthController authCtrl,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final clinicalNotesCount = events
        .where(
          (e) =>
              e.type == TimelineEventType.clinicalEntry ||
              e.type == TimelineEventType.initialAssessment ||
              e.type == TimelineEventType.consultation ||
              e.type == TimelineEventType.progressNote,
        )
        .length;

    final diagnosisCount = events
        .where((e) => e.type == TimelineEventType.diagnosis)
        .length;

    final planCount = events
        .where((e) => e.type == TimelineEventType.plan)
        .length;

    final medsCount = events
        .where(
          (e) =>
              e.type == TimelineEventType.medicationOrdered ||
              e.type == TimelineEventType.medicationAdministered ||
              (e.type == TimelineEventType.action &&
                  e.action != null &&
                  e.action!.actionCategory == ActionCategory.medication),
        )
        .length;

    final labsCount = events
        .where(
          (e) =>
              e.type == TimelineEventType.lab ||
              e.type == TimelineEventType.labOrdered ||
              e.type == TimelineEventType.labResult ||
              (e.type == TimelineEventType.action &&
                  e.action != null &&
                  e.action!.actionCategory == ActionCategory.laboratory),
        )
        .length;

    final radiologyCount = events
        .where(
          (e) =>
              e.type == TimelineEventType.radiology ||
              e.type == TimelineEventType.imaging ||
              (e.type == TimelineEventType.action &&
                  e.action != null &&
                  e.action!.actionCategory == ActionCategory.radiology),
        )
        .length;

    final surgeriesCount = events
        .where(
          (e) =>
              e.type == TimelineEventType.surgery ||
              e.type == TimelineEventType.procedure ||
              (e.type == TimelineEventType.action &&
                  e.action != null &&
                  e.action!.actionCategory == ActionCategory.surgery),
        )
        .length;

    final vitalsCount = events
        .where((e) => e.type == TimelineEventType.vitalSigns)
        .length;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // TITLE & ACTION TOOLBAR
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF6366F1).withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      LucideIcons.history,
                      color: Color(0xFF6366F1),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Clinical Timeline',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: isDark
                              ? Colors.white
                              : const Color(0xFF0F172A),
                        ),
                      ),
                      Text(
                        'Integrated chronological record of clinical entries, orders & procedures',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark
                              ? Colors.grey[400]
                              : const Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ],
              ),

              // ACTION BUTTONS
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  // Clinical Note Entry Menu
                  PopupMenuButton<ClinicalEntryType>(
                    icon: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF6366F1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            LucideIcons.stethoscope,
                            size: 15,
                            color: Colors.white,
                          ),
                          SizedBox(width: 6),
                          Text(
                            '+ Clinical Entry',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          SizedBox(width: 4),
                          Icon(
                            LucideIcons.chevronDown,
                            size: 14,
                            color: Colors.white,
                          ),
                        ],
                      ),
                    ),
                    onSelected: (entryType) {
                      if (!canEdit) {
                        _showPermissionDeniedSnackbar();
                        return;
                      }
                      ClinicalEntryFormDialog.show(
                        context: context,
                        encounter: encounter,
                        patient: patient,
                        entryType: entryType,
                      );
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(
                        value: ClinicalEntryType.initialAssessment,
                        child: Row(
                          children: [
                            Icon(
                              LucideIcons.stethoscope,
                              size: 16,
                              color: Color(0xFF6366F1),
                            ),
                            SizedBox(width: 8),
                            Text('Initial Assessment'),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: ClinicalEntryType.fullHxEx,
                        child: Row(
                          children: [
                            Icon(
                              LucideIcons.clipboardCheck,
                              size: 16,
                              color: Color(0xFF2563EB),
                            ),
                            SizedBox(width: 8),
                            Text('Full Hx & Ex'),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: ClinicalEntryType.diagnosis,
                        child: Row(
                          children: [
                            Icon(
                              LucideIcons.activity,
                              size: 16,
                              color: Color(0xFF8B5CF6),
                            ),
                            SizedBox(width: 8),
                            Text('Diagnosis'),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: ClinicalEntryType.consultation,
                        child: Row(
                          children: [
                            Icon(
                              LucideIcons.userCheck,
                              size: 16,
                              color: Color(0xFF0284C7),
                            ),
                            SizedBox(width: 8),
                            Text('Consultation'),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: ClinicalEntryType.clinicalProgress,
                        child: Row(
                          children: [
                            Icon(
                              LucideIcons.trendingUp,
                              size: 16,
                              color: Color(0xFF3B82F6),
                            ),
                            SizedBox(width: 8),
                            Text('Clinical Progress Note'),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: ClinicalEntryType.nurseProgress,
                        child: Row(
                          children: [
                            Icon(
                              LucideIcons.heartPulse,
                              size: 16,
                              color: Color(0xFFEC4899),
                            ),
                            SizedBox(width: 8),
                            Text('Nurse Progress Note'),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: ClinicalEntryType.genericNote,
                        child: Row(
                          children: [
                            Icon(
                              LucideIcons.fileText,
                              size: 16,
                              color: Color(0xFFF59E0B),
                            ),
                            SizedBox(width: 8),
                            Text('Generic Note'),
                          ],
                        ),
                      ),
                    ],
                  ),

                  // Order & Procedure Menu. Every item opens the plan form.
                  if (authCtrl.can(AppPermissions.createClinicalPlan))
                  PopupMenuButton<String>(
                    icon: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0D9488),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(LucideIcons.plus, size: 15, color: Colors.white),
                          SizedBox(width: 6),
                          Text(
                            '+ Order / Procedure',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          SizedBox(width: 4),
                          Icon(
                            LucideIcons.chevronDown,
                            size: 14,
                            color: Colors.white,
                          ),
                        ],
                      ),
                    ),
                    onSelected: (val) {
                      if (!canEdit) {
                        _showPermissionDeniedSnackbar();
                        return;
                      }
                      if (val == 'lab') {
                        _showRequestLabDialog(context, patientCtrl, encounter);
                      } else if (val == 'rad') {
                        _showRequestRadiologyDialog(
                          context,
                          patientCtrl,
                          encounter,
                        );
                      } else if (val == 'med') {
                        _showPrescribeMedicationDialog(
                          context,
                          patientCtrl,
                          encounter,
                        );
                      } else if (val == 'surgery') {
                        _showAddSurgeryDialog(context, patient, encounter);
                      } else if (val == 'plan') {
                        _showClinicalPlanDialog(
                          context,
                          patientCtrl,
                          encounter,
                        );
                      }
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(
                        value: 'plan',
                        child: Row(
                          children: [
                            Icon(
                              LucideIcons.clipboardCheck,
                              size: 16,
                              color: Color(0xFF2563EB),
                            ),
                            SizedBox(width: 8),
                            Text('Clinical Plan & Orders'),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'lab',
                        child: Row(
                          children: [
                            Icon(
                              LucideIcons.flaskConical,
                              size: 16,
                              color: Color(0xFF8B5CF6),
                            ),
                            SizedBox(width: 8),
                            Text('Order Lab Test'),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'rad',
                        child: Row(
                          children: [
                            Icon(
                              LucideIcons.fileImage,
                              size: 16,
                              color: Color(0xFF0284C7),
                            ),
                            SizedBox(width: 8),
                            Text('Order Radiology Scan'),
                          ],
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'med',
                        child: Row(
                          children: [
                            Icon(
                              LucideIcons.pill,
                              size: 16,
                              color: Color(0xFF059669),
                            ),
                            SizedBox(width: 8),
                            Text('Prescribe Medication'),
                          ],
                        ),
                      ),
                      if (encounter.type != ServiceType.er)
                        const PopupMenuItem(
                          value: 'surgery',
                          child: Row(
                            children: [
                              Icon(
                                LucideIcons.scissors,
                                size: 16,
                                color: Color(0xFF0D9488),
                              ),
                              SizedBox(width: 8),
                              Text('Schedule Surgery'),
                            ],
                          ),
                        ),
                    ],
                  ),

                  // Generate Document
                  OutlinedButton.icon(
                    onPressed: () {
                      GenerateDocumentDialog.show(
                        context: context,
                        encounter: encounter,
                        patient: patient,
                        entries: PatientScope.sessionOrFocused(context).selectedEncounterClinicalEntries,
                      );
                    },
                    icon: const Icon(LucideIcons.fileText, size: 16),
                    label: const Text('Generate Document'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF6366F1),
                      side: const BorderSide(color: Color(0xFF6366F1)),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),

          const SizedBox(height: 16),

          // FILTER CHIPS ROW
          Obx(() {
            final filter = selectedTimelineFilter.value;
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildFilterChip(
                    'all',
                    'All (${events.length})',
                    filter,
                    isDark,
                  ),
                  const SizedBox(width: 8),
                  _buildFilterChip(
                    'notes',
                    'Clinical Notes ($clinicalNotesCount)',
                    filter,
                    isDark,
                  ),
                  const SizedBox(width: 8),
                  _buildFilterChip(
                    'diagnosis',
                    'Diagnoses ($diagnosisCount)',
                    filter,
                    isDark,
                  ),
                  const SizedBox(width: 8),
                  _buildFilterChip(
                    'plan',
                    'Action Plans ($planCount)',
                    filter,
                    isDark,
                  ),
                  const SizedBox(width: 8),
                  _buildFilterChip(
                    'medications',
                    'Medications ($medsCount)',
                    filter,
                    isDark,
                  ),
                  const SizedBox(width: 8),
                  _buildFilterChip('labs', 'Labs ($labsCount)', filter, isDark),
                  const SizedBox(width: 8),
                  _buildFilterChip(
                    'radiology',
                    'Radiology ($radiologyCount)',
                    filter,
                    isDark,
                  ),
                  const SizedBox(width: 8),
                  _buildFilterChip(
                    'surgeries',
                    'Surgeries ($surgeriesCount)',
                    filter,
                    isDark,
                  ),
                  const SizedBox(width: 8),
                  _buildFilterChip(
                    'vitals',
                    'Vital Signs ($vitalsCount)',
                    filter,
                    isDark,
                  ),
                ],
              ),
            );
          }),

          const SizedBox(height: 16),
          const Divider(height: 1),
          const SizedBox(height: 20),

          // TIMELINE CONTENT FEED
          Obx(() {
            final filter = selectedTimelineFilter.value;
            List<EncounterEventItem> filteredEvents = events;
            if (filter == 'notes') {
              filteredEvents = events
                  .where(
                    (e) =>
                        e.type == TimelineEventType.clinicalEntry ||
                        e.type == TimelineEventType.initialAssessment ||
                        e.type == TimelineEventType.consultation ||
                        e.type == TimelineEventType.progressNote,
                  )
                  .toList();
            } else if (filter == 'diagnosis') {
              filteredEvents = events
                  .where((e) => e.type == TimelineEventType.diagnosis)
                  .toList();
            } else if (filter == 'plan') {
              filteredEvents = events
                  .where((e) => e.type == TimelineEventType.plan)
                  .toList();
            } else if (filter == 'medications') {
              filteredEvents = events
                  .where(
                    (e) =>
                        e.type == TimelineEventType.medicationOrdered ||
                        e.type == TimelineEventType.medicationAdministered ||
                        (e.type == TimelineEventType.action &&
                            e.action != null &&
                            e.action!.actionCategory ==
                                ActionCategory.medication),
                  )
                  .toList();
            } else if (filter == 'labs') {
              filteredEvents = events
                  .where(
                    (e) =>
                        e.type == TimelineEventType.lab ||
                        e.type == TimelineEventType.labOrdered ||
                        e.type == TimelineEventType.labResult ||
                        (e.type == TimelineEventType.action &&
                            e.action != null &&
                            e.action!.actionCategory ==
                                ActionCategory.laboratory),
                  )
                  .toList();
            } else if (filter == 'radiology') {
              filteredEvents = events
                  .where(
                    (e) =>
                        e.type == TimelineEventType.radiology ||
                        e.type == TimelineEventType.imaging ||
                        (e.type == TimelineEventType.action &&
                            e.action != null &&
                            e.action!.actionCategory ==
                                ActionCategory.radiology),
                  )
                  .toList();
            } else if (filter == 'surgeries') {
              filteredEvents = events
                  .where(
                    (e) =>
                        e.type == TimelineEventType.surgery ||
                        e.type == TimelineEventType.procedure ||
                        (e.type == TimelineEventType.action &&
                            e.action != null &&
                            e.action!.actionCategory == ActionCategory.surgery),
                  )
                  .toList();
            } else if (filter == 'vitals') {
              filteredEvents = events
                  .where((e) => e.type == TimelineEventType.vitalSigns)
                  .toList();
            }

            if (filteredEvents.isEmpty) {
              return Container(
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
                  children: [
                    Icon(
                      LucideIcons.clipboard,
                      size: 40,
                      color: Colors.grey[400],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'No Events Logged in this Category',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Use the action buttons above to log clinical notes, order laboratory/radiology tests, or schedule surgeries.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: isDark ? Colors.grey[400] : Colors.grey[600],
                      ),
                    ),
                  ],
                ),
              );
            }

            return Column(
              children: List.generate(filteredEvents.length, (index) {
                final item = filteredEvents[index];
                final isLast = index == filteredEvents.length - 1;
                return RepaintBoundary(
                  key: ValueKey('tl_${item.id}_$index'),
                  child: _buildUnifiedTimelineItemNode(
                    context,
                    patient,
                    encounter,
                    item,
                    isLast,
                    canEdit,
                  ),
                );
              }),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildFilterChip(
    String key,
    String label,
    String activeKey,
    bool isDark,
  ) {
    final bool isActive = key == activeKey;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: isActive ? FontWeight.bold : FontWeight.w500,
          color: isActive
              ? Colors.white
              : (isDark ? Colors.grey[300] : const Color(0xFF475569)),
        ),
      ),
      selected: isActive,
      selectedColor: const Color(0xFF6366F1),
      backgroundColor: isDark
          ? const Color(0xFF0F172A)
          : const Color(0xFFF1F5F9),
      side: BorderSide(
        color: isActive
            ? const Color(0xFF6366F1)
            : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      onSelected: (selected) {
        if (selected) {
          selectedTimelineFilter.value = key;
        }
      },
    );
  }

  Widget _buildGenericEventCard(
    BuildContext context,
    EncounterEventItem item,
    IconData icon,
    Color color,
  ) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final dateStr = DateFormat('MMM dd, yyyy • HH:mm').format(item.date);

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.3)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 8,
            offset: const Offset(0, 3),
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
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 18, color: color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title ?? 'Clinical Event',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      dateStr,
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
              if (item.statusText != null && item.statusText!.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    item.statusText!.toUpperCase(),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: color,
                    ),
                  ),
                ),
            ],
          ),
          if (item.subtitle != null && item.subtitle!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              item.subtitle!,
              style: TextStyle(
                fontSize: 13,
                color: isDark ? Colors.grey[300] : const Color(0xFF334155),
              ),
            ),
          ],
          if (item.authorName != null && item.authorName!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  LucideIcons.user,
                  size: 13,
                  color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                ),
                const SizedBox(width: 4),
                Text(
                  item.authorName!,
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildUnifiedTimelineItemNode(
    BuildContext context,
    Patient patient,
    ClinicalService encounter,
    EncounterEventItem item,
    bool isLast,
    bool canEdit,
  ) {
    switch (item.type) {
      case TimelineEventType.encounterStarted:
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.playCircle,
          const Color(0xFF3B82F6),
        );

      case TimelineEventType.initialAssessment:
        if (item.clinicalEntry != null) {
          return _buildTimelineItemNode(
            context,
            patient,
            encounter,
            item.clinicalEntry!,
            isLast,
            canEdit,
          );
        }
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.clipboardCheck,
          const Color(0xFF6366F1),
        );

      case TimelineEventType.vitalSigns:
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.activity,
          const Color(0xFFEC4899),
        );

      case TimelineEventType.diagnosis:
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.stethoscope,
          const Color(0xFFEF4444),
        );

      case TimelineEventType.medicationOrdered:
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.pill,
          const Color(0xFF10B981),
        );

      case TimelineEventType.medicationAdministered:
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.syringe,
          const Color(0xFF059669),
        );

      case TimelineEventType.labOrdered:
      case TimelineEventType.lab:
        if (item.lab != null) {
          return _buildTimelineWrapperNode(
            context: context,
            icon: LucideIcons.flaskConical,
            color: const Color(0xFF8B5CF6),
            isLast: isLast,
            child: _buildLabTimelineCard(context, item.lab!),
          );
        }
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.flaskConical,
          const Color(0xFF8B5CF6),
        );

      case TimelineEventType.labResult:
        if (item.lab != null) {
          return _buildTimelineWrapperNode(
            context: context,
            icon: LucideIcons.checkCheck,
            color: const Color(0xFF7C3AED),
            isLast: isLast,
            child: _buildLabTimelineCard(context, item.lab!),
          );
        }
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.checkCheck,
          const Color(0xFF7C3AED),
        );

      case TimelineEventType.imaging:
      case TimelineEventType.radiology:
        if (item.radiology != null) {
          return _buildTimelineWrapperNode(
            context: context,
            icon: LucideIcons.fileImage,
            color: const Color(0xFF0284C7),
            isLast: isLast,
            child: _buildRadiologyTimelineCard(context, item.radiology!),
          );
        }
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.fileImage,
          const Color(0xFF0284C7),
        );

      case TimelineEventType.consultation:
        if (item.action != null) {
          return _buildTimelineWrapperNode(
            context: context,
            icon: LucideIcons.userCheck,
            color: const Color(0xFFF59E0B),
            isLast: isLast,
            child: _buildActionTimelineCard(context, item.action!),
          );
        }
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.userCheck,
          const Color(0xFFF59E0B),
        );

      case TimelineEventType.procedure:
      case TimelineEventType.surgery:
        if (item.surgery != null) {
          return _buildTimelineWrapperNode(
            context: context,
            icon: LucideIcons.scissors,
            color: const Color(0xFF0D9488),
            isLast: isLast,
            child: _buildSurgicalCard(
              context,
              item.surgery!,
              canEdit,
              patient,
              encounter,
            ),
          );
        } else if (item.action != null) {
          return _buildTimelineWrapperNode(
            context: context,
            icon: LucideIcons.scissors,
            color: const Color(0xFF0D9488),
            isLast: isLast,
            child: _buildActionTimelineCard(context, item.action!),
          );
        }
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.scissors,
          const Color(0xFF0D9488),
        );

      case TimelineEventType.progressNote:
      case TimelineEventType.clinicalEntry:
        if (item.clinicalEntry != null) {
          return _buildTimelineItemNode(
            context,
            patient,
            encounter,
            item.clinicalEntry!,
            isLast,
            canEdit,
          );
        }
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.fileText,
          const Color(0xFF64748B),
        );

      case TimelineEventType.plan:
        if (item.plan != null) {
          return _buildTimelineWrapperNode(
            context: context,
            icon: item.plan!.planType.icon,
            color: item.plan!.planType.color,
            isLast: isLast,
            child: _buildPlanTimelineCard(context, item.plan!),
          );
        }
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.target,
          const Color(0xFFF97316),
        );

      case TimelineEventType.discharge:
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.doorOpen,
          const Color(0xFF10B981),
        );

      case TimelineEventType.action:
        if (item.action != null) {
          return _buildTimelineWrapperNode(
            context: context,
            icon: item.action!.actionCategory.icon,
            color: item.action!.actionCategory.color,
            isLast: isLast,
            child: _buildActionTimelineCard(context, item.action!),
          );
        }
        return _buildGenericEventCard(
          context,
          item,
          LucideIcons.checkSquare,
          const Color(0xFF6366F1),
        );
    }
  }

  Widget _buildTimelineWrapperNode({
    required BuildContext context,
    required IconData icon,
    required Color color,
    required bool isLast,
    required Widget child,
  }) {
    return Padding(padding: const EdgeInsets.only(bottom: 16), child: child);
  }

  Widget _buildPlanTimelineCard(BuildContext context, ClinicalPlan plan) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final dateStr = DateFormat('MMM dd, yyyy • HH:mm').format(plan.createdAt);
    final color = plan.planType.color;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.3), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.08),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              color: color.withValues(alpha: 0.08),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(plan.planType.icon, color: color, size: 18),
                      const SizedBox(width: 8),
                      Text(
                        plan.title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: color,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: plan.status.color.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: plan.status.color.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Text(
                          plan.status.displayName,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: plan.status.color,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    dateStr,
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Created By: ${Get.find<AuthController>().getUserName(plan.createdById)}${Get.find<AuthController>().userById(plan.createdById)?.role.displayName != null ? " (${Get.find<AuthController>().userById(plan.createdById)?.role.displayName})" : ""}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.white70 : Colors.black87,
                    ),
                  ),
                  if (plan.summary != null && plan.summary!.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      plan.summary!,
                      style: TextStyle(
                        fontSize: 13,
                        color: isDark ? Colors.white70 : Colors.black87,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionTimelineCard(BuildContext context, ClinicalAction action) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final dateStr = DateFormat('MMM dd, yyyy • HH:mm').format(action.createdAt);
    final color = action.actionCategory.color;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.15 : 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              color: color.withValues(alpha: 0.08),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Icon(
                          action.actionCategory.icon,
                          color: color,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            action.title,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: color,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: action.priority.color.withValues(
                              alpha: 0.15,
                            ),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: action.priority.color.withValues(
                                alpha: 0.4,
                              ),
                            ),
                          ),
                          child: Text(
                            action.priority.displayName,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: action.priority.color,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        GestureDetector(
                          onTap: () async {
                            // Completing a disposition order is the discharge
                            // itself, which this chip cannot record.
                            if (action.actionCategory ==
                                ActionCategory.disposition) {
                              AppToast.snackbar(
                                'Disposition order',
                                'Carry it out from the Disposition tab, where the discharge is recorded with it.',
                                snackPosition: SnackPosition.BOTTOM,
                              );
                              return;
                            }
                            final newStatus = action.isCompleted
                                ? 'requested'
                                : 'completed';
                            final patientCtrl = Get.find<PatientController>();
                            await patientCtrl.patientRepo.db.updateActionStatus(
                              collectionName:
                                  action.actionCategory.collectionName,
                              actionId: action.id,
                              newStatus: newStatus,
                            );
                            AppToast.snackbar(
                              'Status Updated',
                              '${action.actionCategory.displayName} marked as $newStatus',
                              snackPosition: SnackPosition.BOTTOM,
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: action.isCompleted
                                  ? const Color(
                                      0xFF10B981,
                                    ).withValues(alpha: 0.2)
                                  : const Color(
                                      0xFFF59E0B,
                                    ).withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: action.isCompleted
                                    ? const Color(0xFF10B981)
                                    : const Color(0xFFF59E0B),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  action.isCompleted
                                      ? LucideIcons.checkCircle2
                                      : LucideIcons.clock,
                                  size: 11,
                                  color: action.isCompleted
                                      ? const Color(0xFF10B981)
                                      : const Color(0xFFF59E0B),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  action.status.toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w900,
                                    color: action.isCompleted
                                        ? const Color(0xFF10B981)
                                        : const Color(0xFFF59E0B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    dateStr,
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Requested By: ${action.requestedBy}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.white60 : Colors.black54,
                    ),
                  ),
                  const SizedBox(height: 6),
                  _buildActionDetailsBody(context, action),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionDetailsBody(BuildContext context, ClinicalAction action) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    if (action is LabActionOrder) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (action.tests.isNotEmpty)
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: action.tests.map((t) {
                return Chip(
                  label: Text(t, style: const TextStyle(fontSize: 11)),
                  padding: EdgeInsets.zero,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  backgroundColor: const Color(
                    0xFF0284C7,
                  ).withValues(alpha: 0.1),
                  side: BorderSide(
                    color: const Color(0xFF0284C7).withValues(alpha: 0.3),
                  ),
                );
              }).toList(),
            ),
          if (action.specimenSource != null &&
              action.specimenSource!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Specimen: ${action.specimenSource}',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
          if (action.testResults.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF0F172A)
                    : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: action.testResults.entries.map((e) {
                  return Text(
                    '${e.key}: ${e.value}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
        ],
      );
    } else if (action is RadiologyActionOrder) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Modality: ${action.modality} • Body Site: ${action.bodySite}${action.contrast ? " (Contrast)" : ""}',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
          ),
          if (action.clinicalIndication != null &&
              action.clinicalIndication!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Indication: ${action.clinicalIndication}',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
          if (action.reportSummary != null &&
              action.reportSummary!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF0F172A)
                    : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'Report: ${action.reportSummary}',
                style: const TextStyle(
                  fontSize: 12,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ),
          ],
        ],
      );
    } else if (action is SurgeryActionOrder) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Procedure: ${action.procedureName}',
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: Color(0xFFDC2626),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Surgeon: ${action.operatingSurgeon ?? "Unassigned"} | Urgency: ${action.urgency} | Anesthesia: ${action.anesthesiaType ?? "TBD"}',
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
          if (action.operatingRoomBooking != null)
            Text(
              'Operating Room: ${action.operatingRoomBooking}',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
        ],
      );
    } else if (action is MedicationActionOrder) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${action.orderType.toUpperCase()}: ${action.medication} ${action.dose} ${action.route} ${action.frequency}',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: Color(0xFF059669),
            ),
          ),
          if (action.indication != null && action.indication!.isNotEmpty)
            Text(
              'Indication: ${action.indication}',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
        ],
      );
    }

    if (action.description != null && action.description!.isNotEmpty) {
      return Text(
        action.description!,
        style: TextStyle(
          fontSize: 12,
          color: isDark ? Colors.white70 : Colors.black87,
        ),
      );
    }

    return const SizedBox.shrink();
  }

  void _showPermissionDeniedSnackbar() {
    AppToast.snackbar(
      'Permission Denied',
      'Only physicians and authorized medical providers can create or modify physician documentation.',
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: Colors.red.withValues(alpha: 0.9),
      colorText: Colors.white,
    );
  }

  // --- HERO HEADER BANNER ---
  /// The care team, the modules on this chart, and the controls that change
  /// them. It sits with the other per-encounter chips because that is what it
  /// is - a fact about this visit, edited by tapping it, like triage and
  /// allergies above.
  ///
  /// Reads only. Every write happens in a callback below, never while this is
  /// building.
  Widget _buildModuleBar(
    BuildContext context,
    Patient patient,
    ClinicalService encounter, {
    required bool canEdit,
    required bool isDark,
  }) {
    final ctrl = Get.find<PatientController>();
    final modules = ctrl.modulesFor(encounter, patient);
    final suggestions =
        canEdit ? ctrl.suggestedModulesFor(encounter, patient) : const <ClinicalModule>[];
    final addable = ClinicalModule.values
        .where((m) =>
            m.definition.supportsService(encounter.type) &&
            m.definition.availableFor(patient) &&
            !modules.contains(m))
        .toList();

    final hasTeam = encounter.serviceLineId != null;
    if (!hasTeam && modules.isEmpty && suggestions.isEmpty && !canEdit) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (hasTeam) CareTeamChip(encounter: encounter),
          for (final m in modules)
            _moduleChip(
              context,
              module: m,
              isDark: isDark,
              onRemove: canEdit
                  ? () => ctrl.setEncounterModules(
                        encounter,
                        modules.where((other) => other != m).toList(),
                      )
                  : null,
            ),
          for (final m in suggestions)
            _suggestionChip(
              context,
              module: m,
              isDark: isDark,
              onAccept: () =>
                  ctrl.setEncounterModules(encounter, [...modules, m]),
              onDismiss: () =>
                  ctrl.dismissModuleSuggestion(encounter.id, m),
            ),
          if (canEdit && (addable.isNotEmpty || encounter.modules != null))
            _addModuleButton(
              context,
              isDark: isDark,
              addable: addable,
              canReset: encounter.modules != null,
              onAdd: (m) => ctrl.setEncounterModules(encounter, [...modules, m]),
              onReset: () => ctrl.setEncounterModules(encounter, null),
            ),
        ],
      ),
    );
  }

  Widget _moduleChip(
    BuildContext context, {
    required ClinicalModule module,
    required bool isDark,
    VoidCallback? onRemove,
  }) {
    final def = module.definition;
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: def.accent.withValues(alpha: isDark ? 0.22 : 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: def.accent.withValues(alpha: 0.5), width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(def.icon, size: 11, color: def.accent),
          const SizedBox(width: 4),
          Text(
            def.displayName,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: def.accent,
            ),
          ),
          if (onRemove != null) ...[
            const SizedBox(width: 4),
            Icon(LucideIcons.x, size: 10, color: def.accent.withValues(alpha: 0.8)),
          ],
        ],
      ),
    );
    if (onRemove == null) {
      return Tooltip(message: def.description, child: chip);
    }
    return Tooltip(
      message: '${def.description}\nRemove from this chart',
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onRemove,
        child: chip,
      ),
    );
  }

  /// An offer, not a decision: tapping it attaches, the cross says never mind.
  /// Either way it is gone for this chart for the rest of the session.
  Widget _suggestionChip(
    BuildContext context, {
    required ClinicalModule module,
    required bool isDark,
    required VoidCallback onAccept,
    required VoidCallback onDismiss,
  }) {
    final def = module.definition;
    final muted = isDark ? Colors.grey[400]! : const Color(0xFF64748B);
    return Tooltip(
      message: def.description,
      child: Container(
        padding: const EdgeInsets.only(left: 6, right: 2, top: 1, bottom: 1),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: def.accent.withValues(alpha: 0.4),
            width: 0.8,
            style: BorderStyle.solid,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            InkWell(
              onTap: onAccept,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(def.icon, size: 11, color: def.accent),
                  const SizedBox(width: 4),
                  Text(
                    'Suggested: Add ${def.displayName}',
                    style: TextStyle(fontSize: 10, color: muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 2),
            InkWell(
              onTap: onDismiss,
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: Icon(LucideIcons.x, size: 10, color: muted),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _addModuleButton(
    BuildContext context, {
    required bool isDark,
    required List<ClinicalModule> addable,
    required bool canReset,
    required ValueChanged<ClinicalModule> onAdd,
    required VoidCallback onReset,
  }) {
    const resetSentinel = 'reset-to-service-line';
    final muted = isDark ? Colors.grey[400]! : const Color(0xFF64748B);
    return PopupMenuButton<String>(
      tooltip: 'Add a clinical module to this chart',
      position: PopupMenuPosition.under,
      onSelected: (value) {
        if (value == resetSentinel) {
          onReset();
          return;
        }
        final module = ClinicalModule.fromWire(value);
        if (module != null) onAdd(module);
      },
      itemBuilder: (context) => [
        for (final m in addable)
          PopupMenuItem<String>(
            value: m.wire,
            child: Row(
              children: [
                Icon(m.definition.icon, size: 15, color: m.definition.accent),
                const SizedBox(width: 10),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(m.definition.displayName,
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w600)),
                      Text(
                        m.definition.description,
                        style: const TextStyle(fontSize: 11, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        if (canReset) ...[
          if (addable.isNotEmpty) const PopupMenuDivider(),
          const PopupMenuItem<String>(
            value: resetSentinel,
            child: Row(
              children: [
                Icon(LucideIcons.rotateCcw, size: 15, color: Colors.grey),
                SizedBox(width: 10),
                Flexible(
                  child: Text(
                    'Follow the service line again',
                    style: TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1),
            width: 0.8,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.plus, size: 11, color: muted),
            const SizedBox(width: 4),
            Text('Module', style: TextStyle(fontSize: 10, color: muted)),
          ],
        ),
      ),
    );
  }

  Widget _buildHeroHeader(
    BuildContext context,
    Patient patient,
    ClinicalService encounter,
    Color accentColor, {
    required bool canEdit,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isDischarged = encounter.dischargeDateTime != null;

    final initials = patient.name.trim().isNotEmpty
        ? patient.name
              .trim()
              .split(' ')
              .map((e) => e[0])
              .take(2)
              .join()
              .toUpperCase()
        : 'P';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 650;
          return Row(
            children: [
              // Patient Initials Avatar
              GestureDetector(
                onTap: () =>
                    _navigateToPatientProfile(context, patient, encounter),
                child: CircleAvatar(
                  radius: 20,
                  backgroundColor: accentColor,
                  child: Text(
                    initials,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              // Patient Primary Details
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: GestureDetector(
                            onTap: () => _navigateToPatientProfile(
                              context,
                              patient,
                              encounter,
                            ),
                            child: Text(
                              patient.name,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${patient.gender.name.capitalizeFirst} • ${patient.ageString}',
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark ? Colors.grey[400] : Colors.grey[600],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: isDischarged
                                ? const Color(
                                    0xFF64748B,
                                  ).withValues(alpha: 0.12)
                                : const Color(
                                    0xFF10B981,
                                  ).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isDischarged
                                  ? const Color(
                                      0xFF64748B,
                                    ).withValues(alpha: 0.3)
                                  : const Color(
                                      0xFF10B981,
                                    ).withValues(alpha: 0.4),
                            ),
                          ),
                          child: Text(
                            isDischarged ? 'DISCHARGED' : 'ACTIVE VISIT',
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              color: isDischarged
                                  ? const Color(0xFF64748B)
                                  : const Color(0xFF10B981),
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'MRN: ${patient.id.length > 8 ? patient.id.substring(0, 8).toUpperCase() : patient.id}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: isDark ? Colors.grey[400] : Colors.grey[600],
                          ),
                        ),
                        if (encounter.icrcId != null &&
                            encounter.icrcId!.isNotEmpty)
                          Text(
                            '• ICRC: ${encounter.icrcId}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: accentColor,
                            ),
                          ),
                        if (encounter.triageLevel != null) ...[
                          GestureDetector(
                            onTap: () =>
                                showEditTriageDialog(context, encounter),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: encounter.triageLevel!.color.withValues(
                                  alpha: 0.15,
                                ),
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: encounter.triageLevel!.color
                                      .withValues(alpha: 0.3),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    encounter.triageLevel!.icon,
                                    size: 10,
                                    color: encounter.triageLevel!.color,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    encounter.triageLevel!.shortName,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w900,
                                      color: encounter.triageLevel!.color,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Tooltip(
                            message: 'View Triage Audit Trail',
                            child: InkWell(
                              borderRadius: BorderRadius.circular(4),
                              onTap: () => showTriageAuditHistorySheet(
                                context,
                                encounterId: encounter.id,
                                encounter: encounter,
                                casualtyTag: encounter.casualtyTag,
                                patientName: patient.name,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 2),
                                child: Icon(
                                  LucideIcons.history,
                                  size: 13,
                                  color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                                ),
                              ),
                            ),
                          ),
                        ],
                        GestureDetector(
                          onTap: () => showEditAllergiesDialog(
                            context,
                            patient,
                            encounter: encounter,
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: patient.hasKnownAllergies
                                  ? const Color(
                                      0xFFEF4444,
                                    ).withValues(alpha: 0.15)
                                  : (isDark
                                        ? const Color(0xFF334155)
                                        : const Color(0xFFF1F5F9)),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: patient.hasKnownAllergies
                                    ? const Color(
                                        0xFFEF4444,
                                      ).withValues(alpha: 0.3)
                                    : (isDark
                                          ? const Color(0xFF475569)
                                          : const Color(0xFFCBD5E1)),
                              ),
                            ),
                            child: Text(
                              'Allergies: ${patient.allergiesDisplay}',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: patient.hasKnownAllergies
                                    ? const Color(0xFFEF4444)
                                    : (isDark
                                          ? Colors.grey[300]
                                          : const Color(0xFF475569)),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    _buildModuleBar(context, patient, encounter,
                        canEdit: canEdit, isDark: isDark),
                  ],
                ),
              ),
              if (!isNarrow) ...[
                const SizedBox(width: 12),
                TextButton.icon(
                  onPressed: () =>
                      _navigateToPatientProfile(context, patient, encounter),
                  icon: const Icon(LucideIcons.userCheck, size: 14),
                  label: const Text('Profile', style: TextStyle(fontSize: 12)),
                  style: TextButton.styleFrom(
                    foregroundColor: accentColor,
                    backgroundColor: accentColor.withValues(alpha: 0.08),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  // --- OVERVIEW METRICS GRID ---
  Widget _buildOverviewMetricsGrid(
    BuildContext context,
    Patient patient,
    ClinicalService encounter,
  ) {
    final patientCtrl = Get.find<PatientController>();
    final ward = patientCtrl.wards.firstWhereOrNull(
      (w) => encounter.isOnWard(w),
    );
    final wardCode = ward?.code ?? encounter.wardNumber;
    final wardDisplay = wardCode != null
        ? '$wardCode (Bed ${encounter.bedNumber ?? "N/A"})'
        : 'N/A';

    final admissionDateStr = encounter.admissionDateTime != null
        ? DateFormat(
            'MMM dd, yyyy • HH:mm',
          ).format(encounter.admissionDateTime!)
        : null;

    final logDateStr = DateFormat(
      'MMM dd, yyyy • HH:mm',
    ).format(encounter.timestamp);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth > 600;
        final count = isWide ? 4 : 2;

        return GridView.count(
          shrinkWrap: true,
          padding: const EdgeInsets.only(top: 0),
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: count,
          childAspectRatio: isWide ? 2.2 : 2.0,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          children: [
            _buildMetricTile(
              context,
              icon: LucideIcons.calendar,
              title: encounter.admissionDateTime != null
                  ? 'Admission Date'
                  : 'Log Date',
              value: admissionDateStr ?? logDateStr,
              color: const Color(0xFF3B82F6),
            ),
            _buildMetricTile(
              context,
              icon: patient.hasKnownAllergies
                  ? LucideIcons.shieldAlert
                  : LucideIcons.shield,
              title: 'Allergies',
              value: patient.allergiesDisplay,
              color: patient.hasKnownAllergies
                  ? const Color(0xFFEF4444)
                  : Colors.grey,
              onTap: () => showEditAllergiesDialog(
                context,
                patient,
                encounter: encounter,
              ),
            ),
            if (encounter.type == ServiceType.er)
              _buildMetricTile(
                context,
                icon: encounter.triageLevel?.icon ?? LucideIcons.activity,
                title: 'Triage (Audit Log)',
                value: encounter.triageLevel?.shortName ?? 'Not Triaged',
                color: encounter.triageLevel?.color ?? const Color(0xFFEF4444),
                onTap: () => showTriageAuditHistorySheet(
                  context,
                  encounterId: encounter.id,
                  encounter: encounter,
                  casualtyTag: encounter.casualtyTag,
                  patientName: patient.name,
                ),
              )
            else
              _buildMetricTile(
                context,
                icon:
                    (encounter.clinicName != null &&
                        encounter.clinicName!.isNotEmpty)
                    ? LucideIcons.stethoscope
                    : LucideIcons.building,
                title:
                    (encounter.clinicName != null &&
                        encounter.clinicName!.isNotEmpty)
                    ? 'Outpatient Clinic'
                    : 'Allocated Location',
                value:
                    (encounter.clinicName != null &&
                        encounter.clinicName!.isNotEmpty)
                    ? encounter.clinicName!
                    : wardDisplay,
                color: const Color(0xFF0D9488),
              ),
            _buildMetricTile(
              context,
              icon: LucideIcons.userCheck,
              title: 'Created By',
              value: Get.isRegistered<AuthController>()
                  ? Get.find<AuthController>().getUserName(encounter.createdBy)
                  : (encounter.createdBy ?? 'N/A'),
              color: const Color(0xFF8B5CF6),
            ),
          ],
        );
      },
    );
  }

  Widget _buildMetricTile(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String value,
    required Color color,
    VoidCallback? onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final tileWidget = Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.15 : 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    Text(
                      title,
                      overflow: TextOverflow.clip,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.grey[400] : Colors.grey[600],
                      ),
                    ),
                    if (onTap != null) ...[
                      const SizedBox(width: 4),
                      Icon(
                        LucideIcons.pencil,
                        size: 10,
                        color: isDark ? Colors.grey[400] : Colors.grey[600],
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                  maxLines: 1,
                ),
              ],
            ),
          ),
        ],
      ),
    );

    if (onTap != null) {
      return MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: tileWidget,
        ),
      );
    }
    return tileWidget;
  }

  // --- MINIMAL MODERN COMBINED VITALS & ANTHROPOMETRICS WIDGET (OPTION 1) ---
  Widget _buildCombinedVitalsAnthropometricsSection(
    BuildContext context,
    Patient patient,
    ClinicalService encounter,
    bool canEdit,
    PatientController patientCtrl,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return DefaultTabController(
      length: 2,
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.15 : 0.04),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Segmented Header Toolbar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF0F172A)
                    : const Color(0xFFF8FAFC),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(16),
                ),
                border: Border(
                  bottom: BorderSide(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0),
                  ),
                ),
              ),
              child: TabBar(
                indicatorSize: TabBarIndicatorSize.tab,
                indicator: BoxDecoration(
                  color: const Color(0xFF059669),
                  borderRadius: BorderRadius.circular(20),
                ),
                labelColor: Colors.white,
                unselectedLabelColor: isDark
                    ? const Color(0xFF94A3B8)
                    : const Color(0xFF64748B),
                labelStyle: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
                dividerColor: Colors.transparent,
                tabs: const [
                  Tab(
                    height: 32,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(LucideIcons.activity, size: 14),
                        SizedBox(width: 6),
                        Text('Vital Signs'),
                      ],
                    ),
                  ),
                  Tab(
                    height: 32,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(LucideIcons.scale, size: 14),
                        SizedBox(width: 6),
                        Text('Growth & Body'),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // TabBar View Body (Sleek ~210px Height)
            SizedBox(
              height: 215,
              child: TabBarView(
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  // Tab 1: Minimal Vital Signs Grid
                  _buildMinimalVitalsGrid(
                    context,
                    patient,
                    encounter,
                    canEdit,
                    patientCtrl,
                    isDark,
                  ),

                  // Tab 2: Minimal Anthropometrics Grid
                  _buildMinimalAnthropometricsGrid(
                    context,
                    patient,
                    encounter,
                    canEdit,
                    patientCtrl,
                    isDark,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMinimalVitalsGrid(
    BuildContext context,
    Patient patient,
    ClinicalService encounter,
    bool canEdit,
    PatientController patientCtrl,
    bool isDark,
  ) {
    final vitals = PatientScope.sessionOrFocused(context).selectedEncounterVitals;
    final VitalEntry? newest = vitals.isNotEmpty ? vitals.first : null;

    final String bp = newest?.bloodPressure ?? 'N/A';
    final String hr = newest?.heartRate != null
        ? '${newest!.heartRate} bpm'
        : 'N/A';
    final String temp = newest?.temperature != null
        ? '${newest!.temperature}°C'
        : 'N/A';
    final String spo2 = newest?.spo2 != null ? '${newest!.spo2}%' : 'N/A';
    final String rr = newest?.respiratoryRate != null
        ? '${newest!.respiratoryRate}/min'
        : 'N/A';
    final String? bg = newest?.bloodGlucoseLevel != null
        ? '${newest!.bloodGlucoseLevel} mg/dL'
        : null;

    final lastRecordedStr = newest?.timestamp != null
        ? DateFormat('MMM dd • HH:mm').format(newest!.timestamp)
        : null;

    void navigateToVitalForm() {
      context.go(
        AppLinks.encounterVitals(encounter.id),
        extra: {
          'patient': patient,
          'encounter': encounter,
          'existingVital': newest,
        },
      );
    }

    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                lastRecordedStr != null
                    ? 'Recorded: $lastRecordedStr'
                    : 'No Vitals Recorded',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: isDark
                      ? const Color(0xFF94A3B8)
                      : const Color(0xFF64748B),
                ),
              ),
              Row(
                children: [
                  InkWell(
                    onTap: navigateToVitalForm,
                    child: const Row(
                      children: [
                        Text(
                          'Full View',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF059669),
                          ),
                        ),
                        SizedBox(width: 2),
                        Icon(
                          LucideIcons.arrowUpRight,
                          size: 12,
                          color: Color(0xFF059669),
                        ),
                      ],
                    ),
                  ),
                  if (canEdit) ...[
                    const SizedBox(width: 10),
                    InkWell(
                      onTap: navigateToVitalForm,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEF4444),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Row(
                          children: [
                            Icon(
                              LucideIcons.plus,
                              size: 10,
                              color: Colors.white,
                            ),
                            SizedBox(width: 2),
                            Text(
                              'Record',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Builder(
            builder: (context) {
              final String sixthLabel = bg != null
                  ? 'Blood Glucose'
                  : (newest?.consciousLevel != null
                        ? 'Conscious (AVPU)'
                        : 'Pain Level');
              final String sixthValue = bg != null
                  ? bg
                  : (newest?.consciousLevel != null
                        ? newest!.consciousLevel!
                        : (newest?.painLevel != null
                              ? '${newest!.painLevel}/10'
                              : 'Normal'));
              final IconData sixthIcon = bg != null
                  ? LucideIcons.droplets
                  : (newest?.consciousLevel != null
                        ? LucideIcons.brain
                        : LucideIcons.activity);
              final Color sixthColor = bg != null
                  ? const Color(0xFFE11D48)
                  : (newest?.consciousLevel != null
                        ? const Color(0xFF8B5CF6)
                        : const Color(0xFF6366F1));

              return Expanded(
                child: Column(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Expanded(
                            child: _buildMinimalMetricTile(
                              context: context,
                              label: 'Blood Pressure',
                              value: bp,
                              icon: LucideIcons.activity,
                              color: const Color(0xFFA855F7),
                              isDark: isDark,
                              onTap: navigateToVitalForm,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _buildMinimalMetricTile(
                              context: context,
                              label: 'Heart Rate',
                              value: hr,
                              icon: LucideIcons.heart,
                              color: const Color(0xFFEF4444),
                              isDark: isDark,
                              onTap: navigateToVitalForm,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _buildMinimalMetricTile(
                              context: context,
                              label: 'Temperature',
                              value: temp,
                              icon: LucideIcons.thermometer,
                              color: const Color(0xFFF97316),
                              isDark: isDark,
                              onTap: navigateToVitalForm,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Expanded(
                      child: Row(
                        children: [
                          Expanded(
                            child: _buildMinimalMetricTile(
                              context: context,
                              label: 'SpO2 Saturation',
                              value: spo2,
                              icon: LucideIcons.percent,
                              color: const Color(0xFF3B82F6),
                              isDark: isDark,
                              onTap: navigateToVitalForm,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _buildMinimalMetricTile(
                              context: context,
                              label: 'Resp. Rate',
                              value: rr,
                              icon: LucideIcons.wind,
                              color: const Color(0xFF14B8A6),
                              isDark: isDark,
                              onTap: navigateToVitalForm,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _buildMinimalMetricTile(
                              context: context,
                              label: sixthLabel,
                              value: sixthValue,
                              icon: sixthIcon,
                              color: sixthColor,
                              isDark: isDark,
                              onTap: navigateToVitalForm,
                            ),
                          ),
                        ],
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

  Widget _buildMinimalAnthropometricsGrid(
    BuildContext context,
    Patient patient,
    ClinicalService encounter,
    bool canEdit,
    PatientController patientCtrl,
    bool isDark,
  ) {
    final measurements = PatientScope.sessionOrFocused(context).selectedPatientAnthropometrics.isNotEmpty
        ? PatientScope.sessionOrFocused(context).selectedPatientAnthropometrics
        : patientCtrl.allAnthropometrics
              .where((a) => a.patientId == patient.id)
              .toList();

    final AnthropometricMeasurement? newest = measurements.isNotEmpty
        ? measurements.first
        : null;

    final String weight = newest?.weight != null
        ? '${newest!.weight!.toStringAsFixed(1)} kg'
        : 'N/A';
    final String height = newest?.height != null
        ? '${newest!.height!.toStringAsFixed(1)} cm'
        : 'N/A';
    final String bmi = newest?.bmi != null
        ? '${newest!.bmi!.toStringAsFixed(1)}'
        : 'N/A';
    final String muac = newest?.muac != null
        ? '${newest!.muac!.toStringAsFixed(1)} cm'
        : 'N/A';

    final lastRecordedStr = newest?.timestamp != null
        ? DateFormat('MMM dd • HH:mm').format(newest!.timestamp)
        : null;

    void navigateToAnthropometricsForm() {
      context.go(
        AppLinks.encounterAnthropometrics(encounter.id),
        extra: {
          'patient': patient,
          'encounter': encounter,
          'existingAnthropometric': newest,
        },
      );
    }

    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                lastRecordedStr != null
                    ? 'Measured: $lastRecordedStr'
                    : 'No Physical Measurements',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: isDark
                      ? const Color(0xFF94A3B8)
                      : const Color(0xFF64748B),
                ),
              ),
              Row(
                children: [
                  InkWell(
                    onTap: navigateToAnthropometricsForm,
                    child: const Row(
                      children: [
                        Text(
                          'Full View',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF059669),
                          ),
                        ),
                        SizedBox(width: 2),
                        Icon(
                          LucideIcons.arrowUpRight,
                          size: 12,
                          color: Color(0xFF059669),
                        ),
                      ],
                    ),
                  ),
                  if (canEdit) ...[
                    const SizedBox(width: 10),
                    InkWell(
                      onTap: navigateToAnthropometricsForm,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF059669),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Row(
                          children: [
                            Icon(
                              LucideIcons.plus,
                              size: 10,
                              color: Colors.white,
                            ),
                            SizedBox(width: 2),
                            Text(
                              'Log',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Column(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Expanded(
                        child: _buildMinimalMetricTile(
                          context: context,
                          label: 'Weight',
                          value: weight,
                          icon: LucideIcons.scale,
                          color: const Color(0xFF3B82F6),
                          isDark: isDark,
                          onTap: navigateToAnthropometricsForm,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _buildMinimalMetricTile(
                          context: context,
                          label: 'Height',
                          value: height,
                          icon: LucideIcons.ruler,
                          color: const Color(0xFF8B5CF6),
                          isDark: isDark,
                          onTap: navigateToAnthropometricsForm,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: Row(
                    children: [
                      Expanded(
                        child: _buildMinimalMetricTile(
                          context: context,
                          label: 'Body Mass Index',
                          value: bmi,
                          icon: LucideIcons.activity,
                          color: const Color(0xFF10B981),
                          badgeText: newest?.bmiCategory,
                          badgeColor: _getBmiColor(newest?.bmiCategory),
                          isDark: isDark,
                          onTap: navigateToAnthropometricsForm,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _buildMinimalMetricTile(
                          context: context,
                          label: 'MUAC',
                          value: muac,
                          icon: LucideIcons.heartPulse,
                          color: const Color(0xFFF59E0B),
                          badgeText: newest?.muacCategory != null
                              ? (newest!.muacCategory!.contains('SAM')
                                    ? 'SAM'
                                    : (newest.muacCategory!.contains('MAM')
                                          ? 'MAM'
                                          : 'Normal'))
                              : null,
                          badgeColor: _getMuacColor(newest?.muacCategory),
                          isDark: isDark,
                          onTap: navigateToAnthropometricsForm,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMinimalMetricTile({
    required BuildContext context,
    required String label,
    required String value,
    required IconData icon,
    required Color color,
    required bool isDark,
    String? badgeText,
    Color? badgeColor,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, size: 14, color: color),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: isDark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 1),
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          value,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (badgeText != null) ...[
                        const SizedBox(width: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: badgeColor ?? color,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            badgeText,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 8,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Color _getBmiColor(String? category) {
    if (category == null) return Colors.grey;
    if (category == 'Underweight') return Colors.blue;
    if (category == 'Normal weight') return const Color(0xFF10B981);
    if (category == 'Overweight') return Colors.orange;
    return Colors.red;
  }

  Color _getMuacColor(String? category) {
    if (category == null) return Colors.grey;
    if (category.contains('SAM')) return Colors.red;
    if (category.contains('MAM')) return Colors.orange;
    return const Color(0xFF10B981);
  }

  // --- REVAMPED COMPACT VITALS SECTION (SHOWING LAST RECORDED VITAL DATA) ---
  Widget _buildCompactVitalsSection(
    BuildContext context,
    Patient patient,
    ClinicalService encounter,
    bool canEdit, {
    bool isTabChild = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final patientCtrl = Get.find<PatientController>();
    final vitals = PatientScope.sessionOrFocused(context).selectedEncounterVitals;
    final VitalEntry? newestVital = vitals.isNotEmpty ? vitals.first : null;

    final String bp = newestVital?.bloodPressure ?? 'N/A';
    final String hr = newestVital?.heartRate != null
        ? '${newestVital!.heartRate} bpm'
        : 'N/A';
    final String temp = newestVital?.temperature != null
        ? '${newestVital!.temperature}°C'
        : 'N/A';
    final String spo2 = newestVital?.spo2 != null
        ? '${newestVital!.spo2}%'
        : 'N/A';
    final String rr = newestVital?.respiratoryRate != null
        ? '${newestVital!.respiratoryRate}/min'
        : 'N/A';
    final String? bg = newestVital?.bloodGlucoseLevel != null
        ? '${newestVital!.bloodGlucoseLevel} mg/dL'
        : null;
    final String? avpu = newestVital?.consciousLevel != null
        ? 'AVPU (${newestVital!.consciousLevel!.toUpperCase()})'
        : null;
    final String? capRefill = newestVital?.capillaryRefill != null
        ? 'CR ${newestVital!.capillaryRefill}'
        : null;
    final String? respDistress =
        newestVital?.respiratoryDistress != null &&
            newestVital!.respiratoryDistress != 'none'
        ? '${newestVital.respiratoryDistress?.capitalizeFirst}'
        : null;

    final DateTime? lastTime = newestVital?.timestamp;

    final lastRecordedStr = lastTime != null
        ? DateFormat('MMM dd • HH:mm').format(lastTime)
        : null;

    return GestureDetector(
      onTap: () {
        context.go(
          AppLinks.encounterVitals(encounter.id),
          extra: {
            'patient': patient,
            'encounter': encounter,
            'existingVital': newestVital,
          },
        );
      },
      child: Container(
        width: double.infinity,
        padding: isTabChild ? EdgeInsets.zero : const EdgeInsets.all(16),
        decoration: isTabChild
            ? null
            : BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header Row spanning full width
            SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: const Color(
                            0xFFEF4444,
                          ).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Icon(
                          LucideIcons.activity,
                          size: 16,
                          color: Color(0xFFEF4444),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'Latest Vital Signs',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFEF4444),
                        ),
                      ),
                      if (lastRecordedStr != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            'Recorded $lastRecordedStr',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? Colors.grey[300]
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),

                  // Action Buttons (Trend Chart + Record)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (vitals.isNotEmpty)
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                          ),
                          icon: Icon(
                            showTrendChart.value
                                ? LucideIcons.chevronUp
                                : LucideIcons.lineChart,
                            size: 14,
                          ),
                          label: Text(
                            showTrendChart.value ? 'Hide Chart' : 'Trend Chart',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          onPressed: () => showTrendChart.toggle(),
                        ),
                      if (canEdit) ...[
                        const SizedBox(width: 6),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFEF4444),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            elevation: 0,
                          ),
                          icon: const Icon(LucideIcons.plus, size: 13),
                          label: const Text(
                            'Record',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          onPressed: () {
                            context.go(
                              AppLinks.encounterVitals(encounter.id),
                              extra: {
                                'patient': patient,
                                'encounter': encounter,
                                'existingVital': null,
                              },
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Compact Mini-Vital Chips (Full-Width Responsive Grid)
            LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                int cols = 2;
                if (width > 600) {
                  cols = 6;
                } else if (width > 420) {
                  cols = 3;
                } else if (width > 280) {
                  cols = 2;
                }

                final itemWidth = (width - (cols - 1) * 8) / cols;
                final childAspectRatio = (itemWidth / 52).clamp(1.2, 4.0);

                return GridView.count(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(top: 0),
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: cols,
                  childAspectRatio: childAspectRatio,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                  children: [
                    if (encounter.type == ServiceType.er &&
                        encounter.triageLevel != null)
                      _buildMiniVitalChip(
                        context,
                        encounter.triageLevel!.icon,
                        'Triage',
                        encounter.triageLevel!.shortName,
                        encounter.triageLevel!.color,
                      ),
                    _buildMiniVitalChip(
                      context,
                      LucideIcons.heartPulse,
                      'BP',
                      bp,
                      const Color(0xFFEF4444),
                    ),
                    _buildMiniVitalChip(
                      context,
                      LucideIcons.activity,
                      'HR',
                      hr,
                      const Color(0xFFF59E0B),
                    ),
                    _buildMiniVitalChip(
                      context,
                      LucideIcons.thermometer,
                      'TEMP',
                      temp,
                      const Color(0xFF3B82F6),
                    ),
                    _buildMiniVitalChip(
                      context,
                      LucideIcons.percent,
                      'SpO2',
                      spo2,
                      const Color(0xFF06B6D4),
                    ),
                    _buildMiniVitalChip(
                      context,
                      LucideIcons.wind,
                      'RR',
                      rr,
                      const Color(0xFF8B5CF6),
                    ),
                    if (bg != null)
                      _buildMiniVitalChip(
                        context,
                        LucideIcons.droplets,
                        'GLUCOSE',
                        bg,
                        const Color(0xFF10B981),
                      ),
                    if (avpu != null)
                      _buildMiniVitalChip(
                        context,
                        LucideIcons.brain,
                        'AVPU',
                        avpu,
                        const Color(0xFF8B5CF6),
                      ),
                    if (capRefill != null)
                      _buildMiniVitalChip(
                        context,
                        LucideIcons.timer,
                        'REFILL',
                        capRefill,
                        const Color(0xFF0D9488),
                      ),
                    if (respDistress != null)
                      _buildMiniVitalChip(
                        context,
                        LucideIcons.stethoscope,
                        'DISTRESS',
                        respDistress,
                        const Color(0xFFF97316),
                      ),
                  ],
                );
              },
            ),

            // Expandable Vitals Trend Chart
            if (showTrendChart.value && vitals.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Column(
                  children: [
                    const Divider(height: 1),
                    const SizedBox(height: 12),
                    VitalsTrendChart(vitals: vitals),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMiniVitalChip(
    BuildContext context,
    IconData icon,
    String label,
    String value,
    Color color,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.08 : 0.05),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: color, size: 12),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    color: color,
                    letterSpacing: 0.4,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // --- REVAMPED COMPACT ANTHROPOMETRICS SECTION ---
  Widget _buildCompactAnthropometricsSection(
    BuildContext context,
    Patient patient,
    ClinicalService encounter,
    bool canEdit,
    PatientController patientCtrl, {
    bool isTabChild = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final AnthropometricMeasurement? newest =
        PatientScope.sessionOrFocused(context).selectedPatientAnthropometrics.firstWhereOrNull(
          (a) => a.patientId == patient.id,
        ) ??
        patientCtrl.allAnthropometrics.firstWhereOrNull(
          (a) => a.patientId == patient.id,
        );

    final String weight = newest?.weight != null
        ? '${newest!.weight!.toStringAsFixed(1)} kg'
        : 'N/A';
    final String height = newest?.height != null
        ? '${newest!.height!.toStringAsFixed(1)} cm'
        : 'N/A';
    final String bmi = newest?.bmi != null
        ? '${newest!.bmi!.toStringAsFixed(1)} kg/m²'
        : 'N/A';
    final String muac = newest?.muac != null
        ? '${newest!.muac!.toStringAsFixed(1)} cm'
        : 'N/A';

    final String? lastRecordedStr = newest != null
        ? DateFormat('MMM dd • HH:mm').format(newest.timestamp)
        : null;

    return GestureDetector(
      onTap: () {
        context.go(
          AppLinks.encounterAnthropometrics(encounter.id),
          extra: {
            'patient': patient,
            'encounter': encounter,
            'existingAnthropometric': newest,
          },
        );
      },
      child: Container(
        width: double.infinity,
        padding: isTabChild ? EdgeInsets.zero : const EdgeInsets.all(16),
        decoration: isTabChild
            ? null
            : BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header Row
            SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: const Color(
                            0xFF0D9488,
                          ).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Icon(
                          LucideIcons.scale,
                          size: 16,
                          color: Color(0xFF0D9488),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'Latest Anthropometrics',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0D9488),
                        ),
                      ),
                      if (lastRecordedStr != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            'Recorded $lastRecordedStr',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? Colors.grey[300]
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),

                  // Actions (History + Trend Chart + Record)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(LucideIcons.history, size: 16),
                        tooltip: 'View Full Anthropometrics History',
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          context.go(
                            AppLinks.encounterAnthropometrics(encounter.id),
                            extra: {'patient': patient, 'encounter': encounter},
                          );
                        },
                      ),
                      if (PatientScope.sessionOrFocused(context).selectedPatientAnthropometrics.isNotEmpty)
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                          ),
                          icon: Icon(
                            showAnthropometricChart.value
                                ? LucideIcons.chevronUp
                                : LucideIcons.lineChart,
                            size: 14,
                          ),
                          label: Text(
                            showAnthropometricChart.value
                                ? 'Hide Chart'
                                : 'Trend Chart',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          onPressed: () => showAnthropometricChart.toggle(),
                        ),
                      if (canEdit) ...[
                        const SizedBox(width: 4),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0D9488),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            elevation: 0,
                          ),
                          icon: const Icon(LucideIcons.plus, size: 13),
                          label: const Text(
                            'Record',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          onPressed: () {
                            context.go(
                              AppLinks.encounterAnthropometrics(encounter.id),
                              extra: {
                                'patient': patient,
                                'encounter': encounter,
                                'existingAnthropometric': null,
                              },
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            if (newest == null) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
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
                  children: [
                    const Icon(LucideIcons.scale, size: 28, color: Colors.grey),
                    const SizedBox(height: 6),
                    Text(
                      'No anthropometrics logged for this patient yet.',
                      style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                    ),
                    if (canEdit) ...[
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF0D9488),
                          side: const BorderSide(color: Color(0xFF0D9488)),
                        ),
                        icon: const Icon(LucideIcons.plus, size: 14),
                        label: const Text(
                          'Log Anthropometrics',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        onPressed: () {
                          context.go(
                            AppLinks.encounterAnthropometrics(encounter.id),
                            extra: {'patient': patient, 'encounter': encounter},
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ] else ...[
              // Compact Metric Chips
              LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  int cols = 2;
                  if (width > 600) {
                    cols = 4;
                  } else if (width > 420) {
                    cols = 3;
                  } else if (width > 280) {
                    cols = 2;
                  }

                  final itemWidth = (width - (cols - 1) * 8) / cols;
                  final childAspectRatio = (itemWidth / 52).clamp(1.2, 4.0);

                  return GridView.count(
                    shrinkWrap: true,
                    padding: const EdgeInsets.only(top: 0),
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisCount: cols,
                    childAspectRatio: childAspectRatio,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                    children: [
                      _buildMiniVitalChip(
                        context,
                        LucideIcons.weight,
                        'WEIGHT',
                        weight,
                        const Color(0xFF3B82F6),
                      ),
                      _buildMiniVitalChip(
                        context,
                        LucideIcons.ruler,
                        'HEIGHT',
                        height,
                        const Color(0xFF8B5CF6),
                      ),
                      _buildMiniVitalChip(
                        context,
                        LucideIcons.activity,
                        'BMI',
                        bmi,
                        getBmiColor(newest.bmiCategory),
                      ),
                      _buildMiniVitalChip(
                        context,
                        LucideIcons.heartPulse,
                        'MUAC',
                        muac,
                        getMuacColor(newest.muacCategory),
                      ),
                    ],
                  );
                },
              ),

              // Additional details row if present
              if (newest.bmiCategory != null ||
                  newest.muacCategory != null ||
                  (newest.notes != null && newest.notes!.isNotEmpty)) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (newest.bmiCategory != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: getBmiColor(
                            newest.bmiCategory,
                          ).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: getBmiColor(
                              newest.bmiCategory,
                            ).withValues(alpha: 0.3),
                          ),
                        ),
                        child: Text(
                          'BMI Status: ${newest.bmiCategory}',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: getBmiColor(newest.bmiCategory),
                          ),
                        ),
                      ),
                    if (newest.muacCategory != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: getMuacColor(
                            newest.muacCategory,
                          ).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: getMuacColor(
                              newest.muacCategory,
                            ).withValues(alpha: 0.3),
                          ),
                        ),
                        child: Text(
                          'MUAC: ${newest.muacCategory}',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: getMuacColor(newest.muacCategory),
                          ),
                        ),
                      ),
                  ],
                ),
                if (newest.notes != null && newest.notes!.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Notes: ${newest.notes}',
                    style: TextStyle(
                      fontSize: 11,
                      fontStyle: FontStyle.italic,
                      color: isDark ? Colors.grey[400] : Colors.grey[600],
                    ),
                  ),
                ],
              ],

              // Expandable Anthropometrics Trend Chart
              if (showAnthropometricChart.value &&
                  PatientScope.sessionOrFocused(context).selectedPatientAnthropometrics.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Column(
                    children: [
                      const Divider(height: 1),
                      const SizedBox(height: 12),
                      AnthropometricTrendChart(
                        measurements:
                            PatientScope.sessionOrFocused(context).selectedPatientAnthropometrics,
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTimelineItemNode(
    BuildContext context,
    Patient patient,
    ClinicalService encounter,
    ClinicalEntry entry,
    bool isLast,
    bool canEdit,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return _buildTimelineWrapperNode(
      context: context,
      icon: entry.type.icon,
      color: entry.type.color,
      isLast: isLast,
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => _showClinicalEntryDetailBottomSheet(
                context,
                patient,
                encounter,
                entry,
                canEdit,
              ),
              borderRadius: BorderRadius.circular(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // HEADER STRIP: EVENT TYPE HEADER & TIMESTAMP
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: entry.type.color.withValues(
                        alpha: isDark ? 0.12 : 0.06,
                      ),
                      border: Border(
                        bottom: BorderSide(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFF1F5F9),
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: entry.type.color.withValues(alpha: 0.15),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            entry.type.icon,
                            size: 14,
                            color: entry.type.color,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          entry.entryTitle.toUpperCase(),
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                            color: entry.type.color,
                            letterSpacing: 0.5,
                          ),
                        ),
                        if (entry.version > 1) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.amber.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.amber, width: 1),
                            ),
                            child: Text(
                              'v${entry.version}',
                              style: const TextStyle(
                                color: Colors.amber,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                        const Spacer(),
                        Row(
                          children: [
                            Icon(
                              LucideIcons.clock,
                              size: 13,
                              color: isDark
                                  ? Colors.grey[400]
                                  : Colors.grey[600],
                            ),
                            const SizedBox(width: 4),
                            Text(
                              DateFormat(
                                'MMM dd, yyyy • HH:mm',
                              ).format(entry.createdAt),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: isDark
                                    ? Colors.grey[300]
                                    : const Color(0xFF475569),
                              ),
                            ),
                          ],
                        ),
                        if (entry.editHistory.isNotEmpty)
                          IconButton(
                            icon: const Icon(LucideIcons.history, size: 16),
                            tooltip: 'View Audit History (v${entry.version})',
                            visualDensity: VisualDensity.compact,
                            onPressed: () {
                              ClinicalEntryHistoryDialog.show(
                                context: context,
                                entry: entry,
                              );
                            },
                          ),
                        if (canEdit)
                          IconButton(
                            icon: const Icon(LucideIcons.edit2, size: 16),
                            tooltip: 'Edit / Create New Version',
                            visualDensity: VisualDensity.compact,
                            onPressed: () {
                              ClinicalEntryFormDialog.show(
                                context: context,
                                encounter: encounter,
                                patient: patient,
                                entryType: entry.type,
                                existingEntry: entry,
                              );
                            },
                          ),
                      ],
                    ),
                  ),

                  // MINIMAL CARD BODY
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // AUTHOR & ROLE DETAILS
                        Row(
                          children: [
                            Icon(
                              LucideIcons.userCheck,
                              size: 14,
                              color: isDark
                                  ? Colors.grey[400]
                                  : Colors.grey[600],
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '${entry.authorName} (${entry.authorRole})'
                                '${entry.authorDepartment != null ? " • ${entry.authorDepartment}" : ""}',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 8),

                        // MINIMAL SUMMARY PREVIEW
                        _buildEntryCardMinimalSummary(context, entry, isDark),

                        const SizedBox(height: 10),

                        // TAP FOR DETAILS INDICATOR
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Text(
                              'Tap for full details',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: entry.type.color,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              LucideIcons.chevronRight,
                              size: 14,
                              color: entry.type.color,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEntryCardMinimalSummary(
    BuildContext context,
    ClinicalEntry entry,
    bool isDark,
  ) {
    String summaryText = '';
    Widget? extraBadge;

    switch (entry.type) {
      case ClinicalEntryType.initialAssessment:
        final data = entry.initialAssessment;
        if (data != null) {
          summaryText = data.chiefComplaint.isNotEmpty
              ? data.chiefComplaint
              : data.hpi;
          if (data.initialImpression != null &&
              data.initialImpression!.isNotEmpty) {
            extraBadge = Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFF6366F1).withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'Impression: ${data.initialImpression}',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF6366F1),
                ),
              ),
            );
          }
        }
        break;

      case ClinicalEntryType.fullHxEx:
        final data = entry.fullHxEx;
        if (data != null) {
          summaryText = data.chiefComplaint.isNotEmpty
              ? data.chiefComplaint
              : data.hpi;
          if (data.physicalExam.systemExam.isNotEmpty) {
            extraBadge = Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFF2563EB).withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                '${data.physicalExam.systemExam.length} Systems Examined',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF2563EB),
                ),
              ),
            );
          }
        }
        break;

      case ClinicalEntryType.diagnosis:
        final data = entry.diagnosis;
        if (data != null) {
          final icd = data.icd10Code;
          summaryText =
              '${data.diagnosisName}${(icd != null && icd.isNotEmpty) ? ' ($icd)' : ''}';
          extraBadge = Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: data.status.color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              '${data.priority.displayName} • ${data.status.displayName}',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: data.status.color,
              ),
            ),
          );
        }
        break;

      case ClinicalEntryType.consultation:
        final data = entry.consultation;
        if (data != null) {
          summaryText =
              'Specialty: ${data.specialty} — ${data.reasonForConsultation}';
          extraBadge = Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: data.status.color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              data.status.displayName,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: data.status.color,
              ),
            ),
          );
        }
        break;

      case ClinicalEntryType.planOrders:
        final data = entry.planOrders;
        if (data != null) {
          final parts = <String>[];
          if (data.medications.isNotEmpty) {
            parts.add('${data.medications.length} Medication(s)');
          }
          final invCount =
              data.investigations.labOrders.length +
              data.investigations.imagingOrders.length +
              data.investigations.otherInvestigations.length;
          if (invCount > 0) {
            parts.add('$invCount Investigation(s)');
          }
          final procCount =
              data.procedures.surgicalProcedures.length +
              data.procedures.bedsideProcedures.length;
          if (procCount > 0) {
            parts.add('$procCount Procedure(s)');
          }
          summaryText = parts.isNotEmpty
              ? parts.join(' • ')
              : (data.admissionDispositionPlan ?? 'Plan / Orders logged');
        }
        break;

      case ClinicalEntryType.clinicalProgress:
        final data = entry.clinicalProgress;
        if (data != null) {
          summaryText = data.assessment.isNotEmpty
              ? data.assessment
              : (data.subjective.isNotEmpty ? data.subjective : data.plan);
          if (data.patientCondition != null &&
              data.patientCondition!.isNotEmpty) {
            extraBadge = Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFF3B82F6).withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'Condition: ${data.patientCondition}',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF3B82F6),
                ),
              ),
            );
          }
        }
        break;

      case ClinicalEntryType.nurseProgress:
        final data = entry.nurseProgress;
        if (data != null) {
          summaryText = data.nursingAssessment.isNotEmpty
              ? data.nursingAssessment
              : data.interventions;
          if (data.shift.isNotEmpty) {
            extraBadge = Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFFEC4899).withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'Shift: ${data.shift}',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFFEC4899),
                ),
              ),
            );
          }
        }
        break;

      case ClinicalEntryType.genericNote:
        final data = entry.genericNote;
        if (data != null) {
          summaryText = data.content;
        }
        break;
    }

    if (summaryText.isEmpty && extraBadge == null) {
      summaryText = 'Clinical entry logged';
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF0F172A).withValues(alpha: 0.6)
            : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark
              ? const Color(0xFF334155).withValues(alpha: 0.5)
              : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (extraBadge != null) ...[extraBadge, const SizedBox(height: 6)],
          if (summaryText.isNotEmpty)
            Text(
              summaryText,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                height: 1.35,
                color: isDark ? Colors.grey[300] : const Color(0xFF334155),
              ),
            ),
        ],
      ),
    );
  }

  void _showClinicalEntryDetailBottomSheet(
    BuildContext context,
    Patient patient,
    ClinicalService encounter,
    ClinicalEntry entry,
    bool canEdit,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      useSafeArea: true,
      builder: (ctx) {
        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.88,
          ),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0F172A) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.25),
                blurRadius: 20,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Drag handle pill
              Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 12, bottom: 8),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF475569)
                        : const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),

              // Header Section
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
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
                        color: entry.type.color.withValues(alpha: 0.15),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        entry.type.icon,
                        size: 22,
                        color: entry.type.color,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  entry.entryTitle,
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: isDark
                                        ? Colors.white
                                        : const Color(0xFF0F172A),
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (entry.version > 1) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.amber.withValues(alpha: 0.2),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: Colors.amber),
                                  ),
                                  child: Text(
                                    'v${entry.version}',
                                    style: const TextStyle(
                                      color: Colors.amber,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${entry.authorName} (${entry.authorRole}) • ${DateFormat("MMM dd, yyyy • HH:mm").format(entry.createdAt)}',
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
                    if (entry.editHistory.isNotEmpty)
                      IconButton(
                        icon: const Icon(LucideIcons.history, size: 20),
                        tooltip: 'View Audit History (v${entry.version})',
                        onPressed: () {
                          ClinicalEntryHistoryDialog.show(
                            context: ctx,
                            entry: entry,
                          );
                        },
                      ),
                    if (canEdit)
                      IconButton(
                        icon: const Icon(LucideIcons.edit2, size: 20),
                        tooltip: 'Edit / Create New Version',
                        onPressed: () {
                          Navigator.pop(ctx);
                          ClinicalEntryFormDialog.show(
                            context: context,
                            encounter: encounter,
                            patient: patient,
                            entryType: entry.type,
                            existingEntry: entry,
                          );
                        },
                      ),
                    IconButton(
                      icon: const Icon(LucideIcons.x, size: 20),
                      tooltip: 'Close',
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              ),

              // Body Content (Scrollable full details)
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: _buildEntryCardBodyContent(
                    context,
                    patient,
                    entry,
                    isDark,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildEntryCardBodyContent(
    BuildContext context,
    Patient patient,
    ClinicalEntry entry,
    bool isDark,
  ) {
    switch (entry.type) {
      case ClinicalEntryType.initialAssessment:
        final data = entry.initialAssessment;
        if (data == null) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Chief Complaint:',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.grey[400] : Colors.grey[700],
              ),
            ),
            Text(
              data.chiefComplaint,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              'History of Present Illness (HPI):',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.grey[400] : Colors.grey[700],
              ),
            ),
            Text(data.hpi, style: const TextStyle(fontSize: 13)),
            if (data.pastMedicalHistory.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Past Medical/Surgical History: ${data.pastMedicalHistory}',
                style: TextStyle(
                  fontSize: 12,
                  color: isDark ? Colors.grey[300] : Colors.grey[800],
                ),
              ),
            ],
            if (patient.hasKnownAllergies) ...[
              const SizedBox(height: 4),
              Text(
                'Allergies: ${patient.allergiesDisplay}',
                style: const TextStyle(
                  fontSize: 12,
                  color: Colors.redAccent,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              'Physical Exam:',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.grey[400] : Colors.grey[700],
              ),
            ),
            Text(
              '• General: ${data.physicalExam.generalAppearance}',
              style: const TextStyle(fontSize: 13),
            ),
            if (data.physicalExam.vitalsReference != null)
              Text(
                '• Vitals Ref: ${data.physicalExam.vitalsReference}',
                style: const TextStyle(fontSize: 12),
              ),
            if (data.physicalExam.systemExam.isNotEmpty) ...[
              const SizedBox(height: 4),
              ...data.physicalExam.systemExam.entries.map(
                (e) => Text(
                  '• ${e.key}: ${e.value}',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
            if (data.initialImpression != null) ...[
              const SizedBox(height: 8),
              Text(
                'Initial Impression: ${data.initialImpression}',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF6366F1),
                ),
              ),
            ],
          ],
        );

      case ClinicalEntryType.fullHxEx:
        final data = entry.fullHxEx;
        if (data == null) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Chief Complaint:',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.grey[400] : Colors.grey[700],
              ),
            ),
            Text(
              data.chiefComplaint,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              'History of Present Illness (HPI):',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.grey[400] : Colors.grey[700],
              ),
            ),
            Text(data.hpi, style: const TextStyle(fontSize: 13)),
            if (data.pastMedicalHistory.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Past Medical/Surgical History: ${data.pastMedicalHistory}',
                style: TextStyle(
                  fontSize: 12,
                  color: isDark ? Colors.grey[300] : Colors.grey[800],
                ),
              ),
            ],
            if (data.familySocialHistory != null &&
                data.familySocialHistory!.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'Family & Social History: ${data.familySocialHistory}',
                style: TextStyle(
                  fontSize: 12,
                  color: isDark ? Colors.grey[300] : Colors.grey[800],
                ),
              ),
            ],
            if (patient.hasKnownAllergies) ...[
              const SizedBox(height: 4),
              Text(
                'Allergies: ${patient.allergiesDisplay}',
                style: const TextStyle(
                  fontSize: 12,
                  color: Colors.redAccent,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
            if (data.rosNarrative != null && data.rosNarrative!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Review of Systems (ROS):',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.grey[400] : Colors.grey[700],
                ),
              ),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                margin: const EdgeInsets.only(top: 4),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF0F172A)
                      : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: const Color(0xFF2563EB).withValues(alpha: 0.25),
                  ),
                ),
                child: Text(
                  data.rosNarrative!,
                  style: TextStyle(
                    fontSize: 12,
                    fontFamily: 'monospace',
                    color: isDark ? Colors.grey[200] : const Color(0xFF334155),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              'Physical Exam:',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.grey[400] : Colors.grey[700],
              ),
            ),
            Text(
              '• General: ${data.physicalExam.generalAppearance}',
              style: const TextStyle(fontSize: 13),
            ),
            if (data.physicalExam.vitalsReference != null)
              Text(
                '• Vitals Ref: ${data.physicalExam.vitalsReference}',
                style: const TextStyle(fontSize: 12),
              ),
            if (data.physicalExam.systemExam.isNotEmpty) ...[
              const SizedBox(height: 4),
              ...data.physicalExam.systemExam.entries.map(
                (e) => Text(
                  '• ${e.key}: ${e.value}',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
            if (data.assessmentAndPlan != null &&
                data.assessmentAndPlan!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Assessment & Plan: ${data.assessmentAndPlan}',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF2563EB),
                ),
              ),
            ],
            if (data.linkedDiagnosisIds.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                'Linked Diagnoses:',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.grey[400] : Colors.grey[700],
                ),
              ),
              const SizedBox(height: 6),
              ...data.linkedDiagnosisIds.map((diagId) {
                final patientCtrl = Get.find<PatientController>();
                final dxEntry = PatientScope.sessionOrFocused(context).selectedEncounterClinicalEntries
                    .firstWhereOrNull((e) => e.id == diagId);
                final dx = dxEntry?.diagnosis;
                if (dx == null) return const SizedBox.shrink();
                return Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: dx.status.color.withValues(
                      alpha: isDark ? 0.12 : 0.08,
                    ),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: dx.status.color.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${dx.diagnosisName}${dx.icd10Code != null ? " (${dx.icd10Code})" : ""}',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: dx.status.color.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          dx.status.displayName,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: dx.status.color,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ],
        );

      case ClinicalEntryType.diagnosis:
        final data = entry.diagnosis;
        if (data == null) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${data.diagnosisName} ${data.icd10Code != null ? "(${data.icd10Code})" : ""}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: data.status.color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: data.status.color),
                  ),
                  child: Text(
                    data.status.displayName,
                    style: TextStyle(
                      color: data.status.color,
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Priority: ${data.priority.displayName}',
              style: TextStyle(
                fontSize: 12,
                color: isDark ? Colors.grey[400] : Colors.grey[600],
              ),
            ),
            if (data.notes != null && data.notes!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'Notes: ${data.notes}',
                style: const TextStyle(fontSize: 13),
              ),
            ],
          ],
        );

      case ClinicalEntryType.consultation:
        final data = entry.consultation;
        if (data == null) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  '${data.specialty} Consultation',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: data.status.color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: data.status.color),
                  ),
                  child: Text(
                    data.status.displayName,
                    style: TextStyle(
                      color: data.status.color,
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Consultant: ${data.consultantName}',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              'Reason: ${data.reasonForConsultation}',
              style: const TextStyle(fontSize: 13),
            ),
            if (data.assessment != null && data.assessment!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'Specialist Assessment: ${data.assessment}',
                style: const TextStyle(fontSize: 13),
              ),
            ],
            if (data.recommendations != null &&
                data.recommendations!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'Recommendations: ${data.recommendations}',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF0284C7),
                ),
              ),
            ],
          ],
        );

      case ClinicalEntryType.planOrders:
        final data = entry.planOrders;
        if (data == null) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (data.medications.isNotEmpty) ...[
              Text(
                'Medication Orders:',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.grey[400] : Colors.grey[700],
                ),
              ),
              const SizedBox(height: 4),
              ...data.medications.map(
                (m) => Text(
                  '• ${m.drug} ${m.dose} ${m.route} ${m.frequency} x ${m.duration}',
                  style: const TextStyle(fontSize: 13),
                ),
              ),
              const SizedBox(height: 8),
            ],
            if (data.investigations.labOrders.isNotEmpty ||
                data.investigations.imagingOrders.isNotEmpty) ...[
              Text(
                'Investigations:',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.grey[400] : Colors.grey[700],
                ),
              ),
              if (data.investigations.labOrders.isNotEmpty)
                Text(
                  '• Labs: ${data.investigations.labOrders.join(", ")}',
                  style: const TextStyle(fontSize: 13),
                ),
              if (data.investigations.imagingOrders.isNotEmpty)
                Text(
                  '• Imaging: ${data.investigations.imagingOrders.join(", ")}',
                  style: const TextStyle(fontSize: 13),
                ),
              const SizedBox(height: 8),
            ],
            if (data.procedures.surgicalProcedures.isNotEmpty ||
                data.procedures.bedsideProcedures.isNotEmpty) ...[
              Text(
                'Procedures:',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.grey[400] : Colors.grey[700],
                ),
              ),
              if (data.procedures.surgicalProcedures.isNotEmpty)
                Text(
                  '• Surgical: ${data.procedures.surgicalProcedures.join(", ")}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              if (data.procedures.bedsideProcedures.isNotEmpty)
                Text(
                  '• Bedside: ${data.procedures.bedsideProcedures.join(", ")}',
                  style: const TextStyle(fontSize: 13),
                ),
              const SizedBox(height: 8),
            ],
            if (data.nursingInstructions != null &&
                data.nursingInstructions!.isNotEmpty) ...[
              Text(
                'Nursing Instructions: ${data.nursingInstructions}',
                style: const TextStyle(fontSize: 13),
              ),
            ],
            if (data.admissionDispositionPlan != null &&
                data.admissionDispositionPlan!.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'Disposition Plan: ${data.admissionDispositionPlan}',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF0D9488),
                ),
              ),
            ],
          ],
        );

      case ClinicalEntryType.clinicalProgress:
        final data = entry.clinicalProgress;
        if (data == null) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (data.patientCondition != null &&
                data.patientCondition!.isNotEmpty) ...[
              Row(
                children: [
                  Text(
                    'Overall Status: ',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.grey[400] : Colors.grey[700],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF3B82F6).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFF3B82F6)),
                    ),
                    child: Text(
                      data.patientCondition!,
                      style: const TextStyle(
                        color: Color(0xFF3B82F6),
                        fontWeight: FontWeight.bold,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
            ],
            Text(
              'Subjective (S):',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.grey[400] : Colors.grey[700],
              ),
            ),
            Text(data.subjective, style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 6),
            Text(
              'Objective (O):',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.grey[400] : Colors.grey[700],
              ),
            ),
            Text(data.objective, style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 6),
            Text(
              'Assessment (A):',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.grey[400] : Colors.grey[700],
              ),
            ),
            Text(
              data.assessment,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Color(0xFF3B82F6),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Plan (P):',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.grey[400] : Colors.grey[700],
              ),
            ),
            Text(data.plan, style: const TextStyle(fontSize: 13)),
          ],
        );

      case ClinicalEntryType.nurseProgress:
        final data = entry.nurseProgress;
        if (data == null) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEC4899).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFEC4899)),
                  ),
                  child: Text(
                    data.shift,
                    style: const TextStyle(
                      color: Color(0xFFEC4899),
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                ),
                if (data.patientCondition != null &&
                    data.patientCondition!.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Text(
                    'Condition: ${data.patientCondition}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.grey[300] : Colors.grey[800],
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Nursing Assessment:',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.grey[400] : Colors.grey[700],
              ),
            ),
            Text(data.nursingAssessment, style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 6),
            Text(
              'Care & Interventions:',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.grey[400] : Colors.grey[700],
              ),
            ),
            Text(data.interventions, style: const TextStyle(fontSize: 13)),
            if (data.vitalSignsSummary != null &&
                data.vitalSignsSummary!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'Vitals & I/O Summary:',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.grey[400] : Colors.grey[700],
                ),
              ),
              Text(
                data.vitalSignsSummary!,
                style: const TextStyle(fontSize: 13),
              ),
            ],
            const SizedBox(height: 6),
            Text(
              'Shift Handover & Plan:',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.grey[400] : Colors.grey[700],
              ),
            ),
            Text(
              data.nursingPlanHandover,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Color(0xFFEC4899),
              ),
            ),
          ],
        );

      case ClinicalEntryType.genericNote:
        final data = entry.genericNote;
        if (data == null) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (data.category != null && data.category!.isNotEmpty) ...[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFF59E0B)),
                ),
                child: Text(
                  data.category!,
                  style: const TextStyle(
                    color: Color(0xFFF59E0B),
                    fontWeight: FontWeight.bold,
                    fontSize: 11,
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
            Text(
              data.content,
              style: const TextStyle(fontSize: 13, height: 1.4),
            ),
            if (data.attachments.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Divider(height: 1),
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(
                    LucideIcons.paperclip,
                    size: 14,
                    color: isDark ? Colors.grey[400] : Colors.grey[600],
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Attachments (${data.attachments.length}):',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.grey[400] : Colors.grey[700],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: data.attachments.map((attUrl) {
                  final fileName = AttachmentSection.getFileNameFromUrl(attUrl);
                  final isPdf = AttachmentSection.isPdfUrl(attUrl);
                  return InkWell(
                    onTap: () => AttachmentSection.showPreview(context, attUrl),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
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
                          Icon(
                            isPdf ? LucideIcons.fileText : LucideIcons.image,
                            size: 14,
                            color: isPdf ? Colors.redAccent : Colors.blueAccent,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              fileName,
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark
                                    ? Colors.grey[300]
                                    : const Color(0xFF334155),
                                fontWeight: FontWeight.w500,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(
                            LucideIcons.eye,
                            size: 12,
                            color: Colors.grey,
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ],
        );
    }
  }

  // --- DETAILED LAB TIMELINE CARD ---
  Widget _buildLabTimelineCard(BuildContext context, LabActionOrder lab) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const accentColor = Color(0xFF8B5CF6);

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header strip
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: isDark ? 0.12 : 0.06),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(16),
              ),
              border: Border(
                bottom: BorderSide(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFF1F5F9),
                ),
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    LucideIcons.flaskConical,
                    size: 14,
                    color: accentColor,
                  ),
                ),
                const SizedBox(width: 10),
                const Text(
                  'LABORATORY REQUEST',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                    color: accentColor,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: lab.isCompleted
                        ? const Color(0xFF10B981).withValues(alpha: 0.15)
                        : const Color(0xFFF59E0B).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: lab.isCompleted
                          ? const Color(0xFF10B981).withValues(alpha: 0.4)
                          : const Color(0xFFF59E0B).withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    lab.isCompleted ? 'COMPLETED' : 'PENDING LAB',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: lab.isCompleted
                          ? const Color(0xFF10B981)
                          : const Color(0xFFF59E0B),
                    ),
                  ),
                ),
                const Spacer(),
                Row(
                  children: [
                    Icon(
                      LucideIcons.clock,
                      size: 13,
                      color: isDark ? Colors.grey[400] : Colors.grey[600],
                    ),
                    const SizedBox(width: 4),
                    Text(
                      DateFormat('MMM dd, yyyy • HH:mm').format(lab.timestamp),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? Colors.grey[300]
                            : const Color(0xFF475569),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Requested Tests Chips
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: lab.tests.map((t) {
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: accentColor.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: accentColor.withValues(alpha: 0.2),
                        ),
                      ),
                      child: Text(
                        t,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: accentColor,
                        ),
                      ),
                    );
                  }).toList(),
                ),

                // Detailed Test Results (If available)
                if (lab.testResults.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  const Text(
                    'Laboratory Results:',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Colors.grey,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                    child: Column(
                      children: lab.testResults.entries.map<Widget>((entry) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                entry.key,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              Text(
                                entry.value.toString(),
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF10B981),
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],

                if (lab.result != null &&
                    lab.result!.isNotEmpty &&
                    lab.testResults.isEmpty) ...[
                  const SizedBox(height: 12),
                  _buildTextSection(context, 'Result Summary', lab.result!),
                ],

                if (lab.technicianNotes != null &&
                    lab.technicianNotes!.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Tech Notes: ${lab.technicianNotes}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontStyle: FontStyle.italic,
                      color: Colors.grey,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  // --- DETAILED RADIOLOGY TIMELINE CARD ---
  Widget _buildRadiologyTimelineCard(
    BuildContext context,
    RadiologyActionOrder rad,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const accentColor = Color(0xFF0284C7);

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header strip
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: isDark ? 0.12 : 0.06),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(16),
              ),
              border: Border(
                bottom: BorderSide(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFF1F5F9),
                ),
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    LucideIcons.fileImage,
                    size: 14,
                    color: accentColor,
                  ),
                ),
                const SizedBox(width: 10),
                const Text(
                  'RADIOLOGY IMAGING REQUEST',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                    color: accentColor,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: rad.isCompleted
                        ? const Color(0xFF10B981).withValues(alpha: 0.15)
                        : const Color(0xFF3B82F6).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: rad.isCompleted
                          ? const Color(0xFF10B981).withValues(alpha: 0.4)
                          : const Color(0xFF3B82F6).withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    rad.isCompleted ? 'COMPLETED' : 'PENDING SCAN',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: rad.isCompleted
                          ? const Color(0xFF10B981)
                          : const Color(0xFF3B82F6),
                    ),
                  ),
                ),
                const Spacer(),
                Row(
                  children: [
                    Icon(
                      LucideIcons.clock,
                      size: 13,
                      color: isDark ? Colors.grey[400] : Colors.grey[600],
                    ),
                    const SizedBox(width: 4),
                    Text(
                      DateFormat('MMM dd, yyyy • HH:mm').format(rad.timestamp),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? Colors.grey[300]
                            : const Color(0xFF475569),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Requested Imaging Modalities
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: rad.tests.map((t) {
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: accentColor.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: accentColor.withValues(alpha: 0.2),
                        ),
                      ),
                      child: Text(
                        t,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: accentColor,
                        ),
                      ),
                    );
                  }).toList(),
                ),

                if (rad.result != null && rad.result!.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _buildTextSection(
                    context,
                    'Radiologist Report / Findings',
                    rad.result!,
                  ),
                ],

                if (rad.technicianNotes != null &&
                    rad.technicianNotes!.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Tech Notes: ${rad.technicianNotes}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontStyle: FontStyle.italic,
                      color: Colors.grey,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  // --- SURGICAL CARD ---
  Widget _buildSurgicalCard(
    BuildContext context,
    SurgeryActionOrder surgery,
    bool canEdit,
    Patient patient,
    ClinicalService encounter,
  ) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surgeryCtrl = Get.find<SurgeryController>();
    final patientCtrl = Get.find<PatientController>();
    final authCtrl = Get.find<AuthController>();

    Color statusColor = const Color(0xFF3B82F6);
    switch (SurgeryStatus.fromString(surgery.status)) {
      case SurgeryStatus.pending:
        statusColor = const Color(0xFFF59E0B);
        break;
      case SurgeryStatus.called:
        statusColor = const Color(0xFF8B5CF6);
        break;
      case SurgeryStatus.scheduled:
        statusColor = const Color(0xFF3B82F6);
        break;
      case SurgeryStatus.preOpCheckedIn:
        statusColor = const Color(0xFF0891B2);
        break;
      case SurgeryStatus.inProgress:
        statusColor = const Color(0xFF06B6D4);
        break;
      case SurgeryStatus.postOpRecovery:
        statusColor = const Color(0xFF8B5CF6);
        break;
      case SurgeryStatus.completed:
        statusColor = const Color(0xFF10B981);
        break;
      case SurgeryStatus.cancelled:
        statusColor = const Color(0xFFEF4444);
        break;
      case SurgeryStatus.postponed:
        statusColor = const Color(0xFF6B7280);
        break;
    }

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Status & Header Strip
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: isDark ? 0.12 : 0.06),
                border: Border(
                  bottom: BorderSide(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFF1F5F9),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      LucideIcons.scissors,
                      size: 14,
                      color: statusColor,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'SURGICAL PROCEDURE',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                      color: statusColor,
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (surgery.sequence > 0) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF3B82F6).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: const Color(0xFF3B82F6).withValues(alpha: 0.3),
                        ),
                      ),
                      child: Text(
                        '#${surgery.sequence}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 10,
                          color: Color(0xFF3B82F6),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],

                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: surgery.urgencyColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: surgery.urgencyColor.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Text(
                      surgery.urgencyDisplay.toUpperCase(),
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 10,
                        color: surgery.urgencyColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),

                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.06)
                          : const Color(0xFFE2E8F0),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          LucideIcons.mapPin,
                          size: 11,
                          color: isDark
                              ? Colors.grey[400]
                              : const Color(0xFF64748B),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _getRoomDisplayName(surgery.operatingRoom),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: isDark
                                ? Colors.grey[300]
                                : const Color(0xFF475569),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),

                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: statusColor.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(
                      SurgeryStatus.fromString(
                        surgery.status,
                      ).displayName.toUpperCase(),
                      style: TextStyle(
                        color: statusColor,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Row(
                    children: [
                      Icon(
                        LucideIcons.clock,
                        size: 13,
                        color: isDark ? Colors.grey[400] : Colors.grey[600],
                      ),
                      const SizedBox(width: 4),
                      Text(
                        DateFormat(
                          'MMM dd, yyyy • HH:mm',
                        ).format(surgery.scheduledDateTime),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isDark
                              ? Colors.grey[300]
                              : const Color(0xFF475569),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    surgery.operationName ?? 'Unspecified Surgical Procedure',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      fontSize: 17,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                  ),
                  if (surgery.preOpDiagnosis != null &&
                      surgery.preOpDiagnosis!.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Icon(
                          LucideIcons.stethoscope,
                          size: 13,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF64748B),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Pre-Op Diagnosis: ${surgery.preOpDiagnosis}',
                            style: TextStyle(
                              fontSize: 13,
                              color: isDark
                                  ? const Color(0xFFCBD5E1)
                                  : const Color(0xFF475569),
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],

                  const SizedBox(height: 16),
                  const Divider(height: 1),
                  const SizedBox(height: 16),

                  _buildDetailRow(
                    context,
                    LucideIcons.scissors,
                    'Surgeon Name',
                    surgery.surgeonName,
                  ),
                  const SizedBox(height: 12),
                  _buildDetailRow(
                    context,
                    LucideIcons.clock,
                    'Scheduled Date & Time',
                    DateFormat(
                      'MMMM dd, yyyy • HH:mm',
                    ).format(surgery.scheduledDateTime),
                  ),

                  if (SurgeryStatus.fromString(surgery.status) ==
                      SurgeryStatus.postponed) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF64748B).withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: const Color(
                            0xFF64748B,
                          ).withValues(alpha: 0.25),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(
                                LucideIcons.calendarClock,
                                size: 15,
                                color: Color(0xFF64748B),
                              ),
                              SizedBox(width: 8),
                              Text(
                                'Postponed Surgery Details',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Reason: ${surgery.postponementReason ?? 'N/A'}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          if (surgery.preferredDate != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              'Rescheduled To: ${DateFormat('MMMM dd, yyyy • HH:mm').format(surgery.preferredDate!)}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],

                  if (SurgeryStatus.fromString(surgery.status) ==
                      SurgeryStatus.cancelled) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEF4444).withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: const Color(
                            0xFFEF4444,
                          ).withValues(alpha: 0.25),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            LucideIcons.xCircle,
                            size: 15,
                            color: Color(0xFFEF4444),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Cancelled: ${surgery.cancelReason ?? 'N/A'}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFFEF4444),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  if (SurgeryStatus.fromString(surgery.status) ==
                      SurgeryStatus.completed) ...[
                    const Divider(height: 32),
                    Text(
                      'Intraoperative & Post-Operative Report',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: statusColor,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _buildDetailRow(
                      context,
                      LucideIcons.user,
                      'Patient Position',
                      surgery.patientPosition ?? 'N/A',
                    ),
                    const Divider(height: 24),
                    _buildDetailRow(
                      context,
                      LucideIcons.activity,
                      'Anesthesia Type',
                      surgery.anesthesiaType ?? 'N/A',
                    ),
                    const Divider(height: 24),
                    _buildDetailRow(
                      context,
                      LucideIcons.userCheck,
                      'Anesthesia Doctor',
                      surgery.effectiveAnesthesiaDoctor.isEmpty
                          ? 'N/A'
                          : surgery.effectiveAnesthesiaDoctor,
                    ),
                    if (surgery.assistantSurgeon != null &&
                        surgery.assistantSurgeon!.isNotEmpty) ...[
                      const Divider(height: 24),
                      _buildDetailRow(
                        context,
                        LucideIcons.userPlus,
                        'Assistant Surgeon',
                        surgery.assistantSurgeon!,
                      ),
                    ],
                    if (surgery.scrubNurse != null &&
                        surgery.scrubNurse!.isNotEmpty) ...[
                      const Divider(height: 24),
                      _buildDetailRow(
                        context,
                        LucideIcons.users,
                        'Scrub Nurse',
                        surgery.scrubNurse!,
                      ),
                    ],
                    if (surgery.circulatingNurse != null &&
                        surgery.circulatingNurse!.isNotEmpty) ...[
                      const Divider(height: 24),
                      _buildDetailRow(
                        context,
                        LucideIcons.userCheck,
                        'Circulating Nurse',
                        surgery.circulatingNurse!,
                      ),
                    ],
                    if (surgery.anesthesiaTechnician != null &&
                        surgery.anesthesiaTechnician!.isNotEmpty) ...[
                      const Divider(height: 24),
                      _buildDetailRow(
                        context,
                        LucideIcons.wrench,
                        'Anesthesia Tech',
                        surgery.anesthesiaTechnician!,
                      ),
                    ],
                    if (surgery.findings != null &&
                        surgery.findings!.isNotEmpty) ...[
                      const Divider(height: 24),
                      _buildTextSection(
                        context,
                        'Intraoperative Findings',
                        surgery.findings!,
                      ),
                    ],
                    const Divider(height: 24),
                    _buildTextSection(
                      context,
                      'Procedure Description',
                      surgery.procedureDescription ?? 'N/A',
                    ),
                    if (surgery.postOpPlan != null &&
                        surgery.postOpPlan!.isNotEmpty) ...[
                      const Divider(height: 24),
                      _buildTextSection(
                        context,
                        'Post-Op Plan',
                        surgery.postOpPlan!,
                      ),
                    ],
                    if (surgery.postOpDiagnosis != null &&
                        surgery.postOpDiagnosis!.isNotEmpty) ...[
                      const Divider(height: 24),
                      _buildTextSection(
                        context,
                        'Post-Op Diagnosis',
                        surgery.postOpDiagnosis!,
                      ),
                    ],
                  ],

                  const Divider(height: 24),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (authCtrl.can(AppPermissions.createClinicalPlan))
                      ElevatedButton.icon(
                        onPressed: () {
                          _showClinicalPlanDialog(
                            context,
                            patientCtrl,
                            encounter,
                            initialCategory: ActionCategory.surgery,
                          );
                        },
                        icon: const Icon(LucideIcons.plusCircle, size: 14),
                        label: const Text('Book Second Operation'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF7C3AED),
                          foregroundColor: Colors.white,
                        ),
                      ),

                      if (canEdit &&
                          SurgeryStatus.fromString(surgery.status) !=
                              SurgeryStatus.completed &&
                          SurgeryStatus.fromString(surgery.status) !=
                              SurgeryStatus.cancelled &&
                          SurgeryStatus.fromString(surgery.status) !=
                              SurgeryStatus.postponed) ...[
                        if (SurgeryStatus.fromString(surgery.status) ==
                            SurgeryStatus.pending)
                          ElevatedButton.icon(
                            onPressed: () => surgeryCtrl.updateSurgeryStatus(
                              surgery,
                              SurgeryStatus.called,
                            ),
                            icon: const Icon(LucideIcons.bell, size: 14),
                            label: const Text('Mark Called'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF8B5CF6),
                            ),
                          ),

                        if (SurgeryStatus.fromString(surgery.status) ==
                                SurgeryStatus.called ||
                            SurgeryStatus.fromString(surgery.status) ==
                                SurgeryStatus.scheduled)
                          ElevatedButton.icon(
                            onPressed: () => surgeryCtrl.updateSurgeryStatus(
                              surgery,
                              SurgeryStatus.inProgress,
                            ),
                            icon: const Icon(LucideIcons.play, size: 14),
                            label: const Text('Start Surgery'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0D9488),
                            ),
                          ),

                        OutlinedButton.icon(
                          onPressed: () => _showPostponeDialog(
                            context,
                            surgery,
                            authCtrl.user.value?.name ?? 'Clinician',
                          ),
                          icon: const Icon(LucideIcons.calendarClock, size: 14),
                          label: const Text('Postpone'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.orange,
                          ),
                        ),

                        OutlinedButton.icon(
                          onPressed: () => _showCancelDialog(context, surgery),
                          icon: const Icon(LucideIcons.xCircle, size: 14),
                          label: const Text('Cancel'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.red,
                          ),
                        ),

                        ElevatedButton.icon(
                          onPressed: () =>
                              _showCompletionFormDialog(context, surgery),
                          icon: const Icon(LucideIcons.checkCircle2, size: 14),
                          label: const Text('Complete Surgery'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF10B981),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --- DISCHARGE REVERT HELPER ---
  Future<void> _confirmRevertEncounter(
    BuildContext context,
    ClinicalService encounter,
    PatientController patientCtrl,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(
              LucideIcons.undo2,
              size: 18,
              color: Color(0xFFEF4444),
            ),
            SizedBox(width: 10),
            Text('Cancel Visit End'),
          ],
        ),
        content: const Text(
          'This will revert the visit to "In Progress" and delete any follow-up encounters created during the End Visit. Continue?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('No'),
          ),
          ElevatedButton.icon(
            icon: const Icon(LucideIcons.undo2, size: 14),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            label: const Text('Yes, Cancel End'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await patientCtrl.patientRepo.db.revertEncounterDischarge(encounter.id);
      AppToast.snackbar(
        'Visit End Cancelled',
        'The visit is in progress again.',
      );
    } catch (e) {
      AppToast.snackbar('Revert Error', '$e');
    }
  }

  // --- DISCHARGE CARD ---
  Widget _buildDischargeCard(BuildContext context, ClinicalService encounter) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final authCtrl = Get.find<AuthController>();
    final canEdit = authCtrl.can(AppPermissions.closeEncounter);

    // Calculate exact Disposition status & icon
    String disposition;
    Color dispColor;
    IconData dispIcon;

    final dashCtrl = Get.find<DashboardController>();
    final followUp = dashCtrl.allEncounters.firstWhereOrNull(
      (e) => e.parentEncounterId == encounter.id,
    );
    final dt = encounter.disposition;

    if (dt != null) {
      switch (dt) {
        case EncounterDisposition.referToHospital:
          disposition =
              (encounter.referredHospitalName != null &&
                  encounter.referredHospitalName!.isNotEmpty)
              ? 'Referred to ${encounter.referredHospitalName}'
              : dt.displayName;
          dispColor = const Color(0xFFD97706);
          dispIcon = LucideIcons.landmark;
        case EncounterDisposition.scheduleOpd:
          disposition = dt.displayName;
          dispColor = const Color(0xFF0D9488);
          dispIcon = LucideIcons.clipboardList;
        case EncounterDisposition.inpatientAdmission:
          if (followUp?.isDaycare == true) {
            disposition = followUp?.isAdmissionScheduled == true
                ? 'Daycare Admission Scheduled'
                : 'Daycare Admission';
            dispColor = const Color(0xFF8B5CF6);
            dispIcon = LucideIcons.scissors;
          } else {
            disposition = dt.displayName;
            dispColor = const Color(0xFF3B82F6);
            dispIcon = LucideIcons.hotel;
          }
        case EncounterDisposition.internalTransfer:
          disposition = 'Internal Transfer (${encounter.wardNumber ?? "Inpatient"})';
          dispColor = const Color(0xFF6366F1);
          dispIcon = LucideIcons.arrowRightLeft;
        case EncounterDisposition.dischargeHome:
          disposition = dt.displayName;
          dispColor = const Color(0xFF10B981);
          dispIcon = LucideIcons.home;
        case EncounterDisposition.leftAgainstMedicalAdvice:
          disposition = dt.displayName;
          dispColor = const Color(0xFFEA580C);
          dispIcon = LucideIcons.alertOctagon;
        case EncounterDisposition.deceased:
          disposition = dt.displayName;
          dispColor = const Color(0xFF64748B);
          dispIcon = LucideIcons.heartCrack;
      }
    } else {
      if (encounter.referredHospitalName != null &&
          encounter.referredHospitalName!.isNotEmpty) {
        disposition = 'Referred to ${encounter.referredHospitalName}';
        dispColor = const Color(0xFFD97706);
        dispIcon = LucideIcons.landmark;
      } else if (followUp?.type == ServiceType.opd) {
        disposition = 'OPD Follow-up Booked';
        dispColor = const Color(0xFF0D9488);
        dispIcon = LucideIcons.clipboardList;
      } else if (followUp?.type == ServiceType.admission) {
        if (followUp?.isDaycare == true) {
          disposition = 'Daycare Admission';
          dispColor = const Color(0xFF8B5CF6);
          dispIcon = LucideIcons.scissors;
        } else {
          disposition = 'Admitted to Hospital';
          dispColor = const Color(0xFF3B82F6);
          dispIcon = LucideIcons.hotel;
        }
      } else {
        disposition = 'Discharged Home';
        dispColor = const Color(0xFF10B981);
        dispIcon = LucideIcons.home;
      }
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: dispColor.withValues(alpha: 0.3)),
        boxShadow: [
          BoxShadow(
            color: dispColor.withValues(alpha: isDark ? 0.15 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Disposition Header Badge ──
          Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: dispColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: dispColor.withValues(alpha: 0.3)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(dispIcon, size: 16, color: dispColor),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        disposition,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: dispColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white10
                      : Colors.black.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'Discharged Case',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Divider(height: 1),
          const SizedBox(height: 16),

          _buildDetailRow(
            context,
            LucideIcons.clock,
            'Discharge Date & Time',
            DateFormat(
              'MMMM dd, yyyy • HH:mm',
            ).format(encounter.dischargeDateTime!),
          ),
          if (encounter.referredHospitalName != null &&
              encounter.referredHospitalName!.isNotEmpty) ...[
            const SizedBox(height: 12),
            _buildDetailRow(
              context,
              LucideIcons.landmark,
              'Referred Facility',
              encounter.referredHospitalName!,
            ),
          ],
          if (followUp != null) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      LucideIcons.link,
                      size: 16,
                      color: isDark
                          ? Colors.grey[400]
                          : const Color(0xFF64748B),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Linked Follow-up',
                      style: TextStyle(
                        fontWeight: FontWeight.w500,
                        fontSize: 13,
                        color: isDark
                            ? Colors.grey[400]
                            : const Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
                ActionChip(
                  avatar: Icon(
                    followUp.type == ServiceType.opd
                        ? LucideIcons.clipboardList
                        : (followUp.isDaycare == true
                              ? LucideIcons.scissors
                              : LucideIcons.hotel),
                    size: 14,
                    color: theme.primaryColor,
                  ),
                  label: Text(
                    '${followUp.type.displayName} #${followUp.id.substring(0, followUp.id.length.clamp(0, 6))}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: theme.primaryColor,
                    ),
                  ),
                  backgroundColor: theme.primaryColor.withValues(alpha: 0.1),
                  side: BorderSide(
                    color: theme.primaryColor.withValues(alpha: 0.3),
                  ),
                  onPressed: () => context.push(AppLinks.encounter(followUp.id)),
                ),
              ],
            ),
          ],

          const SizedBox(height: 16),
          const Divider(height: 1),
          const SizedBox(height: 16),

          if (canEdit || authCtrl.user.value?.isAdmin == true) ...[
            const SizedBox(height: 16),
            const Divider(height: 1),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (authCtrl.user.value?.isAdmin == true)
                  TextButton.icon(
                    icon: const Icon(
                      LucideIcons.undo2,
                      size: 14,
                      color: Color(0xFFEF4444),
                    ),
                    label: const Text(
                      'Revert Visit to Active',
                      style: TextStyle(fontSize: 12, color: Color(0xFFEF4444)),
                    ),
                    onPressed: () {
                      final patientCtrl = Get.find<PatientController>();
                      _confirmRevertEncounter(context, encounter, patientCtrl);
                    },
                  ),
                if (canEdit) ...[
                  OutlinedButton.icon(
                    icon: const Icon(LucideIcons.printer, size: 14),
                    label: const Text('Print Official Summary'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: dispColor,
                      side: BorderSide(color: dispColor.withValues(alpha: 0.5)),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    onPressed: () {
                      final patientCtrl = Get.find<PatientController>();
                      final activePatient = PatientScope.sessionOrFocused(context).selectedPatient.value;
                      if (activePatient != null) {
                        final dxList = Get.isRegistered<DiagnosisController>()
                            ? Get.find<DiagnosisController>().activeDiagnoses.map((d) => d.diagnosisName).toList()
                            : <String>[];
                        PrintableDischargeSummaryDialog.show(
                          context,
                          patient: activePatient,
                          encounter: encounter,
                          activeDiagnoses: dxList,
                        );
                      }
                    },
                  ),
                  if (authCtrl.can(AppPermissions.createClinicalPlan))
                  ElevatedButton.icon(
                    icon: const Icon(LucideIcons.pencil, size: 14),
                    label: const Text('Edit Disposition Details'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: dispColor,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    onPressed: () {
                      ClinicalPlanFormView.open(
                        context,
                        encounterId: encounter.id,
                        encounter: encounter,
                        section: ActionCategory.disposition,
                        type: PlanType.dispositionPlan,
                      );
                    },
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  // --- DISPOSITION / REFERRAL TAB VIEW ---
  Widget _buildDispositionTabContent(
    BuildContext context,
    Patient activePatient,
    ClinicalService encounter,
    bool canEdit,
    PatientController patientCtrl,
    AuthController authCtrl, {
    List<ClinicalAction> actions = const [],
    List<ClinicalPlan> plans = const [],
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final theme = Theme.of(context);

    final allDispOrders = actions.whereType<DispositionActionOrder>().toList();
    final activeDispOrders = allDispOrders.where((d) => d.status != 'cancelled').toList();
    final cancelledDispOrders = allDispOrders.where((d) => d.status == 'cancelled').toList();
    final primaryDispOrder = activeDispOrders.isNotEmpty ? activeDispOrders.first : allDispOrders.firstOrNull;

    final referralOrders = actions.whereType<ReferralActionOrder>().toList();
    final isDischarged = encounter.dischargeDateTime != null;
    final hasReferral = referralOrders.isNotEmpty ||
        (primaryDispOrder?.disposition == EncounterDisposition.referToHospital) ||
        (encounter.disposition == EncounterDisposition.referToHospital);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. UNIFIED SECTION HEADER WITH SINGLE CONTEXTUAL ACTION TOOLBAR
        _buildSectionHeader(
          context,
          title: 'Disposition & Referral',
          icon: LucideIcons.share2,
          color: const Color(0xFF4F46E5),
          trailing: Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              // Single Print Action: prints Referral Letter if referral, otherwise Discharge Summary
              OutlinedButton.icon(
                icon: Icon(hasReferral ? LucideIcons.landmark : LucideIcons.printer, size: 14),
                label: Text(hasReferral ? 'Print Referral Letter' : 'Print Discharge Summary'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: hasReferral ? const Color(0xFFD97706) : const Color(0xFF10B981),
                  side: BorderSide(color: (hasReferral ? const Color(0xFFD97706) : const Color(0xFF10B981)).withValues(alpha: 0.5)),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: () {
                  final dxList = Get.isRegistered<DiagnosisController>()
                      ? Get.find<DiagnosisController>().activeDiagnoses.map((d) => d.diagnosisName).toList()
                      : <String>[];
                  if (hasReferral) {
                    if (primaryDispOrder != null && primaryDispOrder.disposition == EncounterDisposition.referToHospital) {
                      PrintableReferralLetterDialog.show(
                        context,
                        patient: activePatient,
                        encounter: encounter,
                        dispositionOrder: primaryDispOrder,
                        activeDiagnoses: dxList,
                        clinicianName: primaryDispOrder.requestedById != null
                            ? authCtrl.getUserName(primaryDispOrder.requestedById!)
                            : primaryDispOrder.requestedBy,
                      );
                    } else if (referralOrders.isNotEmpty) {
                      PrintableReferralLetterDialog.show(
                        context,
                        patient: activePatient,
                        encounter: encounter,
                        referralOrder: referralOrders.first,
                        activeDiagnoses: dxList,
                        clinicianName: authCtrl.getUserName(referralOrders.first.requestedById),
                      );
                    } else {
                      PrintableReferralLetterDialog.show(
                        context,
                        patient: activePatient,
                        encounter: encounter,
                        activeDiagnoses: dxList,
                        clinicianName: authCtrl.user.value?.name ?? 'Attending Clinician',
                      );
                    }
                  } else {
                    PrintableDischargeSummaryDialog.show(
                      context,
                      patient: activePatient,
                      encounter: encounter,
                      dispositionOrder: primaryDispOrder,
                      activeDiagnoses: dxList,
                      clinicianName: authCtrl.user.value?.name ?? 'Attending Clinician',
                    );
                  }
                },
              ),

              // Single Edit / Update Disposition Action
              if (canEdit && authCtrl.can(AppPermissions.createClinicalPlan))
                ElevatedButton.icon(
                  icon: const Icon(LucideIcons.pencil, size: 14),
                  label: const Text('Edit Disposition'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4F46E5),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: () {
                    ClinicalPlanFormView.open(
                      context,
                      encounterId: encounter.id,
                      patient: activePatient,
                      encounter: encounter,
                      section: ActionCategory.disposition,
                      type: PlanType.dispositionPlan,
                    );
                  },
                ),

              // Single Revert Visit Action (Admin only, when encounter is discharged)
              if (isDischarged && authCtrl.user.value?.isAdmin == true)
                TextButton.icon(
                  icon: const Icon(LucideIcons.undo2, size: 14, color: Color(0xFFEF4444)),
                  label: const Text(
                    'Revert Visit',
                    style: TextStyle(fontSize: 12, color: Color(0xFFEF4444)),
                  ),
                  onPressed: () => _confirmRevertEncounter(context, encounter, patientCtrl),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 2. PRIMARY DISPOSITION DISPLAY: EITHER FINALIZED DISCHARGE OR PENDING ORDER
        if (isDischarged) ...[
          // When already discharged:
          if (primaryDispOrder != null)
            _buildFinalizedDischargeCard(
              context,
              activePatient,
              encounter,
              primaryDispOrder,
              isDark,
              theme,
              canEdit,
              patientCtrl,
              authCtrl,
            )
          else
            _buildDischargeCard(context, encounter),
          const SizedBox(height: 16),
        ] else ...[
          // When visit is still in progress (pending execution):
          if (primaryDispOrder != null)
            _buildPendingDispositionCard(
              context,
              activePatient,
              encounter,
              primaryDispOrder,
              isDark,
              theme,
              canEdit,
              patientCtrl,
              authCtrl,
            )
          else if (referralOrders.isEmpty)
            _buildEmptyDispositionBanner(context, encounter, activePatient, canEdit, authCtrl),
          const SizedBox(height: 16),
        ],

        // 3. ANY STANDALONE REFERRAL ORDERS (if distinct from primary disposition order)
        if (referralOrders.isNotEmpty) ...[
          _buildSectionHeader(
            context,
            title: 'Referral Orders (${referralOrders.length})',
            icon: LucideIcons.landmark,
            color: const Color(0xFFD97706),
          ),
          const SizedBox(height: 12),
          ...referralOrders.map(
            (ref) => _buildReferralActionOrderCard(
              context,
              activePatient,
              encounter,
              ref,
              isDark,
              theme,
              canEdit,
              patientCtrl,
            ),
          ),
          const SizedBox(height: 16),
        ],

        // 4. CANCELLED DISPOSITION ORDERS (Expandable history so they don't clutter)
        if (cancelledDispOrders.isNotEmpty) ...[
          _buildCancelledDispositionOrdersTile(context, cancelledDispOrders, isDark, authCtrl),
          const SizedBox(height: 16),
        ],

        // 5. DOCUMENTED CLINICAL DISCHARGE NOTES
        _buildDischargeSummaryClinicalNotes(
          context,
          encounter,
          patientCtrl,
          isDark,
        ),
      ],
    );
  }

  /// Single unified card shown when an encounter has been discharged with an executed disposition order.
  Widget _buildFinalizedDischargeCard(
    BuildContext context,
    Patient activePatient,
    ClinicalService encounter,
    DispositionActionOrder order,
    bool isDark,
    ThemeData theme,
    bool canEdit,
    PatientController patientCtrl,
    AuthController authCtrl,
  ) {
    final isReferral = order.disposition == EncounterDisposition.referToHospital;

    // Calculate exact Disposition status & icon
    String disposition;
    Color dispColor;
    IconData dispIcon;

    final dashCtrl = Get.find<DashboardController>();
    final followUp = dashCtrl.allEncounters.firstWhereOrNull(
      (e) => e.parentEncounterId == encounter.id,
    );
    final dt = encounter.disposition ?? order.disposition;

    switch (dt) {
      case EncounterDisposition.referToHospital:
        final facility = order.receivingFacility ?? encounter.referredHospitalName ?? order.targetDepartment;
        disposition = (facility != null && facility.isNotEmpty)
            ? 'Referred to $facility'
            : dt.displayName;
        dispColor = const Color(0xFFD97706);
        dispIcon = LucideIcons.landmark;
      case EncounterDisposition.scheduleOpd:
        disposition = dt.displayName;
        dispColor = const Color(0xFF0D9488);
        dispIcon = LucideIcons.clipboardList;
      case EncounterDisposition.inpatientAdmission:
        if (order.isDaycare == true || followUp?.isDaycare == true) {
          disposition = (order.scheduledDate != null || followUp?.isAdmissionScheduled == true)
              ? 'Daycare Admission Scheduled'
              : 'Daycare Admission';
          dispColor = const Color(0xFF8B5CF6);
          dispIcon = LucideIcons.scissors;
        } else {
          disposition = dt.displayName;
          dispColor = const Color(0xFF3B82F6);
          dispIcon = LucideIcons.hotel;
        }
      case EncounterDisposition.internalTransfer:
        disposition = 'Internal Transfer (${order.targetWardName ?? encounter.wardNumber ?? "Inpatient"})';
        dispColor = const Color(0xFF6366F1);
        dispIcon = LucideIcons.arrowRightLeft;
      case EncounterDisposition.dischargeHome:
        disposition = dt.displayName;
        dispColor = const Color(0xFF10B981);
        dispIcon = LucideIcons.home;
      case EncounterDisposition.leftAgainstMedicalAdvice:
        disposition = dt.displayName;
        dispColor = const Color(0xFFEA580C);
        dispIcon = LucideIcons.alertOctagon;
      case EncounterDisposition.deceased:
        disposition = dt.displayName;
        dispColor = const Color(0xFF64748B);
        dispIcon = LucideIcons.heartCrack;
    }

    final dischargeTime = encounter.dischargeDateTime ?? order.executedAt ?? DateTime.now();
    final executorId = order.executedById ?? encounter.dischargedById;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: dispColor.withValues(alpha: 0.3)),
        boxShadow: [
          BoxShadow(
            color: dispColor.withValues(alpha: isDark ? 0.15 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Disposition Header Badge & Timestamps ──
          Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: dispColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: dispColor.withValues(alpha: 0.3)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(dispIcon, size: 16, color: dispColor),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        disposition,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: dispColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.3)),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(LucideIcons.checkCheck, size: 12, color: Color(0xFF10B981)),
                    SizedBox(width: 4),
                    Text(
                      'Discharged & Finalized',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF10B981),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Divider(height: 1),
          const SizedBox(height: 14),

          // Date / Time / Executor
          _buildDetailRow(
            context,
            LucideIcons.clock,
            'Discharge Finalized',
            '${DateFormat("MMMM dd, yyyy • HH:mm").format(dischargeTime)}${executorId != null ? " • Carried out by ${authCtrl.getUserName(executorId)}" : ""}',
          ),

          // Linked Follow-up Encounter if any
          if (followUp != null) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      LucideIcons.link,
                      size: 16,
                      color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Linked Follow-up',
                      style: TextStyle(
                        fontWeight: FontWeight.w500,
                        fontSize: 13,
                        color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
                ActionChip(
                  avatar: Icon(
                    followUp.type == ServiceType.opd
                        ? LucideIcons.clipboardList
                        : (followUp.isDaycare == true ? LucideIcons.scissors : LucideIcons.hotel),
                    size: 14,
                    color: theme.primaryColor,
                  ),
                  label: Text(
                    '${followUp.type.displayName} #${followUp.id.substring(0, followUp.id.length.clamp(0, 6))}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: theme.primaryColor,
                    ),
                  ),
                  backgroundColor: theme.primaryColor.withValues(alpha: 0.1),
                  side: BorderSide(color: theme.primaryColor.withValues(alpha: 0.3)),
                  onPressed: () => context.push(AppLinks.encounter(followUp.id)),
                ),
              ],
            ),
          ],

          const SizedBox(height: 14),
          const Divider(height: 1),
          const SizedBox(height: 14),

          // Doctor's Order Details
          if (order.conditionAtDisposition != null && order.conditionAtDisposition!.isNotEmpty) ...[
            _buildDetailRow(context, LucideIcons.activity, 'Condition at Disposition', order.conditionAtDisposition!),
            const SizedBox(height: 8),
          ],
          if (order.receivingFacility != null && order.receivingFacility!.isNotEmpty) ...[
            _buildDetailRow(context, LucideIcons.landmark, 'Receiving Facility', order.receivingFacility!),
            const SizedBox(height: 8),
          ],
          if (order.targetDepartment != null && order.targetDepartment!.isNotEmpty) ...[
            _buildDetailRow(context, LucideIcons.building2, 'Target Department', order.targetDepartment!),
            const SizedBox(height: 8),
          ],
          if (isReferral && order.transferReason != null && order.transferReason!.isNotEmpty) ...[
            _buildDetailRow(context, LucideIcons.helpCircle, 'Referral Reason', order.transferReason!),
            const SizedBox(height: 8),
          ],
          if (isReferral && (order.transportMode != null || order.escortPersonnel != null)) ...[
            _buildDetailRow(
              context,
              LucideIcons.ambulance,
              'Transport & Escort',
              [
                ?order.transportMode,
                if (order.escortPersonnel != null) 'Escort: ${order.escortPersonnel}',
              ].join(' • '),
            ),
            const SizedBox(height: 8),
          ],
          if (isReferral &&
              (order.receivingPhysician?.isNotEmpty == true || order.receivingContact?.isNotEmpty == true)) ...[
            _buildDetailRow(
              context,
              LucideIcons.userCheck,
              'Receiving Contact',
              [order.receivingPhysician, order.receivingContact].where((s) => s != null && s.isNotEmpty).join(' • '),
            ),
            const SizedBox(height: 8),
          ],
          if (isReferral && order.enRouteSupport?.isNotEmpty == true) ...[
            _buildDetailRow(context, LucideIcons.activity, 'En-route Support', order.enRouteSupport!),
            const SizedBox(height: 8),
          ],
          if (order.targetWardName != null && order.targetWardName!.isNotEmpty) ...[
            _buildDetailRow(context, LucideIcons.hotel, 'Target Ward', '${order.targetWardName}${order.bedNumber != null ? " • Bed ${order.bedNumber}" : ""}'),
            const SizedBox(height: 8),
          ],
          if (order.targetClinicName != null && order.targetClinicName!.isNotEmpty) ...[
            _buildDetailRow(context, LucideIcons.clipboardList, 'Outpatient Clinic', order.targetClinicName!),
            const SizedBox(height: 8),
          ],
          if (order.followUpDate != null) ...[
            _buildDetailRow(context, LucideIcons.calendarClock, 'Scheduled Date', DateFormat('MMMM dd, yyyy • HH:mm').format(order.followUpDate!)),
            const SizedBox(height: 8),
          ],

          // Take-Home Medications Box
          if (order.takeHomeMedications != null && order.takeHomeMedications!.isNotEmpty) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.25)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(LucideIcons.pill, size: 14, color: Color(0xFF10B981)),
                      SizedBox(width: 6),
                      Text(
                        'Prescribed Take-Home Medications',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF10B981)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ...order.takeHomeMedications!.map((m) => Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text('• $m', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  )),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],

          if (order.instructions != null && order.instructions!.isNotEmpty) ...[
            _buildDetailRow(context, LucideIcons.fileText, 'Doctor Instructions', order.instructions!),
            const SizedBox(height: 8),
          ],
          if (order.dischargeSummary != null && order.dischargeSummary!.isNotEmpty) ...[
            _buildDetailRow(context, LucideIcons.clipboardCheck, 'Discharge Summary', order.dischargeSummary!),
            const SizedBox(height: 8),
          ],

          // Bedside Execution Verification Record (What was confirmed at bedside)
          if (order.execution != null) ...[
            const SizedBox(height: 6),
            _buildDispositionExecutionBox(context, order),
          ],
        ],
      ),
    );
  }

  /// Card shown when a disposition has been ordered by a doctor and is awaiting bedside execution by a nurse.
  Widget _buildPendingDispositionCard(
    BuildContext context,
    Patient activePatient,
    ClinicalService encounter,
    DispositionActionOrder order,
    bool isDark,
    ThemeData theme,
    bool canEdit,
    PatientController patientCtrl,
    AuthController authCtrl,
  ) {
    Color statusColor;
    switch (order.status.toLowerCase()) {
      case 'dispatched':
      case 'in_transit':
      case 'intransit':
      case 'in_progress':
      case 'inprogress':
        statusColor = const Color(0xFF3B82F6);
        break;
      default:
        statusColor = const Color(0xFFD97706);
    }

    final isReferral = order.disposition == EncounterDisposition.referToHospital;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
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
                  color: (isReferral ? const Color(0xFFD97706) : const Color(0xFF475569)).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  isReferral ? LucideIcons.landmark : LucideIcons.share2,
                  size: 18,
                  color: isReferral ? const Color(0xFFD97706) : const Color(0xFF475569),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      order.title,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Ordered by ${order.requestedById != null ? authCtrl.getUserName(order.requestedById!) : order.requestedBy} • ${DateFormat("MMM dd, yyyy • HH:mm").format(order.createdAt)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: statusColor.withValues(alpha: 0.3)),
                ),
                child: Text(
                  order.status == 'ordered' ? 'AWAITING EXECUTION' : order.status.replaceAll('_', ' ').toUpperCase(),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 12),
          if (order.conditionAtDisposition != null && order.conditionAtDisposition!.isNotEmpty) ...[
            _buildDetailRow(context, LucideIcons.activity, 'Condition at Disposition', order.conditionAtDisposition!),
            const SizedBox(height: 8),
          ],
          if (order.receivingFacility != null && order.receivingFacility!.isNotEmpty) ...[
            _buildDetailRow(context, LucideIcons.landmark, 'Receiving Facility', order.receivingFacility!),
            const SizedBox(height: 8),
          ],
          if (order.targetDepartment != null && order.targetDepartment!.isNotEmpty) ...[
            _buildDetailRow(context, LucideIcons.building2, 'Target Department', order.targetDepartment!),
            const SizedBox(height: 8),
          ],
          if (isReferral && order.transferReason != null && order.transferReason!.isNotEmpty) ...[
            _buildDetailRow(context, LucideIcons.helpCircle, 'Referral Reason', order.transferReason!),
            const SizedBox(height: 8),
          ],
          if (isReferral && (order.transportMode != null || order.escortPersonnel != null)) ...[
            _buildDetailRow(
              context,
              LucideIcons.ambulance,
              'Transport & Escort',
              [
                ?order.transportMode,
                if (order.escortPersonnel != null) 'Escort: ${order.escortPersonnel}',
              ].join(' • '),
            ),
            const SizedBox(height: 8),
          ],
          if (isReferral &&
              (order.receivingPhysician?.isNotEmpty == true ||
                  order.receivingContact?.isNotEmpty == true)) ...[
            _buildDetailRow(
              context,
              LucideIcons.userCheck,
              'Receiving Contact',
              [order.receivingPhysician, order.receivingContact]
                  .where((s) => s != null && s.isNotEmpty)
                  .join(' • '),
            ),
            const SizedBox(height: 8),
          ],
          if (isReferral && order.enRouteSupport?.isNotEmpty == true) ...[
            _buildDetailRow(context, LucideIcons.activity, 'En-route Support', order.enRouteSupport!),
            const SizedBox(height: 8),
          ],
          if (order.targetWardName != null && order.targetWardName!.isNotEmpty) ...[
            _buildDetailRow(context, LucideIcons.hotel, 'Target Inpatient Ward', '${order.targetWardName}${order.bedNumber != null ? " • Bed ${order.bedNumber}" : ""}'),
            const SizedBox(height: 8),
          ],
          if (order.targetClinicName != null && order.targetClinicName!.isNotEmpty) ...[
            _buildDetailRow(context, LucideIcons.clipboardList, 'Outpatient Clinic', order.targetClinicName!),
            const SizedBox(height: 8),
          ],
          if (order.followUpDate != null) ...[
            _buildDetailRow(context, LucideIcons.calendarClock, 'Target / Scheduled Date', DateFormat('MMMM dd, yyyy • HH:mm').format(order.followUpDate!)),
            const SizedBox(height: 8),
          ],

          // Take-Home Medications Box
          if (order.takeHomeMedications != null && order.takeHomeMedications!.isNotEmpty) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.25)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(LucideIcons.pill, size: 14, color: Color(0xFF10B981)),
                      SizedBox(width: 6),
                      Text(
                        'Prescribed Take-Home Medications',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF10B981)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ...order.takeHomeMedications!.map((m) => Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text('• $m', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  )),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],

          // Pre-Discharge Safety Checklist Badges
          if (order.checklistItems != null && order.checklistItems!.isNotEmpty) ...[
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: order.checklistItems!.map((chk) {
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xFF3B82F6).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFF3B82F6).withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(LucideIcons.check, size: 12, color: Color(0xFF3B82F6)),
                      const SizedBox(width: 4),
                      Text(chk, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF3B82F6))),
                    ],
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 8),
          ],

          if (order.instructions != null && order.instructions!.isNotEmpty) ...[
            _buildDetailRow(context, LucideIcons.fileText, 'Instructions & Handover Notes', order.instructions!),
            const SizedBox(height: 8),
          ],
          if (order.dischargeSummary != null && order.dischargeSummary!.isNotEmpty) ...[
            _buildDetailRow(context, LucideIcons.clipboardCheck, 'Discharge Summary', order.dischargeSummary!),
            const SizedBox(height: 8),
          ],

          // Bedside Execution Action Row (NO duplicate print button here)
          if (canEdit && order.isOpen) ...[
            const SizedBox(height: 6),
            const Divider(height: 1),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (isReferral && order.status == 'ordered')
                  ElevatedButton.icon(
                    icon: const Icon(LucideIcons.ambulance, size: 14),
                    label: const Text('Mark Dispatched'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF3B82F6),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    ),
                    onPressed: () async {
                      try {
                        await patientCtrl.patientRepo.db
                            .dispatchDispositionOrder(order.id);
                        AppToast.snackbar('Referral', 'Referral marked dispatched');
                      } catch (e) {
                        AppToast.snackbar('Dispatch Error', '$e');
                      }
                    },
                  ),
                if (isReferral &&
                    (order.status == 'dispatched' || order.status == 'in_transit'))
                  ElevatedButton.icon(
                    icon: const Icon(LucideIcons.checkCheck, size: 14),
                    label: const Text('Confirm Handover Complete'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    ),
                    onPressed: () => DischargeEncounterDialog.show(
                      context,
                      encounter: encounter,
                      patientId: activePatient.id,
                      pendingDispositionOrder: order,
                    ),
                  ),
                if (!isReferral && order.status != 'completed' && order.status != 'executed') ...[
                  ElevatedButton.icon(
                    icon: const Icon(LucideIcons.clipboardCheck, size: 14),
                    label: const Text('Execute & Finalize Discharge'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0D9488),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    ),
                    onPressed: () {
                      DischargeEncounterDialog.show(
                        context,
                        encounter: encounter,
                        patientId: activePatient.id,
                        pendingDispositionOrder: order,
                      );
                    },
                  ),
                ],
                if (authCtrl.can(AppPermissions.createClinicalPlan))
                  OutlinedButton.icon(
                    icon: const Icon(LucideIcons.x, size: 14),
                    label: const Text('Cancel Order'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFEF4444),
                      side: const BorderSide(color: Color(0xFFEF4444)),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    ),
                    onPressed: () =>
                        _confirmCancelDispositionOrder(context, order, patientCtrl),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// Empty state banner when no disposition order has been placed.
  Widget _buildEmptyDispositionBanner(
    BuildContext context,
    ClinicalService encounter,
    Patient activePatient,
    bool canEdit,
    AuthController authCtrl,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        children: [
          Icon(
            LucideIcons.clipboardList,
            size: 36,
            color: isDark ? Colors.grey[500] : const Color(0xFF94A3B8),
          ),
          const SizedBox(height: 12),
          const Text(
            'No Active Disposition Order',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
          ),
          const SizedBox(height: 4),
          Text(
            'A clinician can create a discharge, transfer, or referral plan for this encounter.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
            ),
          ),
          if (canEdit && authCtrl.can(AppPermissions.createClinicalPlan)) ...[
            const SizedBox(height: 16),
            ElevatedButton.icon(
              icon: const Icon(LucideIcons.plus, size: 14),
              label: const Text('Create Disposition Plan'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF4F46E5),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              ),
              onPressed: () {
                ClinicalPlanFormView.open(
                  context,
                  encounterId: encounter.id,
                  patient: activePatient,
                  encounter: encounter,
                  section: ActionCategory.disposition,
                  type: PlanType.dispositionPlan,
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  /// Subtle expandable tile showing past cancelled disposition orders for audit history.
  Widget _buildCancelledDispositionOrdersTile(
    BuildContext context,
    List<DispositionActionOrder> cancelledOrders,
    bool isDark,
    AuthController authCtrl,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          leading: const Icon(LucideIcons.history, size: 18, color: Color(0xFF94A3B8)),
          title: Text(
            'Cancelled Disposition Orders (${cancelledOrders.length})',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
            ),
          ),
          children: cancelledOrders.map((order) {
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  const Icon(LucideIcons.xCircle, size: 14, color: Color(0xFFEF4444)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${order.title} • Ordered by ${order.requestedById != null ? authCtrl.getUserName(order.requestedById!) : order.requestedBy} • ${DateFormat("MMM dd, yyyy").format(order.createdAt)}',
                      style: TextStyle(
                        fontSize: 12,
                        decoration: TextDecoration.lineThrough,
                        color: isDark ? Colors.grey[500] : const Color(0xFF94A3B8),
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      'CANCELLED',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFFEF4444)),
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Future<void> _confirmCancelDispositionOrder(
    BuildContext context,
    DispositionActionOrder order,
    PatientController patientCtrl,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel disposition order?'),
        content: Text(
          '${order.title} will be cancelled, and a new disposition can then be ordered.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep Order'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Cancel Order'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await patientCtrl.patientRepo.db.updateActionStatus(
        collectionName: order.actionCategory.collectionName,
        actionId: order.id,
        newStatus: 'cancelled',
      );
      AppToast.snackbar('Disposition', 'Order cancelled');
    } catch (e) {
      AppToast.snackbar('Cancel Error', '$e');
    }
  }

  /// The bedside record kept when a disposition order was carried out.
  Widget _buildDispositionExecutionBox(
    BuildContext context,
    DispositionActionOrder order,
  ) {
    final done = order.execution!;
    final authCtrl = Get.find<AuthController>();
    const green = Color(0xFF10B981);
    final heading = StringBuffer('Carried out');
    if (order.executedById != null) {
      heading.write(' by ${authCtrl.getUserName(order.executedById!)}');
    }
    if (order.executedAt != null) {
      heading.write(' • ${DateFormat("MMM dd, yyyy • HH:mm").format(order.executedAt!)}');
    }
    final verified = done.verifiedChecklist ?? const <String>[];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: green.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: green.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.clipboardCheck, size: 14, color: green),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  heading.toString(),
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: green),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (done.conditionAtDischarge != null) ...[
            _buildDetailRow(context, LucideIcons.activity, 'Condition at Discharge', done.conditionAtDischarge!),
            const SizedBox(height: 6),
          ],
          if (done.receivingFacility != null) ...[
            _buildDetailRow(context, LucideIcons.landmark, 'Handed Over To', done.receivingFacility!),
            const SizedBox(height: 6),
          ],
          if (done.transportMode != null || done.escortPersonnel != null) ...[
            _buildDetailRow(
              context,
              LucideIcons.ambulance,
              'Transport & Escort',
              [
                ?done.transportMode,
                if (done.escortPersonnel != null) 'Escort: ${done.escortPersonnel}',
                if (done.enRouteSupport != null) done.enRouteSupport!,
              ].join(' • '),
            ),
            const SizedBox(height: 6),
          ],
          if (done.receivingPhysician != null || done.receivingContact != null) ...[
            _buildDetailRow(
              context,
              LucideIcons.userCheck,
              'Received By',
              [?done.receivingPhysician, ?done.receivingContact].join(' • '),
            ),
            const SizedBox(height: 6),
          ],
          if (done.takeHomeMedications?.isNotEmpty == true) ...[
            _buildDetailRow(context, LucideIcons.pill, 'Take-Home Medications Given', done.takeHomeMedications!.join(', ')),
            const SizedBox(height: 6),
          ],
          if (done.instructions != null) ...[
            _buildDetailRow(context, LucideIcons.fileText, 'Instructions Given', done.instructions!),
            const SizedBox(height: 6),
          ],
          _buildDetailRow(
            context,
            LucideIcons.listChecks,
            'Bedside Checklist',
            verified.isEmpty ? 'Not verified' : verified.join(', '),
          ),
          if (done.checklistExceptions != null) ...[
            const SizedBox(height: 6),
            _buildDetailRow(context, LucideIcons.alertTriangle, 'Checklist Exceptions', done.checklistExceptions!),
          ],
        ],
      ),
    );
  }

  Widget _buildReferralActionOrderCard(
    BuildContext context,
    Patient activePatient,
    ClinicalService encounter,
    ReferralActionOrder order,
    bool isDark,
    ThemeData theme,
    bool canEdit,
    PatientController patientCtrl,
  ) {
    final authCtrl = Get.find<AuthController>();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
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
                  color: const Color(0xFFD97706).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(LucideIcons.landmark, size: 18, color: Color(0xFFD97706)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Referral to ${order.targetFacility} (${order.targetDepartment})',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Ordered by ${authCtrl.getUserName(order.requestedById)} • ${DateFormat("MMM dd, yyyy • HH:mm").format(order.createdAt)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFD97706).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFD97706).withValues(alpha: 0.3)),
                ),
                child: Text(
                  order.status.toUpperCase(),
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFFD97706),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 12),
          if (order.reason.isNotEmpty) ...[
            _buildDetailRow(context, LucideIcons.helpCircle, 'Referral Reason', order.reason),
            const SizedBox(height: 8),
          ],
          if ((order.receivingPhysician != null && order.receivingPhysician!.isNotEmpty) ||
              (order.receivingContact != null && order.receivingContact!.isNotEmpty)) ...[
            _buildDetailRow(
              context,
              LucideIcons.userCheck,
              'Receiving Contact',
              '${order.receivingPhysician ?? ""}${order.receivingContact?.isNotEmpty == true ? " (${order.receivingContact})" : ""}',
            ),
            const SizedBox(height: 8),
          ],
          if ((order.transportMode != null && order.transportMode!.isNotEmpty) ||
              (order.escortPersonnel != null && order.escortPersonnel!.isNotEmpty)) ...[
            _buildDetailRow(
              context,
              LucideIcons.ambulance,
              'Transport & Escort',
              '${order.transportMode ?? ""}${order.escortPersonnel?.isNotEmpty == true ? " • Escort: ${order.escortPersonnel}" : ""}',
            ),
            const SizedBox(height: 8),
          ],
          if (order.clinicalSummary.isNotEmpty) ...[
            _buildDetailRow(context, LucideIcons.fileText, 'Clinical Summary & Handover', order.clinicalSummary),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 6),
          const Divider(height: 1),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            icon: const Icon(LucideIcons.printer, size: 14),
            label: const Text('Print Referral Handover Letter'),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFD97706),
              side: BorderSide(color: const Color(0xFFD97706).withValues(alpha: 0.5)),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            ),
            onPressed: () {
              final dxList = Get.isRegistered<DiagnosisController>()
                  ? Get.find<DiagnosisController>().activeDiagnoses.map((d) => d.diagnosisName).toList()
                  : <String>[];
              PrintableReferralLetterDialog.show(
                context,
                patient: activePatient,
                encounter: encounter,
                referralOrder: order,
                activeDiagnoses: dxList,
                clinicianName: authCtrl.getUserName(order.requestedById),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildDischargeSummaryClinicalNotes(
    BuildContext context,
    ClinicalService encounter,
    PatientController patientCtrl,
    bool isDark,
  ) {
    final entries = PatientScope.sessionOrFocused(context).selectedEncounterClinicalEntries
        .where(
          (e) =>
              e.entryTitle.toLowerCase().contains('discharge') ||
              e.entryTitle.toLowerCase().contains('disposition') ||
              (e.genericNote != null &&
                  e.genericNote!.title.toLowerCase().contains('discharge')),
        )
        .toList();

    if (entries.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(
          context,
          title: 'Documented Discharge Notes (${entries.length})',
          icon: LucideIcons.fileText,
          color: const Color(0xFF10B981),
        ),
        const SizedBox(height: 12),
        ...entries.map((entry) {
          final noteContent = entry.genericNote?.content ??
              entry.clinicalProgress?.plan ??
              entry.clinicalProgress?.subjective ??
              entry.initialAssessment?.chiefComplaint ??
              '';

          return Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: const Color(0xFF10B981).withValues(alpha: 0.3),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      entry.entryTitle,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: Color(0xFF10B981),
                      ),
                    ),
                    Text(
                      DateFormat('MMM dd, yyyy • HH:mm').format(entry.createdAt),
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
                if (noteContent.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    noteContent,
                    style: const TextStyle(fontSize: 13, height: 1.4),
                  ),
                ],
                if (entry.authorName.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Author: ${entry.authorName} (${entry.authorRole})',
                    style: TextStyle(
                      fontSize: 11,
                      fontStyle: FontStyle.italic,
                      color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                    ),
                  ),
                ],
              ],
            ),
          );
        }),
      ],
    );
  }

  // --- GENERAL HELPER WIDGETS ---
  Widget _buildDetailRow(
    BuildContext context,
    IconData icon,
    String label,
    String value,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          icon,
          size: 16,
          color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 2,
          child: Text(
            label,
            style: TextStyle(
              fontWeight: FontWeight.w500,
              fontSize: 13,
              color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 3,
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
          ),
        ),
      ],
    );
  }

  Widget _buildTextSection(BuildContext context, String header, String text) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          header,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 12,
            color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
            letterSpacing: 0.3,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          text,
          style: TextStyle(
            fontSize: 13,
            height: 1.5,
            color: isDark ? Colors.grey[200] : const Color(0xFF1E293B),
          ),
        ),
      ],
    );
  }

  Color _getEncounterColor(ClinicalService encounter) {
    if (encounter.type == ServiceType.admission &&
        encounter.isDaycare == true) {
      return const Color(0xFF0891B2); // Daycare Cyan
    }
    switch (encounter.type) {
      case ServiceType.admission:
        return const Color(0xFF4F46E5); // Inpatient Indigo
      case ServiceType.er:
        return const Color(0xFFE11D48); // ER Rose
      case ServiceType.opd:
        return const Color(0xFF10B981); // OPD Emerald
    }
  }

  String _getRoomDisplayName(String? room) {
    if (room == null || room.isEmpty) return 'N/A';
    final surgeryCtrl = Get.find<SurgeryController>();
    final ot = surgeryCtrl.operationTheaters.firstWhereOrNull(
      (o) => o.id == room,
    );
    return ot != null ? '${ot.name} (${ot.code})' : room;
  }

  List<EncounterEventItem> _getTimelineEvents(
    ClinicalService encounter,
    Patient patient,
    SurgeryController surgeryCtrl,
    PatientController patientCtrl, [
    List<ClinicalAction>? actions,
    List<ClinicalPlan>? plans,
    List<MedicationAdministrationRecord>? administrations,
  ]) {
    final List<EncounterEventItem> events = [];
    final authCtrl = Get.find<AuthController>();

    // 1. Encounter Started
    final startVal = encounter.admissionDateTime ?? encounter.timestamp;
    events.add(
      EncounterEventItem(
        id: 'enc_start_${encounter.id}',
        date: startVal,
        type: TimelineEventType.encounterStarted,
        title: '${encounter.type.displayName} Started',
        subtitle: 'Encounter registered in system',
        authorName: encounter.createdBy,
      ),
    );

    // 2. Clinical Entries (Initial Assessment, Consultations, Progress Notes)
    final clinicalEntries = PatientScope.sessionOrFocused(context).selectedEncounterClinicalEntries;
    for (final entry in clinicalEntries) {
      if (entry.type == ClinicalEntryType.diagnosis) continue;
      TimelineEventType itemType = TimelineEventType.progressNote;
      if (entry.type == ClinicalEntryType.initialAssessment ||
          entry.type == ClinicalEntryType.fullHxEx) {
        itemType = TimelineEventType.initialAssessment;
      } else if (entry.type == ClinicalEntryType.consultation) {
        itemType = TimelineEventType.consultation;
      }
      events.add(
        EncounterEventItem(
          id: 'entry_${entry.id}',
          date: entry.createdAt,
          type: itemType,
          clinicalEntry: entry,
          title: entry.type.displayName,
          subtitle:
              entry.initialAssessment?.chiefComplaint ??
              entry.fullHxEx?.hpi ??
              entry.type.displayName,
          authorName: authCtrl.getUserName(entry.authorId),
        ),
      );
    }

    // 3. Vital Signs Logged
    final vitalsList = PatientScope.sessionOrFocused(context).selectedEncounterVitals;
    for (final v in vitalsList) {
      final bpStr = v.bloodPressure != null && v.bloodPressure!.isNotEmpty
          ? "BP: ${v.bloodPressure} mmHg | "
          : "";
      final hrStr = v.heartRate != null ? "HR: ${v.heartRate} bpm | " : "";
      final spo2Str = v.spo2 != null ? "SpO2: ${v.spo2}% | " : "";
      final tempStr = v.temperature != null ? "Temp: ${v.temperature}°C" : "";
      final subText = '$bpStr$hrStr$spo2Str$tempStr'.trim();
      events.add(
        EncounterEventItem(
          id: 'vit_${v.id}',
          date: v.timestamp,
          type: TimelineEventType.vitalSigns,
          vitals: v,
          title: 'Vital Signs Recorded',
          subtitle: subText.endsWith('|')
              ? subText.substring(0, subText.length - 1).trim()
              : subText,
          authorName: authCtrl.getUserName(v.createdBy),
        ),
      );
    }

    // 4. Encounter Diagnoses
    final diagEntries = PatientScope.sessionOrFocused(context).selectedEncounterClinicalEntries.where(
      (e) => e.type == ClinicalEntryType.diagnosis && e.diagnosis != null,
    );
    for (final entry in diagEntries) {
      final d = entry.diagnosis!;
      events.add(
        EncounterEventItem(
          id: 'diag_${entry.id}',
          date: entry.createdAt,
          type: TimelineEventType.diagnosis,
          title: 'Diagnosis: ${d.diagnosisName}',
          subtitle:
              'Status: ${d.status.displayName} | Priority: ${d.priority.displayName}${d.icd10Code != null ? " (${d.icd10Code})" : ""}',
          authorName: authCtrl.getUserName(entry.authorId),
        ),
      );
    }

    // 7. Lab Orders & Lab Results
    final labReqs = patientCtrl.allLabRequests.where(
      (l) => l.encounterId == encounter.id,
    );
    for (final lab in labReqs) {
      events.add(
        EncounterEventItem(
          id: 'lab_ord_${lab.id}',
          date: lab.timestamp,
          type: TimelineEventType.labOrdered,
          lab: lab,
          title: 'Lab Ordered: ${lab.title}',
          subtitle: 'Priority: ${lab.priority.displayName}',
          statusText: lab.status,
        ),
      );
      if (lab.testResults.isNotEmpty || lab.status == 'completed') {
        events.add(
          EncounterEventItem(
            id: 'lab_res_${lab.id}',
            date: lab.completedAt ?? lab.timestamp,
            type: TimelineEventType.labResult,
            lab: lab,
            title: 'Lab Result Ready: ${lab.title}',
            subtitle: '${lab.testResults.length} parameter(s) reported',
            statusText: lab.status,
          ),
        );
      }
    }

    // 8. Radiology Requests
    final radReqs = patientCtrl.allRadiologyRequests.where(
      (r) => r.encounterId == encounter.id,
    );
    for (final rad in radReqs) {
      events.add(
        EncounterEventItem(
          id: 'rad_${rad.id}',
          date: rad.timestamp,
          type: TimelineEventType.imaging,
          radiology: rad,
          title: 'Radiology Request: ${rad.title}',
          subtitle: 'Priority: ${rad.priority.displayName}',
          statusText: rad.status,
        ),
      );
    }

    // 9. Surgical Procedures
    final surgeries = surgeryCtrl.surgeries.where((s) {
      final sDate = s.preferredDate ?? s.createdAt;
      return s.encounterId == encounter.id ||
          (s.patientId == patient.id &&
              encounter.type == ServiceType.admission &&
              encounter.admissionDateTime != null &&
              sDate.isAfter(
                encounter.admissionDateTime!.subtract(
                  const Duration(hours: 12),
                ),
              ));
    }).toList();

    for (final surg in surgeries) {
      events.add(
        EncounterEventItem(
          id: 'surg_${surg.id}',
          date: surg.preferredDate ?? surg.createdAt,
          type: TimelineEventType.procedure,
          surgery: surg,
          title: 'Surgical Procedure: ${surg.procedureName}',
          subtitle:
              'Surgeon: ${surg.operatingSurgeon ?? "N/A"} | OR: ${surg.operatingRoom ?? "Main OR"}',
          statusText: surg.status,
        ),
      );
    }

    // 10. Clinical Plans
    final activePlans = plans ?? const <ClinicalPlan>[];
    for (final plan in activePlans) {
      events.add(
        EncounterEventItem(
          id: 'plan_${plan.id}',
          date: plan.createdAt,
          type: TimelineEventType.plan,
          plan: plan,
          title: 'Clinical Plan: ${plan.title}',
          subtitle: plan.summary,
          authorName: authCtrl.getUserName(plan.createdById),
        ),
      );
    }

    // 11. Clinical Actions (Consults, Procedures, Interventions)
    final activeActions = actions ?? const <ClinicalAction>[];
    for (final act in activeActions) {
      // Avoid duplicates if action is already represented in surgeries, labs, or radiology
      if ((act.actionCategory == ActionCategory.surgery ||
              act is SurgeryActionOrder) &&
          surgeries.any((s) {
            final sName = s.procedureName
                .replaceFirst(
                  RegExp(
                    r'^(surgery|surgical procedure|procedure):\s*',
                    caseSensitive: false,
                  ),
                  '',
                )
                .trim()
                .toLowerCase();
            final actRawName = act is SurgeryActionOrder
                ? act.procedureName
                : act.title;
            final actName = actRawName
                .replaceFirst(
                  RegExp(
                    r'^(surgery|surgical procedure|procedure):\s*',
                    caseSensitive: false,
                  ),
                  '',
                )
                .trim()
                .toLowerCase();
            return s.id == act.id || sName == actName;
          })) {
        continue;
      }
      if (act.actionCategory == ActionCategory.laboratory &&
          labReqs.any((l) =>
              l.id == act.id ||
              l.title.trim().toLowerCase() == act.title.trim().toLowerCase())) {
        continue;
      }
      if (act.actionCategory == ActionCategory.radiology &&
          radReqs.any((r) =>
              r.id == act.id ||
              r.title.trim().toLowerCase() == act.title.trim().toLowerCase())) {
        continue;
      }

      TimelineEventType actType = TimelineEventType.action;
      if (act.actionCategory == ActionCategory.consultation) {
        actType = TimelineEventType.consultation;
      } else if (act.actionCategory == ActionCategory.procedure ||
          act.actionCategory == ActionCategory.surgery) {
        actType = TimelineEventType.procedure;
      }
      events.add(
        EncounterEventItem(
          id: 'act_${act.id}',
          date: act.createdAt,
          type: actType,
          action: act,
          title: act.title,
          subtitle: act.description,
          authorName: authCtrl.getUserName(act.requestedById ?? act.requestedBy),
          statusText: act.status,
        ),
      );
    }

    // 12. Discharge Event
    if (encounter.dischargeDateTime != null) {
      events.add(
        EncounterEventItem(
          id: 'enc_disc_${encounter.id}',
          date: encounter.dischargeDateTime!,
          type: TimelineEventType.discharge,
          title: 'Encounter Discharged',
          subtitle:
              'Disposition: ${encounter.disposition?.displayName ?? "Completed"}',
          authorName: authCtrl.getUserName(encounter.dischargedById ?? encounter.createdBy),
        ),
      );
    }

    // 13. Medication Administration Log Events (eMAR)
    final activeAdmins =
        administrations ?? const <MedicationAdministrationRecord>[];
    for (final mar in activeAdmins) {
      events.add(
        EncounterEventItem(
          id: 'mar_${mar.id}',
          date: mar.administeredTime ?? mar.createdAt,
          type: TimelineEventType.medicationAdministered,
          medAdminLog: mar,
          title: '${mar.medicationName ?? "Medication"} Administered',
          subtitle:
              'Dose: ${mar.doseGiven ?? ""} ${mar.administeredDoseUnit ?? ""} (${mar.routeUsed ?? "IV"}) | Status: ${mar.status.displayName}',
          authorName: mar.administeredById != null
              ? (Get.isRegistered<AuthController>()
                  ? Get.find<AuthController>().getUserName(mar.administeredById, fallback: "Nurse")
                  : "Nurse")
              : "Nurse",
          statusText: mar.status.displayName,
        ),
      );
    }

    // Deduplicate items by unique ID
    final seenIds = <String>{};
    final uniqueEvents = <EncounterEventItem>[];
    for (final ev in events) {
      if (seenIds.add(ev.id)) {
        uniqueEvents.add(ev);
      }
    }

    // Sort chronologically (newest first)
    uniqueEvents.sort((a, b) => b.date.compareTo(a.date));
    return uniqueEvents;
  }

  // --- DIALOGS ---
  void _showClinicalPlanDialog(
    BuildContext context,
    PatientController patientCtrl,
    ClinicalService encounter, {
    ActionCategory initialCategory = ActionCategory.laboratory,
  }) {
    ClinicalPlanFormView.open(
      context,
      encounterId: encounter.id,
      encounter: encounter,
      patient: PatientScope.sessionOrFocused(context).selectedPatient.value,
      section: initialCategory,
    );
  }

  void _showRequestLabDialog(
    BuildContext context,
    PatientController patientCtrl,
    ClinicalService encounter,
  ) {
    _showClinicalPlanDialog(
      context,
      patientCtrl,
      encounter,
      initialCategory: ActionCategory.laboratory,
    );
  }

  void _showRequestRadiologyDialog(
    BuildContext context,
    PatientController patientCtrl,
    ClinicalService encounter,
  ) {
    _showClinicalPlanDialog(
      context,
      patientCtrl,
      encounter,
      initialCategory: ActionCategory.radiology,
    );
  }

  void _showPrescribeMedicationDialog(
    BuildContext context,
    PatientController patientCtrl,
    ClinicalService encounter,
  ) {
    _showClinicalPlanDialog(
      context,
      patientCtrl,
      encounter,
      initialCategory: ActionCategory.medication,
    );
  }

  void _showPostponeDialog(
    BuildContext context,
    SurgeryActionOrder surgery,
    String providerName,
  ) {
    final reasonCtrl = TextEditingController();
    DateTime newDate = surgery.scheduledDateTime.add(const Duration(days: 1));
    final surgeryCtrl = Get.find<SurgeryController>();

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return AlertDialog(
              title: const Text('Postpone Surgery'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Select new scheduled date and enter postponement reason:',
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    icon: const Icon(LucideIcons.calendar),
                    label: Text(
                      DateFormat('EEE, MMM dd, yyyy  HH:mm').format(newDate),
                    ),
                    onPressed: () async {
                      final picked = await showBoardDateTimePicker(
                        context: context,
                        pickerType: DateTimePickerType.datetime,
                        initialDate: newDate,
                        minimumDate: DateTime.now().subtract(
                          const Duration(days: 1),
                        ),
                      );
                      if (picked != null) {
                        setModalState(() {
                          newDate = picked;
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: reasonCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Postponement Reason',
                      hintText: 'e.g. Patient unstable, OT overrun',
                      border: OutlineInputBorder(),
                    ),
                    maxLines: 2,
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    if (reasonCtrl.text.trim().isEmpty) {
                      AppToast.snackbar(
                        'Required',
                        'Please enter a postponement reason',
                        snackPosition: SnackPosition.BOTTOM,
                      );
                      return;
                    }
                    await surgeryCtrl.postponeSurgery(
                      surgery,
                      newDate: newDate,
                      reason: reasonCtrl.text.trim(),
                      providerName: providerName,
                    );
                    if (context.mounted) Navigator.pop(context);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.orange,
                  ),
                  child: const Text('Confirm Postpone'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showCancelDialog(BuildContext context, SurgeryActionOrder surgery) {
    final reasonCtrl = TextEditingController();
    final surgeryCtrl = Get.find<SurgeryController>();

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Cancel Surgery'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Are you sure you want to cancel this surgery? Enter reason below:',
              ),
              const SizedBox(height: 16),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'Cancellation Reason',
                  border: OutlineInputBorder(),
                ),
                maxLines: 2,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
            ElevatedButton(
              onPressed: () async {
                if (reasonCtrl.text.trim().isEmpty) {
                  AppToast.snackbar(
                    'Required',
                    'Please enter a cancellation reason',
                    snackPosition: SnackPosition.BOTTOM,
                  );
                  return;
                }
                await surgeryCtrl.cancelSurgery(
                  surgery,
                  reason: reasonCtrl.text.trim(),
                );
                if (context.mounted) Navigator.pop(context);
              },
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
              child: const Text('Confirm Cancel'),
            ),
          ],
        );
      },
    );
  }

  void _showAddSurgeryDialog(
    BuildContext context,
    Patient patient,
    ClinicalService encounter,
  ) {
    final patientCtrl = Get.find<PatientController>();
    _showClinicalPlanDialog(
      context,
      patientCtrl,
      encounter,
      initialCategory: ActionCategory.surgery,
    );
  }

  void _showCompletionFormDialog(
    BuildContext context,
    SurgeryActionOrder surgery,
  ) {
    final formKey = GlobalKey<FormState>();
    final positionCtrl = TextEditingController(
      text: surgery.patientPosition ?? 'Supine',
    );
    final anesthesiaTypeCtrl = TextEditingController(
      text: surgery.anesthesiaType ?? 'General Anesthesia',
    );
    final surgeonCtrl = TextEditingController(text: surgery.surgeonName);
    final assistantCtrl = TextEditingController(
      text: surgery.assistantSurgeon ?? '',
    );
    final scrubCtrl = TextEditingController(text: surgery.scrubNurse ?? '');
    final circulateCtrl = TextEditingController(
      text: surgery.circulatingNurse ?? '',
    );
    final anesthesiaDocCtrl = TextEditingController(
      text: surgery.effectiveAnesthesiaDoctor,
    );
    final anesthesiaTechCtrl = TextEditingController(
      text: surgery.anesthesiaTechnician ?? '',
    );
    final findingsCtrl = TextEditingController(text: surgery.findings ?? '');
    final descCtrl = TextEditingController(
      text: surgery.procedureDescription ?? '',
    );
    final planCtrl = TextEditingController(text: surgery.postOpPlan ?? '');
    final postOpDiagCtrl = TextEditingController(
      text: surgery.postOpDiagnosis ?? surgery.preOpDiagnosis ?? '',
    );
    final notesCtrl = TextEditingController(text: surgery.surgicalNotes ?? '');
    final surgeryCtrl = Get.find<SurgeryController>();

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return AlertDialog(
          title: const Text('Complete Surgery Report'),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextFormField(
                      controller: positionCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Patient Position (e.g. Supine, Lithotomy)',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: anesthesiaTypeCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Anesthesia Type',
                      ),
                      validator: (val) =>
                          val == null || val.isEmpty ? 'Required' : null,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: surgeonCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Surgeon Name',
                            ),
                            validator: (val) =>
                                val == null || val.isEmpty ? 'Required' : null,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: assistantCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Assistant Surgeon',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: scrubCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Scrub Nurse',
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: circulateCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Circulating Nurse',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: anesthesiaDocCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Anesthesia Doctor',
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: anesthesiaTechCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Anesthesia Tech',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: postOpDiagCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Post-Operative Diagnosis',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: findingsCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Intraoperative Findings',
                      ),
                      maxLines: 2,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: descCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Procedure Description',
                      ),
                      maxLines: 3,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: planCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Post-Op Plan',
                      ),
                      maxLines: 2,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: notesCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Surgical Notes',
                      ),
                      maxLines: 2,
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () async {
                if (formKey.currentState!.validate()) {
                  await surgeryCtrl.completeSurgery(
                    surgery,
                    patientPosition: positionCtrl.text.trim(),
                    anesthesiaType: anesthesiaTypeCtrl.text.trim(),
                    surgeonName: surgeonCtrl.text.trim(),
                    assistantSurgeon: assistantCtrl.text.trim(),
                    scrubNurse: scrubCtrl.text.trim(),
                    circulatingNurse: circulateCtrl.text.trim(),
                    anesthesiaDoctor: anesthesiaDocCtrl.text.trim(),
                    anesthesiaTechnician: anesthesiaTechCtrl.text.trim(),
                    findings: findingsCtrl.text.trim(),
                    procedureDescription: descCtrl.text.trim(),
                    postOpPlan: planCtrl.text.trim(),
                    postOpDiagnosis: postOpDiagCtrl.text.trim(),
                    surgicalNotes: notesCtrl.text.trim(),
                  );
                  if (!context.mounted) return;
                  Navigator.pop(context);
                }
              },
              child: const Text('Submit Report'),
            ),
          ],
        );
      },
    );
  }

  // --- ENCOUNTER DIAGNOSES SECTION METHODS ---

  List<EncounterDiagnosisDisplayItem> _getEncounterDiagnoses(
    ClinicalService encounter,
    PatientController patientCtrl,
  ) {
    final List<EncounterDiagnosisDisplayItem> items = [];
    final authCtrl = Get.find<AuthController>();

    final Set<String> seenEntryIds = {};
    final List<ClinicalEntry> entries = [];

    for (final e in PatientScope.sessionOrFocused(context).selectedEncounterClinicalEntries) {
      seenEntryIds.add(e.id);
      entries.add(e);
    }

    for (final entry in entries) {
      if (entry.type == ClinicalEntryType.diagnosis &&
          entry.diagnosis != null) {
        final d = entry.diagnosis!;
        items.add(
          EncounterDiagnosisDisplayItem(
            id: entry.id,
            diagnosisName: d.diagnosisName,
            icd10Code: d.icd10Code,
            status: d.status,
            priority: d.priority,
            notes: d.notes,
            addedAt: entry.createdAt,
            authorId: entry.authorId,
            authorName: authCtrl.getUserName(entry.authorId),
            authorRole: entry.authorRole,
            sourceEntryId: entry.id,
            sourceEntryType: entry.type,
            sourceEntry: entry,
          ),
        );
      }
    }

    return items;
  }

  Widget _buildEncounterDiagnosesSection(
    BuildContext context,
    Patient patient,
    ClinicalService encounter,
    bool canEdit,
    PatientController patientCtrl,
    AuthController authCtrl,
  ) {
    return DiagnosisManagementWidget(
      patientId: patient.id,
      encounterId: encounter.id,
    );
  }

  Widget _buildClinicalPlanActionCenterSection(
    BuildContext context,
    Patient patient,
    ClinicalService encounter,
    bool canEdit,
    PatientController patientCtrl,
  ) {
    final activeDiagNames = PatientScope.sessionOrFocused(context).selectedEncounterClinicalEntries
        .where(
          (e) => e.type == ClinicalEntryType.diagnosis && e.diagnosis != null,
        )
        .map((e) => e.diagnosis!.diagnosisName)
        .toList();

    return ClinicalActionCenterWidget(
      patientId: patient.id,
      encounterId: encounter.id,
      patient: patient,
      encounter: encounter,
      activeDiagnoses: activeDiagNames,
      isErEncounter: encounter.type == ServiceType.er,
    );
  }

  Widget _buildMedicationChartSection(
    BuildContext context,
    Patient patient,
    ClinicalService encounter,
    bool canEdit,
    PatientController patientCtrl,
  ) {
    final isEr = encounter.type == ServiceType.er;
    final prescriptions = PrescriptionListWidget(
      patientId: patient.id,
      encounterId: encounter.id,
      canPrescribe: canEdit,
      isErEncounter: isEr,
    );
    final chart = SizedBox(
      height: 720,
      child: MedicationChartWidget(
        patientId: patient.id,
        encounterId: encounter.id,
        planId: '',
        isPhysician: canEdit,
        isErEncounter: isEr,
      ),
    );
    // The ER and wards chart doses given here first, and list what goes
    // home below. An OPD visit prescribes to take home; its MAR shows only
    // once a dose is ordered to be given in clinic (a STAT injection, say).
    if (encounter.type != ServiceType.opd || !Get.isRegistered<MedicationController>()) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [chart, const SizedBox(height: 16), prescriptions],
      );
    }
    final medCtrl = Get.find<MedicationController>();
    return Obx(() {
      final givenHere = medCtrl.orders.any((o) => o.encounterId == encounter.id && !o.isPrescription);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          prescriptions,
          if (givenHere) ...[const SizedBox(height: 16), chart],
        ],
      );
    });
  }

  Widget _buildOverviewTabContent(
    BuildContext context,
    Patient patient,
    ClinicalService encounter,
    bool canEdit,
    PatientController patientCtrl,
    AuthController authCtrl,
    List<EncounterEventItem> timelineEvents, {
    List<ClinicalAction> actions = const [],
    List<ClinicalPlan> plans = const [],
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. CURRENT CLINICAL STATUS (TOP HIGH-VALUE SUMMARY)
        _buildCurrentClinicalStatusSection(
          context,
          patient,
          encounter,
          patientCtrl,
          canEdit,
          actions: actions,
          plans: plans,
        ),
        const SizedBox(height: 16),

        // ACTIVE SPECIALTY CARE MODULES SUMMARY (WARD ROUND QUICK-LENSES)
        _buildActiveSpecialtyLensesSection(context, patient, encounter, patientCtrl),
        const SizedBox(height: 16),

        // 2. COMPACT VISIT METADATA & ARRIVAL STRIP
        _buildCompactVisitMetadataStrip(context, patient, encounter, canEdit),
        const SizedBox(height: 16),

        // 3. VITAL SIGNS SECTION (VALUES HIGH-READABILITY GRID)
        _buildCombinedVitalsAnthropometricsSection(
          context,
          patient,
          encounter,
          canEdit,
          patientCtrl,
        ),
        const SizedBox(height: 20),

        // 4. RECENT ACTIVITY & PENDING ACTIONS ROW
        LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 850;
            if (isWide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 5,
                    child: _buildRecentActivitySection(context, timelineEvents),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    flex: 5,
                    child: _buildPendingActionsSection(
                      context,
                      patient,
                      encounter,
                      patientCtrl,
                      actions: actions,
                    ),
                  ),
                ],
              );
            } else {
              return Column(
                children: [
                  _buildRecentActivitySection(context, timelineEvents),
                  const SizedBox(height: 16),
                  _buildPendingActionsSection(
                    context,
                    patient,
                    encounter,
                    patientCtrl,
                    actions: actions,
                  ),
                ],
              );
            }
          },
        ),
        const SizedBox(height: 20),

        // 5. DISCHARGE SUMMARY IF DISCHARGED OR COMPACT END ER VISIT BUTTON IF ER
        if (encounter.dischargeDateTime != null) ...[
          _buildSectionHeader(
            context,
            title: 'Discharge & Disposition Summary',
            icon: LucideIcons.doorOpen,
            color: const Color(0xFF10B981),
          ),
          const SizedBox(height: 12),
          _buildDischargeCard(context, encounter),
          const SizedBox(height: 20),
        ],
      ],
    );
  }

  Widget _buildCurrentClinicalStatusSection(
    BuildContext context,
    Patient patient,
    ClinicalService encounter,
    PatientController patientCtrl,
    bool canEdit, {
    List<ClinicalAction> actions = const [],
    List<ClinicalPlan> plans = const [],
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accentColor = _getEncounterColor(encounter);
    final surgeryCtrl = Get.find<SurgeryController>();

    // 1. Active Diagnoses / Problems
    final List<String> activeProblems = [];
    final Set<String> seenProblems = {};

    if (Get.isRegistered<DiagnosisController>()) {
      final dxCtrl = Get.find<DiagnosisController>();
      for (final d in dxCtrl.encounterDiagnoses) {
        if (d.status != DiagnosisClinicalStatus.resolved &&
            d.status != DiagnosisClinicalStatus.cancelled &&
            d.status != DiagnosisClinicalStatus.ruledOut &&
            d.stage != DiagnosisStage.ruledOut) {
          final key = d.diagnosisName.trim().toLowerCase();
          if (seenProblems.add(key)) {
            final prefix =
                (d.isPrimary || d.priority == DiagnosisPriority.primary)
                    ? '[Primary] '
                    : '';
            final code =
                (d.icd10Code != null && d.icd10Code!.isNotEmpty)
                    ? ' (${d.icd10Code})'
                    : '';
            activeProblems.add('$prefix${d.diagnosisName}$code');
          }
        }
      }
    }

    for (final e in PatientScope.sessionOrFocused(context).selectedEncounterClinicalEntries) {
      if (e.type == ClinicalEntryType.diagnosis && e.diagnosis != null) {
        final d = e.diagnosis!;
        if (d.status != DiagnosisStatus.ruledOut) {
          final key = d.diagnosisName.trim().toLowerCase();
          if (seenProblems.add(key)) {
            final prefix =
                (d.priority == DiagnosisPriority.primary) ? '[Primary] ' : '';
            final code =
                (d.icd10Code != null && d.icd10Code!.isNotEmpty)
                    ? ' (${d.icd10Code})'
                    : '';
            activeProblems.add('$prefix${d.diagnosisName}$code');
          }
        }
      }
    }

    // 2. Active Medication Orders / Treatments
    final List<String> activeTreatments = [];
    final Set<String> seenTreatments = {};

    if (Get.isRegistered<MedicationController>()) {
      final medCtrl = Get.find<MedicationController>();
      for (final o in medCtrl.orders) {
        if (o.encounterId == encounter.id &&
            o.status == MedicationOrderStatus.active) {
          final key =
              '${o.medicationName.trim().toLowerCase()}_${o.dose}_${o.route}';
          if (seenTreatments.add(key)) {
            final freq =
                o.frequency.isNotEmpty ? ' • ${o.frequency}' : '';
            activeTreatments.add(
              '${o.medicationName} ${o.dose} ${o.unit} ${o.route}$freq',
            );
          }
        }
      }
    }

    for (final a in actions) {
      if (a.encounterId == encounter.id &&
          (a.actionCategory == ActionCategory.medication ||
              a is MedicationActionOrder) &&
          !a.isCompleted &&
          a.status.toLowerCase() != 'cancelled') {
        if (a is MedicationActionOrder) {
          final drugName = a.medication;
          final key =
              '${drugName.trim().toLowerCase()}_${a.dose}_${a.route}';
          if (seenTreatments.add(key)) {
            final freq = a.frequency.isNotEmpty ? ' • ${a.frequency}' : '';
            activeTreatments.add('$drugName ${a.dose} ${a.route}$freq');
          }
        } else {
          final key = a.title.trim().toLowerCase();
          if (seenTreatments.add(key)) {
            activeTreatments.add(a.title);
          }
        }
      }
    }

    for (final e in PatientScope.sessionOrFocused(context).selectedEncounterClinicalEntries) {
      if (e.type == ClinicalEntryType.planOrders && e.planOrders != null) {
        for (final m in e.planOrders!.medications) {
          final key = '${m.drug.trim().toLowerCase()}_${m.dose}_${m.route}';
          if (seenTreatments.add(key)) {
            final freq =
                m.frequency.isNotEmpty
                    ? ' • ${m.frequency}'
                    : '';
            activeTreatments.add('${m.drug} ${m.dose} ${m.route}$freq');
          }
        }
      }
    }

    // 3. Pending Orders & Clinical Tasks
    final List<String> pendingActions = [];
    final Set<String> seenPending = {};

    for (final l in patientCtrl.allLabRequests) {
      if (l.encounterId == encounter.id &&
          (l.status == 'requested' || l.status == 'pending')) {
        final key = 'lab_${l.title.trim().toLowerCase()}';
        if (seenPending.add(key)) {
          pendingActions.add('Lab: ${l.title}');
        }
      }
    }

    for (final r in patientCtrl.allRadiologyRequests) {
      if (r.encounterId == encounter.id &&
          (r.status == 'requested' || r.status == 'pending')) {
        final key = 'rad_${r.title.trim().toLowerCase()}';
        if (seenPending.add(key)) {
          pendingActions.add('Rad: ${r.title}');
        }
      }
    }

    final Set<String> seenSurgeryIds = {};
    final Set<String> seenSurgeryNames = {};

    for (final s in surgeryCtrl.surgeries) {
      if (s.encounterId == encounter.id &&
          !s.isCompleted &&
          s.status.toLowerCase() != 'cancelled') {
        seenSurgeryIds.add(s.id);
        final normName = s.procedureName
            .replaceFirst(
              RegExp(
                r'^(surgery|surgical procedure|procedure):\s*',
                caseSensitive: false,
              ),
              '',
            )
            .trim()
            .toLowerCase();
        seenSurgeryNames.add(normName);
        final key = 'surgery_$normName';
        if (seenPending.add(key)) {
          pendingActions.add('Surgery: ${s.procedureName}');
        }
      }
    }

    for (final a in actions) {
      if (a.encounterId == encounter.id &&
          !a.isCompleted &&
          a.status.toLowerCase() != 'cancelled') {
        if (a.actionCategory == ActionCategory.surgery ||
            a is SurgeryActionOrder) {
          final rawTitle =
              a is SurgeryActionOrder ? a.procedureName : a.title;
          final normName = rawTitle
              .replaceFirst(
                RegExp(
                  r'^(surgery|surgical procedure|procedure):\s*',
                  caseSensitive: false,
                ),
                '',
              )
              .trim()
              .toLowerCase();
          if (seenSurgeryIds.contains(a.id) ||
              seenSurgeryNames.contains(normName)) {
            continue;
          }
          seenSurgeryIds.add(a.id);
          seenSurgeryNames.add(normName);
          final key = 'surgery_$normName';
          if (seenPending.add(key)) {
            pendingActions.add('Surgery: $rawTitle');
          }
          continue;
        }

        if (a.actionCategory == ActionCategory.laboratory) {
          final normName = a.title.trim().toLowerCase();
          if (patientCtrl.allLabRequests.any((l) =>
              l.id == a.id || l.title.trim().toLowerCase() == normName)) {
            continue;
          }
        }

        if (a.actionCategory == ActionCategory.radiology) {
          final normName = a.title.trim().toLowerCase();
          if (patientCtrl.allRadiologyRequests.any((r) =>
              r.id == a.id || r.title.trim().toLowerCase() == normName)) {
            continue;
          }
        }

        String prefix;
        switch (a.actionCategory) {
          case ActionCategory.laboratory:
            prefix = 'Lab';
            break;
          case ActionCategory.radiology:
            prefix = 'Rad';
            break;
          case ActionCategory.procedure:
            prefix = 'Proc';
            break;
          case ActionCategory.consultation:
            prefix = 'Consult';
            break;
          case ActionCategory.nursingInstruction:
          case ActionCategory.monitoring:
          case ActionCategory.bedsideIntervention:
            prefix = 'Care';
            break;
          default:
            prefix = 'Order';
        }
        final key = '${prefix.toLowerCase()}_${a.title.trim().toLowerCase()}';
        if (seenPending.add(key)) {
          pendingActions.add('$prefix: ${a.title}');
        }
      }
    }

    for (final e in PatientScope.sessionOrFocused(context).selectedEncounterClinicalEntries) {
      if (e.type == ClinicalEntryType.consultation && e.consultation != null) {
        final c = e.consultation!;
        if (c.status == ConsultationStatus.requested) {
          final key = 'consult_${c.specialty.trim().toLowerCase()}';
          if (seenPending.add(key)) {
            pendingActions.add('Consult: ${c.specialty}');
          }
        }
      }
    }

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: 0.08),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(16),
              ),
              border: Border(
                bottom: BorderSide(color: accentColor.withValues(alpha: 0.2)),
              ),
            ),
            child: Row(
              children: [
                Icon(LucideIcons.activity, size: 18, color: accentColor),
                const SizedBox(width: 8),
                const Text(
                  'CURRENT CLINICAL STATUS',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                  ),
                ),
                const Spacer(),
                if (encounter.triageLevel != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: encounter.triageLevel!.color.withValues(
                        alpha: 0.18,
                      ),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: encounter.triageLevel!.color.withValues(
                          alpha: 0.4,
                        ),
                      ),
                    ),
                    child: Text(
                      'TRIAGE: ${encounter.triageLevel!.shortName}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                        color: encounter.triageLevel!.color,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          // Content 3-Column Grid
          Padding(
            padding: const EdgeInsets.all(16),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 768;
                return isWide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: _buildStatusColumn(
                              context,
                              title: 'Active Problems',
                              icon: LucideIcons.stethoscope,
                              color: const Color(0xFFE11D48),
                              items: activeProblems,
                              emptyText: 'No active diagnoses recorded',
                              onTap: () => _goToTab(EncounterTab.diagnoses),
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: _buildStatusColumn(
                              context,
                              title: 'Active Treatment',
                              icon: LucideIcons.pill,
                              color: const Color(0xFF0284C7),
                              items: activeTreatments,
                              emptyText: 'No active medications',
                              onTap: () => _goToTab(EncounterTab.medications),
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: _buildStatusColumn(
                              context,
                              title: 'Pending Action',
                              icon: LucideIcons.clock,
                              color: const Color(0xFFF59E0B),
                              items: pendingActions,
                              emptyText: 'No pending actions',
                              onTap: () => _goToTab(EncounterTab.orders),
                            ),
                          ),
                        ],
                      )
                    : Column(
                        children: [
                          _buildStatusColumn(
                            context,
                            title: 'Active Problems',
                            icon: LucideIcons.stethoscope,
                            color: const Color(0xFFE11D48),
                            items: activeProblems,
                            emptyText: 'No active diagnoses recorded',
                            onTap: () => _goToTab(EncounterTab.diagnoses),
                          ),
                          const SizedBox(height: 12),
                          _buildStatusColumn(
                            context,
                            title: 'Active Treatment',
                            icon: LucideIcons.pill,
                            color: const Color(0xFF0284C7),
                            items: activeTreatments,
                            emptyText: 'No active medications',
                            onTap: () => _goToTab(EncounterTab.medications),
                          ),
                          const SizedBox(height: 12),
                          _buildStatusColumn(
                            context,
                            title: 'Pending Action',
                            icon: LucideIcons.clock,
                            color: const Color(0xFFF59E0B),
                            items: pendingActions,
                            emptyText: 'No pending actions',
                            onTap: () => _goToTab(EncounterTab.orders),
                          ),
                        ],
                      );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusColumn(
    BuildContext context, {
    required String title,
    required IconData icon,
    required Color color,
    required List<String> items,
    required String emptyText,
    VoidCallback? onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 14, color: color),
                  const SizedBox(width: 6),
                  Text(
                    title.toUpperCase(),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: color,
                      letterSpacing: 0.4,
                    ),
                  ),
                  if (items.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${items.length}',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: color,
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  if (onTap != null)
                    Icon(
                      LucideIcons.chevronRight,
                      size: 13,
                      color: isDark ? Colors.grey[600] : Colors.grey[400],
                    ),
                ],
              ),
              const SizedBox(height: 8),
              if (items.isEmpty)
                Text(
                  emptyText,
                  style: TextStyle(
                    fontSize: 12,
                    fontStyle: FontStyle.italic,
                    color: isDark ? Colors.grey[500] : Colors.grey[600],
                  ),
                )
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ...items.take(4).map((item) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '• ',
                              style: TextStyle(
                                color: color,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Expanded(
                              child: Text(
                                item,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                    if (items.length > 4)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          '+ ${items.length - 4} more...',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: color,
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCompactVisitMetadataStrip(
    BuildContext context,
    Patient patient,
    ClinicalService encounter,
    bool canEdit,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accentColor = _getEncounterColor(encounter);

    final arrivalSummary = [
      if (encounter.referralSource != null &&
          encounter.referralSource!.isNotEmpty)
        encounter.referralSource,
      if (encounter.arrivalMode != null && encounter.arrivalMode!.isNotEmpty)
        encounter.arrivalMode,
      if (encounter.arrivalMobility != null &&
          encounter.arrivalMobility!.isNotEmpty)
        encounter.arrivalMobility,
      if (encounter.accompaniedBy != null &&
          encounter.accompaniedBy!.isNotEmpty)
        encounter.accompaniedBy,
    ].join(' • ');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.info, size: 16, color: accentColor),
          const SizedBox(width: 8),
          Expanded(
            child: Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Visit: ${DateFormat('MMM dd, yyyy • HH:mm').format(encounter.admissionDateTime ?? encounter.timestamp)}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  '•',
                  style: TextStyle(
                    color: isDark ? Colors.grey[600] : Colors.grey[400],
                  ),
                ),
                Text(
                  'Allergies: ${patient.allergiesDisplay}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: patient.hasKnownAllergies
                        ? FontWeight.bold
                        : FontWeight.normal,
                    color: patient.hasKnownAllergies
                        ? const Color(0xFFEF4444)
                        : (isDark ? Colors.grey[300] : Colors.grey[700]),
                  ),
                ),
                if (arrivalSummary.isNotEmpty) ...[
                  Text(
                    '•',
                    style: TextStyle(
                      color: isDark ? Colors.grey[600] : Colors.grey[400],
                    ),
                  ),
                  Text(
                    'Arrival: $arrivalSummary',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? Colors.grey[300] : Colors.grey[700],
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (canEdit && encounter.type == ServiceType.er)
            IconButton(
              icon: const Icon(LucideIcons.pencil, size: 14),
              tooltip: 'Edit Arrival Information',
              onPressed: () => _showEditArrivalInfoDialog(context, encounter),
            ),
        ],
      ),
    );
  }

  Widget _buildRecentActivitySection(
    BuildContext context,
    List<EncounterEventItem> timelineEvents,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final recent = timelineEvents.take(4).toList();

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
              Row(
                children: const [
                  Icon(LucideIcons.history, size: 16, color: Color(0xFF3B82F6)),
                  SizedBox(width: 8),
                  Text(
                    'RECENT ACTIVITY',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.4,
                    ),
                  ),
                ],
              ),
              TextButton(
                onPressed: () => _goToTab(EncounterTab.timeline),
                child: const Text(
                  'View Timeline →',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const Divider(height: 16),
          if (recent.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'No activity logged yet',
                style: TextStyle(
                  fontSize: 12,
                  fontStyle: FontStyle.italic,
                  color: Colors.grey[500],
                ),
              ),
            )
          else
            Column(
              children: recent.map((item) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        DateFormat('HH:mm').format(item.date),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: isDark ? Colors.grey[400] : Colors.grey[600],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.title ?? item.type.name,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            if (item.subtitle != null &&
                                item.subtitle!.isNotEmpty)
                              Text(
                                item.subtitle!,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: isDark
                                      ? Colors.grey[400]
                                      : Colors.grey[600],
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }

  Widget _buildPendingActionsSection(
    BuildContext context,
    Patient patient,
    ClinicalService encounter,
    PatientController patientCtrl, {
    List<ClinicalAction> actions = const [],
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surgeryCtrl = Get.find<SurgeryController>();

    final List<Map<String, String>> pendingItems = [];
    final Set<String> seenPending = {};

    for (final l in patientCtrl.allLabRequests) {
      if (l.encounterId == encounter.id &&
          (l.status == 'requested' || l.status == 'pending')) {
        final key = 'lab_${l.title.trim().toLowerCase()}';
        if (seenPending.add(key)) {
          pendingItems.add({
            'title': l.title,
            'category': 'Lab',
            'priority': l.priority.displayName,
          });
        }
      }
    }

    for (final r in patientCtrl.allRadiologyRequests) {
      if (r.encounterId == encounter.id &&
          (r.status == 'requested' || r.status == 'pending')) {
        final key = 'rad_${r.title.trim().toLowerCase()}';
        if (seenPending.add(key)) {
          pendingItems.add({
            'title': r.title,
            'category': 'Radiology',
            'priority': r.priority.displayName,
          });
        }
      }
    }

    final Set<String> seenSurgeryIds = {};
    final Set<String> seenSurgeryNames = {};

    for (final s in surgeryCtrl.surgeries) {
      if (s.encounterId == encounter.id &&
          !s.isCompleted &&
          s.status.toLowerCase() != 'cancelled') {
        seenSurgeryIds.add(s.id);
        final normName = s.procedureName
            .replaceFirst(
              RegExp(
                r'^(surgery|surgical procedure|procedure):\s*',
                caseSensitive: false,
              ),
              '',
            )
            .trim()
            .toLowerCase();
        seenSurgeryNames.add(normName);
        final key = 'surgery_$normName';
        if (seenPending.add(key)) {
          pendingItems.add({
            'title': s.procedureName,
            'category': 'Surgery',
            'priority': s.priority.displayName,
          });
        }
      }
    }

    for (final a in actions) {
      if (a.encounterId == encounter.id &&
          !a.isCompleted &&
          a.status.toLowerCase() != 'cancelled') {
        if (a.actionCategory == ActionCategory.surgery ||
            a is SurgeryActionOrder) {
          final rawTitle =
              a is SurgeryActionOrder ? a.procedureName : a.title;
          final normName = rawTitle
              .replaceFirst(
                RegExp(
                  r'^(surgery|surgical procedure|procedure):\s*',
                  caseSensitive: false,
                ),
                '',
              )
              .trim()
              .toLowerCase();
          if (seenSurgeryIds.contains(a.id) ||
              seenSurgeryNames.contains(normName)) {
            continue;
          }
          seenSurgeryIds.add(a.id);
          seenSurgeryNames.add(normName);
          final key = 'surgery_$normName';
          if (seenPending.add(key)) {
            pendingItems.add({
              'title': rawTitle,
              'category': 'Surgery',
              'priority': a.priority.displayName,
            });
          }
          continue;
        }

        if (a.actionCategory == ActionCategory.laboratory) {
          final normName = a.title.trim().toLowerCase();
          if (patientCtrl.allLabRequests.any((l) =>
              l.id == a.id || l.title.trim().toLowerCase() == normName)) {
            continue;
          }
        }

        if (a.actionCategory == ActionCategory.radiology) {
          final normName = a.title.trim().toLowerCase();
          if (patientCtrl.allRadiologyRequests.any((r) =>
              r.id == a.id || r.title.trim().toLowerCase() == normName)) {
            continue;
          }
        }

        String category;
        switch (a.actionCategory) {
          case ActionCategory.laboratory:
            category = 'Lab';
            break;
          case ActionCategory.radiology:
            category = 'Radiology';
            break;
          case ActionCategory.procedure:
            category = 'Procedure';
            break;
          case ActionCategory.consultation:
            category = 'Consult';
            break;
          case ActionCategory.nursingInstruction:
          case ActionCategory.monitoring:
          case ActionCategory.bedsideIntervention:
            category = 'Care';
            break;
          default:
            category = 'Action';
        }
        final key = '${category.toLowerCase()}_${a.title.trim().toLowerCase()}';
        if (seenPending.add(key)) {
          pendingItems.add({
            'title': a.title,
            'category': category,
            'priority': a.priority.displayName,
          });
        }
      }
    }

    for (final e in PatientScope.sessionOrFocused(context).selectedEncounterClinicalEntries) {
      if (e.type == ClinicalEntryType.consultation && e.consultation != null) {
        final c = e.consultation!;
        if (c.status == ConsultationStatus.requested) {
          final key = 'consult_${c.specialty.trim().toLowerCase()}';
          if (seenPending.add(key)) {
            pendingItems.add({
              'title': c.specialty,
              'category': 'Consult',
              'priority': 'Routine',
            });
          }
        }
      }
    }

    final totalPending = pendingItems.length;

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
              Row(
                children: [
                  const Icon(
                    LucideIcons.clipboardList,
                    size: 16,
                    color: Color(0xFFF59E0B),
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'PENDING ACTIONS',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.4,
                    ),
                  ),
                  if (totalPending > 0) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF59E0B).withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '$totalPending',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFD97706),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              TextButton(
                onPressed: () => _goToTab(EncounterTab.orders),
                child: const Text(
                  'Open Orders →',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const Divider(height: 16),
          if (totalPending == 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'No pending clinical actions',
                style: TextStyle(
                  fontSize: 12,
                  fontStyle: FontStyle.italic,
                  color: Colors.grey[500],
                ),
              ),
            )
          else
            Column(
              children: pendingItems
                  .take(6)
                  .map(
                    (item) => _buildPendingItemRow(
                      context,
                      title: item['title']!,
                      category: item['category']!,
                      priority: item['priority']!,
                    ),
                  )
                  .toList(),
            ),
        ],
      ),
    );
  }

  Widget _buildPendingItemRow(
    BuildContext context, {
    required String title,
    required String category,
    required String priority,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              category,
              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFFF59E0B).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(4),
            ),
            child: const Text(
              'Pending',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.bold,
                color: Color(0xFFD97706),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showAddDiagnosisDialog(
    BuildContext context,
    Patient patient,
    ClinicalService encounter,
    AuthController authCtrl,
    PatientController patientCtrl, {
    EncounterDiagnosisDisplayItem? existingItem,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final nameCtrl = TextEditingController(
      text: existingItem?.diagnosisName ?? '',
    );
    final icdCtrl = TextEditingController(text: existingItem?.icd10Code ?? '');
    final notesCtrl = TextEditingController(text: existingItem?.notes ?? '');

    DiagnosisStatus selectedStatus =
        existingItem?.status ?? DiagnosisStatus.working;
    DiagnosisPriority selectedPriority =
        existingItem?.priority ?? DiagnosisPriority.primary;

    final currentUser = authCtrl.user.value;
    final staffId = currentUser?.uid ?? 'STAFF-001';
    final authorName = currentUser?.name ?? 'Medical Staff';
    final authorRole = currentUser?.role.displayName ?? 'Clinician';

    showDialog(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF8B5CF6).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      LucideIcons.stethoscope,
                      color: Color(0xFF8B5CF6),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    existingItem != null
                        ? 'Edit Diagnosis'
                        : 'Add New Diagnosis',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 500,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              LucideIcons.user,
                              size: 14,
                              color: Color(0xFF64748B),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Clinician Staff ID: $staffId ($authorName)',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: nameCtrl,
                        decoration: InputDecoration(
                          labelText: 'Diagnosis Name *',
                          hintText: 'e.g. Acute Appendicitis, Hypertension...',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          prefixIcon: const Icon(
                            LucideIcons.activity,
                            size: 18,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: icdCtrl,
                        decoration: InputDecoration(
                          labelText: 'ICD-10 Code (Optional)',
                          hintText: 'e.g. K35.8, I10...',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          prefixIcon: const Icon(
                            LucideIcons.fileCode,
                            size: 18,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<DiagnosisStatus>(
                              initialValue: selectedStatus,
                              decoration: InputDecoration(
                                labelText: 'Status',
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              items: DiagnosisStatus.values.map((s) {
                                return DropdownMenuItem(
                                  value: s,
                                  child: Text(s.displayName),
                                );
                              }).toList(),
                              onChanged: (val) {
                                if (val != null) {
                                  setDialogState(() => selectedStatus = val);
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: DropdownButtonFormField<DiagnosisPriority>(
                              initialValue: selectedPriority,
                              decoration: InputDecoration(
                                labelText: 'Priority',
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              items: DiagnosisPriority.values.map((p) {
                                return DropdownMenuItem(
                                  value: p,
                                  child: Text(p.displayName),
                                );
                              }).toList(),

                              onChanged: (val) {
                                if (val != null) {
                                  setDialogState(() => selectedPriority = val);
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: notesCtrl,
                        maxLines: 3,
                        decoration: InputDecoration(
                          labelText: 'Clinical Notes / Description (Optional)',
                          hintText:
                              'Add clinical justification or supporting observations...',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton.icon(
                  icon: const Icon(LucideIcons.check, size: 16),
                  label: Text(
                    existingItem != null
                        ? 'Update Diagnosis'
                        : 'Save Diagnosis',
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF8B5CF6),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                  ),
                  onPressed: () async {
                    final name = nameCtrl.text.trim();
                    if (name.isEmpty) {
                      AppToast.snackbar(
                        'Error',
                        'Diagnosis Name is required',
                        snackPosition: SnackPosition.BOTTOM,
                      );
                      return;
                    }

                    final diagData = DiagnosisData(
                      diagnosisName: name,
                      icd10Code: icdCtrl.text.trim().isEmpty
                          ? null
                          : icdCtrl.text.trim(),
                      status: selectedStatus,
                      priority: selectedPriority,
                      notes: notesCtrl.text.trim().isEmpty
                          ? null
                          : notesCtrl.text.trim(),
                    );

                    if (existingItem != null &&
                        existingItem.sourceEntry != null &&
                        existingItem.sourceEntryType ==
                            ClinicalEntryType.diagnosis) {
                      final updatedEntry = existingItem.sourceEntry!.copyWith(
                        diagnosis: diagData,
                        updatedAt: DateTime.now(),
                        version: existingItem.sourceEntry!.version + 1,
                        editHistory: [
                          ...existingItem.sourceEntry!.editHistory,
                          existingItem.sourceEntry!,
                        ],
                      );
                      Navigator.of(dialogCtx).pop();
                      await patientCtrl.updateClinicalEntry(updatedEntry);
                    } else if (existingItem != null &&
                        existingItem.sourceEntry == null) {
                      Navigator.of(dialogCtx).pop();
                    } else {
                      final entry = ClinicalEntry(
                        id:
                            existingItem?.sourceEntryId ??
                            'diag_${DateTime.now().millisecondsSinceEpoch}',
                        encounterId: encounter.id,
                        patientId: patient.id,
                        type: ClinicalEntryType.diagnosis,
                        authorId: staffId,
                        authorName: authorName,
                        authorRole: authorRole,
                        createdAt: existingItem?.addedAt ?? DateTime.now(),
                        diagnosis: diagData,
                      );

                      Navigator.of(dialogCtx).pop();
                      if (existingItem != null) {
                        await patientCtrl.updateClinicalEntry(entry);
                      } else {
                        await patientCtrl.addClinicalEntry(entry);
                      }
                    }
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildArrivalInfoCard(
    BuildContext context,
    ClinicalService encounter,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final referral = encounter.referralSource;
    final mode = encounter.arrivalMode;
    final mobility = encounter.arrivalMobility;
    final accompanied = encounter.accompaniedBy;

    final hasInfo =
        (referral != null && referral.isNotEmpty) ||
        (mode != null && mode.isNotEmpty) ||
        (mobility != null && mobility.isNotEmpty) ||
        (accompanied != null && accompanied.isNotEmpty);

    return InkWell(
      onTap: () => _showEditArrivalInfoDialog(context, encounter),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: const Color(0xFF3B82F6).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                LucideIcons.truck,
                size: 16,
                color: Color(0xFF3B82F6),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              'Arrival:',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 12,
                color: isDark
                    ? const Color(0xFFF1F5F9)
                    : const Color(0xFF1E293B),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: hasInfo
                  ? SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      child: Row(
                        children: [
                          if (referral != null && referral.isNotEmpty) ...[
                            _buildArrivalChip(
                              context,
                              LucideIcons.mapPin,
                              'Referral',
                              referral,
                              const Color(0xFF3B82F6),
                            ),
                            const SizedBox(width: 6),
                          ],
                          if (mode != null && mode.isNotEmpty) ...[
                            _buildArrivalChip(
                              context,
                              LucideIcons.ambulance,
                              'Mode',
                              mode,
                              const Color(0xFF0D9488),
                            ),
                            const SizedBox(width: 6),
                          ],
                          if (mobility != null && mobility.isNotEmpty) ...[
                            _buildArrivalChip(
                              context,
                              LucideIcons.userCheck,
                              'Mobility',
                              mobility,
                              const Color(0xFF8B5CF6),
                            ),
                            const SizedBox(width: 6),
                          ],
                          if (accompanied != null &&
                              accompanied.isNotEmpty) ...[
                            _buildArrivalChip(
                              context,
                              LucideIcons.users,
                              'Accompanied',
                              accompanied,
                              const Color(0xFFE11D48),
                            ),
                          ],
                        ],
                      ),
                    )
                  : Text(
                      'No arrival data logged — Click to specify',
                      style: TextStyle(
                        fontSize: 12,
                        fontStyle: FontStyle.italic,
                        color: isDark ? Colors.grey[400] : Colors.grey[600],
                      ),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
            ),
            const SizedBox(width: 8),
            Icon(
              LucideIcons.pencil,
              size: 14,
              color: isDark ? Colors.grey[400] : Colors.grey[600],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildArrivalChip(
    BuildContext context,
    IconData icon,
    String label,
    String value,
    Color color,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.18 : 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            '$label: ',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.grey[400] : Colors.grey[600],
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 120),
            child: Text(
              value,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.white : Colors.grey[900],
              ),
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
            ),
          ),
        ],
      ),
    );
  }

  void _showEditArrivalInfoDialog(
    BuildContext context,
    ClinicalService encounter,
  ) {
    const List<Map<String, dynamic>> referralSources = [
      {'label': 'Home', 'icon': LucideIcons.house},
      {'label': 'Self-referred', 'icon': LucideIcons.user},
      {'label': 'Primary Care Clinic', 'icon': LucideIcons.building2},
      {'label': 'Outpatient Clinic', 'icon': LucideIcons.stethoscope},
      {'label': 'Other Hospital', 'icon': LucideIcons.hospital},
      {'label': 'Other', 'icon': LucideIcons.ellipsis},
    ];

    const List<Map<String, dynamic>> arrivalModes = [
      {'label': 'Walk-in', 'icon': LucideIcons.footprints},
      {'label': 'Private Vehicle', 'icon': LucideIcons.car},
      {'label': 'Ambulance', 'icon': LucideIcons.ambulance},
      {'label': 'Wheelchair Transport', 'icon': LucideIcons.accessibility},
      {'label': 'Police Vehicle', 'icon': LucideIcons.shieldCheck},
      {'label': 'Other', 'icon': LucideIcons.ellipsis},
    ];

    const List<Map<String, dynamic>> arrivalMobilities = [
      {'label': 'Walking independently', 'icon': LucideIcons.userCheck},
      {'label': 'Walking with assistance', 'icon': LucideIcons.hand},
      {'label': 'Wheelchair', 'icon': LucideIcons.accessibility},
      {'label': 'Stretcher', 'icon': LucideIcons.bed},
      {'label': 'Carried by Family', 'icon': LucideIcons.users},
      {'label': 'Carried by EMS', 'icon': LucideIcons.cross},
      {'label': 'Spine Board', 'icon': LucideIcons.square},
      {'label': 'Scoop Stretcher', 'icon': LucideIcons.layers},
      {'label': 'Bed Transfer', 'icon': LucideIcons.bedDouble},
      {'label': 'Other', 'icon': LucideIcons.ellipsis},
    ];

    const List<Map<String, dynamic>> accompaniedByOptions = [
      {'label': 'Alone', 'icon': LucideIcons.user},
      {'label': 'Family / Relative', 'icon': LucideIcons.users},
      {'label': 'Friends / Neighbor', 'icon': LucideIcons.userPlus},
      {'label': 'Police / Security', 'icon': LucideIcons.shieldCheck},
      {'label': 'EMS / Paramedics', 'icon': LucideIcons.ambulance},
      {'label': 'Bystander / Good Samaritan', 'icon': LucideIcons.heart},
      {'label': 'Other', 'icon': LucideIcons.ellipsis},
    ];

    final referralDetailsCtrl = TextEditingController();
    final modeDetailsCtrl = TextEditingController();
    final mobilityDetailsCtrl = TextEditingController();
    final accompaniedDetailsCtrl = TextEditingController();

    String parseSelection(
      String? raw,
      List<Map<String, dynamic>> options,
      TextEditingController detailsCtrl,
    ) {
      if (raw == null || raw.isEmpty) return '';
      final match = options.firstWhereOrNull((opt) => opt['label'] == raw);
      if (match != null) return raw;
      if (raw.startsWith('Other: ')) {
        detailsCtrl.text = raw.substring('Other: '.length);
        return 'Other';
      }
      if (raw.startsWith('Referred from ')) {
        detailsCtrl.text = raw.substring('Referred from '.length);
        return 'Other Hospital';
      }
      detailsCtrl.text = raw;
      return 'Other';
    }

    String? selectedReferral = parseSelection(
      encounter.referralSource,
      referralSources,
      referralDetailsCtrl,
    );
    String? selectedMode = parseSelection(
      encounter.arrivalMode,
      arrivalModes,
      modeDetailsCtrl,
    );
    String? selectedMobility = parseSelection(
      encounter.arrivalMobility,
      arrivalMobilities,
      mobilityDetailsCtrl,
    );
    String? selectedAccompanied = parseSelection(
      encounter.accompaniedBy,
      accompaniedByOptions,
      accompaniedDetailsCtrl,
    );

    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF3B82F6).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(
                      LucideIcons.truck,
                      color: Color(0xFF3B82F6),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Text('Edit Arrival Information'),
                ],
              ),
              content: SingleChildScrollView(
                child: SizedBox(
                  width: 520,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 1. Referral Source
                      Text(
                        '1. Referral Source (Where patient is arriving from)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isDark
                              ? Colors.grey[300]
                              : const Color(0xFF475569),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: referralSources.map((item) {
                          final String label = item['label'] as String;
                          final IconData icon = item['icon'] as IconData;
                          final isSelected = selectedReferral == label;
                          return ChoiceChip(
                            label: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  icon,
                                  size: 13,
                                  color: isSelected
                                      ? Colors.white
                                      : (isDark
                                            ? Colors.grey[400]
                                            : const Color(0xFF64748B)),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  label,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: isSelected
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                    color: isSelected
                                        ? Colors.white
                                        : (isDark
                                              ? Colors.grey[200]
                                              : Colors.grey[800]),
                                  ),
                                ),
                              ],
                            ),
                            selected: isSelected,
                            selectedColor: const Color(0xFF3B82F6),
                            backgroundColor: isDark
                                ? const Color(0xFF1E293B)
                                : const Color(0xFFF1F5F9),
                            side: BorderSide(
                              color: isSelected
                                  ? const Color(0xFF2563EB)
                                  : (isDark
                                        ? const Color(0xFF334155)
                                        : const Color(0xFFCBD5E1)),
                            ),
                            onSelected: (selected) {
                              if (selected)
                                setState(() => selectedReferral = label);
                            },
                          );
                        }).toList(),
                      ),
                      if (selectedReferral == 'Other Hospital' ||
                          selectedReferral == 'Other') ...[
                        const SizedBox(height: 8),
                        TextFormField(
                          controller: referralDetailsCtrl,
                          decoration: InputDecoration(
                            labelText: selectedReferral == 'Other Hospital'
                                ? 'Specify Hospital Name *'
                                : 'Specify Referral Details *',
                            hintText: selectedReferral == 'Other Hospital'
                                ? 'e.g. Al-Shifa Hospital / Nasser Hospital'
                                : 'Enter details...',
                            prefixIcon: const Icon(
                              LucideIcons.hospital,
                              size: 16,
                            ),
                            isDense: true,
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),

                      // 2. Mode of Arrival
                      Text(
                        '2. Mode of Arrival (Transport vehicle/method used)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isDark
                              ? Colors.grey[300]
                              : const Color(0xFF475569),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: arrivalModes.map((item) {
                          final String label = item['label'] as String;
                          final IconData icon = item['icon'] as IconData;
                          final isSelected = selectedMode == label;
                          return ChoiceChip(
                            label: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  icon,
                                  size: 13,
                                  color: isSelected
                                      ? Colors.white
                                      : (isDark
                                            ? Colors.grey[400]
                                            : const Color(0xFF64748B)),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  label,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: isSelected
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                    color: isSelected
                                        ? Colors.white
                                        : (isDark
                                              ? Colors.grey[200]
                                              : Colors.grey[800]),
                                  ),
                                ),
                              ],
                            ),
                            selected: isSelected,
                            selectedColor: const Color(0xFF0D9488),
                            backgroundColor: isDark
                                ? const Color(0xFF1E293B)
                                : const Color(0xFFF1F5F9),
                            side: BorderSide(
                              color: isSelected
                                  ? const Color(0xFF0F766E)
                                  : (isDark
                                        ? const Color(0xFF334155)
                                        : const Color(0xFFCBD5E1)),
                            ),
                            onSelected: (selected) {
                              if (selected)
                                setState(() => selectedMode = label);
                            },
                          );
                        }).toList(),
                      ),
                      if (selectedMode == 'Other') ...[
                        const SizedBox(height: 8),
                        TextFormField(
                          controller: modeDetailsCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Specify Mode of Arrival Details *',
                            hintText: 'e.g. Helicopter / Boat / Scooter',
                            prefixIcon: Icon(LucideIcons.truck, size: 16),
                            isDense: true,
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),

                      // 3. Arrival Mobility
                      Text(
                        '3. Arrival Mobility (Physical status upon entry)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isDark
                              ? Colors.grey[300]
                              : const Color(0xFF475569),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: arrivalMobilities.map((item) {
                          final String label = item['label'] as String;
                          final IconData icon = item['icon'] as IconData;
                          final isSelected = selectedMobility == label;
                          return ChoiceChip(
                            label: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  icon,
                                  size: 13,
                                  color: isSelected
                                      ? Colors.white
                                      : (isDark
                                            ? Colors.grey[400]
                                            : const Color(0xFF64748B)),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  label,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: isSelected
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                    color: isSelected
                                        ? Colors.white
                                        : (isDark
                                              ? Colors.grey[200]
                                              : Colors.grey[800]),
                                  ),
                                ),
                              ],
                            ),
                            selected: isSelected,
                            selectedColor: const Color(0xFF8B5CF6),
                            backgroundColor: isDark
                                ? const Color(0xFF1E293B)
                                : const Color(0xFFF1F5F9),
                            side: BorderSide(
                              color: isSelected
                                  ? const Color(0xFF7C3AED)
                                  : (isDark
                                        ? const Color(0xFF334155)
                                        : const Color(0xFFCBD5E1)),
                            ),
                            onSelected: (selected) {
                              if (selected)
                                setState(() => selectedMobility = label);
                            },
                          );
                        }).toList(),
                      ),
                      if (selectedMobility == 'Other') ...[
                        const SizedBox(height: 8),
                        TextFormField(
                          controller: mobilityDetailsCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Specify Mobility Details *',
                            hintText: 'e.g. Immobile / Support device',
                            prefixIcon: Icon(LucideIcons.activity, size: 16),
                            isDense: true,
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),

                      // 4. Accompanied By
                      Text(
                        '4. Accompanied By',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isDark
                              ? Colors.grey[300]
                              : const Color(0xFF475569),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: accompaniedByOptions.map((item) {
                          final String label = item['label'] as String;
                          final IconData icon = item['icon'] as IconData;
                          final isSelected = selectedAccompanied == label;
                          return ChoiceChip(
                            label: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  icon,
                                  size: 13,
                                  color: isSelected
                                      ? Colors.white
                                      : (isDark
                                            ? Colors.grey[400]
                                            : const Color(0xFF64748B)),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  label,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: isSelected
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                    color: isSelected
                                        ? Colors.white
                                        : (isDark
                                              ? Colors.grey[200]
                                              : Colors.grey[800]),
                                  ),
                                ),
                              ],
                            ),
                            selected: isSelected,
                            selectedColor: const Color(0xFFE11D48),
                            backgroundColor: isDark
                                ? const Color(0xFF1E293B)
                                : const Color(0xFFF1F5F9),
                            side: BorderSide(
                              color: isSelected
                                  ? const Color(0xFFBE123C)
                                  : (isDark
                                        ? const Color(0xFF334155)
                                        : const Color(0xFFCBD5E1)),
                            ),
                            onSelected: (selected) {
                              if (selected)
                                setState(() => selectedAccompanied = label);
                            },
                          );
                        }).toList(),
                      ),
                      if (selectedAccompanied == 'Other') ...[
                        const SizedBox(height: 8),
                        TextFormField(
                          controller: accompaniedDetailsCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Specify Accompanied Details *',
                            hintText: 'e.g. Neighbor / Bystander',
                            prefixIcon: Icon(LucideIcons.users, size: 16),
                            isDense: true,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton.icon(
                  icon: const Icon(LucideIcons.check, size: 16),
                  label: const Text('Save Arrival Info'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF3B82F6),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () async {
                    String? computeVal(
                      String? selected,
                      TextEditingController details,
                    ) {
                      if (selected == null || selected.isEmpty) return null;
                      if (selected == 'Other' &&
                          details.text.trim().isNotEmpty) {
                        return 'Other: ${details.text.trim()}';
                      }
                      if (selected == 'Other Hospital' &&
                          details.text.trim().isNotEmpty) {
                        return 'Referred from ${details.text.trim()}';
                      }
                      return selected;
                    }

                    final updatedEncounter = encounter.copyWith(
                      referralSource: computeVal(
                        selectedReferral,
                        referralDetailsCtrl,
                      ),
                      arrivalMode: computeVal(selectedMode, modeDetailsCtrl),
                      arrivalMobility: computeVal(
                        selectedMobility,
                        mobilityDetailsCtrl,
                      ),
                      accompaniedBy: computeVal(
                        selectedAccompanied,
                        accompaniedDetailsCtrl,
                      ),
                    );

                    final patientCtrl = Get.find<PatientController>();
                    await patientCtrl.updateEncounter(updatedEncounter);

                    if (dialogCtx.mounted) {
                      Navigator.pop(dialogCtx);
                    }
                    AppToast.snackbar(
                      'Arrival Info Saved',
                      'Encounter arrival information updated successfully.',
                      snackPosition: SnackPosition.BOTTOM,
                    );
                  },
                ),
              ],
            );
          },
        );
      },
    );
  }

  // --- HELPER: ACTIVE SPECIALTY MODULES (WARD ROUND SUMMARY) ---
  Widget _buildActiveSpecialtyLensesSection(
    BuildContext context,
    Patient patient,
    ClinicalService encounter,
    PatientController patientCtrl,
  ) {
    final modules = patientCtrl.modulesFor(encounter, patient);
    if (modules.isEmpty) return const SizedBox.shrink();

    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.sparkles, size: 16, color: Color(0xFF0D9488)),
              const SizedBox(width: 8),
              const Text(
                'Active Specialty Care Modules',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${modules.length} Active',
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0D9488),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            children: modules.map((mod) {
              return _buildModuleLensCard(mod, isDark);
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildModuleLensCard(ClinicalModule mod, bool isDark) {
    final def = mod.definition;
    return Container(
      width: 280,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: def.accent.withValues(alpha: isDark ? 0.12 : 0.05),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: def.accent.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(def.icon, size: 16, color: def.accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  def.displayName,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: def.accent,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (def.tab != null)
                TextButton(
                  key: ValueKey('open-${mod.name}-tab-btn'),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    visualDensity: VisualDensity.compact,
                    foregroundColor: def.accent,
                  ),
                  onPressed: () => _goToTab(def.tab!),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Open Tab', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                      SizedBox(width: 2),
                      Icon(LucideIcons.arrowRight, size: 12),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            def.description,
            style: TextStyle(fontSize: 11, color: isDark ? Colors.grey[300] : Colors.grey[700]),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
