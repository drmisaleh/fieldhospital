import 'package:get/get.dart';
import 'package:fieldhospital/ui/features/common/widgets/app_toast.dart';

import '../../../../app/routes/app_router.dart';
import '../../../../app/routes/app_links.dart';
import '../../../../app/routes/app_routes.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/patient.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../dashboard/controllers/dashboard_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../patient/controllers/patient_session_registry.dart';
import '../../surgery/controllers/surgery_controller.dart';
import '../models/portal_tab_memory.dart';
import '../models/workspace_portal.dart';
import '../models/workspace_tab.dart';
import 'workspace_tab_memory.dart';

/// Owns the set of records the clinician currently has open.
///
/// Tabs are *derived from the router location* rather than opened explicitly by
/// each navigation call site — see [syncLocation]. That keeps the strip correct
/// for deep links, browser back, and the 85 existing `context.go`/`context.push`
/// calls without touching any of them.
///
/// Stage 2 of `docs/patient-tabs-design.md`: tabs render, switch, close and
/// reorder, but the per-patient data they show still comes from the single
/// [PatientController]. Isolating that is Stage 3.
class TabsController extends GetxController {
  /// How the controller navigates. Injectable so tab bookkeeping can be tested
  /// without standing up a router.
  final void Function(String location) _navigate;

  /// Shows a tab again: its location, with the router extra it carried
  /// ([WorkspaceTab.extra]).
  final void Function(String location, Object? extra) _navigateTo;

  /// Called when a new chart cannot be opened because every tab is pinned or
  /// holds unsaved work. Injectable, and kept out of the controller body so tab
  /// bookkeeping stays testable without a widget tree.
  final void Function(String title, String message) _notify;

  /// Points the chart-session registry at the focused patient, and disposes a
  /// chart's session when its tab closes. Injected so tab bookkeeping stays
  /// testable without standing up the registry.
  final void Function(String? patientId) _focusSession;
  final void Function(String patientId) _releaseSession;

  /// Whether a chart holds in-progress form input. Consulted before evicting
  /// or closing, so a half-written note is never discarded silently.
  final bool Function(String patientId) _hasUnsavedWork;

  /// Whether the signed-in user holds a permission. Asked of portal tabs when
  /// the badge changes hands, so the next user is not shown a portal they
  /// cannot open.
  final bool Function(String permission) _can;

  TabsController({
    void Function(String location)? navigate,
    void Function(String location, Object? extra)? navigateTo,
    void Function(String title, String message)? notify,
    void Function(String? patientId)? focusSession,
    void Function(String patientId)? releaseSession,
    bool Function(String patientId)? hasUnsavedWork,
    bool Function(String permission)? can,
    this.rememberTabs = true,
  }) // Lazy on purpose: a direct `AppRouter.router.go` tear-off would build
    // the router while InitialBinding is still registering dependencies.
    : _navigate = navigate ?? ((location) => AppRouter.router.go(location)),
       _navigateTo =
           navigateTo ??
           (navigate != null
               ? (location, _) => navigate(location)
               : (location, extra) =>
                     AppRouter.router.go(location, extra: extra)),
       _notify = notify ?? AppToast.snackbar,
       _focusSession =
           focusSession ??
           ((patientId) => Get.find<PatientSessionRegistry>().focus(patientId)),
       _releaseSession =
           releaseSession ??
           ((patientId) =>
               Get.find<PatientSessionRegistry>().release(patientId)),
       _hasUnsavedWork =
           hasUnsavedWork ??
           ((patientId) =>
               Get.find<PatientSessionRegistry>().hasUnsavedDrafts(patientId)),
       _can =
           can ??
           ((permission) =>
               !Get.isRegistered<AuthController>() ||
               Get.find<AuthController>().can(permission));

  /// Open tabs, in strip order: portals first, then charts and records. The
  /// two groups never interleave.
  final RxList<WorkspaceTab> tabs = <WorkspaceTab>[].obs;

  /// Id of the focused tab, or null while a section with no tab (dashboard,
  /// patient directory, settings) is showing. Tabs stay open in that case.
  final RxnString activeId = RxnString();

