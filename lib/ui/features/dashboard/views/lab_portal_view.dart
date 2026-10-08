import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../controllers/dashboard_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../../../app/routes/app_links.dart';
import '../../../../app/routes/app_routes.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/lab_draw_schedule.dart';
import '../../../../data/models/lab_models.dart';
import '../../../../data/models/lab_worklist.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/services/database_service.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../bloodbank/widgets/blood_group_dialog.dart';
import '../../common/widgets/app_tab_bar.dart';
import '../widgets/lab_batch_entry.dart';
import '../widgets/lab_bench_sheet_dialog.dart';
import '../widgets/lab_catalog_panel.dart';
import '../widgets/lab_completed_list.dart';
import '../widgets/lab_quick_result_dialog.dart';
import '../widgets/lab_reject_specimen_dialog.dart';
import '../widgets/lab_request_card.dart';
import '../widgets/lab_requests_toolbar.dart';
import '../../workspace/widgets/remembers_portal_view.dart';
import '../../../design_system/design_system.dart';

enum LabPortalMode { requests, batchEntry, catalog }

/// The laboratory portal: the requests worklist, batch entry and the test
/// catalog.
///
/// The Requests tab is two lists, open and completed, narrowed by one
/// toolbar ([LabRequestsToolbar]). It used to be one list scoped by a date
/// picker and four KPI tiles that doubled as filters, so a finished result
/// could only be found by knowing the day its test had been ordered.
class LabPortalTab extends StatefulWidget {
  const LabPortalTab({super.key});

  @override
  State<LabPortalTab> createState() => _LabPortalTabState();
}

