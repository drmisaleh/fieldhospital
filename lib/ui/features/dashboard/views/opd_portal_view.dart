import 'dart:async';

import 'package:board_datetime_picker/board_datetime_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/routes/app_links.dart';
import '../../../../app/routes/app_routes.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/checkpoint_form.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/lab_draw_schedule.dart'
    show facilityOffsetForZone, onHospitalClock;
import '../../../../data/models/outpatient_clinic.dart';
import '../../../../data/models/opd_wait_report.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/services/database_service.dart';
import '../../../design_system/design_system.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../patient/widgets/checkpoint_forms/care_prompts_due_chip.dart';
import '../../patient/widgets/opd/opd_visit_actions.dart';
import '../../../widgets/allergy_banner_chip.dart';
import '../controllers/dashboard_controller.dart';
import '../controllers/ward_order_signals_controller.dart';
import '../widgets/stale_visits_notice.dart';
import '../widgets/order_signals_chips.dart';
import '../../../../data/models/clinical_value_interpretation.dart' show VitalCriticality;
import '../widgets/schedule_visit_dialog.dart';
import '../../workspace/widgets/remembers_portal_view.dart';

enum OpdGroupingMode {
  /// One day, a section per clinic: the clinic's queue.
  groupByClinic,

  /// One week, a section per day: what is booked and what happened.
  groupByDate,

  /// Bookings nobody kept, to rebook or close: the clinic's recall list.
  missed,

  /// How long patients waited, a week at a time, overall and per clinic.
  waits,
}

/// How far back the missed list looks.
const _missedLookback = Duration(days: 90);

class OpdPortalTab extends StatefulWidget {
  const OpdPortalTab({super.key});

  @override
  State<OpdPortalTab> createState() => _OpdPortalTabState();
}