  /// Whether the open charts are kept on the device and put back after a
  /// restart. On by default; a test that wants a bare strip turns it off.
  final bool rememberTabs;

  /// The memory has been consulted once, on the first location the shell
  /// showed. Restoring is not something to do twice.
  bool _restored = false;

  /// Putting the remembered tabs back, which opens them from nothing.
  bool _restoring = false;

  /// Patient the currently routed screen belongs to, and the location that
  /// answer was computed for.
  ///
  /// Published as observables written only outside build, so the shell can
  /// scope the page without reading the tab list — reading it there meant
  /// every tab mutation rebuilt the whole routed page.
  ///
  /// The location is published alongside deliberately. This value lags one
  /// frame behind navigation, and a stale answer is not merely useless here:
  /// moving from one patient to another would scope the new screen to the
  /// previous patient for that frame. The shell ignores it unless the
  /// location matches, so the worst case is an empty scope, never a wrong one.
  final RxnString scopePatientId = RxnString();
  final RxnString scopeLocation = RxnString();

  /// Upper bound on concurrently open charts. Each tab will, from Stage 3, hold
  /// its own live Supabase subscriptions, so this cap is a resource limit as
  /// much as a UI one.
  static const int maxTabs = 8;

  /// Upper bound on open portal tabs, counted apart from [maxTabs]: moving
  /// between departments must never push a chart out of the strip.
  static const int maxPortalTabs = 5;

  /// The portal group, at the front of the strip.
  Iterable<WorkspaceTab> get portalTabs =>
      tabs.where((t) => t.kind == TabKind.portal);

  /// Charts and records, after the portals.
  Iterable<WorkspaceTab> get recordTabs =>
      tabs.where((t) => t.kind != TabKind.portal);

  /// Search text and scroll positions per portal tab, by portal key. Kept
  /// in memory only and dropped with the tab; see [PortalTabMemory].
  final Map<String, PortalTabMemory> _portalMemory = {};

  /// The memory of the portal tab keyed [key] ([WorkspacePortal.keyFor]).
  /// Made on first ask: the portal's screen builds a frame before its tab
  /// is created.
  PortalTabMemory portalMemory(String key) =>
      _portalMemory.putIfAbsent(key, PortalTabMemory.new);

  WorkspaceTab? get active =>
      tabs.firstWhereOrNull((t) => t.id == activeId.value);

  bool get hasTabs => tabs.isNotEmpty;

  @override
  void onInit() {
    super.onInit();
    if (rememberTabs) {
      ever(tabs, (_) => _remember());
      ever(activeId, (_) => _remember());
    }
    // Patient records stream in after the first frame, so a tab opened from a
    // deep link is titled 'Patient' until its record arrives. Re-title when it
    // does rather than leaving the strip unlabelled.
    if (Get.isRegistered<PatientController>()) {
      final patientCtrl = Get.find<PatientController>();
      ever(patientCtrl.patients, (_) => _refreshTitles());
      // A chart opened straight onto an encounter does not know its patient
      // until the encounter list arrives. Adopt it when it does, so the tab
      // stops being encounter-keyed and gets a real per-patient session.
      ever(patientCtrl.allEncounters, (_) => _resolveOwners());
      ever(patientCtrl.allLabRequests, (_) => _resolveOwners());
      ever(patientCtrl.allRadiologyRequests, (_) => _resolveOwners());
      // A service line's portal tab is titled with the line's name.
      ever(patientCtrl.serviceLines, (_) => _refreshTitles());
    }
    if (Get.isRegistered<SurgeryController>()) {
      ever(Get.find<SurgeryController>().surgeries, (_) => _resolveOwners());
    }
    // A sign-out passes through "nobody signed in"; a badge switch on a shared
    // device does not, and keeping the charts open is the point of that flow.
    // So this fires only for a real sign-out, whichever path called it.
    if (Get.isRegistered<AuthController>()) {
      ever(Get.find<AuthController>().user, (user) {
        if (user == null) {
          clearForSignOut();
        } else {
          dropForbiddenPortals();
        }
      });
    }
  }

