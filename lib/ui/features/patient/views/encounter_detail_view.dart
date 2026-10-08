import 'package:flutter/material.dart';
import '../widgets/encounter/timeline/encounter_order_timeline_cards.dart' show EncounterLabResults;
import '../../../../app/theme/app_theme.dart';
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
import '../controllers/encounter_tab_memory.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../dashboard/controllers/dashboard_controller.dart';
import '../widgets/diagnosis_management_widget.dart';
import '../widgets/clinical_action_center_widget.dart';
import '../../../../data/models/clinical_plan_model.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/lab_models.dart';
import '../../../../data/models/standing_order_schedule.dart';
import '../widgets/charts/charts_tab_widget.dart';
import '../../workspace/widgets/patient_scope.dart';
import '../../../../app/routes/app_links.dart';
import '../../../../app/routes/app_routes.dart';
import '../../../../data/models/clinical_module.dart';
import '../widgets/clinical_module_page.dart';
import '../widgets/encounter/encounter_module_bar.dart';
import '../../mci/widgets/mci_encounter_resuscitation_tab.dart';
import '../../mci/widgets/mci_encounter_orders_disposition_tab.dart';
import '../models/encounter_timeline_models.dart';
import '../widgets/encounter/encounter_detail_shared.dart';
import '../widgets/encounter/encounter_medications_tab.dart';
import '../widgets/encounter/encounter_hero_header.dart';
import '../widgets/encounter/encounter_timeline_events.dart';
import '../widgets/encounter/timeline/encounter_timeline_tab.dart';
import '../widgets/encounter/notes/encounter_draft_panel.dart';
import '../widgets/encounter/notes/encounter_notes_tab.dart';
import '../widgets/encounter/overview/encounter_overview_tab.dart';
import '../widgets/encounter/disposition/encounter_disposition_tab.dart';
import '../widgets/encounter/closed_encounter_banner.dart';
import '../../workspace/widgets/workspace_back.dart';

class EncounterDetailView extends StatefulWidget {
  final String? encounterId;

  /// The tab the location names. The URL owns it: picking a tab rewrites the
  /// location, and a new location moves the tab.
  final ChartTab tab;