class _OpdPortalTabState extends State<OpdPortalTab>
    with RemembersPortalView {
  final DashboardController dashCtrl = Get.find<DashboardController>();
  final PatientController patientCtrl = Get.find<PatientController>();

  OpdGroupingMode _groupingMode = OpdGroupingMode.groupByClinic;

  /// The day picked, when it is not today. While [_followToday], the board
  /// shows the hospital's today, and moves on at its midnight: a board left
  /// open overnight, or reopened from a remembered link, used to show
  /// yesterday's queue under yesterday's date.
  DateTime _selectedDate = DateTime.now();
  bool _followToday = true;

  /// The hospital's offset from UTC (getFacilityTimeZone). Its days and
  /// clock times are the board's, not the device's: a laptop on UTC put a
  /// visit at 01:30 hospital time on the day before.
  Duration? _offset;

  /// While a call-in is on its way: a second tap, or Call Next pressed
  /// twice, would call a second patient or show a refusal.
  bool _calling = false;

  /// Keep the clinic and line filters to ones that exist.
  final List<Worker> _filterWorkers = [];

  /// The clinics shown; empty for all. A nurse covering two clinics used
  /// to see one, or every one.
  Set<String> _clinicIds = {};

  /// The state a tile was tapped for; null for every state.
  OpdVisitState? _stateFilter;

  /// The missed list, worked out again only when the visits change: it
  /// compares every visit with every other, and used to on every keystroke
  /// and every minute.
  List<ClinicalService>? _missedCache;
  String? _lineFilter; // null = all, 'general' = on no service line
  bool _mineOnly = false; // the visits the viewer is attending

  /// Why each visit on screen came (opd_visit_reasons), by visit id; asked
  /// again when the visits on screen change, or after two minutes.
  Map<String, String> _reasons = const {};
  String _reasonsKey = '';
  DateTime _reasonsAt = DateTime(0);
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  bool _urlSynced = false;

  /// Waits are shown in minutes; this keeps them moving without a data
  /// change to rebuild on.
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
    _loadClock();
    _filterWorkers.addAll([
      ever(patientCtrl.outpatientClinics, (_) => _normaliseFilters()),
      ever(patientCtrl.serviceLines, (_) => _normaliseFilters()),
      ever(dashCtrl.allEncounters, (_) => _missedCache = null),
    ]);
    // What waits on each patient here - results back, orders unseen or
    // overdue - while the board is on screen, as the ER board has it.
    WardOrderSignalsController.retain(ServiceType.opd);
    WidgetsBinding.instance.addPostFrameCallback((_) => _normaliseFilters());
  }

  Future<void> _loadClock() async {
    try {
      final zone = await Get.find<DatabaseService>().getFacilityTimeZone();
      if (mounted) setState(() => _offset = facilityOffsetForZone(zone));
    } catch (_) {
      // The device's day stands in.
    }
  }

  /// A clinic or a line named in the link that no longer exists, or a clinic
  /// no longer on the line, filtered the board while its dropdown read
  /// "All". Once the lists have loaded, such a filter is let go.
  void _normaliseFilters() {
    if (!mounted) return;
    final clinics = patientCtrl.outpatientClinics;
    final lines = patientCtrl.serviceLines;
    var changed = false;
    if (_lineFilter != null &&
        _lineFilter != 'general' &&
        lines.isNotEmpty &&
        !lines.any((l) => l.id == _lineFilter && l.isActive)) {
      _lineFilter = null;
      changed = true;
    }
    if (_clinicIds.isNotEmpty && clinics.isNotEmpty) {
      final kept = {
        for (final id in _clinicIds)
          if (clinics.firstWhereOrNull((c) => c.id == id) case final c?
              when _clinicInLineFilter(c))
            id,
      };
      if (kept.length != _clinicIds.length) {
        _clinicIds = kept;
        changed = true;
      }
    }
    if (changed) {
      setState(() {});
      _updateUrl();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_urlSynced) {
      _urlSynced = true;
      // The search box is not in the URL: it is usually a patient's name.
      _searchCtrl.text = portalMemory.search;
      _searchQuery = portalMemory.search.trim();
      try {
        final queryParams = GoRouterState.of(context).uri.queryParameters;
        _clinicIds = {
          for (final id in (queryParams['clinicId'] ?? '').split(','))
            if (id.trim().isNotEmpty) id.trim(),
        };
        _stateFilter = OpdVisitState.fromWire(queryParams['state']);
        final line = queryParams['line']?.trim();
        _lineFilter = line == null || line.isEmpty ? null : line;
        _mineOnly = queryParams['mine'] == '1';
        if (queryParams.containsKey('date')) {
          final parsed = DateTime.tryParse(queryParams['date']!);
          // A link naming today follows today, as one naming no day does.
          if (parsed != null && _day(parsed) != _today) {
            _selectedDate = parsed;
            _followToday = false;
          }
        }
        if (queryParams['grouping'] == 'date') {
          _groupingMode = OpdGroupingMode.groupByDate;
        } else if (queryParams['grouping'] == 'missed') {
          _groupingMode = OpdGroupingMode.missed;
        } else if (queryParams['grouping'] == 'waits') {
          _groupingMode = OpdGroupingMode.waits;
        } else if (queryParams['grouping'] == 'clinic') {
          _groupingMode = OpdGroupingMode.groupByClinic;
        }
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _clock?.cancel();
    for (final w in _filterWorkers) {
      w.dispose();
    }
    WardOrderSignalsController.release(ServiceType.opd);
    _searchCtrl.dispose();
    super.dispose();
  }

  /// Whether [clinic] belongs to the service line being filtered on.
  bool _clinicInLineFilter(OutpatientClinic clinic) {
    if (_lineFilter == null) return true;
    return (clinic.serviceLineId ?? 'general') == _lineFilter;
  }

  void _updateUrl() {
    final params = <String, String>{};
    if (_clinicIds.isNotEmpty) params['clinicId'] = (_clinicIds.toList()..sort()).join(',');
    if (_stateFilter != null) params['state'] = _stateFilter!.wire;
    if (_lineFilter != null) params['line'] = _lineFilter!;
    // Today is not written down: the link keeps following the day.
    if (!_followToday) {
      params['date'] = DateFormat('yyyy-MM-dd').format(_selectedDate);
    }
    if (_mineOnly) params['mine'] = '1';
    params['grouping'] = switch (_groupingMode) {
      OpdGroupingMode.groupByClinic => 'clinic',
      OpdGroupingMode.groupByDate => 'date',
      OpdGroupingMode.missed => 'missed',
      OpdGroupingMode.waits => 'waits',
    };
    context.replace(
      Uri(path: Routes.OPD_PORTAL, queryParameters: params).toString(),
    );
  }

  Future<void> _selectDate(BuildContext context) async {
    final picked = await showBoardDateTimePicker(
      context: context,
      pickerType: DateTimePickerType.date,
      initialDate: _shownDate,
      // The device holds the last ${DashboardController.workingWindow.inDays}
      // days (and charts still open); an older day would show part of itself.
      minimumDate: _today.subtract(DashboardController.workingWindow),
    );
    if (picked != null) {
      setState(() {
        _selectedDate = picked;
        _followToday = _day(picked) == _today;
      });
      _updateUrl();
    }
  }

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  /// The hospital's calendar day of [t].
  DateTime _hospitalDay(DateTime t) => _day(onHospitalClock(t, _offset));

  /// Today, in the hospital.
  DateTime get _today => _hospitalDay(DateTime.now());

  /// The day the board shows.
  DateTime get _shownDate => _followToday ? _today : _day(_selectedDate);

  /// The days on screen: the selected day, or the Monday-to-Sunday week it
  /// falls in. The date view used to list every OPD visit ever recorded.
  (DateTime, DateTime) get _window {
    final day = _shownDate;
    if (_groupingMode == OpdGroupingMode.groupByClinic) {
      return (day, day.add(const Duration(days: 1)));
    }
    final monday = day.subtract(Duration(days: day.weekday - 1));
    return (monday, monday.add(const Duration(days: 7)));
  }

  String _formatDateHeader(DateTime date) {
    final diff = _day(date).difference(_today).inDays;
    final full = DateFormat('EEEE, MMM d, yyyy').format(date);
    return switch (diff) {
      0 => 'Today — $full',
      1 => 'Tomorrow — $full',
      -1 => 'Yesterday — $full',
      _ => full,
    };
  }

  void _open(ClinicalService visit) => context.go(AppLinks.encounter(visit.id));

  /// Calls the next patient at [visits]' clinic in - the viewer's own
  /// first, then the one ready longest, else waiting longest - and opens
  /// their visit. One taken by another clinician meanwhile is passed over
  /// for the next, not reported as an error.
  Future<void> _callNext(List<ClinicalService> visits) async {
    if (_calling) return;
    setState(() => _calling = true);
    try {
      final me = Get.find<AuthController>().user.value?.uid;
      final passed = <String>{};
      while (true) {
        final next = nextOpdPatient(
          visits.where((v) => !passed.contains(v.id)),
          me: me,
        );
        if (next == null) {
          if (passed.isNotEmpty) {
            AppToast.info(
              'Nobody Left to Call',
              'The patients waiting here were called in by someone else.',
            );
          }
          return;
        }
        switch (await callOpdPatientIn(next)) {
          case OpdCallIn.called:
            if (mounted) _open(next);
            return;
          case OpdCallIn.takenByOthers:
            passed.add(next.id);
          case OpdCallIn.failed:
            return;
        }
      }
    } finally {
      if (mounted) setState(() => _calling = false);
    }
  }

  Future<void> _startConsultation(ClinicalService visit) async {
    if (_calling) return;
    setState(() => _calling = true);
    try {
      if (await changeOpdVisitState(
            context,
            visit,
            OpdVisitState.inConsultation,
          ) &&
          mounted) {
        _open(visit);
      }
    } finally {
      if (mounted) setState(() => _calling = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = Get.find<AuthController>();
    final canEdit = auth.can(AppPermissions.editEncounter);

    return Obx(() {
      final configuredClinics = patientCtrl.outpatientClinics.toList();
      // One lookup for the whole list, not a scan of every patient per card.
      final patientsById = <String, Patient>{
        for (final p in patientCtrl.patients) p.id: p,
      };
      final (from, to) = _window;
      final query = _searchQuery.toLowerCase();

      // Every OPD visit the filters keep, on any day; the queue views take
      // their days from it, the missed list its no-shows.
      final me = auth.user.value?.uid;
      final opdAll = [
        for (final e in dashCtrl.allEncounters)
          if (e.type == ServiceType.opd) e,
      ];
      bool keptByFilters(ClinicalService e) {
        if (_mineOnly && (me == null || e.attendingId != me)) return false;
        if (_lineFilter != null &&
            (e.serviceLineId ?? 'general') != _lineFilter) {
          return false;
        }
        if (_clinicIds.isNotEmpty && !_clinicIds.contains(e.clinicId)) {
          return false;
        }
        return true;
      }

      // The patient by name, national ID, record number or phone; the visit
      // by Visit ID, clinic, clinician or why they came.
      bool matchesSearch(ClinicalService e) {
        if (query.isEmpty) return true;
        final patient = patientsById[e.patientId];
        if (patient != null &&
            (patient.matchesSearch(query) ||
                patient.phoneNumbers.any((n) => n.toLowerCase().contains(query)))) {
          return true;
        }
        final haystack = [
          e.visitId,
          e.clinicName,
          _reasons[e.id],
          auth.getUserName(e.attendingId, fallback: ''),
          auth.getUserName(e.createdBy, fallback: ''),
        ].whereType<String>().join(' ').toLowerCase();
        return haystack.contains(query);
      }

      // Today's queue keeps the patients still here from an earlier day -
      // checked in at 23:40, a consultation nobody signed off - who used to
      // drop off it at midnight, out of every tile and Call Next.
      final todaysQueue =
          _groupingMode == OpdGroupingMode.groupByClinic && from == _today;
      // The days first - a few dozen visits - and only then the filters and
      // the search, which looked up names for every visit in the window.
      final onDays = opdVisitsOnBoard(
        opdAll,
        from: from,
        to: to,
        dayOf: _hospitalDay,
        keepStillHere: todaysQueue,
      );
      final dayVisits = onDays.where(keptByFilters).toList();
      final visits = dayVisits.where(matchesSearch).toList();
      // A tile tapped narrows the list, not the counts.
      final shown = _stateFilter == null
          ? visits
          : visits.where((v) => v.opdState == _stateFilter).toList();
      // Missed is worked out over every OPD visit, not just the filtered
      // ones: a rebooking is a later visit whatever the search says.
      final missedIds = {
        for (final v in _missedCache ??= missedOpdVisits(
          opdAll,
          since: DateTime.now().subtract(_missedLookback),
        ))
          v.id,
      };
      final missed = [
        for (final v in opdAll)
          if (missedIds.contains(v.id) && keptByFilters(v) && matchesSearch(v)) v,
      ]..sort((a, b) => b.timestamp.compareTo(a.timestamp));
      final showMissed = _groupingMode == OpdGroupingMode.missed;
      // A search with nothing on the days shown says where it does find
      // someone: a clerk on today's board looking for next Tuesday's
      // booking used to read "No OPD Visits Found".
      final elsewhere = query.isNotEmpty && visits.isEmpty && !showMissed
          ? (opdAll.where((e) => keptByFilters(e) && matchesSearch(e)).toList()
            ..sort((a, b) => (a.timestamp.difference(DateTime.now()).abs())
                .compareTo(b.timestamp.difference(DateTime.now()).abs())))
          : const <ClinicalService>[];
      // Asked for every OPD visit of the days shown, not just those the
      // search keeps: a keystroke used to send another request. And after
      // the frame, not from inside it - this builder only reads.
      final reasonIds = <String>{
        for (final e in onDays) e.id,
        for (final e in missed) e.id,
      };
      WidgetsBinding.instance.addPostFrameCallback((_) => _askReasons(reasonIds));

      int count(OpdVisitState s) => visits.where((v) => v.opdState == s).length;
      // Kept on today's queue from an earlier day (see opdVisitsOnBoard):
      // most are patients who went home without the visit being closed.
      final fromEarlierDays = todaysQueue
          ? visits.where((v) => _hospitalDay(v.timestamp).isBefore(_today)).length
          : 0;
      // Every clinic that runs on the day is listed, with nobody yet, while
      // nothing narrows the board to particular patients.
      final listEmptyClinics =
          !_mineOnly && query.isEmpty && _stateFilter == null;

      final showEmpty = elsewhere.isEmpty &&
          shown.isEmpty &&
          !(listEmptyClinics &&
              _groupingMode == OpdGroupingMode.groupByClinic &&
              _clinicsRunning(configuredClinics).isNotEmpty);

      // The page as slivers: the header, filters and counts once, then each
      // section a card whose visits are built as they scroll in.
      return LayoutBuilder(
        builder: (context, constraints) => CustomScrollView(
          key: const Key('opd-board-scroll'),
          controller: rememberedScroll('page'),
          slivers: [
            SliverPadding(
              padding: AppInsets.pageFor(constraints.maxWidth),
              sliver: SliverMainAxisGroup(
                slivers: [
                  SliverList.list(
                    children: [
                      AppPageHeader(
                        title: 'Outpatient (OPD) Portal',
                        subtitle:
                            'Clinic queues: who is booked, who is waiting and for how long, who is being seen.',
                        icon: LucideIcons.stethoscope,
                        actions: [
                          FilledButton.icon(
                            // The board's clinic, when it shows one.
                            onPressed: () => showScheduleOpdVisitDialog(
                              context,
                              clinicId: _clinicIds.length == 1 ? _clinicIds.single : null,
                            ),
                            icon: const Icon(
                              LucideIcons.plus,
                              size: AppDimensions.iconSm,
                            ),
                            label: const Text('Schedule OPD Visit'),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xl),
                      _buildFilterToolbar(context, configuredClinics, missed.length),
                      const SizedBox(height: AppSpacing.xl),
                      if (!showMissed &&
                          from.isBefore(_today.subtract(DashboardController.workingWindow))) ...[
                        AppCard(
                          key: const Key('opd-old-days-notice'),
                          child: Row(
                            children: [
                              Icon(
                                LucideIcons.info,
                                size: AppDimensions.iconSm,
                                color: context.colors.info,
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Text(
                                  'This device holds the last '
                                  '${DashboardController.workingWindow.inDays} days. '
                                  'For an older day only visits still open are shown, '
                                  'so the counts and waits are not the whole day.',
                                  style: context.text.bodySmall,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xl),
                      ],
                      if (!showMissed && _groupingMode != OpdGroupingMode.waits) ...[
                        _buildMetrics(
                          booked: count(OpdVisitState.booked),
                          waiting: count(OpdVisitState.waiting),
                          ready: count(OpdVisitState.ready),
                          inConsultation: count(OpdVisitState.inConsultation),
                          done: count(OpdVisitState.done),
                          noShow: count(OpdVisitState.noShow),
                          cancelled: count(OpdVisitState.cancelled),
                        ),
                        if (fromEarlierDays > 0) ...[
                          const SizedBox(height: AppSpacing.lg),
                          StaleVisitsNotice(
                            key: const Key('opd-stale-visits'),
                            title: fromEarlierDays == 1
                                ? '1 visit from an earlier day is still open'
                                : '$fromEarlierDays visits from earlier days are still open',
                            message: 'They are kept on today\'s queue in case the patient is '
                                'still here. If they went home, sign the visit off, or use Left '
                                'Unseen, so the counts and Call Next are right.',
                          ),
                        ],
                        const SizedBox(height: AppSpacing.xxl),
                        if (_stateFilter case final state?) ...[
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: InputChip(
                              key: const Key('opd-state-filter'),
                              avatar: Icon(opdVisitStateIcon(state), size: AppDimensions.iconXs),
                              label: Text('Showing ${state.label.toLowerCase()} only'),
                              onDeleted: () {
                                setState(() => _stateFilter = null);
                                _updateUrl();
                              },
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                        ],
                        if (elsewhere.isNotEmpty)
                          AppCard(
                            key: const Key('opd-search-elsewhere'),
                            child: Wrap(
                              spacing: AppSpacing.md,
                              runSpacing: AppSpacing.sm,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  '${elsewhere.length} match${elsewhere.length == 1 ? '' : 'es'} '
                                  'on other days.',
                                  style: context.text.body,
                                ),
                                OutlinedButton.icon(
                                  key: const Key('opd-search-elsewhere-go'),
                                  onPressed: () {
                                    final day = _hospitalDay(elsewhere.first.timestamp);
                                    setState(() {
                                      _selectedDate = day;
                                      _followToday = day == _today;
                                    });
                                    _updateUrl();
                                  },
                                  icon: const Icon(LucideIcons.calendarSearch, size: AppDimensions.iconSm),
                                  label: Text(
                                    'Show ${DateFormat('EEE d MMM').format(_hospitalDay(elsewhere.first.timestamp))}',
                                  ),
                                ),
                              ],
                            ),
                          )
                        else if (showEmpty)
                          AppEmptyState.card(
                            icon: LucideIcons.clipboardList,
                            title: 'No OPD Visits Found',
                            message: _groupingMode == OpdGroupingMode.groupByClinic
                                ? 'No outpatient visits for ${DateFormat('MMMM d, yyyy').format(_shownDate)}'
                                      '${_searchQuery.isNotEmpty ? ' matching the search.' : '.'}'
                                : 'No outpatient visits in the week of ${DateFormat('MMMM d').format(from)}'
                                      '${_searchQuery.isNotEmpty ? ' matching the search.' : '.'}',
                          ),
                      ],
                    ],
                  ),
                  if (showMissed)
                    _buildMissed(context, missed, patientsById, canEdit)
                  else if (_groupingMode == OpdGroupingMode.waits)
                    SliverList.list(
                      children: _buildWaits(context, visits, configuredClinics, from, to),
                    )
                  else if (elsewhere.isEmpty && !showEmpty)
                    // One feed for the care prompts every visit shown still owes.
                    CarePromptsDueBuilder(
                      encounterIds: [for (final v in shown) v.id],
                      builder: (context, due) => SliverMainAxisGroup(
                        slivers: _groupingMode == OpdGroupingMode.groupByClinic
                            ? _buildClinicSections(
                                context,
                                shown,
                                configuredClinics,
                                patientsById,
                                canEdit,
                                listEmpty: listEmptyClinics,
                                careDue: due,
                              )
                            : _buildDateSections(context, shown, patientsById, canEdit, careDue: due),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    });
  }

  /// Which clinics the board shows: all, one, or several.
  Widget _clinicPicker(BuildContext context, List<OutpatientClinic> configuredClinics) {
    final offered = configuredClinics.where(_clinicInLineFilter).toList();
    final chosen = offered.where((c) => _clinicIds.contains(c.id)).toList();
    final label = switch (chosen.length) {
      0 => 'All Outpatient Clinics',
      1 => '${chosen.single.name} (${chosen.single.code})',
      _ => '${chosen.length} clinics: ${chosen.map((c) => c.code).join(', ')}',
    };
    void toggle(String id) {
      setState(() {
        _clinicIds = {..._clinicIds};
        if (!_clinicIds.remove(id)) _clinicIds.add(id);
      });
      _updateUrl();
    }

    return MenuAnchor(
      menuChildren: [
        MenuItemButton(
          key: const Key('opd-clinics-all'),
          leadingIcon: Icon(
            _clinicIds.isEmpty ? LucideIcons.circleCheck : LucideIcons.circle,
            size: AppDimensions.iconSm,
          ),
          onPressed: () {
            setState(() => _clinicIds = {});
            _updateUrl();
          },
          child: const Text('All Outpatient Clinics'),
        ),
        for (final c in offered)
          CheckboxMenuButton(
            key: Key('opd-clinic-${c.id}'),
            value: _clinicIds.contains(c.id),
            closeOnActivate: false,
            onChanged: (_) => toggle(c.id),
            child: Text('${c.name} (${c.code})'),
          ),
      ],
      builder: (context, controller, _) => OutlinedButton.icon(
        key: const Key('opd-clinic-picker'),
        onPressed: () => controller.isOpen ? controller.close() : controller.open(),
        icon: const Icon(LucideIcons.building, size: AppDimensions.iconSm),
        label: Text(label),
      ),
    );
  }

  Widget _buildFilterToolbar(
    BuildContext context,
    List<OutpatientClinic> configuredClinics,
    int missedCount,
  ) {
    final activeLines =
        patientCtrl.serviceLines.where((l) => l.isActive).toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final (from, to) = _window;
    final dateLabel = _groupingMode == OpdGroupingMode.groupByClinic
        ? '${_followToday ? 'Today · ' : ''}${DateFormat('EEE, MMM d, yyyy').format(_shownDate)}'
        : 'Week of ${DateFormat('MMM d').format(from)} – '
              '${DateFormat('MMM d').format(to.subtract(const Duration(days: 1)))}';

    // On a phone the search comes first: it is what the desk reaches for,
    // and it used to sit below the tabs, the date and two dropdowns.
    final compact = MediaQuery.sizeOf(context).width < AppBreakpoints.compact;
    final search = AppSearchField(
      controller: _searchCtrl,
      hintText: 'Search name, MRN, phone, Visit ID, clinic, clinician or reason…',
      onChanged: (val) {
        portalMemory.search = val;
        setState(() => _searchQuery = val.trim());
      },
    );

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (compact) ...[search, const SizedBox(height: AppSpacing.md)],
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.md,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              AppTabBar<OpdGroupingMode>(
                fitContent: true,
                items: [
                  const AppTabItem(
                    value: OpdGroupingMode.groupByClinic,
                    label: 'Day by Clinic',
                    icon: LucideIcons.building,
                  ),
                  const AppTabItem(
                    value: OpdGroupingMode.groupByDate,
                    label: 'Week by Date',
                    icon: LucideIcons.calendarDays,
                  ),
                  const AppTabItem(
                    value: OpdGroupingMode.waits,
                    label: 'Waits',
                    icon: LucideIcons.timer,
                  ),
                  AppTabItem(
                    value: OpdGroupingMode.missed,
                    label: missedCount == 0
                        ? 'Missed'
                        : 'Missed ($missedCount)',
                    icon: opdVisitStateIcon(OpdVisitState.noShow),
                  ),
                ],
                selectedValue: _groupingMode,
                onSelected: (mode) {
                  setState(() => _groupingMode = mode);
                  _updateUrl();
                },
              ),
              // The missed list spans the last weeks, not a day.
              if (_groupingMode != OpdGroupingMode.missed)
                OutlinedButton.icon(
                  onPressed: () => _selectDate(context),
                  icon: const Icon(
                    LucideIcons.calendar,
                    size: AppDimensions.iconSm,
                  ),
                  label: Text(dateLabel),
                ),
              if (activeLines.isNotEmpty || _lineFilter != null)
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AppDimensions.dialogSmall,
                  ),
                  child: DropdownButtonFormField<String?>(
                    isExpanded: true,
                    initialValue:
                        _lineFilter == null ||
                            _lineFilter == 'general' ||
                            activeLines.any((l) => l.id == _lineFilter)
                        ? _lineFilter
                        : null,
                    decoration: const InputDecoration(
                      labelText: 'Service line',
                      isDense: true,
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('All Service Lines'),
                      ),
                      const DropdownMenuItem<String?>(
                        value: 'general',
                        child: Text('General'),
                      ),
                      for (final l in activeLines)
                        DropdownMenuItem<String?>(
                          value: l.id,
                          child: Text(l.name),
                        ),
                    ],
                    onChanged: (val) {
                      setState(() {
                        _lineFilter = val;
                        // Keep the clinic filter only if the line still offers it.
                        _clinicIds = {
                          for (final c in configuredClinics)
                            if (_clinicIds.contains(c.id) && _clinicInLineFilter(c)) c.id,
                        };
                      });
                      _updateUrl();
                    },
                  ),
                ),
              _clinicPicker(context, configuredClinics),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilterChip(
              key: const Key('opd-filter-mine'),
              avatar: const Icon(LucideIcons.userCheck, size: AppDimensions.iconXs),
              label: const Text('My patients'),
              selected: _mineOnly,
              onSelected: (on) {
                setState(() => _mineOnly = on);
                _updateUrl();
              },
            ),
          ),
          if (!compact) ...[const SizedBox(height: AppSpacing.md), search],
        ],
      ),
    );
  }

  /// Asks for the reasons of [visits] when they are not the ones last asked
  /// about, or those answers are two minutes old. The answer arrives after
  /// this build; nothing observable changes here.
  void _askReasons(Set<String> visitIds) {
    if (!mounted) return;
    final ids = visitIds.toList()..sort();
    final key = ids.join(',');
    final stale = DateTime.now().difference(_reasonsAt) > const Duration(minutes: 2);
    if (key == _reasonsKey && !stale) return;
    _reasonsKey = key;
    _reasonsAt = DateTime.now();
    if (ids.isEmpty || !Get.isRegistered<DatabaseService>()) return;
    Get.find<DatabaseService>().getOpdVisitReasons(ids).then((reasons) {
      if (mounted && key == _reasonsKey) setState(() => _reasons = reasons);
    }).catchError((Object _) {
      // The board works without them; the next change asks again.
      _reasonsKey = '';
    });
  }

  /// A tile is a filter: tapped, the list below shows that state only;
  /// tapped again, every state.
  VoidCallback _tileFilter(OpdVisitState state) => () {
        setState(() => _stateFilter = _stateFilter == state ? null : state);
        _updateUrl();
      };

  Widget _buildMetrics({
    required int booked,
    required int waiting,
    required int ready,
    required int inConsultation,
    required int done,
    required int noShow,
    required int cancelled,
  }) {
    final colors = context.colors;
    final tiles = [
      AppStatCard(
        compact: true,
        key: const Key('opd-tile-booked'),
        onTap: _tileFilter(OpdVisitState.booked),
        subtitle: _stateFilter == OpdVisitState.booked ? 'Shown below' : null,
        title: 'Booked',
        value: '$booked',
        icon: opdVisitStateIcon(OpdVisitState.booked),
        color: opdVisitStateHue(colors, OpdVisitState.booked),
      ),
      AppStatCard(
        compact: true,
        key: const Key('opd-tile-waiting'),
        onTap: _tileFilter(OpdVisitState.waiting),
        subtitle: _stateFilter == OpdVisitState.waiting ? 'Shown below' : null,
        title: 'Waiting',
        value: '$waiting',
        icon: opdVisitStateIcon(OpdVisitState.waiting),
        color: opdVisitStateHue(colors, OpdVisitState.waiting),
      ),
      AppStatCard(
        compact: true,
        key: const Key('opd-tile-ready'),
        onTap: _tileFilter(OpdVisitState.ready),
        subtitle: _stateFilter == OpdVisitState.ready ? 'Shown below' : null,
        title: 'Ready',
        value: '$ready',
        icon: opdVisitStateIcon(OpdVisitState.ready),
        color: opdVisitStateHue(colors, OpdVisitState.ready),
      ),
      AppStatCard(
        compact: true,
        key: const Key('opd-tile-inConsultation'),
        onTap: _tileFilter(OpdVisitState.inConsultation),
        subtitle: _stateFilter == OpdVisitState.inConsultation ? 'Shown below' : null,
        title: 'In Consultation',
        value: '$inConsultation',
        icon: opdVisitStateIcon(OpdVisitState.inConsultation),
        color: opdVisitStateHue(colors, OpdVisitState.inConsultation),
      ),
      AppStatCard(
        compact: true,
        key: const Key('opd-tile-done'),
        onTap: _tileFilter(OpdVisitState.done),
        subtitle: _stateFilter == OpdVisitState.done ? 'Shown below' : null,
        title: 'Completed',
        value: '$done',
        icon: opdVisitStateIcon(OpdVisitState.done),
        color: opdVisitStateHue(colors, OpdVisitState.done),
      ),
      AppStatCard(
        compact: true,
        key: const Key('opd-tile-noShow'),
        onTap: _tileFilter(OpdVisitState.noShow),
        subtitle: _stateFilter == OpdVisitState.noShow ? 'Shown below' : null,
        title: 'No-show',
        value: '$noShow',
        icon: opdVisitStateIcon(OpdVisitState.noShow),
        color: opdVisitStateHue(colors, OpdVisitState.noShow),
      ),
      AppStatCard(
        compact: true,
        key: const Key('opd-tile-cancelled'),
        onTap: _tileFilter(OpdVisitState.cancelled),
        subtitle: _stateFilter == OpdVisitState.cancelled ? 'Shown below' : null,
        title: 'Cancelled',
        value: '$cancelled',
        icon: opdVisitStateIcon(OpdVisitState.cancelled),
        color: opdVisitStateHue(colors, OpdVisitState.cancelled),
      ),
    ];
    // Four to a row: the queue as it stands, then how the day ended. On a
    // phone, one line of counts, each a filter as the tiles are: seven
    // tiles two to a row pushed the queue two screens down.
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth / AppDimensions.textFactor(context) >= AppBreakpoints.compact) {
          return _tileGrid(tiles);
        }
        final counts = {
          OpdVisitState.booked: booked,
          OpdVisitState.waiting: waiting,
          OpdVisitState.ready: ready,
          OpdVisitState.inConsultation: inConsultation,
          OpdVisitState.done: done,
          OpdVisitState.noShow: noShow,
          OpdVisitState.cancelled: cancelled,
        };
        return Wrap(
          key: const Key('opd-counts-compact'),
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            for (final MapEntry(key: state, value: n) in counts.entries)
              FilterChip(
                key: Key('opd-count-${state.wire}'),
                avatar: Icon(
                  opdVisitStateIcon(state),
                  size: AppDimensions.iconXs,
                  color: opdVisitStateHue(context.colors, state),
                ),
                label: Text('${state.label} $n'),
                selected: _stateFilter == state,
                onSelected: (_) => _tileFilter(state)(),
              ),
          ],
        );
      },
    );
  }

  /// [tiles] four to a row, two on a phone, each row as tall as its tallest.
  Widget _tileGrid(List<Widget> tiles) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final perRow =
            constraints.maxWidth / AppDimensions.textFactor(context) <
                AppBreakpoints.phone
            ? 2
            : 4;
        final rows = <Widget>[];
        for (var i = 0; i < tiles.length; i += perRow) {
          if (rows.isNotEmpty) rows.add(const SizedBox(height: AppSpacing.md));
          rows.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var j = i; j < i + perRow && j < tiles.length; j++) ...[
                    if (j > i) const SizedBox(width: AppSpacing.md),
                    Expanded(child: tiles[j]),
                  ],
                ],
              ),
            ),
          );
        }
        return Column(children: rows);
      },
    );
  }

  // ── How long patients waited ──────────────────────────────────────────
  List<Widget> _buildWaits(
    BuildContext context,
    List<ClinicalService> visits,
    List<OutpatientClinic> configuredClinics,
    DateTime from,
    DateTime to,
  ) {
    final period = 'Week of ${DateFormat('MMM d').format(from)} – '
        '${DateFormat('MMM d').format(to.subtract(const Duration(days: 1)))}';
    final overall = OpdWaitReport.of(visits);
    if (overall.arrived == 0 && overall.missed == 0) {
      return [
        AppEmptyState.card(
          icon: LucideIcons.timer,
          title: 'No Visits That Week',
          message: 'Nobody was checked in at the clinics shown in the $period.',
        ),
      ];
    }
    final byClinic = <String?, List<ClinicalService>>{};
    for (final v in visits) {
      byClinic.putIfAbsent(v.clinicId, () => []).add(v);
    }
    return [
      _waitsCard(context, 'All clinics shown', period, overall, key: const Key('opd-waits-all')),
      for (final clinic in configuredClinics)
        if (byClinic[clinic.id] case final list?)
          _waitsCard(context, clinic.name, period, OpdWaitReport.of(list),
              key: Key('opd-waits-${clinic.id}')),
    ];
  }

  Widget _waitsCard(
    BuildContext context,
    String title,
    String period,
    OpdWaitReport r, {
    Key? key,
  }) {
    final colors = context.colors;
    String span(Duration? d) {
      if (d == null) return '–';
      if (d.inMinutes < 60) return '${d.inMinutes} min';
      final m = d.inMinutes % 60;
      return m == 0 ? '${d.inHours} h' : '${d.inHours} h $m min';
    }

    Widget tile(String name, IconData icon, OpdWaitStat s) => AppStatCard(
          title: name,
          value: span(s.median),
          icon: icon,
          color: colors.accent,
          subtitle: s.count == 0
              ? 'No visits yet'
              : '9 in 10 within ${span(s.p90)} · ${s.count} visit${s.count == 1 ? '' : 's'}',
        );

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      child: AppCard(
        key: key,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppSectionHeader(title: title, icon: LucideIcons.timer, tintTitle: false),
            const SizedBox(height: AppSpacing.xs),
            Text(
              '$period · median times. ${r.arrived} arrived · ${r.seen} seen · '
              '${r.signedOff} signed off · ${r.leftUnseen} left unseen · ${r.missed} missed.',
              style: context.text.caption,
            ),
            const SizedBox(height: AppSpacing.md),
            _tileGrid([
              tile('Arrival to doctor', LucideIcons.hourglass, r.toDoctor),
              tile('With the doctor', LucideIcons.stethoscope, r.withDoctor),
              tile('Arrival to sign-off', LucideIcons.clock, r.total),
              tile('Arrival to ready', opdVisitStateIcon(OpdVisitState.ready), r.toReady),
            ]),
          ],
        ),
      ),
    );
  }

  // ── Bookings nobody kept ───────────────────────────────────────────────
  /// The missed list, as a sliver: a fortnight of no-shows is built as it
  /// scrolls in.
  Widget _buildMissed(
    BuildContext context,
    List<ClinicalService> missed,
    Map<String, Patient> patientsById,
    bool canEdit,
  ) {
    if (missed.isEmpty) {
      return SliverToBoxAdapter(
        child: AppEmptyState.card(
          icon: LucideIcons.userCheck,
          title: 'No Missed Visits',
          message:
              'Every booking of the last ${_missedLookback.inDays} days '
              'was kept, rebooked or closed.',
        ),
      );
    }
    final colors = context.colors;
    return DecoratedSliver(
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: AppRadius.cardAll,
        border: Border.all(color: colors.border),
      ),
      sliver: SliverPadding(
        padding: AppInsets.card,
        sliver: SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppSectionHeader(
                    title: 'Missed Visits',
                    icon: opdVisitStateIcon(OpdVisitState.noShow),
                    tintTitle: false,
                    trailing: AppBadge(
                      label: '${missed.length} to follow up',
                      color: opdVisitStateHue(colors, OpdVisitState.noShow),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Bookings of the last ${_missedLookback.inDays} days the patient '
                    'did not come to, with no later visit at that clinic. Rebook '
                    'them, check them in if they have come, or close them with a reason.',
                    style: context.text.caption,
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
              ),
            ),
            SliverList.separated(
              itemCount: missed.length,
              separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
              itemBuilder: (context, i) => _MissedVisitCard(
                key: ValueKey(missed[i].id),
                visit: missed[i],
                patient: patientsById[missed[i].patientId],
                canEdit: canEdit,
                onOpen: () => _open(missed[i]),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── A section per clinic, for one day ──────────────────────────────────
  /// Who is in each of [clinic]'s rooms now, by room: a patient ready or in
  /// consultation there, with how long. Rooms named on no patient are free.
  Map<String, ClinicalService> _roomsInUse(OutpatientClinic clinic) => {
        for (final e in dashCtrl.allEncounters)
          if (e.type == ServiceType.opd &&
              e.clinicId == clinic.id &&
              (e.opdState == OpdVisitState.ready || e.opdState == OpdVisitState.inConsultation) &&
              (e.opdRoom?.trim().isNotEmpty ?? false))
            e.opdRoom!.trim(): e,
      };

  /// The clinics on screen that run on the day shown.
  List<OutpatientClinic> _clinicsRunning(List<OutpatientClinic> clinics) => [
        for (final c in clinics)
          if (c.operatesOn(_shownDate) &&
              _clinicInLineFilter(c) &&
              (_clinicIds.isEmpty || _clinicIds.contains(c.id)))
            c,
      ];

  /// Whether [clinic] is open as the hospital's clock reads now, on the day
  /// shown: "Open until 14:00", "Opens 08:00", "Closed at 14:00"; on another
  /// day, its hours.
  AppBadge _hoursBadge(BuildContext context, OutpatientClinic clinic) {
    final colors = context.colors;
    if (!clinic.operatesOn(_shownDate)) {
      return AppBadge(label: 'Runs ${clinic.formattedDays}', color: colors.warningStrong);
    }
    final opens = clinic.openingOn(_shownDate);
    final closes = clinic.closingOn(_shownDate);
    final hm = DateFormat('HH:mm');
    if (_shownDate != _today || closes == null) {
      return AppBadge(label: 'Runs ${clinic.formattedHours}', color: colors.successStrong);
    }
    final now = onHospitalClock(DateTime.now(), _offset);
    final wall = DateTime(now.year, now.month, now.day, now.hour, now.minute);
    if (wall.isBefore(opens)) {
      return AppBadge(label: 'Opens ${hm.format(opens)}', color: colors.info);
    }
    if (wall.isBefore(closes)) {
      return AppBadge(label: 'Open until ${hm.format(closes)}', color: colors.successStrong);
    }
    return AppBadge(label: 'Closed at ${hm.format(closes)}', color: colors.textMuted);
  }

  /// Whether [clinic] has closed for today, as the hospital's clock reads
  /// now. Only today: another day shown is never "closed now".
  bool _closedNow(OutpatientClinic clinic) {
    if (_shownDate != _today || !clinic.operatesOn(_shownDate)) return false;
    final closes = clinic.closingOn(_shownDate);
    if (closes == null) return false;
    final now = onHospitalClock(DateTime.now(), _offset);
    return !DateTime(now.year, now.month, now.day, now.hour, now.minute).isBefore(closes);
  }

  List<Widget> _buildClinicSections(
    BuildContext context,
    List<ClinicalService> visits,
    List<OutpatientClinic> configuredClinics,
    Map<String, Patient> patientsById,
    bool canEdit, {
    bool listEmpty = false,
    Map<String, CheckpointDueSummary> careDue = const {},
  }) {
    final running = {for (final c in _clinicsRunning(configuredClinics)) c.id};
    final grouped = <String?, List<ClinicalService>>{};
    for (final v in visits) {
      final known = configuredClinics.any((c) => c.id == v.clinicId);
      grouped.putIfAbsent(known ? v.clinicId : null, () => []).add(v);
    }

    final sections = <Widget>[];
    for (final clinic in configuredClinics) {
      // A clinic running today is listed before its first patient arrives:
      // the clerk sees it, and how full it is.
      final clinicVisits =
          grouped[clinic.id] ?? (listEmpty && running.contains(clinic.id) ? const <ClinicalService>[] : null);
      if (clinicVisits == null) continue;
      final cap = clinic.dailyCapacity;
      final booked = cap == null ? 0 : clinic.visitsOn(_shownDate, dashCtrl.allEncounters);
      sections.add(
        _section(
          context,
          title: clinic.name,
          icon: LucideIcons.stethoscope,
          badges: [
            AppBadge.neutral(context, clinic.code),
            _hoursBadge(context, clinic),
            if (cap != null)
              AppBadge(
                key: Key('opd-capacity-${clinic.id}'),
                label: '$booked / $cap booked',
                color: booked >= cap ? context.colors.warningStrong : context.colors.info,
                icon: LucideIcons.users,
              ),
          ],
          details: [
            if (clinic.attendingDoctor?.isNotEmpty == true)
              (LucideIcons.user, clinic.attendingDoctor!),
            if (clinic.location?.isNotEmpty == true)
              (LucideIcons.mapPin, clinic.location!),
          ],
          visits: clinicVisits,
          patientsById: patientsById,
          canEdit: canEdit,
          showClinic: false,
          clinic: clinic,
          careDue: careDue,
        ),
      );
    }
    final unassigned = grouped[null];
    if (unassigned != null) {
      sections.add(
        _section(
          context,
          title: 'No clinic assigned',
          icon: LucideIcons.layoutGrid,
          visits: unassigned,
          patientsById: patientsById,
          canEdit: canEdit,
          showClinic: true,
          // Not one clinic's queue: nobody's next patient.
          allowCallNext: false,
          careDue: careDue,
        ),
      );
    }
    return sections;
  }

  // ── A section per day, for one week ────────────────────────────────────
  List<Widget> _buildDateSections(
    BuildContext context,
    List<ClinicalService> visits,
    Map<String, Patient> patientsById,
    bool canEdit, {
    Map<String, CheckpointDueSummary> careDue = const {},
  }) {
    final byDay = <DateTime, List<ClinicalService>>{};
    for (final v in visits) {
      byDay.putIfAbsent(_hospitalDay(v.timestamp), () => []).add(v);
    }
    final days = byDay.keys.toList()..sort();
    return [
      for (final day in days)
        _section(
          context,
          title: _formatDateHeader(day),
          icon: LucideIcons.calendarDays,
          visits: byDay[day]!,
          patientsById: patientsById,
          canEdit: canEdit,
          showClinic: true,
          // Calling the next patient is for today's queue at one clinic: a
          // day of every clinic used to hand out another clinic's patient.
          allowCallNext: day == _today && _clinicIds.length == 1,
          careDue: careDue,
        ),
    ];
  }

  Widget _section(
    BuildContext context, {
    required String title,
    required IconData icon,
    List<Widget> badges = const [],
    List<(IconData, String)> details = const [],
    required List<ClinicalService> visits,
    required Map<String, Patient> patientsById,
    required bool canEdit,
    required bool showClinic,
    bool allowCallNext = true,
    OutpatientClinic? clinic,
    Map<String, CheckpointDueSummary> careDue = const {},
  }) {
    final colors = context.colors;
    final rooms = clinic?.rooms ?? const <String>[];
    final inUse = clinic == null ? const <String, ClinicalService>{} : _roomsInUse(clinic);
    final busyNames = {
      for (final MapEntry(key: room, value: v) in inUse.entries)
        room: patientsById[v.patientId]?.name ?? 'a patient',
    };
    final waiting = visits
        .where((v) => v.opdState == OpdVisitState.waiting)
        .length;
    final ready = visits.where((v) => v.opdState == OpdVisitState.ready).length;
    final callNext = canEdit && waiting + ready > 0 && allowCallNext;
    // Past closing, Call Next stays usable - a clinic running late still
    // calls - but stops being the screen's main action and says so.
    final afterHours = clinic != null && _closedNow(clinic);
    final writesPlans = Get.find<AuthController>().can(AppPermissions.createClinicalPlan);
    final clinicsById = {for (final c in patientCtrl.outpatientClinics) c.id: c};
    return SliverPadding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      // AppCard's shell, as a sliver: a clinic's visit cards are built as
      // they scroll in, where every card of every clinic used to be built
      // and laid out again on each change to the board.
      sliver: DecoratedSliver(
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: AppRadius.cardAll,
          border: Border.all(color: colors.border),
        ),
        sliver: SliverPadding(
          padding: AppInsets.card,
          sliver: SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppSectionHeader(
                      title: title,
                      icon: icon,
                      tintTitle: false,
                      trailing: AppBadge(
                        label:
                            '${visits.length} patient${visits.length == 1 ? '' : 's'}',
                        color: colors.accent,
                      ),
                    ),
                    if (badges.isNotEmpty || details.isNotEmpty || callNext) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Wrap(
                        spacing: AppSpacing.md,
                        runSpacing: AppSpacing.sm,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          ...badges,
                          for (final (i, text) in details)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  i,
                                  size: AppDimensions.iconXs,
                                  color: colors.textMuted,
                                ),
                                const SizedBox(width: AppSpacing.xs),
                                Flexible(
                                  child: Text(text, style: context.text.caption),
                                ),
                              ],
                            ),
                          if (callNext)
                            (afterHours ? OutlinedButton.icon : FilledButton.icon)(
                              key: Key('opd-call-next-$title'),
                              onPressed: _calling ? null : () => _callNext(visits),
                              icon: const Icon(
                                LucideIcons.megaphone,
                                size: AppDimensions.iconSm,
                              ),
                              label: Text(
                                [
                                  afterHours ? 'Call Next after hours (' : 'Call Next (',
                                  if (ready > 0) '$ready ready',
                                  if (ready > 0 && waiting > 0) ' · ',
                                  if (waiting > 0) '$waiting waiting',
                                  ')',
                                ].join(),
                              ),
                            ),
                        ],
                      ),
                    ],
                    // The clinic's rooms: who is in each and since when, or free.
                    if (rooms.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Wrap(
                        key: Key('opd-rooms-${clinic!.id}'),
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        children: [
                          for (final r in rooms)
                            if (inUse[r] case final v?)
                              AppBadge(
                                label: '$r: ${busyNames[r]} '
                                    '(${opdWaitLabel(v.consultStartedAt ?? v.readyAt ?? v.timestamp)})',
                                color: opdVisitStateHue(colors, v.opdState),
                                icon: LucideIcons.doorClosed,
                              )
                            else
                              AppBadge(
                                label: '$r free',
                                color: colors.successStrong,
                                icon: LucideIcons.doorOpen,
                                outlined: true,
                              ),
                        ],
                      ),
                    ],
                    const SizedBox(height: AppSpacing.md),
                    if (visits.isEmpty)
                      Text('Nobody booked or here yet.', style: context.text.caption),
                  ],
                ),
              ),
              SliverList.separated(
                itemCount: visits.length,
                separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
                itemBuilder: (context, i) {
                  final visit = visits[i];
                  final own = clinicsById[visit.clinicId];
                  return _VisitCard(
                    key: ValueKey(visit.id),
                    visit: visit,
                    patient: patientsById[visit.patientId],
                    reason: _reasons[visit.id],
                    offset: _offset,
                    // Still here from an earlier day than the one shown.
                    sinceDay: _hospitalDay(visit.timestamp).isBefore(_window.$1)
                        ? _hospitalDay(visit.timestamp)
                        : null,
                    // The visit's own clinic's limits, in a section of many.
                    waitLimits: own?.waitLimits ?? OpdWaitLimits.standard,
                    showClinic: showClinic,
                    canEdit: canEdit,
                    writesPlans: writesPlans,
                    onOpen: () => _open(visit),
                    onStart: _calling ? null : () => _startConsultation(visit),
                    // The visit's own clinic's rooms, in a section of many.
                    rooms: clinic?.rooms ?? own?.rooms ?? const [],
                    busyRooms: busyNames,
                    carePrompts: careDue[visit.id],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One visit in a clinic's list: who, where it stands and since when, and
/// the step on it. Tapping opens the visit itself, not the patient's chart.
class _VisitCard extends StatelessWidget {
  final ClinicalService visit;
  final Patient? patient;

  /// Why the patient came, when the visit says (opd_visit_reasons).
  final String? reason;

  /// When its wait turns amber and red: its clinic's.
  final OpdWaitLimits waitLimits;
  final bool showClinic;
  final bool canEdit;

  /// The hospital's offset from UTC, for the clock times on the card.
  final Duration? offset;

  /// The day a visit still open came in on, when it is earlier than the
  /// day shown; null otherwise.
  final DateTime? sinceDay;

  /// A clinician who takes patients from the room; anyone else (the nurse
  /// rooming them) is offered "Ready for Doctor" first.
  final bool writesPlans;
  final VoidCallback onOpen;

  /// Null while a call-in is under way.
  final VoidCallback? onStart;

  /// The clinic's rooms, and who is in each, for rooming the patient.
  final List<String> rooms;
  final Map<String, String> busyRooms;

  /// What the visit still owes in care prompts, from the board's one feed.
  final CheckpointDueSummary? carePrompts;

  const _VisitCard({
    super.key,
    required this.visit,
    required this.patient,
    this.reason,
    this.offset,
    this.sinceDay,
    this.rooms = const [],
    this.busyRooms = const {},
    this.carePrompts,
    this.waitLimits = OpdWaitLimits.standard,
    required this.showClinic,
    required this.canEdit,
    this.writesPlans = true,
    required this.onOpen,
    required this.onStart,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final state = visit.opdState;
    final finished =
        state == OpdVisitState.done ||
        state == OpdVisitState.noShow ||
        state == OpdVisitState.cancelled;

    final waitingToBeSeen = state == OpdVisitState.booked ||
        state == OpdVisitState.waiting ||
        state == OpdVisitState.ready;
    final steps = <Widget>[
      // Seen sooner: the desk or the nurse rooming the patient says so.
      if (canEdit && waitingToBeSeen)
        // By wire name: a menu reads a null choice as no choice, so
        // "Routine" is 'routine', not null.
        PopupMenuButton<String>(
          key: Key('opd-priority-${visit.id}'),
          tooltip: 'Priority',
          onSelected: (wire) => setOpdVisitPriority(visit, OpdPriority.fromWire(wire)),
          itemBuilder: (_) => [
            for (final p in OpdPriority.values)
              CheckedPopupMenuItem<String>(
                key: Key('opd-priority-${p.wire}'),
                value: p.wire,
                checked: visit.opdPriority == p,
                child: Text(p.label),
              ),
            CheckedPopupMenuItem<String>(
              key: const Key('opd-priority-routine'),
              value: 'routine',
              checked: visit.opdPriority == null,
              child: const Text('Routine'),
            ),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: AppSpacing.smPlus,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(LucideIcons.chevronsUp, size: AppDimensions.iconSm, color: colors.accent),
                const SizedBox(width: AppSpacing.xs),
                Flexible(
                  child: Text(
                    'Priority',
                    style: context.text.button.copyWith(color: colors.accent),
                  ),
                ),
              ],
            ),
          ),
        ),
      if (canEdit)
        ...switch (state) {
          OpdVisitState.booked => [
            OutlinedButton(
              key: Key('opd-check-in-${visit.id}'),
              onPressed: () =>
                  changeOpdVisitState(context, visit, OpdVisitState.waiting),
              child: const Text('Check In'),
            ),
            TextButton(
              onPressed: () =>
                  changeOpdVisitState(context, visit, OpdVisitState.noShow),
              child: const Text('No-show'),
            ),
            TextButton(
              onPressed: () =>
                  changeOpdVisitState(context, visit, OpdVisitState.cancelled),
              child: const Text('Cancel'),
            ),
          ],
          OpdVisitState.waiting => [
            if (writesPlans) ...[
              FilledButton(
                key: Key('opd-start-${visit.id}'),
                onPressed: onStart,
                child: const Text('Start Consultation'),
              ),
              OutlinedButton(
                key: Key('opd-ready-${visit.id}'),
                onPressed: () =>
                    changeOpdVisitState(
                      context,
                      visit,
                      OpdVisitState.ready,
                      rooms: rooms,
                      busyRooms: busyRooms,
                    ),
                child: const Text('Ready for Doctor'),
              ),
            ] else ...[
              FilledButton(
                key: Key('opd-ready-${visit.id}'),
                onPressed: () =>
                    changeOpdVisitState(
                      context,
                      visit,
                      OpdVisitState.ready,
                      rooms: rooms,
                      busyRooms: busyRooms,
                    ),
                child: const Text('Ready for Doctor'),
              ),
              // Nurse-led clinics see their own patients.
              TextButton(
                key: Key('opd-start-${visit.id}'),
                onPressed: onStart,
                child: const Text('Start Consultation'),
              ),
            ],
            TextButton(
              onPressed: () => changeOpdVisitState(
                context,
                visit,
                OpdVisitState.cancelled,
                cancelReason: opdLeftUnseenReason,
              ),
              child: const Text('Left Unseen'),
            ),
          ],
          OpdVisitState.ready => [
            FilledButton(
              key: Key('opd-start-${visit.id}'),
              onPressed: onStart,
              child: const Text('Start Consultation'),
            ),
            TextButton(
              onPressed: () =>
                  changeOpdVisitState(context, visit, OpdVisitState.waiting),
              child: const Text('Back to Waiting'),
            ),
            TextButton(
              onPressed: () => changeOpdVisitState(
                context,
                visit,
                OpdVisitState.cancelled,
                cancelReason: opdLeftUnseenReason,
              ),
              child: const Text('Left Unseen'),
            ),
          ],
          OpdVisitState.inConsultation => [
            FilledButton(onPressed: onOpen, child: const Text('Resume')),
            TextButton(
              onPressed: () =>
                  changeOpdVisitState(context, visit, OpdVisitState.waiting),
              child: const Text('Back to Queue'),
            ),
          ],
          OpdVisitState.noShow || OpdVisitState.cancelled => [
            TextButton(
              onPressed: () => restoreOpdVisit(visit),
              child: const Text('Restore'),
            ),
          ],
          OpdVisitState.done => const <Widget>[],
        },
    ];

    // Read as one line by a screen reader: who, where they stand, how long.
    return Semantics(
      container: true,
      label: [
        patient?.name ?? 'Unknown patient',
        state.label,
        if (reason != null && reason!.trim().isNotEmpty) reason!.trim(),
        opdVisitTimeLine(visit, offset: offset),
      ].join(', '),
      child: AppCard(
        key: Key('opd-visit-${visit.id}'),
        padding: AppInsets.cardDense,
        color: colors.inset,
        onTap: onOpen,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  patient?.name ?? 'Unknown Patient',
                  style: finished
                      ? context.text.cardTitle.copyWith(color: colors.textMuted)
                      : context.text.cardTitle,
                ),
                if (patient != null)
                  Text(
                    '${patient!.ageString} · ${patient!.gender.displayName}',
                    style: context.text.caption,
                  ),
                OpdVisitStateBadge(state: state),
              if (visit.opdPriority case final p?) OpdPriorityBadge(priority: p),
                if (patient != null && !finished)
                  AllergyBannerChip(patient: patient!, compact: true),
                if (visit.visitId != null)
                  AppBadge.neutral(context, 'Visit ${visit.visitId}'),
                if (showClinic && visit.clinicName?.isNotEmpty == true)
                  AppBadge(
                    label: visit.clinicName!,
                    color: colors.accent,
                    icon: LucideIcons.stethoscope,
                  ),
                if (sinceDay case final day?)
                  AppBadge(
                    key: Key('opd-visit-since-${visit.id}'),
                    label: 'Here since ${DateFormat('EEE d MMM').format(day)}',
                    color: colors.warningStrong,
                    icon: LucideIcons.calendarClock,
                  ),
                if (carePrompts != null) CarePromptsDueChip(summary: carePrompts),
              ],
            ),
            if (reason != null && reason!.trim().isNotEmpty) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                reason!.trim(),
                key: Key('opd-visit-reason-${visit.id}'),
                style: finished
                    ? context.text.body.copyWith(color: colors.textMuted)
                    : context.text.body,
              ),
            ],
            const SizedBox(height: AppSpacing.xs),
            _timeLine(context),
            if (opdArrivedStates.contains(state)) ...[
              const SizedBox(height: AppSpacing.xs),
              _OpdCardSignals(visit: visit),
            ],
            if (steps.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: steps,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Under a patient who is here: what waits on them. Vitals not taken yet, or
/// critical; results back, orders unseen or overdue (OrderSignalsChips). The
/// nurse sees whom to take vitals from, the doctor whose result is back.
class _OpdCardSignals extends StatelessWidget {
  final ClinicalService visit;

  const _OpdCardSignals({required this.visit});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final patients = Get.find<PatientController>();
    return Obx(() {
      VitalEntry? latest;
      for (final v in patients.allVitals) {
        if (v.encounterId != visit.id) continue;
        if (latest == null || v.timestamp.isAfter(latest.timestamp)) latest = v;
      }
      final critical = latest != null && VitalCriticality.isCritical(latest);
      return Wrap(
        key: Key('opd-signals-${visit.id}'),
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (latest == null)
            AppBadge(
              key: Key('opd-no-vitals-${visit.id}'),
              icon: LucideIcons.heartPulse,
              label: 'No vitals yet',
              color: colors.warning,
              outlined: true,
            )
          else if (critical)
            AppBadge(
              key: Key('opd-critical-vitals-${visit.id}'),
              icon: LucideIcons.triangleAlert,
              label: 'Critical vitals: ${VitalCriticality.summarise(latest) ?? ''}'.trim(),
              color: colors.danger,
            ),
          OrderSignalsChips(encounterId: visit.id),
        ],
      );
    });
  }
}