  /// Reconcile the tab set with the location the router is showing.
  ///
  /// Must be called outside the build phase — the workspace shell defers it to
  /// a post-frame callback.
  ///
  /// [extra] is what the router carried there (`GoRouterState.extra`), kept
  /// on the tab so coming back to it rebuilds the same screen.
  void syncLocation(String location, {Object? extra}) {
    // Where the workspace was until now: the opener of a tab this creates.
    final cameFrom = _lastLocation;
    if (!_restored) {
      _restored = true;
      final active = _restoreRemembered();
      // Opened on a workspace screen — the dashboard after a restart — go
      // back to the chart that was in front. Opened on a chart, as a web
      // refresh does, that chart is the one to show and is reconciled below.
      if (active != null && LocationSubject.parse(location).isEmpty) {
        _navigate(active);
        return;
      }
    }
    _publishScope(location);
    final subject = LocationSubject.parse(location);

    // A workspace screen: nothing is focused, but open tabs are untouched.
    if (subject.isEmpty) {
      if (activeId.value != null) {
        activeId.value = null;
        // Nothing focused: the legacy `selected*` shims must read an empty
        // session rather than the last patient looked at.
        _focusSession(null);
      }
      return;
    }

    final index = tabs.indexWhere((t) => t.matches(subject));
    if (index >= 0) {
      final existing = tabs[index];
      final moved = existing.location != location;
      final focusing = activeId.value != existing.id;
      final learnedPatient =
          existing.patientId == null && subject.patientId != null;
      final learnedEncounter =
          existing.encounterId == null && subject.encounterId != null;
      // Reached by a link from another tab or a section - a portal opening a
      // chart that is already open - rather than through the strip. That
      // starts a new trail: back should lead to where the clinician just
      // came from, not through what the tab walked before. Not on the first
      // location of a run, which came from nowhere.
      final arrived = focusing && moved && cameFrom != null;

      // Write only on a real change. This runs from a post-frame callback on
      // every build, so an unconditional write (a fresh lastActiveAt, say)
      // would rebuild the shell, re-fire the callback, and spin forever.
      if (moved || focusing || learnedPatient || learnedEncounter) {
        tabs[index] = existing.copyWith(
          location: location,
          extra: extra,
          history: arrived ? const [] : _historyAfter(existing, location),
          newOpener: arrived,
          openerId: activeId.value,
          openedFrom: cameFrom,
          lastActiveAt: DateTime.now(),
          // A route naming the patient fills in a tab opened on a bare encounter.
          patientId: existing.patientId ?? subject.patientId,
          encounterId: existing.encounterId ?? subject.encounterId,
        );
      }
      if (focusing) {
        activeId.value = existing.id;
        _focusSession(existing.patientId);
        _autoCollapseSidebar(existing);
      } else if (learnedPatient) {
        // The chart just learned which patient it is; point the shims at it.
        _focusSession(subject.patientId);
      }
      return;
    }

    final isPortal = subject.kind == TabKind.portal;
    if (!_makeRoom(portal: isPortal)) {
      // Every tab is pinned or dirty. Focus nothing rather than silently
      // discarding someone's unsaved work.
      if (activeId.value != null) {
        activeId.value = null;
        _focusSession(null);
      }
      _notify(
        isPortal ? 'Too many open portals' : 'Too many open charts',
        isPortal
            ? 'Unpin or close a portal tab to keep this one open.'
            : 'Close a tab before opening another. Tabs with unsaved work '
                  'are never closed automatically.',
      );
      return;
    }

    final tab = _buildTab(
      subject: subject,
      location: location,
      extra: extra,
      // A tab put back after a restart was opened from nothing in this run.
      openerId: _restoring ? null : activeId.value,
      openedFrom: _restoring ? null : cameFrom,
    );
    if (isPortal) {
      tabs.insert(portalTabs.length, tab);
    } else {
      tabs.add(tab);
    }
    activeId.value = tab.id;
    _focusSession(tab.patientId);
    _autoCollapseSidebar(tab);
  }

