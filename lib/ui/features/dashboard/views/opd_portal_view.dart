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
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/outpatient_clinic.dart';
import '../../../../data/models/opd_wait_report.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/services/database_service.dart';
import '../../../design_system/design_system.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../patient/widgets/opd/opd_visit_actions.dart';
import '../../../widgets/allergy_banner_chip.dart';
import '../controllers/dashboard_controller.dart';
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
  DateTime _selectedDate = DateTime.now();
  String? _selectedClinicId; // null = All Clinics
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
        if (queryParams.containsKey('clinicId')) {
          _selectedClinicId = queryParams['clinicId'];
        }
        _lineFilter = queryParams['line'];
        _mineOnly = queryParams['mine'] == '1';
        if (queryParams.containsKey('date')) {
          final parsed = DateTime.tryParse(queryParams['date']!);
          if (parsed != null) _selectedDate = parsed;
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
    if (_selectedClinicId != null && _selectedClinicId!.isNotEmpty) {
      params['clinicId'] = _selectedClinicId!;
    }
    if (_lineFilter != null) params['line'] = _lineFilter!;
    params['date'] = DateFormat('yyyy-MM-dd').format(_selectedDate);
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
      initialDate: _selectedDate,
    );
    if (picked != null) {
      setState(() => _selectedDate = picked);
      _updateUrl();
    }
  }

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  /// The days on screen: the selected day, or the Monday-to-Sunday week it
  /// falls in. The date view used to list every OPD visit ever recorded.
  (DateTime, DateTime) get _window {
    final day = _day(_selectedDate);
    if (_groupingMode == OpdGroupingMode.groupByClinic) {
      return (day, day.add(const Duration(days: 1)));
    }
    final monday = day.subtract(Duration(days: day.weekday - 1));
    return (monday, monday.add(const Duration(days: 7)));
  }

  String _formatDateHeader(DateTime date) {
    final diff = _day(date).difference(_day(DateTime.now())).inDays;
    final full = DateFormat('EEEE, MMM d, yyyy').format(date);
    return switch (diff) {
      0 => 'Today — $full',
      1 => 'Tomorrow — $full',
      -1 => 'Yesterday — $full',
      _ => full,
    };
  }

  void _open(ClinicalService visit) => context.go(AppLinks.encounter(visit.id));

  /// Calls the next patient at [visits]' clinic in - the one ready longest,
  /// else the one waiting longest - and opens their visit.
  Future<void> _callNext(List<ClinicalService> visits) async {
    final next = nextOpdPatient(visits);
    if (next == null) return;
    if (await changeOpdVisitState(
          context,
          next,
          OpdVisitState.inConsultation,
        ) &&
        mounted) {
      _open(next);
    }
  }

  Future<void> _startConsultation(ClinicalService visit) async {
    if (await changeOpdVisitState(
          context,
          visit,
          OpdVisitState.inConsultation,
        ) &&
        mounted) {
      _open(visit);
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
      final filtered = dashCtrl.allEncounters.where((e) {
        if (e.type != ServiceType.opd) return false;
        if (_mineOnly && (me == null || e.attendingId != me)) return false;
        if (_lineFilter != null &&
            (e.serviceLineId ?? 'general') != _lineFilter) {
          return false;
        }
        if (_selectedClinicId != null && e.clinicId != _selectedClinicId) {
          return false;
        }
        if (query.isNotEmpty) {
          final haystack = [
            patientsById[e.patientId]?.name,
            e.icrcId,
            e.clinicName,
            auth.getUserName(e.attendingId, fallback: ''),
            auth.getUserName(e.createdBy, fallback: ''),
          ].whereType<String>().join(' ').toLowerCase();
          if (!haystack.contains(query)) return false;
        }
        return true;
      }).toList();
      final visits =
          filtered
              .where(
                (e) => !e.timestamp.isBefore(from) && e.timestamp.isBefore(to),
              )
              .toList()
            ..sort(compareOpdQueue);
      // Missed is worked out over every OPD visit, not just the filtered
      // ones: a rebooking is a later visit whatever the search says.
      final missedIds = {
        for (final v in missedOpdVisits(
          dashCtrl.allEncounters.where((e) => e.type == ServiceType.opd),
          since: DateTime.now().subtract(_missedLookback),
        ))
          v.id,
      };
      final missed = filtered.where((v) => missedIds.contains(v.id)).toList()
        ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
      final showMissed = _groupingMode == OpdGroupingMode.missed;
      _askReasons([...visits, ...missed]);

      int count(OpdVisitState s) => visits.where((v) => v.opdState == s).length;

      return LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          controller: rememberedScroll('page'),
          padding: AppInsets.pageFor(constraints.maxWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppPageHeader(
                title: 'Outpatient (OPD) Portal',
                subtitle:
                    'Clinic queues: who is booked, who is waiting and for how long, who is being seen.',
                icon: LucideIcons.stethoscope,
                actions: [
                  FilledButton.icon(
                    onPressed: () => showScheduleOpdVisitDialog(context),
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
              if (showMissed)
                ..._buildMissed(context, missed, patientsById, canEdit)
              else if (_groupingMode == OpdGroupingMode.waits)
                ..._buildWaits(context, visits, configuredClinics, from, to)
              else ...[
                _buildMetrics(
                  booked: count(OpdVisitState.booked),
                  waiting: count(OpdVisitState.waiting),
                  ready: count(OpdVisitState.ready),
                  inConsultation: count(OpdVisitState.inConsultation),
                  done: count(OpdVisitState.done),
                  noShow: count(OpdVisitState.noShow),
                  cancelled: count(OpdVisitState.cancelled),
                ),
                const SizedBox(height: AppSpacing.xxl),
                if (visits.isEmpty)
                  AppEmptyState.card(
                    icon: LucideIcons.clipboardList,
                    title: 'No OPD Visits Found',
                    message: _groupingMode == OpdGroupingMode.groupByClinic
                        ? 'No outpatient visits for ${DateFormat('MMMM d, yyyy').format(_selectedDate)}'
                              '${_searchQuery.isNotEmpty ? ' matching the search.' : '.'}'
                        : 'No outpatient visits in the week of ${DateFormat('MMMM d').format(from)}'
                              '${_searchQuery.isNotEmpty ? ' matching the search.' : '.'}',
                  )
                else if (_groupingMode == OpdGroupingMode.groupByClinic)
                  ..._buildClinicSections(
                    context,
                    visits,
                    configuredClinics,
                    patientsById,
                    canEdit,
                  )
                else
                  ..._buildDateSections(context, visits, patientsById, canEdit),
              ],
            ],
          ),
        ),
      );
    });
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
        ? DateFormat('EEE, MMM d, yyyy').format(_selectedDate)
        : 'Week of ${DateFormat('MMM d').format(from)} – '
              '${DateFormat('MMM d').format(to.subtract(const Duration(days: 1)))}';

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
              if (activeLines.isNotEmpty)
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
                        final clinic = configuredClinics.firstWhereOrNull(
                          (c) => c.id == _selectedClinicId,
                        );
                        if (clinic != null && !_clinicInLineFilter(clinic)) {
                          _selectedClinicId = null;
                        }
                      });
                      _updateUrl();
                    },
                  ),
                ),
              ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppDimensions.dialogSmall,
                ),
                child: DropdownButtonFormField<String?>(
                  isExpanded: true,
                  initialValue:
                      configuredClinics.any((c) => c.id == _selectedClinicId)
                      ? _selectedClinicId
                      : null,
                  decoration: const InputDecoration(
                    labelText: 'Clinic',
                    isDense: true,
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('All Outpatient Clinics'),
                    ),
                    for (final c in configuredClinics.where(
                      _clinicInLineFilter,
                    ))
                      DropdownMenuItem<String?>(
                        value: c.id,
                        child: Text('${c.name} (${c.code})'),
                      ),
                  ],
                  onChanged: (val) {
                    setState(() => _selectedClinicId = val);
                    _updateUrl();
                  },
                ),
              ),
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
          const SizedBox(height: AppSpacing.md),
          AppSearchField(
            controller: _searchCtrl,
            hintText: 'Search patient name, ICRC ID, clinic or clinician…',
            onChanged: (val) {
              portalMemory.search = val;
              setState(() => _searchQuery = val.trim());
            },
          ),
        ],
      ),
    );
  }

  /// Asks for the reasons of [visits] when they are not the ones last asked
  /// about, or those answers are two minutes old. The answer arrives after
  /// this build; nothing observable changes here.
  void _askReasons(List<ClinicalService> visits) {
    final ids = [for (final v in visits) v.id]..sort();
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
        title: 'Booked',
        value: '$booked',
        icon: opdVisitStateIcon(OpdVisitState.booked),
        color: opdVisitStateHue(colors, OpdVisitState.booked),
      ),
      AppStatCard(
        title: 'Waiting',
        value: '$waiting',
        icon: opdVisitStateIcon(OpdVisitState.waiting),
        color: opdVisitStateHue(colors, OpdVisitState.waiting),
      ),
      AppStatCard(
        title: 'Ready',
        value: '$ready',
        icon: opdVisitStateIcon(OpdVisitState.ready),
        color: opdVisitStateHue(colors, OpdVisitState.ready),
      ),
      AppStatCard(
        title: 'In Consultation',
        value: '$inConsultation',
        icon: opdVisitStateIcon(OpdVisitState.inConsultation),
        color: opdVisitStateHue(colors, OpdVisitState.inConsultation),
      ),
      AppStatCard(
        title: 'Completed',
        value: '$done',
        icon: opdVisitStateIcon(OpdVisitState.done),
        color: opdVisitStateHue(colors, OpdVisitState.done),
      ),
      AppStatCard(
        title: 'No-show',
        value: '$noShow',
        icon: opdVisitStateIcon(OpdVisitState.noShow),
        color: opdVisitStateHue(colors, OpdVisitState.noShow),
      ),
      AppStatCard(
        title: 'Cancelled',
        value: '$cancelled',
        icon: opdVisitStateIcon(OpdVisitState.cancelled),
        color: opdVisitStateHue(colors, OpdVisitState.cancelled),
      ),
    ];
    // Four to a row: the queue as it stands, then how the day ended.
    return _tileGrid(tiles);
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
  List<Widget> _buildMissed(
    BuildContext context,
    List<ClinicalService> missed,
    Map<String, Patient> patientsById,
    bool canEdit,
  ) {
    if (missed.isEmpty) {
      return [
        AppEmptyState.card(
          icon: LucideIcons.userCheck,
          title: 'No Missed Visits',
          message:
              'Every booking of the last ${_missedLookback.inDays} days '
              'was kept, rebooked or closed.',
        ),
      ];
    }
    final colors = context.colors;
    return [
      AppCard(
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
            for (final (i, visit) in missed.indexed) ...[
              if (i > 0) const SizedBox(height: AppSpacing.sm),
              _MissedVisitCard(
                key: ValueKey(visit.id),
                visit: visit,
                patient: patientsById[visit.patientId],
                canEdit: canEdit,
                onOpen: () => _open(visit),
              ),
            ],
          ],
        ),
      ),
    ];
  }

  // ── A section per clinic, for one day ──────────────────────────────────
  List<Widget> _buildClinicSections(
    BuildContext context,
    List<ClinicalService> visits,
    List<OutpatientClinic> configuredClinics,
    Map<String, Patient> patientsById,
    bool canEdit,
  ) {
    final grouped = <String?, List<ClinicalService>>{};
    for (final v in visits) {
      final known = configuredClinics.any((c) => c.id == v.clinicId);
      grouped.putIfAbsent(known ? v.clinicId : null, () => []).add(v);
    }

    final sections = <Widget>[];
    for (final clinic in configuredClinics) {
      final clinicVisits = grouped[clinic.id];
      if (clinicVisits == null) continue;
      sections.add(
        _section(
          context,
          title: clinic.name,
          icon: LucideIcons.stethoscope,
          badges: [
            AppBadge.neutral(context, clinic.code),
            AppBadge(
              label: clinic.operatesOn(_selectedDate)
                  ? 'Open ${clinic.formattedHours}'
                  : 'Runs ${clinic.formattedDays}',
              color: clinic.operatesOn(_selectedDate)
                  ? context.colors.successStrong
                  : context.colors.warningStrong,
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
    bool canEdit,
  ) {
    final byDay = <DateTime, List<ClinicalService>>{};
    for (final v in visits) {
      byDay.putIfAbsent(_day(v.timestamp), () => []).add(v);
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
          // Calling the next patient is for today's queue.
          allowCallNext: _day(day) == _day(DateTime.now()),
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
  }) {
    final colors = context.colors;
    final waiting = visits
        .where((v) => v.opdState == OpdVisitState.waiting)
        .length;
    final ready = visits.where((v) => v.opdState == OpdVisitState.ready).length;
    final callNext = canEdit && waiting + ready > 0 && allowCallNext;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      child: AppCard(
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
                    FilledButton.icon(
                      key: Key('opd-call-next-$title'),
                      onPressed: () => _callNext(visits),
                      icon: const Icon(
                        LucideIcons.megaphone,
                        size: AppDimensions.iconSm,
                      ),
                      label: Text(
                        [
                          'Call Next (',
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
            const SizedBox(height: AppSpacing.md),
            for (final (i, visit) in visits.indexed) ...[
              if (i > 0) const SizedBox(height: AppSpacing.sm),
              RepaintBoundary(
                key: ValueKey(visit.id),
                child: _VisitCard(
                  visit: visit,
                  patient: patientsById[visit.patientId],
                  reason: _reasons[visit.id],
                  // The visit's own clinic's limits, in a section of many.
                  waitLimits: patientCtrl.outpatientClinics
                          .firstWhereOrNull((c) => c.id == visit.clinicId)
                          ?.waitLimits ??
                      OpdWaitLimits.standard,
                  showClinic: showClinic,
                  canEdit: canEdit,
                  writesPlans: Get.find<AuthController>().can(
                    AppPermissions.createClinicalPlan,
                  ),
                  onOpen: () => _open(visit),
                  onStart: () => _startConsultation(visit),
                ),
              ),
            ],
          ],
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

  /// A clinician who takes patients from the room; anyone else (the nurse
  /// rooming them) is offered "Ready for Doctor" first.
  final bool writesPlans;
  final VoidCallback onOpen;
  final VoidCallback onStart;

  const _VisitCard({
    required this.visit,
    required this.patient,
    this.reason,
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

    final steps = <Widget>[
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
                    changeOpdVisitState(context, visit, OpdVisitState.ready),
                child: const Text('Ready for Doctor'),
              ),
            ] else ...[
              FilledButton(
                key: Key('opd-ready-${visit.id}'),
                onPressed: () =>
                    changeOpdVisitState(context, visit, OpdVisitState.ready),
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
              onPressed: () =>
                  changeOpdVisitState(context, visit, OpdVisitState.cancelled),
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
              onPressed: () =>
                  changeOpdVisitState(context, visit, OpdVisitState.cancelled),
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

    return AppCard(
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
              if (patient != null && !finished)
                AllergyBannerChip(patient: patient!, compact: true),
              if (visit.icrcId != null)
                AppBadge.neutral(context, 'ICRC ${visit.icrcId}'),
              if (showClinic && visit.clinicName?.isNotEmpty == true)
                AppBadge(
                  label: visit.clinicName!,
                  color: colors.accent,
                  icon: LucideIcons.stethoscope,
                ),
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
    );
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
      opdVisitTimeLine(visit),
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
              if (visit.icrcId != null)
                AppBadge.neutral(context, 'ICRC ${visit.icrcId}'),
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