class _LabPortalTabState extends State<LabPortalTab>
    with RemembersPortalView {
  final DashboardController dashCtrl = Get.find<DashboardController>();
  final PatientController patientCtrl = Get.find<PatientController>();

  LabPortalMode currentMode = LabPortalMode.requests;
  LabWorklistQuery _q = const LabWorklistQuery();
  final TextEditingController _searchCtrl = TextEditingController();
  bool _urlSynced = false;

  /// The time the worklist is judged at, moved on every minute: a 06:00 draw
  /// comes onto the bench at 05:30, and a wait becomes too long, without
  /// waiting for some other change to rebuild the list.
  DateTime _now = DateTime.now();
  Timer? _tick;

  /// The hospital's offset from UTC (hospital_settings.time_zone), for
  /// "Today" and "Yesterday"; the device's until it has loaded.
  Duration? _offset;

  /// The latest results of every order on the worklist that has some, by
  /// order: one query for them all, opened again only when the set of
  /// orders changes (never from build).
  final RxMap<String, List<LabResult>> _results = <String, List<LabResult>>{}.obs;
  StreamSubscription<List<LabResult>>? _resultsSub;
  Worker? _resultsWorker;
  Set<String> _resultIds = const {};

  void _bindResults() {
    final weekAgo = DateTime.now().subtract(const Duration(days: 7));
    final ids = {
      for (final r in dashCtrl.allLabRequests)
        if (LabRequestCard.wantsResults(r) &&
            (!r.isCompleted || (r.completedAt ?? r.updatedAt).isAfter(weekAgo)))
          r.id,
    };
    if (ids.length == _resultIds.length && ids.containsAll(_resultIds)) return;
    _resultIds = ids;
    _resultsSub?.cancel();
    if (ids.isEmpty) {
      _results.clear();
      return;
    }
    _resultsSub = Get.find<DatabaseService>().getLabResultsForActionsStream(ids.toList()).listen(
      (rows) {
        final byOrder = <String, List<LabResult>>{};
        for (final r in rows) {
          byOrder.putIfAbsent(r.actionId, () => []).add(r);
        }
        _results.assignAll({
          for (final e in byOrder.entries) e.key: LabResult.latestFor(e.key, e.value),
        });
      },
      onError: (Object e) => debugPrint('Lab portal: results stream error: $e'),
    );
  }

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
    _loadClock();
    _resultsWorker = ever(dashCtrl.allLabRequests, (_) => _bindResults());
    _bindResults();
  }

  Future<void> _loadClock() async {
    try {
      final zone = await Get.find<DatabaseService>().getFacilityTimeZone();
      if (mounted) setState(() => _offset = facilityOffsetForZone(zone));
    } catch (_) {
      // The device's day stands in; it keeps the hospital's clock.
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_urlSynced) return;
    _urlSynced = true;
    Map<String, String> params = const {};
    try {
      params = GoRouterState.of(context).uri.queryParameters;
    } catch (_) {}
    currentMode = switch (params['mode']) {
      'catalog' => LabPortalMode.catalog,
      'batch' || 'batchEntry' => LabPortalMode.batchEntry,
      _ => LabPortalMode.requests,
    };
    // The search box is not in the URL: it is usually a patient's name.
    _searchCtrl.text = portalMemory.search;
    _q = LabWorklistQuery.fromParams(
      params,
    ).copyWith(query: portalMemory.search.trim());
    // A bookmark or restored tab from before the open and completed views
    // still lands in the right place; its address is then rewritten so it
    // does not carry a date that no longer means anything.
    if (LabWorklistQuery.isLegacy(params)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _updateUrl();
      });
    }
  }

  void _updateUrl() {
    final params = {
      if (currentMode == LabPortalMode.catalog) 'mode': 'catalog',
      if (currentMode == LabPortalMode.batchEntry) 'mode': 'batch',
      ..._q.toParams(),
    };
    final uri = Uri(
      path: Routes.LAB_PORTAL,
      queryParameters: params.isEmpty ? null : params,
    );
    context.replace(uri.toString());
  }

  void _setQuery(LabWorklistQuery q) {
    setState(() => _q = q);
    _updateUrl();
  }

  void _onSearch(String value) {
    portalMemory.search = value;
    _setQuery(_q.copyWith(query: value.trim()));
  }

  void _clearFilters() {
    _searchCtrl.clear();
    portalMemory.search = '';
    _setQuery(_q.cleared());
  }

  @override
  void dispose() {
    _resultsWorker?.dispose();
    _resultsSub?.cancel();
    _tick?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  bool get _canEnterResults =>
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().can(AppPermissions.enterLabResults);

  bool _can(String permission) =>
      Get.isRegistered<AuthController>() && Get.find<AuthController>().can(permission);

  bool get _canViewPatientChart =>
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().can(AppPermissions.viewPatientChart);

  void _openForm(LabWorklistItem order, Patient patient) {
    context.push(
      '/lab-portal/${order.request.id}',
      extra: {
        'patient': patient,
        'encounter': order.encounter,
        'existingRequest': order.request,
        'isRequestingMode': false,
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final now = _now;
      final known = {for (final p in patientCtrl.patients) p.id: p};
      // The app's own patient list, else the identity the worklist read with
      // each order: a patient past the list used to read "Unknown Patient",
      // with no age or sex, and could not have results entered.
      final patientsById = {
        for (final r in dashCtrl.allLabRequests)
          r.patientId: ?labPatientFor(r, known[r.patientId]),
      };
      final encounterIds = {for (final e in dashCtrl.allEncounters) e.id};
      final wards = patientCtrl.wards.toList();
      final catalog = patientCtrl.labCatalog.toList();

      // Outstanding first, then by priority, and within a priority the
      // longest wait leads; completed newest first: see LabWorklist.build.
      final items = LabWorklist.build(
        requests: dashCtrl.allLabRequests,
        patientNames: {for (final e in patientsById.entries) e.key: e.value.name},
        encounters: dashCtrl.allEncounters,
        now: now,
      );
      // Bench, location and search narrow both views, so the counts on the
      // switch and on the chips are of the same list the cards come from.
      final narrowed = LabWorklist.apply(
        items,
        bench: _q.bench,
        location: _q.location,
        query: _q.query,
      );
      final open = LabWorklist.inView(narrowed, LabWorklistView.open);
      final completed = LabWorklist.inView(narrowed, LabWorklistView.completed);
      final shownOpen = LabWorklist.apply(open, filter: _q.filter);

      Widget card(LabWorklistItem item) {
        final patient = patientsById[item.request.patientId];
        return LabRequestCard(
          item: item,
          patient: patient,
          locationLabel: encounterIds.contains(item.encounter.id)
              ? labLocationLabel(item.encounter, wards)
              : '',
          catalog: catalog,
          canEnterResults: _canEnterResults,
          canCollect: _can(AppPermissions.collectSpecimen),
          canBloodBank: _can(AppPermissions.manageBloodBank),
          canViewPatientChart: _canViewPatientChart,
          now: now,
          latestResults: _results[item.request.id] ?? const [],
          onOpen: _canEnterResults && patient != null
              ? () => _openForm(item, patient)
              : null,
          onAdvance: () => _advance(item),
          onRedraw: () => _redraw(item),
          onStartRun: () => _startRun(item),
          onSecondCheck: () => _secondCheck(item),
          onQuickResult: () => showDialog<bool>(
            context: context,
            builder: (_) => LabQuickResultDialog(order: item, catalog: catalog),
          ),
          onReject: () => showDialog<bool>(
            context: context,
            builder: (_) => LabRejectSpecimenDialog(order: item),
          ),
          onBloodGroup: () => showDialog<bool>(
            context: context,
            builder: (_) => RecordBloodGroupDialog(
              patientId: item.request.patientId,
              patientName: item.patientName,
            ),
          ),
          onOpenPatient: _canViewPatientChart && patient != null
              ? () => context.go(AppLinks.patient(patient.id))
              : null,
          onOpenEncounter: _canViewPatientChart && encounterIds.contains(item.encounter.id)
              ? () => context.go(AppLinks.encounter(item.encounter.id))
              : null,
        );
      }

      final requests = currentMode == LabPortalMode.requests;
      final top = <Widget>[
        _header(context, items, now),
        const SizedBox(height: 16),
        AppTabBar<LabPortalMode>(
          tabKey: const Key('lab-mode'),
          selectedValue: currentMode,
          items: [
            const AppTabItem(
              value: LabPortalMode.requests,
              label: 'Requests',
              icon: LucideIcons.clipboardList,
            ),
            // Entering a run of results is bench work; the server refuses
            // it without enter_lab_results, so the tab is not offered.
            if (_canEnterResults)
              const AppTabItem(
                value: LabPortalMode.batchEntry,
                label: 'Batch entry',
                icon: LucideIcons.listChecks,
              ),
            const AppTabItem(
              value: LabPortalMode.catalog,
              label: 'Test catalog',
              icon: LucideIcons.flaskConical,
            ),
          ],
          onSelected: (mode) {
            setState(() => currentMode = mode);
            _updateUrl();
          },
        ),
        const SizedBox(height: 16),
        if (currentMode != LabPortalMode.catalog) ...[
          LabRequestsToolbar(
            query: _q,
            search: _searchCtrl,
            onChanged: _setQuery,
            onSearch: _onSearch,
            viewCounts: requests
                ? {
                    LabWorklistView.open: open.length,
                    LabWorklistView.completed: completed.length,
                  }
                : null,
            triageCounts: requests && _q.view == LabWorklistView.open
                ? LabWorklist.counts(open)
                : null,
            onBenchSheet: requests && _q.view == LabWorklistView.open
                ? () => showDialog(
                    context: context,
                    builder: (_) => LabBenchSheetDialog(
                      items: shownOpen,
                      date: DateTime.now(),
                      bench: _q.bench,
                      patients: patientsById,
                    ),
                  )
                : null,
          ),
          const SizedBox(height: 16),
        ],
      ];

      // What fills the page below: one widget, or the cards - built as they
      // scroll into view, each keyed where the list can see it. Every card
      // used to be built at once, and a key under an unkeyed Padding did
      // not survive a change above it.
      final Widget body;
      if (currentMode == LabPortalMode.catalog) {
        body = const SliverToBoxAdapter(child: LabCatalogPanel());
      } else if (!requests) {
        // Batch entry is open work only, and follows the search: it used to
        // be handed the list before the search narrowed it.
        body = SliverToBoxAdapter(
          child: LabBatchEntry(
            items: open,
            patientsById: patientsById,
            onSaid: (message, {bool isError = false}) => _say(message, isError: isError),
          ),
        );
      } else if (dashCtrl.labError.value != null && dashCtrl.allLabRequests.isEmpty) {
        body = SliverToBoxAdapter(
          child: AppErrorState(
            key: const Key('lab-worklist-error'),
            title: 'The laboratory worklist could not be loaded',
            message: dashCtrl.labError.value,
            onRetry: dashCtrl.retryLabRequests,
          ),
        );
      } else if (!dashCtrl.labLoaded.value) {
        body = const SliverToBoxAdapter(
          child: AppLoadingState(
            key: Key('lab-worklist-loading'),
            message: 'Loading the laboratory worklist…',
          ),
        );
      } else if (_q.view == LabWorklistView.open) {
        body = shownOpen.isEmpty
            ? SliverToBoxAdapter(
                child: _empty(
                  context,
                  _q.isNarrowed ? 'No open requests match.' : 'Nothing is waiting in the laboratory.',
                  narrowed: _q.isNarrowed,
                ),
              )
            : SliverList.builder(
                itemCount: shownOpen.length,
                itemBuilder: (_, i) => Padding(
                  key: ValueKey(shownOpen[i].request.id),
                  padding: const EdgeInsets.only(bottom: 8),
                  child: card(shownOpen[i]),
                ),
              );
      } else if (completed.isEmpty) {
        body = SliverToBoxAdapter(
          child: _empty(
            context,
            _q.isNarrowed ? 'No completed requests match.' : 'No completed requests yet.',
            narrowed: _q.isNarrowed,
          ),
        );
      } else {
        body = LabCompletedList(
          groups: LabWorklist.completedGroups(completed, now: now, offset: _offset),
          query: _q.query,
          cardBuilder: card,
        );
      }

      return CustomScrollView(
        controller: rememberedScroll('page'),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
            sliver: SliverList.list(children: top),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            sliver: body,
          ),
        ],
      );
    });
  }

  /// The title, and one read-only line of how the laboratory stands. It
  /// replaces four KPI tiles that repeated the view counts and were filters
  /// in disguise; this counts the whole laboratory, whatever is filtered.
  Widget _header(
    BuildContext context,
    List<LabWorklistItem> items,
    DateTime now,
  ) {
    final theme = Theme.of(context);
    final surfaces = AppSurfaces.of(context);
    final openCount = items.where((i) => !i.isCompleted).length;
    final overdue = items.where((i) => i.isOverdue).length;
    final doneToday = LabWorklist.completedOn(items, now, offset: _offset);
    final median = LabWorklist.medianTurnaround(items, now, offset: _offset);
    final warn = LabResultFlag.abnormal.color;
    final muted = TextStyle(fontSize: 12, color: surfaces.mutedText);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppTheme.accentTeal.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(
            LucideIcons.flaskConical,
            size: 22,
            color: AppTheme.accentTeal,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Laboratory Portal', style: theme.textTheme.headlineMedium),
              const SizedBox(height: 4),
              Text(
                currentMode == LabPortalMode.catalog
                    ? 'The test catalog: tests, reference ranges and send-out routing.'
                    : 'Laboratory requests across the hospital, open and completed.',
                style: TextStyle(fontSize: 13, color: surfaces.mutedText),
              ),
              if (currentMode != LabPortalMode.catalog) ...[
                const SizedBox(height: 6),
                Text.rich(
                  key: const Key('lab-summary'),
                  TextSpan(
                    style: muted,
                    children: [
                      TextSpan(text: '$openCount open · '),
                      TextSpan(
                        text: '$overdue waiting too long',
                        style: overdue > 0
                            ? TextStyle(
                                color: warn,
                                fontWeight: FontWeight.w600,
                              )
                            : null,
                      ),
                      TextSpan(text: ' · $doneToday completed today'),
                      if (median != null)
                        TextSpan(
                          text:
                              ' · median turnaround today ${LabWorklistItem.formatWaited(median)}',
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _empty(
    BuildContext context,
    String message, {
    required bool narrowed,
  }) {
    final surfaces = AppSurfaces.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
      decoration: BoxDecoration(
        color: surfaces.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: surfaces.border),
      ),
      child: Column(
        children: [
          Icon(LucideIcons.flaskConical, size: 32, color: surfaces.faintIcon),
          const SizedBox(height: 10),
          Text(
            message,
            style: TextStyle(fontSize: 14, color: surfaces.mutedText),
          ),
          if (narrowed) ...[
            const SizedBox(height: 8),
            TextButton(
              key: const Key('lab-clear-filters'),
              onPressed: _clearFilters,
              child: const Text('Clear filters'),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _startRun(LabWorklistItem order) async {
    try {
      await Get.find<DatabaseService>().startLabRun(
        labRequestId: order.request.id,
      );
      if (!mounted) return;
      _say('${order.patientName}: run started.');
    } catch (e) {
      if (!mounted) return;
      _say('$e'.replaceFirst('Bad state: ', ''), isError: true);
    }
  }

  /// The second check of a critical or corrected value, by somebody other
  /// than whoever entered it; the database refuses the author.
  Future<void> _secondCheck(LabWorklistItem order) async {
    try {
      await Get.find<DatabaseService>().checkLabResults(order.request.id);
      if (!mounted) return;
      _say('${order.patientName}: second check recorded.');
    } catch (e) {
      if (!mounted) return;
      _say('$e'.replaceFirst('Bad state: ', ''), isError: true);
    }
  }

  Future<void> _redraw(LabWorklistItem order) async {
    try {
      await Get.find<DatabaseService>().advanceLabSpecimen(
        labRequestId: order.request.id,
        to: LabSpecimenStage.collected,
      );
      if (!mounted) return;
      _say('${order.patientName}: specimen redrawn.');
    } catch (e) {
      if (!mounted) return;
      _say('$e'.replaceFirst('Bad state: ', ''), isError: true);
    }
  }

  Future<void> _advance(LabWorklistItem order) async {
    final next = order.stage.next;
    if (next == null) return;
    try {
      await Get.find<DatabaseService>().advanceLabSpecimen(
        labRequestId: order.request.id,
        to: next,
      );
      if (!mounted) return;
      _say('${order.patientName}: specimen ${next.label.toLowerCase()}.');
    } catch (e) {
      if (!mounted) return;
      // The server's words: it knows whose job this was.
      _say('$e'.replaceFirst('Bad state: ', ''), isError: true);
    }
  }

  void _say(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? LabResultFlag.criticalHigh.color : null,
      ),
    );
  }
}