  const EncounterDetailView({
    super.key,
    this.encounterId,
    this.tab = const ChartTab(EncounterTab.overview),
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

  /// The encounter's structured lab results, for the Orders tab to flag
  /// values beside their orders. Bound here with the rest; only that tab
  /// listens, so there is a live query only while it is on screen.
  late Stream<List<LabResult>> _labResultsStream;

  /// The same results for the Timeline's lab cards to flag their values.
  /// Its own query: a stream here may be listened to only once.
  late Stream<List<LabResult>> _timelineLabResultsStream;

  /// Each time a standing order on the encounter was carried out, for the
  /// Orders tab to say when each is next due. Only that tab listens.
  late Stream<List<StandingOrderCheck>> _standingChecksStream;

  /// When vitals were last taken on [encounterId], from the session the
  /// chart bound them on; null before any, or when that session holds
  /// another encounter's.
  DateTime? _lastVitalsAt(PatientSessionController session, String encounterId) {
    // Read first, so an Obx around this always has the list to watch.
    final vitals = session.selectedEncounterVitals.toList();
    if (session.boundVitalsEncounterId != encounterId) return null;
    DateTime? latest;
    for (final v in vitals) {
      if (latest == null || v.timestamp.isAfter(latest)) latest = v.timestamp;
    }
    return latest;
  }

  void _bindChartStreams(PatientController patientCtrl, String encounterId) {
    if (_streamsEncounterId == encounterId) return;
    _streamsEncounterId = encounterId;
    final db = patientCtrl.patientRepo.db;
    _plansStream = db.getPlansForEncounterStream(encounterId);
    _actionsStream = db.getActionsForEncounterStream(encounterId);
    _marStream = db.getMedicationAdministrationsForEncounterStream(encounterId);
    _labResultsStream = db.getLabResultsForEncounterStream(encounterId);
    _timelineLabResultsStream = db.getLabResultsForEncounterStream(encounterId);
    _standingChecksStream = db.getStandingOrderChecksForEncounterStream(encounterId);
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

  /// Feeds the encounter's entries to the draft workspace until the note it
  /// was writing comes back. See EncounterDraftWorkspace.restoreFrom.
  Worker? _draftRestoreWorker;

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
  /// The invariant every reader depends on: the fixed eight come first, and
  /// every conditional tab after them. Break it and the enum index and the
  /// screen index stop agreeing, which is why nothing may use the former.
  List<ChartTab> _visibleTabs = [
    for (final t in EncounterTab.values.take(8)) ChartTab(t),
  ];
  bool? _userMciModeOverride;

  /// The tab this chart was last left on, to go to once it is on screen.
  ///
  /// Set once, when the location named no tab; cleared as soon as the tab is
  /// among the visible ones. A module tab (maternity, burns) is visible only
  /// after the encounter resolves, so the move can wait a build or two.
  ChartTab? _pendingRestoreTab;
  bool _restoreChecked = false;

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
    if (encId != null) EncounterTabMemory.save(encId, selected);
    final link = AppLinks.encounterChartTab(
      encId,
      selected,
      mci: state.uri.path.startsWith('/mci-portal'),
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
  /// reach here; [ClinicalModulePage] holds the one switch from module to
  /// page, which the OPD screen opens too.
  Widget _buildModuleTab(
    ClinicalModule module,
    Patient patient,
    ClinicalService encounter,
  ) => ClinicalModulePage(
    module: module,
    patient: patient,
    encounter: encounter,
  );

  /// The module tab whose "not on this chart" notice was dismissed. Keyed by
  /// tab, so following another module's link still explains itself.
  ChartTab? _dismissedModuleNotice;

  /// [body] with [notice] above it. Always the same Column, so the tabs are
  /// not torn down and rebuilt when the notice comes or goes.
  Widget _withModuleNotice(
    Widget? notice,
    Widget body, {
    ClinicalService? closed,
  }) => Column(
        children: [
          if (closed != null) ClosedEncounterBanner(encounter: closed),
          ?notice,
          Expanded(key: const ValueKey('chart-tabs'), child: body),
        ],
      );

  /// Moves to [tab] by its position on screen, not its enum index: the tabs
  /// after the fixed eight come and go, so the two are not the same number.
  /// Silently does nothing when the tab is not on screen - a module tab can
  /// be detached while something still holds a jump to it.
  void _goToTab(EncounterTab tab) => _goToChartTab(ChartTab(tab));

  void _goToChartTab(ChartTab tab) {
    final index = _visibleTabs.indexOf(tab);
    if (index < 0 || index == _tabController.index) return;
    _tabController.animateTo(index);
  }

  void _ensureTabController(List<ChartTab> tabs) {
    final restore = _pendingRestoreTab;
    if (restore != null && tabs.contains(restore)) {
      _pendingRestoreTab = null;
      // After this build: moving the controller rewrites the location, and
      // that is not something to do from inside a build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _goToChartTab(restore);
      });
    }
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

    // A location that names no tab lands on Overview; go instead to the tab
    // this chart was last left on, once. A location that names a tab is
    // obeyed as it is.
    if (!_restoreChecked && targetId != null && targetId.isNotEmpty) {
      _restoreChecked = true;
      if (routerState.pathParameters['tab'] == null &&
          widget.tab.tab == EncounterTab.overview) {
        final remembered = EncounterTabMemory.load(targetId);
        if (remembered != null && remembered.tab != EncounterTab.overview) {
          _pendingRestoreTab = remembered;
        }
      }
    }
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
      session.bindEncounterCheckpointResponses(targetId);
      session.bindEncounterConsents(targetId);
      // The draft workspace is created here, outside any Obx, so the build
      // below only looks it up. It opens nothing until a note is started —
      // or until the entries stream delivers the note this encounter was
      // writing when the chart was last open, which it then reopens.
      final workspace = session.draftWorkspace(targetId);
      _draftRestoreWorker?.dispose();
      final screenWidth = MediaQuery.sizeOf(context).width;
      _draftRestoreWorker = ever(
        session.selectedEncounterClinicalEntries,
        (List<ClinicalEntry> entries) =>
            workspace.restoreFrom(entries, screenWidth: screenWidth),
      );
      // The list may already hold it. After this frame: opening a draft
      // rebuilds widgets outside this subtree, which a dependency change
      // must not do directly.
      final current = session.selectedEncounterClinicalEntries.toList();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) workspace.restoreFrom(current, screenWidth: screenWidth);
      });