  /// Focus [tabId] and navigate to the location it was last showing.
  void activate(String tabId) {
    final tab = tabs.firstWhereOrNull((t) => t.id == tabId);
    if (tab == null || activeId.value == tabId) return;
    _update(tabId, (t) => t.copyWith(lastActiveAt: DateTime.now()));
    activeId.value = tabId;
    _focusSession(tab.patientId);
    _navigateTo(tab.location, tab.extra);
    _autoCollapseSidebar(tab);
  }

  /// Close [tabId]. Callers are responsible for confirming when the tab is
  /// [WorkspaceTab.dirty] — this method does not prompt.
  void close(String tabId) {
    final index = tabs.indexWhere((t) => t.id == tabId);
    if (index < 0) return;

    final wasActive = activeId.value == tabId;
    final closed = tabs.removeAt(index);
    _dispose(closed);

    if (!wasActive) return;

    if (tabs.isEmpty) {
      activeId.value = null;
      _focusSession(null);
      _navigate(Routes.PATIENTS);
      return;
    }
    // Focus the neighbour that took its place, matching browser tab behaviour.
    final next = tabs[index.clamp(0, tabs.length - 1)];
    activeId.value = next.id;
    _focusSession(next.patientId);
    _navigateTo(next.location, next.extra);
  }

  /// Close every unpinned chart and record. Portal tabs are where the
  /// clinician works from, not what they opened, and stay.
  void closeAll({bool keepDirty = true}) {
    final removed = recordTabs
        .where((t) => !t.pinned && (!keepDirty || !isDirty(t)))
        .toList();
    tabs.removeWhere(removed.contains);
    for (final tab in removed) {
      _dispose(tab);
    }
    if (tabs.every((t) => t.id != activeId.value)) {
      activeId.value = null;
      _focusSession(null);
      _navigate(Routes.PATIENTS);
    }
  }

  /// Empty the strip because the person who opened these charts has signed
  /// out. Not [closeAll]: that one spares pinned and dirty tabs and routes to
  /// the registry, and neither is right here. The drafts behind a dirty tab
  /// were already destroyed with the session, pinning was the outgoing
  /// user's preference, and the router is on its way to the login screen.
  ///
  /// The on-disk memory of the strip was cleared by the sign-out too; emptying
  /// the live list here is what stops the next tab change from writing the old
  /// set straight back under the new user.
  void clearForSignOut() {
    // First, and whatever the strip holds: a portal shown without a tab (the
    // portal cap full of pinned tabs) still has a memory, and its search box
    // is the outgoing user's.
    _portalMemory.clear();
    if (tabs.isEmpty && activeId.value == null) return;
    final removed = tabs.toList();
    tabs.clear();
    activeId.value = null;
    for (final tab in removed) {
      _dispose(tab);
    }
    _focusSession(null);
  }

  /// Move [tabId] so it ends up at [targetIndex] in the strip.
  ///
  /// Stated as a final position rather than as a pair of before/after indices,
  /// because the drop target knows where the tab should land and should not
  /// have to compensate for the removal. A tab stays in its own group: a
  /// chart dropped on a portal lands first among the charts.
  void moveToIndex(String tabId, int targetIndex) {
    final from = tabs.indexWhere((t) => t.id == tabId);
    if (from < 0) return;
    final portals = portalTabs.length;
    final target = tabs[from].kind == TabKind.portal
        ? targetIndex.clamp(0, portals - 1)
        : targetIndex.clamp(portals, tabs.length - 1);
    if (target == from) return;
    final tab = tabs.removeAt(from);
    tabs.insert(target, tab);
  }

  /// Whether [tab] holds unsaved work — its own flag, or a form draft in its
  /// chart. Drafts are the real source now that forms keep them.
  bool isDirty(WorkspaceTab tab) {
    if (tab.dirty) return true;
    final patientId = tab.patientId;
    return patientId != null && _hasUnsavedWork(patientId);
  }

  /// Close the portal tabs the signed-in user may not open. A badge switch
  /// keeps the strip, which is its purpose, but the portals in it were the
  /// previous user's.
  void dropForbiddenPortals() {
    final forbidden = portalTabs.where((t) {
      final portal = WorkspacePortal.forKey(t.recordId ?? '');
      return portal != null && !portal.openableBy(_can);
    }).toList();
    for (final tab in forbidden) {
      close(tab.id);
    }
  }