extension on _VisitCard {
  /// The time line, amber once the wait is long and red once it is too
  /// long (opdWaitLevel), with a clock so it is not read by colour alone.
  Widget _timeLine(BuildContext context) {
    final colors = context.colors;
    final level = opdWaitLevel(visit, limits: waitLimits);
    final hue = switch (level) {
      OpdWaitLevel.ok => null,
      OpdWaitLevel.long => colors.warningStrong,
      OpdWaitLevel.tooLong => colors.dangerStrong,
    };
    final line = Text(
      opdVisitTimeLine(visit, offset: offset),
      key: Key('opd-visit-time-${visit.id}'),
      style: hue == null
          ? context.text.caption
          : context.text.caption.copyWith(color: hue, fontWeight: FontWeight.w600),
    );
    if (hue == null) return line;
    return Row(
      children: [
        Icon(LucideIcons.alarmClock, size: AppDimensions.iconXs, color: hue),
        const SizedBox(width: AppSpacing.xs),
        Flexible(child: line),
      ],
    );
  }
}

/// A booking the patient did not come to: who, which clinic, when, how to
/// reach them, and what to do about it.
class _MissedVisitCard extends StatelessWidget {
  final ClinicalService visit;
  final Patient? patient;
  final bool canEdit;
  final VoidCallback onOpen;