      final dashCtrl = Get.isRegistered<DashboardController>()
          ? Get.find<DashboardController>()
          : Get.put(DashboardController(), permanent: true);
      dashCtrl.requireEncounter(targetId);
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

        session.medications.bindEncounter(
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
    _draftRestoreWorker?.dispose();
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

  /// The tab bar under the app bar: 38 at 100% text, growing with the 13pt
  /// labels so they are not clipped at large text sizes.
  static double _tabBarHeight(BuildContext context) =>
      AppDimensions.forText(context, 38, fontSize: 13);

  Widget _buildCompactTab(IconData icon, String text) {
    return Tab(
      height: _tabBarHeight(context),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [Icon(icon, size: 15), const SizedBox(width: 6), Text(text)],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final patientCtrl = Get.find<PatientController>();
    final authCtrl = Get.find<AuthController>();
    final mayEditEncounter = authCtrl.can(AppPermissions.editEncounter);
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
      // The timeline (and Recent Activity) is built from the chart's vitals
      // inside the StreamBuilders below, which this Obx does not see into.
      // Read them here so they are not missing until something else
      // rebuilds the chart.
      PatientScope.sessionOrFocused(context).selectedEncounterVitals.length;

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
              onPressed: () => context.goBack(fallback: '/dashboard'),
            ),
          ),
          body: const Center(child: CircularProgressIndicator()),
        );
      }
      final activePatient = patient;
      // A closed visit is read-only whoever is looking: every tab below
      // takes this, and the database refuses what gets past it.
      final canEdit = mayEditEncounter && !encounter.isClosed;
      final surgeryCtrl = Get.find<SurgeryController>();

      final accentColor = encounterAccentColor(encounter);

      _bindChartStreams(patientCtrl, encounter.id);

      // The note being written on this encounter, if any, and where its
      // composer shows. Owned by the patient's session so it survives this
      // State being rebuilt on a tab switch. An idempotent lookup: the
      // workspace was created when the streams were bound.
      final draftWorkspace = PatientScope.sessionOrFocused(
        context,
      ).draftWorkspace(encounter.id);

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

                  // One list, read three times below - the TabBar's tabs and
                  // the TabBarView's children must stay in lockstep with what
                  // the controller was built for.
                  final modules = patientCtrl.modulesFor(
                    encounter,
                    activePatient,
                  );
                  // Every module has a page: a built-in one, or the
                  // composed page an administrator's module gets.
                  final moduleTabs = [
                    for (final m in modules) ChartTab.forModule(m),
                  ];

                  final isMciEncounter =
                      encounter.mciIncidentId != null ||
                      (encounter.casualtyTag != null &&
                          encounter.casualtyTag!.trim().isNotEmpty) ||
                      activePatient.isUnidentified;
                  final isDeepLinkedToOtherTab =
                      widget.tab.tab != EncounterTab.overview &&
                      widget.tab.tab != EncounterTab.orders;
                  final showMciMode =
                      isMciEncounter &&
                      (_userMciModeOverride ?? !isDeepLinkedToOtherTab);

                  if (showMciMode) {
                    _ensureTabController(const [
                      ChartTab(EncounterTab.overview),
                      ChartTab(EncounterTab.orders),
                    ]);
                  } else {
                    _ensureTabController([
                      // Disposition always: it used to appear only once a
                      // disposition order existed, shifting every module
                      // tab along and moving a clinician's place.
                      for (final t in EncounterTab.values.take(8)) ChartTab(t),
                      ...moduleTabs,
                    ]);
                  }

                  // A link to a module's tab on a chart without that
                  // module lands on Overview; say so rather than leave the
                  // reader wondering. Not while the encounter's line is
                  // still loading: its modules are not known yet.
                  final requestedModule = showMciMode
                      ? null
                      : widget.tab.pageModule;
                  final linesKnown = encounter.serviceLineId == null ||
                      patientCtrl.serviceLineById(encounter.serviceLineId) !=
                          null;
                  final missingModule = requestedModule != null &&
                          linesKnown &&
                          !modules.contains(requestedModule) &&
                          _dismissedModuleNotice != widget.tab
                      ? requestedModule
                      : null;

                  final screenWidth = MediaQuery.sizeOf(context).width;

                  // The draft composer floats over the whole chart — app
                  // bar, tab strip and every tab, MCI rapid mode included —
                  // or takes a column beside it. Either way a note started
                  // here is still there after switching tabs or modes.
                  return EncounterDraftHost(
                    workspace: draftWorkspace,
                    // In MCI rapid mode there is no Notes tab to dock into;
                    // a docked draft would be unreachable.
                    canDock: _visibleTabs.contains(
                      const ChartTab(EncounterTab.notes),
                    ),
                    onDock: () => _goToTab(EncounterTab.notes),
                    child: Scaffold(
                      resizeToAvoidBottomInset: true,
                      backgroundColor: isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF8FAFC),
                      appBar: AppBar(
                        // Three rows of 8.5-14.5pt text: 62 at 100%, plus
                        // what those rows gain at the user's text size.
                        toolbarHeight: AppDimensions.forText(context, 62, fontSize: 11, lines: 3),
                        titleSpacing: 0,
                        leading: IconButton(
                          icon: const Icon(LucideIcons.arrowLeft),
                          // Back to where the chart was opened from; the
                          // fallback is for a chart reached by a link or a
                          // restart, which was opened from nothing.
                          onPressed: () => context.goBack(
                            fallback: encounter.mciIncidentId != null
                                ? Routes.MCI_PORTAL
                                : encounter.type == ServiceType.er
                                ? Routes.ER_PORTAL
                                // Nothing below reaches a null patient: the
                                // builder returns the spinner above until
                                // both the encounter and the patient have
                                // resolved.
                                : AppLinks.patient(patient.id),
                          ),
                        ),
                        title: EncounterAppBarTitle(
                          patient: activePatient,
                          encounter: encounter,
                          accentColor: accentColor,
                          canEdit: canEdit,
                          actions: actions,
                          onOpenPatientProfile: () => _navigateToPatientProfile(
                            context,
                            activePatient,
                            encounter,
                          ),
                        ),
                        centerTitle: false,
                        elevation: 0,
                        actions: [
                          if (isMciEncounter)
                            Container(
                              margin: const EdgeInsets.only(right: 6),
                              child: Tooltip(
                                message: showMciMode
                                    ? 'Switch to comprehensive inpatient chart with all tabs'
                                    : 'Switch to rapid 2-tab trauma resuscitation mode',
                                child: showMciMode
                                    ? OutlinedButton.icon(
                                        icon: const Icon(
                                          LucideIcons.fileSpreadsheet,
                                          size: 13,
                                        ),
                                        label: Text(
                                          screenWidth > 720
                                              ? 'Full Chart'
                                              : 'Chart',
                                        ),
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
                                            horizontal: 8,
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
                                          size: 13,
                                        ),
                                        label: Text(
                                          screenWidth > 720
                                              ? 'MCI Rapid Mode (2 Tabs)'
                                              : 'MCI Rapid',
                                        ),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: const Color(
                                            0xFFDC2626,
                                          ),
                                          foregroundColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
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
                              margin: const EdgeInsets.only(right: 6),
                              child: ElevatedButton.icon(
                                key: const ValueKey('return-to-er-canvas-btn'),
                                icon: const Icon(
                                  LucideIcons.activity,
                                  size: 13,
                                ),
                                label: Text(
                                  screenWidth > 720
                                      ? 'ER Action Canvas'
                                      : 'ER Canvas',
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFFDC2626),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 6,
                                  ),
                                ),
                                onPressed: () => context.go(
                                  AppLinks.encounter(encounter.id),
                                ),
                              ),
                            ),
                          if (encounter.type == ServiceType.opd)
                            Container(
                              margin: const EdgeInsets.only(right: 6),
                              child: ElevatedButton.icon(
                                key: const ValueKey('return-to-opd-canvas-btn'),
                                icon: const Icon(
                                  LucideIcons.stethoscope,
                                  size: 13,
                                ),
                                label: Text(
                                  screenWidth > 720
                                      ? 'OPD SOAP Canvas'
                                      : 'OPD Canvas',
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF0D9488),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 6,
                                  ),
                                ),
                                onPressed: () => context.go(
                                  AppLinks.encounter(encounter.id),
                                ),
                              ),
                            ),
                          if (!isFromPatientProfile)
                            Container(
                              margin: const EdgeInsets.only(right: 6),
                              child: Tooltip(
                                message: 'View Patient Profile',
                                child: screenWidth > 850
                                    ? TextButton.icon(
                                        onPressed: () =>
                                            _navigateToPatientProfile(
                                              context,
                                              activePatient,
                                              encounter,
                                            ),
                                        icon: const Icon(
                                          LucideIcons.userCheck,
                                          size: 15,
                                        ),
                                        label: const Text('Patient Profile'),
                                        style: TextButton.styleFrom(
                                          foregroundColor: accentColor,
                                          backgroundColor: accentColor
                                              .withValues(alpha: 0.1),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 6,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              20,
                                            ),
                                          ),
                                        ),
                                      )
                                    : IconButton(
                                        icon: const Icon(
                                          LucideIcons.userCheck,
                                          size: 17,
                                        ),
                                        tooltip: 'Patient Profile',
                                        style: IconButton.styleFrom(
                                          foregroundColor: accentColor,
                                          backgroundColor: accentColor
                                              .withValues(alpha: 0.1),
                                        ),
                                        onPressed: () =>
                                            _navigateToPatientProfile(
                                              context,
                                              activePatient,
                                              encounter,
                                            ),
                                      ),
                              ),
                            ),
                          if (canEdit)
                            Container(
                              margin: const EdgeInsets.only(right: 12),
                              child: IconButton(
                                icon: const Icon(LucideIcons.pencil, size: 17),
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
                        bottom: PreferredSize(
                          preferredSize: Size.fromHeight(_tabBarHeight(context)),
                          child: Container(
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
                            child: Row(
                              children: [
                                Expanded(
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
                                    indicatorWeight: 2.5,
                                    labelStyle: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                    ),
                                    tabs: showMciMode
                                        ? [
                                            _buildCompactTab(
                                              LucideIcons.activity,
                                              'Assessment & Resuscitation',
                                            ),
                                            _buildCompactTab(
                                              LucideIcons.clipboardList,
                                              'Orders & Fast Disposition',
                                            ),
                                          ]
                                        : [
                                            _buildCompactTab(
                                              LucideIcons.layoutDashboard,
                                              'Overview',
                                            ),
                                            _buildCompactTab(
                                              LucideIcons.history,
                                              'Timeline',
                                            ),
                                            _buildCompactTab(
                                              LucideIcons.fileText,
                                              'Notes',
                                            ),
                                            _buildCompactTab(
                                              LucideIcons.chartLine,
                                              'Charts',
                                            ),
                                            _buildCompactTab(
                                              LucideIcons.pill,
                                              'Medications',
                                            ),
                                            _buildCompactTab(
                                              LucideIcons.stethoscope,
                                              'Diagnoses',
                                            ),
                                            _buildCompactTab(
                                              LucideIcons.clipboardList,
                                              'Orders & Plan',
                                            ),
                                            _buildCompactTab(
                                              LucideIcons.share2,
                                              'Disposition / Referral',
                                            ),
                                            for (final m in modules)
                                              _buildCompactTab(
                                                m.definition.icon,
                                                m.definition.displayName,
                                              ),
                                          ],
                                  ),
                                ),
                                // A hidden draft's way back on screen.
                                DraftRestoreChip(workspace: draftWorkspace),
                                const SizedBox(width: 8),
                              ],
                            ),
                          ),
                        ),
                      ),
                      body: _withModuleNotice(
                        closed: encounter.isClosed ? encounter : null,
                        missingModule == null
                            ? null
                            : ModuleNotOnChartBanner(
                                module: missingModule,
                                encounter: encounter,
                                patient: activePatient,
                                canEdit: canEdit,
                                onAdd: () => patientCtrl.setEncounterModules(
                                  encounter,
                                  [...modules, missingModule],
                                  patient: activePatient,
                                ),
                                onDismiss: () => setState(
                                  () => _dismissedModuleNotice = widget.tab,
                                ),
                              ),
                        TabBarView(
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
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 8,
                                  ),
                                  child: Center(
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 1400,
                                      ),
                                      child: StreamBuilder<List<LabResult>>(
                                        stream: _timelineLabResultsStream,
                                        builder: (context, labSnap) =>
                                            EncounterLabResults(
                                              results: labSnap.data ?? const [],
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
                                  ),
                                ),

                                // TAB 2: NOTES TAB (DEDICATED DOCUMENTATION WORKSPACE)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 8,
                                  ),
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
                                        workspace: draftWorkspace,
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
                                // No width cap: the 24-hour grid is wider
                                // than any screen, so every pixel is an hour
                                // less to scroll.
                                Padding(
                                  padding: const EdgeInsets.all(AppSpacing.sm),
                                  child: EncounterMedicationsTab(
                                    patient: activePatient,
                                    encounter: encounter,
                                    canEdit: canEdit,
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
                                //
                                // No page scroll: the tab scrolls itself and
                                // builds its rows as they come into view. A
                                // scroll view around it built every order at
                                // once. Its padding and width cap ride in.
                                //
                                // The chart's own plans and orders: the tab
                                // used to query both again.
                                StreamBuilder<List<LabResult>>(
                                  stream: _labResultsStream,
                                  builder: (context, labResults) =>
                                      StreamBuilder<List<StandingOrderCheck>>(
                                    stream: _standingChecksStream,
                                    // The session's vitals are this
                                    // encounter's: a vitals entry is a
                                    // vital-signs order carried out.
                                    builder: (context, checks) {
                                      Widget centre(DateTime? lastVitalsAt) =>
                                          ClinicalActionCenterWidget(
                                            encounterId: encounter.id,
                                            patient: activePatient,
                                            encounter: encounter,
                                            plans: plansSnapshot.hasData
                                                ? plans
                                                : null,
                                            actions: actionsSnapshot.hasData
                                                ? actions
                                                : null,
                                            labResults:
                                                labResults.data ?? const [],
                                            standingChecks:
                                                checks.data ?? const [],
                                            lastVitalsAt: lastVitalsAt,
                                            // A failed stream is said,
                                            // not spun on or dropped.
                                            ordersError: actionsSnapshot.error ??
                                                plansSnapshot.error,
                                            labResultsError: labResults.error,
                                            standingChecksError: checks.error,
                                            padding: const EdgeInsets.all(16),
                                            maxContentWidth: 1400,
                                          );
                                      final session = _boundSession;
                                      if (session == null) return centre(null);
                                      return Obx(
                                        () => centre(
                                          _lastVitalsAt(session, encounter.id),
                                        ),
                                      );
                                    },
                                  ),
                                ),

                                // TAB 7: DISPOSITION / REFERRAL TAB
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

                                // MODULE TABS: one per attached module.
                                for (final m in modules)
                                  _buildModuleTab(
                                    m,
                                    activePatient,
                                    encounter,
                                  ),
                              ],
                      ),
                      ),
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
      readOnly: encounter.isClosed,
    );
  }
}