  void togglePinned(String tabId) =>
      _update(tabId, (t) => t.copyWith(pinned: !t.pinned));

  /// Flag unsaved work so the tab is protected from eviction and close.
  /// Forms are expected to call this on first edit and clear it on save.
  void setDirty(String tabId, bool dirty) =>
      _update(tabId, (t) => t.copyWith(dirty: dirty));

  /// The in-app back arrow, for the focused tab: a step back through the
  /// tab's own history, then to the tab it was opened from (focused where it
  /// was left, filters and all), or the section it was opened from. Returns
  /// false when none applies, and the screen falls back to its own "up".
  ///
  /// The tab going back stays open, as a browser tab does.
  bool back() {
    final tab = active;
    if (tab == null) return false;
    if (goBackWithin(tab.id)) return true;
    final opener = tabs.firstWhereOrNull((t) => t.id == tab.openerId);
    if (opener != null) {
      activate(opener.id);
      return true;
    }
    // A section, which has no tab to focus. A closed tab is not reopened.
    final from = tab.openedFrom;
    if (from != null && LocationSubject.parse(from).isEmpty) {
      _navigate(from);
      return true;
    }
    return false;
  }

  /// Whether [back] has somewhere to go, without going: false for a tab
  /// opened from nothing (a link, a restart, a closed opener).
  bool get canGoBack {
    final tab = active;
    if (tab == null) return false;
    if (tab.history.isNotEmpty) return true;
    if (tabs.any((t) => t.id == tab.openerId)) return true;
    final from = tab.openedFrom;
    return from != null && LocationSubject.parse(from).isEmpty;
  }

  /// Step back within a tab's own history. Returns false when the tab has none
  /// left, so the caller can fall back to normal router behaviour.
  bool goBackWithin(String tabId) {
    final index = tabs.indexWhere((t) => t.id == tabId);
    if (index < 0) return false;
    final tab = tabs[index];
    if (tab.history.isEmpty) return false;

    final history = [...tab.history];
    final previous = history.removeLast();
    tabs[index] = tab.copyWith(
      location: previous,
      extra: null,
      history: history,
    );
    _navigate(previous);
    return true;
  }

  // --- internals -----------------------------------------------------------

  void _remember() {
    if (!rememberTabs) return;
    final active = tabs.firstWhereOrNull((t) => t.id == activeId.value);
    WorkspaceTabMemory.save(
      WorkspaceTabMemory(
        locations: [for (final t in tabs) _restorable(t)],
        pinned: {
          for (final t in tabs)
            if (t.pinned) _restorable(t),
        },
        active: active == null ? null : _restorable(active),
      ),
    );
  }

  /// Where [tab] goes back to after a restart. The memory keeps locations
  /// only, so a screen that needs its router extra - a form open over the
  /// chart - is put back as the screen it was opened from.
  static String _restorable(WorkspaceTab tab) {
    if (tab.extra == null) return tab.location;
    final patientId = tab.patientId;
    return tab.history.lastOrNull ??
        (patientId != null ? AppLinks.patient(patientId) : tab.location);
  }

  /// Put back the charts that were open, in order, pinned as they were, and
  /// return the location of the one that was in front, or null if nothing
  /// was kept. Only for an empty strip: a strip with tabs is already live.
  String? _restoreRemembered() {
    if (!rememberTabs || tabs.isNotEmpty) return null;
    final memory = WorkspaceTabMemory.load();
    if (memory.isEmpty) return null;
    _restoring = true;
    try {
      for (final location in memory.locations) {
        syncLocation(location);
        if (memory.pinned.contains(location)) {
          // Not the last tab: a portal goes in ahead of the charts.
          final tab = tabs.firstWhereOrNull((t) => t.location == location);
          if (tab != null && !tab.pinned) togglePinned(tab.id);
        }
      }
    } finally {
      _restoring = false;
    }
    final active = memory.active;
    if (active != null) {
      final tab = tabs.firstWhereOrNull((t) => t.location == active);
      if (tab != null) {
        activeId.value = tab.id;
        _focusSession(tab.patientId);
      }
      return active;
    }
    return tabs.isEmpty ? null : tabs.last.location;
  }