  const _MissedVisitCard({
    super.key,
    required this.visit,
    required this.patient,
    required this.canEdit,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final daysAgo = DateUtils.dateOnly(
      DateTime.now(),
    ).difference(DateUtils.dateOnly(visit.timestamp)).inDays;
    final when = DateFormat('EEE d MMM, HH:mm').format(visit.timestamp);
    final ago = switch (daysAgo) {
      <= 0 => 'today',
      1 => 'yesterday',
      _ => '$daysAgo days ago',
    };
    final phones =
        patient?.phoneNumbers.where((p) => p.trim().isNotEmpty).toList() ??
        const [];

    return AppCard(
      key: Key('opd-missed-${visit.id}'),
      padding: AppInsets.cardDense,
      color: colors.inset,
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                patient?.name ?? 'Unknown Patient',
                style: context.text.cardTitle,
              ),
              if (visit.clinicName?.isNotEmpty == true)
                AppBadge(
                  label: visit.clinicName!,
                  color: colors.accent,
                  icon: LucideIcons.stethoscope,
                ),
              if (visit.visitId != null)
                AppBadge.neutral(context, 'Visit ${visit.visitId}'),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text('Booked for $when · missed $ago', style: context.text.caption),
          if (phones.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xxs),
            Row(
              children: [
                Icon(
                  LucideIcons.phone,
                  size: AppDimensions.iconXs,
                  color: colors.textMuted,
                ),
                const SizedBox(width: AppSpacing.xs),
                Flexible(
                  child: Text(phones.join(' · '), style: context.text.caption),
                ),
              ],
            ),
          ],
          if (canEdit) ...[
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                if (patient != null)
                  FilledButton(
                    key: Key('opd-rebook-${visit.id}'),
                    onPressed: () => showScheduleOpdVisitDialog(
                      context,
                      patient: patient,
                      clinicId: visit.clinicId,
                    ),
                    child: const Text('Rebook'),
                  ),
                OutlinedButton(
                  key: Key('opd-missed-check-in-${visit.id}'),
                  onPressed: () async {
                    if (await changeOpdVisitState(
                      context,
                      visit,
                      OpdVisitState.waiting,
                    )) {
                      onOpen();
                    }
                  },
                  child: const Text('Check In Now'),
                ),
                TextButton(
                  key: Key('opd-missed-close-${visit.id}'),
                  onPressed: () => changeOpdVisitState(
                    context,
                    visit,
                    OpdVisitState.cancelled,
                  ),
                  child: const Text('Close'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
