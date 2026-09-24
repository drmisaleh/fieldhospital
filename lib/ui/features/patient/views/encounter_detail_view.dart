import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_entry.dart';
import '../../surgery/controllers/surgery_controller.dart';
import '../controllers/patient_controller.dart';
import '../controllers/patient_session_controller.dart';
import '../controllers/diagnosis_controller.dart';
import '../controllers/medication_controller.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../dashboard/controllers/dashboard_controller.dart';
import '../widgets/diagnosis_management_widget.dart';
import '../widgets/clinical_action_center_widget.dart';
import '../../../../data/models/clinical_plan_model.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../widgets/charts/charts_tab_widget.dart';
import '../../workspace/widgets/patient_scope.dart';
import '../../../../app/routes/app_links.dart';
import '../../../../app/routes/app_routes.dart';
import '../widgets/maternity/maternity_tab.dart';
import '../widgets/burns_tab.dart';
import '../../../../data/models/clinical_module.dart';
import '../widgets/pathways/stoma_pathway_tab.dart';
import '../widgets/pathways/stump_pathway_tab.dart';
import '../widgets/pathways/physio_pathway_tab.dart';
import '../widgets/pathways/mhpss_pathway_tab.dart';
import '../widgets/trauma_tab.dart';
import '../widgets/pediatrics_tab.dart';
import '../../mci/widgets/mci_encounter_resuscitation_tab.dart';
import '../../mci/widgets/mci_encounter_orders_disposition_tab.dart';
import '../models/encounter_timeline_models.dart';
import '../widgets/encounter/encounter_detail_shared.dart';
import '../widgets/encounter/encounter_medications_tab.dart';
import '../widgets/encounter/encounter_hero_header.dart';
import '../widgets/encounter/encounter_timeline_events.dart';
import '../widgets/encounter/timeline/encounter_timeline_tab.dart';
import '../widgets/encounter/notes/encounter_notes_tab.dart';
import '../widgets/encounter/overview/encounter_overview_tab.dart';
import '../widgets/encounter/disposition/encounter_disposition_tab.dart';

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

  /// The encounter whose streams are bound, and the session they were bound
  /// into.
  ///
  /// The session matters as much as the encounter. A chart opened straight on
  /// an encounter does not know its patient yet, so there is no PatientScope
  /// above it and the first bind goes to whichever chart is focused. The scope
  /// appears once the encounter list resolves the patient — and guarding on
  /// the encounter id alone meant that rebuild returned early, leaving the
  /// notes bound to one session while the tab read another. The tab showed
  /// nothing until a different encounter was opened.
  String? _boundEncounterId;
  PatientSessionController? _boundSession;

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

  /// This encounter and this patient, republished only when their own row
  /// changes.
  ///
  /// The chart used to read `allEncounters` and `patients` inside its own
  /// Obx, to pick one row out of each. That subscribed it to every encounter
  /// and every patient in the hospital: admitting anyone, anywhere, rebuilt
  /// this chart and re-derived its whole timeline. During an MCI that is
  /// continuous, which is exactly when the chart has to stay responsive.
  ///
  /// The lists are watched by [_encounterWorker] and [_patientWorker]
  /// instead. They do the same lookup, off the build path, and write here
  /// only when the row they found differs from the one already published.
  final Rx<ClinicalService?> _encounter = Rx<ClinicalService?>(null);
  final Rx<Patient?> _patient = Rx<Patient?>(null);

  /// What was published last, in full serialised form.
  ///
  /// ClinicalService and Patient define no `==`, and both lists are rebuilt
  /// from the wire on every emission, so neither identity nor equality can
  /// answer "did this row change". Comparing `toMap()` can, and is complete
  /// by construction: no field the chart shows can change without changing
  /// the map. A hand-listed set of fields would be cheaper and would
  /// eventually go stale against a field someone adds later - and on a
  /// chart a stale read is a clinical problem, not a cosmetic one.
  String? _encounterSignature;
  String? _patientSignature;

  Worker? _encounterWorker;
  Worker? _patientWorker;

  /// The route's answer to which chart this is, resolved when dependencies
  /// change and reused by the workers, which have no context to re-read it.
  String? _targetEncounterId;
  ClinicalService? _staticEncounter;
  Patient? _fallbackPatient;

  @override
  void initState() {
    super.initState();
    _tabController = _newTabController();

    final dashCtrl = Get.isRegistered<DashboardController>()
        ? Get.find<DashboardController>()
        : Get.put(DashboardController(), permanent: true);
    final patientCtrl = Get.find<PatientController>();

    // Both lists feed one resolution: the encounter names the patient.
    _encounterWorker = ever(
      dashCtrl.allEncounters,
      (_) => _resolveChartSubject(),
    );
    _patientWorker = ever(patientCtrl.patients, (_) => _resolveChartSubject());
  }

  /// Finds this chart's encounter and patient in the hospital-wide lists and
  /// publishes them only if either has changed.
  ///
  /// Runs on every emission of either list, so it stays one lookup and two
  /// string compares. What it replaced, on every one of those emissions, was
  /// a full rebuild of the chart and a re-derivation of its timeline.
  void _resolveChartSubject() {
    if (!mounted) return;

    final dashCtrl = Get.isRegistered<DashboardController>()
        ? Get.find<DashboardController>()
        : Get.put(DashboardController(), permanent: true);
    final patientCtrl = Get.find<PatientController>();

    final encounter =
        (_targetEncounterId != null
            ? dashCtrl.allEncounters.firstWhereOrNull(
                (e) => e.id == _targetEncounterId,
              )
            : null) ??
        _staticEncounter;

    final targetPatientId = encounter?.patientId ?? _fallbackPatient?.id;
    final patient =
        (targetPatientId != null
            ? patientCtrl.patients.firstWhereOrNull(
                (p) => p.id == targetPatientId,
              )
            : null) ??
        _fallbackPatient;

    final encounterSignature = encounter?.toMap().toString();
    if (encounterSignature != _encounterSignature) {
      _encounterSignature = encounterSignature;
      _encounter.value = encounter;
    }

    final patientSignature = patient?.toMap().toString();
    if (patientSignature != _patientSignature) {
      _patientSignature = patientSignature;
      _patient.value = patient;
    }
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
  /// The invariant every reader depends on: the fixed seven come first, and
  /// every conditional tab after them. Break it and the enum index and the
  /// screen index stop agreeing, which is why nothing may use the former.
  List<EncounterTab> _visibleTabs = EncounterTab.values.take(7).toList();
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
    // The same State being pointed at a different chart. The route usually
    // changes with it, which would reach didChangeDependencies anyway, but
    // the encounter the workers resolve against is not something to leave
    // to that: a stale one shows the wrong patient's chart.
    if (widget.encounterId != oldWidget.encounterId) {
      _checkAndBindStreams();
    }
  }

  /// The page a module's tab shows. Only modules whose definition names a tab
  /// reach here, so anything without one is a bug rather than a blank page -
  /// but return an empty box rather than throwing in a clinician's face.
  Widget _buildModuleTab(
    ClinicalModule module,
    Patient patient,
    ClinicalService encounter,
  ) {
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
    final changed =
        tabs.length != _visibleTabs.length ||
        Iterable<int>.generate(
          tabs.length,
        ).any((i) => tabs[i] != _visibleTabs[i]);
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

    // What the workers resolve against. They run outside the widget tree and
    // cannot read the route themselves.
    _targetEncounterId = targetId;
    _staticEncounter = staticEncounter;
    _fallbackPatient = args?['patient'] as Patient?;
    // The lists are usually already populated by the time a chart opens, and
    // no emission is owed to us; resolve once here so the first frame has
    // its encounter.
    _resolveChartSubject();

    final session = PatientScope.sessionOrFocused(context);

    if (targetId != null &&
        targetId.isNotEmpty &&
        (_boundEncounterId != targetId || !identical(_boundSession, session))) {
      _boundEncounterId = targetId;
      _boundSession = session;
      session.bindEncounterClinicalEntries(targetId);
      session.bindEncounterVitals(targetId);
      session.bindEncounterFluidRecords(targetId);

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
    _encounterWorker?.dispose();
    _patientWorker?.dispose();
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

    // The chart has one location now, and it is not under `/patients`, so
    // only an explicit hand-off says the clinician came from the profile.
    final bool isFromPatientProfile = args?['isFromPatientProfile'] == true;

    return Obx(() {
      // Two reads, and nothing hospital-wide among them. _resolveChartSubject
      // did the looking up; this rebuilds only when what it found changed.
      final encounter = _encounter.value;
      final patient = _patient.value;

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

      final accentColor = encounterAccentColor(encounter);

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
                      buildEncounterTimelineEvents(
                        context,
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
                  final modules = patientCtrl.modulesFor(
                    encounter,
                    activePatient,
                  );
                  final moduleTabs = [
                    for (final m in modules)
                      if (m.definition.tab != null) m.definition.tab!,
                  ];

                  final isMciEncounter =
                      encounter.mciIncidentId != null ||
                      (encounter.casualtyTag != null &&
                          encounter.casualtyTag!.trim().isNotEmpty) ||
                      activePatient.isUnidentified;
                  final isDeepLinkedToOtherTab =
                      widget.tab != EncounterTab.overview &&
                      widget.tab != EncounterTab.orders;
                  final showMciMode =
                      isMciEncounter &&
                      (_userMciModeOverride ?? !isDeepLinkedToOtherTab);

                  if (showMciMode) {
                    _ensureTabController([
                      EncounterTab.overview,
                      EncounterTab.orders,
                    ]);
                  } else {
                    _ensureTabController([
                      ...EncounterTab.values.take(7),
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
                          } else {
                            // Nothing below reaches a null patient: the
                            // builder returns the spinner above until both
                            // the encounter and the patient have resolved.
                            context.go(AppLinks.patient(patient.id));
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
                                      label: const Text(
                                        'MCI Rapid Mode (2 Tabs)',
                                      ),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: const Color(
                                          0xFFDC2626,
                                        ),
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
                              icon: const Icon(
                                LucideIcons.stethoscope,
                                size: 14,
                              ),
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
                          child: EncounterHeroHeader(
                            patient: activePatient,
                            encounter: encounter,
                            accentColor: accentColor,
                            canEdit: canEdit,
                            onOpenPatientProfile: () =>
                                _navigateToPatientProfile(
                                  context,
                                  activePatient,
                                  encounter,
                                ),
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
                                      icon: Icon(
                                        LucideIcons.fileText,
                                        size: 18,
                                      ),
                                      text: 'Notes',
                                    ),
                                    const Tab(
                                      icon: Icon(
                                        LucideIcons.chartLine,
                                        size: 18,
                                      ),
                                      text: 'Charts',
                                    ),
                                    const Tab(
                                      icon: Icon(LucideIcons.pill, size: 18),
                                      text: 'Medications',
                                    ),
                                    const Tab(
                                      icon: Icon(
                                        LucideIcons.stethoscope,
                                        size: 18,
                                      ),
                                      text: 'Diagnoses',
                                    ),
                                    const Tab(
                                      icon: Icon(
                                        LucideIcons.clipboardList,
                                        size: 18,
                                      ),
                                      text: 'Orders & Plan',
                                    ),
                                    if (hasDispositionAction)
                                      const Tab(
                                        icon: Icon(
                                          LucideIcons.share2,
                                          size: 18,
                                        ),
                                        text: 'Disposition / Referral',
                                      ),
                                    for (final m in modules)
                                      if (m.definition.tab != null)
                                        Tab(
                                          icon: Icon(
                                            m.definition.icon,
                                            size: 18,
                                          ),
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
                                    //
                                    // Scrolls itself, like the timeline below and
                                    // for a related reason: while it is being
                                    // rearranged it floats a Done control over
                                    // the viewport, and a control positioned
                                    // inside a page-level scroll view anchors to
                                    // the end of the content instead — reachable
                                    // only by scrolling to the bottom, which is
                                    // the opposite of the point.
                                    EncounterOverviewTab(
                                      patient: activePatient,
                                      encounter: encounter,
                                      canEdit: canEdit,
                                      patientCtrl: patientCtrl,
                                      authCtrl: authCtrl,
                                      timelineEvents: timelineEvents,
                                      onGoToTab: _goToTab,
                                      actions: actions,
                                      plans: plans,
                                    ),

                                    // TAB 1: TIMELINE TAB
                                    //
                                    // The only tab that scrolls itself. Its feed is
                                    // built on demand, which a page-level scroll
                                    // view would defeat by asking for every event's
                                    // height at once.
                                    Padding(
                                      padding: const EdgeInsets.all(16),
                                      child: Center(
                                        child: ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            maxWidth: 1400,
                                          ),
                                          child: EncounterTimelineTab(
                                            patient: activePatient,
                                            encounter: encounter,
                                            events: timelineEvents,
                                            canEdit: canEdit,
                                            patientCtrl: patientCtrl,
                                            authCtrl: authCtrl,
                                            onGoToTab: _goToTab,
                                          ),
                                        ),
                                      ),
                                    ),

                                    // TAB 2: NOTES TAB (DEDICATED DOCUMENTATION WORKSPACE)
                                    Padding(
                                      padding: const EdgeInsets.all(16),
                                      child: Center(
                                        child: ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            maxWidth: 1400,
                                          ),
                                          child: EncounterNotesTab(
                                            patient: activePatient,
                                            encounter: encounter,
                                            canEdit: canEdit,
                                            patientCtrl: patientCtrl,
                                            authCtrl: authCtrl,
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
                                    //
                                    // No page scroll: the chart inside fills its box
                                    // and scrolls itself, and a scroll view around
                                    // that one would swallow every drag over it.
                                    Padding(
                                      padding: const EdgeInsets.all(16),
                                      child: Center(
                                        child: ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            maxWidth: 1400,
                                          ),
                                          child: EncounterMedicationsTab(
                                            patient: activePatient,
                                            encounter: encounter,
                                            canEdit: canEdit,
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
                                          child:
                                              _buildEncounterDiagnosesSection(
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
                                            child: EncounterDispositionTab(
                                              activePatient: activePatient,
                                              encounter: encounter,
                                              canEdit: canEdit,
                                              patientCtrl: patientCtrl,
                                              authCtrl: authCtrl,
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
                                        _buildModuleTab(
                                          m,
                                          activePatient,
                                          encounter,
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
        },
      );
    });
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
    final activeDiagNames = PatientScope.sessionOrFocused(context)
        .selectedEncounterClinicalEntries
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
}