  /// Release what a closed tab owned: a portal's memory, or the chart session
  /// and its Supabase subscriptions. The session is kept while another tab
  /// still shows the same patient.
  void _dispose(WorkspaceTab tab) {
    if (tab.kind == TabKind.portal) _portalMemory.remove(tab.recordId);
    final patientId = tab.patientId;
    if (patientId == null) return;
    if (tabs.any((t) => t.patientId == patientId)) return;
    _releaseSession(patientId);
  }

  /// [tab]'s history once it moves to [location].
  List<String> _historyAfter(WorkspaceTab tab, String location) {
    // A portal's moves are its filters changing, written into the URL as
    // they change; none is a step back.
    if (location == tab.location || tab.kind == TabKind.portal) {
      return tab.history;
    }
    // Leaving a screen its location cannot rebuild (WorkspaceTab.extra): a
    // form pushed over the chart. It is no step to walk back into - Back
    // would reopen it blank - and closing it onto the screen it was opened
    // from is a step back, not forward.
    if (tab.extra != null) {
      return tab.history.lastOrNull == location
          ? tab.history.sublist(0, tab.history.length - 1)
          : tab.history;
    }
    // Another view of the same screen - a chart tab, a plan form section -
    // changes where this workspace tab returns to, but is not a step to walk
    // back through.
    return AppLinks.screenOf(tab.location) != AppLinks.screenOf(location)
        ? [...tab.history, tab.location]
        : tab.history;
  }

  void _update(String tabId, WorkspaceTab Function(WorkspaceTab) change) {
    final index = tabs.indexWhere((t) => t.id == tabId);
    if (index < 0) return;
    tabs[index] = change(tabs[index]);
  }

  int _handleSeed = 0;

  WorkspaceTab _buildTab({
    required LocationSubject subject,
    required String location,
    Object? extra,
    String? openerId,
    String? openedFrom,
  }) {
    // An encounter or record route still names a patient, indirectly.
    // Resolving it now means the tab gets a real session rather than sharing
    // the detached one.
    if (subject.patientId == null) {
      final patientId = subject.kind.isChart
          ? (subject.encounterId == null
                ? null
                : _patientForEncounter(subject.encounterId!))
          : _patientForRecord(subject);
      if (patientId != null) {
        subject = LocationSubject(
          patientId: patientId,
          encounterId: subject.encounterId,
          recordId: subject.recordId,
          kind: subject.kind,
        );
      }
    }
    final label = _labelFor(subject);
    return WorkspaceTab(
      // Opaque handle; the clinical ids live in their own fields.
      id: 'tab-${DateTime.now().microsecondsSinceEpoch}-${_handleSeed++}',
      patientId: subject.patientId,
      encounterId: subject.encounterId,
      kind: subject.kind,
      recordId: subject.recordId,
      location: location,
      extra: extra,
      openerId: openerId,
      openedFrom: openedFrom,
      title: label.$1,
      subtitle: label.$2,
      lastActiveAt: DateTime.now(),
    );
  }

  /// (title, subtitle) for a subject, best-effort from whatever is loaded.
  /// [_refreshTitles] fills in the rest once the corpus arrives.
  (String, String?) _labelFor(LocationSubject subject) {
    final patientName = _patientName(subject.patientId);

    switch (subject.kind) {
      case TabKind.portal:
        return _portalLabel(subject.recordId ?? '');
      case TabKind.surgery:
        final surgery = _surgery(subject.recordId);
        return (
          patientName ?? 'Dossier',
          surgery?.procedureName ?? 'Surgical dossier',
        );
      case TabKind.labRequest:
        final request = _labRequest(subject.recordId);
        final tests = request?.tests ?? const <String>[];
        return (
          patientName ?? 'Lab request',
          tests.isEmpty ? 'Laboratory' : tests.join(', '),
        );
      case TabKind.radiologyRequest:
        final request = _radiologyRequest(subject.recordId);
        return (
          patientName ?? 'Imaging request',
          request == null
              ? 'Radiology'
              : '${request.modality} · ${request.bodySite}',
        );
      case TabKind.patient:
      case TabKind.encounter:
        if (subject.patientId == null) return ('Encounter', null);
        final patient = _patient(subject.patientId!);
        if (patient == null) return ('Patient', null);
        final who = '${patient.age}y ${patient.gender.symbol}';
        if (subject.kind == TabKind.patient) return (patient.name, 'Profile · $who');
        final visit = _visitKind(subject.encounterId);
        return (patient.name, visit == null ? who : '$visit · $who');
    }
  }

  /// (title, subtitle) for a portal tab. A service line's entry is titled as
  /// the sidebar titles it, "Maternity OPD", once the lines have loaded.
  (String, String?) _portalLabel(String key) {
    final portal = WorkspacePortal.forKey(key);
    if (portal == null) return ('Portal', null);
    final lineId = WorkspacePortal.lineOf(key);
    if (lineId == null || portal.lineLabel == null) {
      return (portal.tabLabel, portal.label);
    }
    final line = Get.isRegistered<PatientController>()
        ? Get.find<PatientController>().serviceLines.firstWhereOrNull(
            (l) => l.id == lineId,
          )
        : null;
    final title = line == null
        ? portal.tabLabel
        : '${line.name} ${portal.lineLabel}';
    return (title, portal.label);
  }

  Patient? _patient(String patientId) => Get.isRegistered<PatientController>()
      ? Get.find<PatientController>().patients.firstWhereOrNull(
          (p) => p.id == patientId,
        )
      : null;

  /// "Admission", "Emergency visit", "Outpatient visit": which of the
  /// patient's visits a chart tab holds.
  String? _visitKind(String? encounterId) {
    if (encounterId == null || !Get.isRegistered<DashboardController>()) return null;
    final e = Get.find<DashboardController>().allEncounters.firstWhereOrNull((e) => e.id == encounterId);
    if (e == null) return null;
    return switch (e.type) {
      ServiceType.admission => e.isDaycare == true ? 'Daycare admission' : 'Admission',
      ServiceType.er => 'Emergency visit',
      ServiceType.opd => 'Outpatient visit',
    };
  }

  String? _patientName(String? patientId) =>
      patientId == null ? null : _patient(patientId)?.name;

  SurgeryActionOrder? _surgery(String? id) =>
      id == null || !Get.isRegistered<SurgeryController>()
      ? null
      : Get.find<SurgeryController>().surgeries.firstWhereOrNull(
          (s) => s.id == id,
        );

  LabActionOrder? _labRequest(String? id) =>
      id == null || !Get.isRegistered<PatientController>()
      ? null
      : Get.find<PatientController>().allLabRequests.firstWhereOrNull(
          (r) => r.id == id,
        );

  RadiologyActionOrder? _radiologyRequest(String? id) =>
      id == null || !Get.isRegistered<PatientController>()
      ? null
      : Get.find<PatientController>().allRadiologyRequests.firstWhereOrNull(
          (r) => r.id == id,
        );

  /// Patient a record belongs to. Every ClinicalAction carries one, so a
  /// dossier tab gets a real session and shares it with that patient's chart.
  String? _patientForRecord(LocationSubject subject) {
    switch (subject.kind) {
      case TabKind.surgery:
        return _surgery(subject.recordId)?.patientId;
      case TabKind.labRequest:
        return _labRequest(subject.recordId)?.patientId;
      case TabKind.radiologyRequest:
        return _radiologyRequest(subject.recordId)?.patientId;
      case TabKind.portal:
        return null;
      case TabKind.patient:
      case TabKind.encounter:
        return subject.patientId;
    }
  }

  /// Patient whose chart [location] belongs to, resolving an encounter route
  /// through the open tab or the shared encounter list. Null for workspace
  /// screens and for encounters whose patient is not known yet.
  String? patientIdForLocation(String location) {
    final subject = LocationSubject.parse(location);
    if (subject.patientId != null) return subject.patientId;
    final tab = tabs.firstWhereOrNull((t) => t.matches(subject));
    if (tab?.patientId != null) return tab!.patientId;
    if (!subject.kind.isChart) return _patientForRecord(subject);
    final encounterId = subject.encounterId;
    return encounterId == null ? null : _patientForEncounter(encounterId);
  }

  /// Patient behind [encounterId], if the shared encounter list knows it.
  String? _patientForEncounter(String encounterId) {
    if (!Get.isRegistered<PatientController>()) return null;
    final found = Get.find<PatientController>().allEncounters
        .firstWhereOrNull((e) => e.id == encounterId)
        ?.patientId;
    // One older than the working set is fetched; the list then changes and
    // the owners are resolved again.
    if (found == null && Get.isRegistered<DashboardController>()) {
      Get.find<DashboardController>().requireEncounter(encounterId);
    }
    return found;
  }

  /// Fill in the patient behind a tab opened on an encounter or a record, once
  /// the list that names it has loaded. Until then such a tab has no session
  /// of its own and reads the shared detached one.
  void _resolveOwners() {
    for (var i = 0; i < tabs.length; i++) {
      final tab = tabs[i];
      if (tab.patientId != null) continue;
      final patientId = tab.kind.isChart
          ? (tab.encounterId == null
                ? null
                : _patientForEncounter(tab.encounterId!))
          : _patientForRecord(
              LocationSubject(kind: tab.kind, recordId: tab.recordId),
            );
      if (patientId == null) continue;
      tabs[i] = tab.copyWith(patientId: patientId);
      if (tab.id == activeId.value) _focusSession(patientId);
    }
    _refreshTitles();
    if (_lastLocation != null) _publishScope(_lastLocation!);
  }

  String? _lastLocation;

  /// Recompute [scopePatientId]. Always called outside build — from
  /// syncLocation's post-frame callback, or when ownership resolves late.
  void _publishScope(String location) {
    _lastLocation = location;
    final patientId = patientIdForLocation(location);
    if (scopeLocation.value != location) scopeLocation.value = location;
    if (scopePatientId.value != patientId) scopePatientId.value = patientId;
  }

  /// Patient to scope [location] to, or null if that is not yet known.
  /// Answers synchronously for a route that names its patient outright, which
  /// is the common case and avoids waiting a frame for the published value.
  String? scopeFor(String location) {
    // Both read unconditionally, before the early return. This runs inside the
    // shell's Obx, and an Obx whose body reads no observable is rejected by
    // Get — answering from the location alone would leave it watching nothing.
    final publishedLocation = scopeLocation.value;
    final publishedPatient = scopePatientId.value;

    final direct = LocationSubject.parse(location).patientId;
    if (direct != null) return direct;
    return publishedLocation == location ? publishedPatient : null;
  }

  void _refreshTitles() {
    for (var i = 0; i < tabs.length; i++) {
      final tab = tabs[i];
      if (tab.patientId == null && tab.recordId == null) continue;
      final label = _labelFor(
        LocationSubject(
          patientId: tab.patientId,
          encounterId: tab.encounterId,
          recordId: tab.recordId,
          kind: tab.kind,
        ),
      );
      if (label.$1 != tab.title || label.$2 != tab.subtitle) {
        tabs[i] = tab.copyWith(title: label.$1, subtitle: label.$2);
      }
    }
  }

  /// Ensure there is room for one more tab in its group, evicting that
  /// group's least recently active tab that is neither pinned nor dirty.
  /// Returns false when none qualifies.
  bool _makeRoom({required bool portal}) {
    final group = (portal ? portalTabs : recordTabs).toList();
    if (group.length < (portal ? maxPortalTabs : maxTabs)) return true;
    final evictable = group.where((t) => !t.pinned && !isDirty(t)).toList()
      ..sort((a, b) => a.lastActiveAt.compareTo(b.lastActiveAt));
    if (evictable.isEmpty) return false;
    final evicted = evictable.first;
    tabs.remove(evicted);
    _dispose(evicted);
    return true;
  }

  /// Put the sidebar away when a chart or record comes to the front. Not for
  /// a portal: a clinician opening one is still moving between departments.
  void _autoCollapseSidebar(WorkspaceTab tab) {
    if (tab.kind == TabKind.portal) return;
    if (Get.isRegistered<DashboardController>()) {
      Get.find<DashboardController>().collapseSidebar();
    }
  }
}
