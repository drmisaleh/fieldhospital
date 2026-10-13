import 'dart:async';

import 'package:board_datetime_picker/board_datetime_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/routes/app_routes.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/care_unit_routing.dart';
import '../../../../data/models/casualty_board.dart';
import '../../../../data/models/checkpoint_form.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/er_board.dart';
import '../../../../data/models/er_room.dart';
import '../../../../data/models/lab_draw_schedule.dart' show facilityOffsetForZone;
import '../../../../data/models/service_line.dart';
import '../../../../data/services/database_service.dart';
import '../../../design_system/design_system.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../patient/widgets/checkpoint_forms/care_prompts_due_chip.dart';
import '../../patient/widgets/trauma/primary_survey_age.dart';
import '../../../../data/models/primary_survey.dart';
import '../../patient/widgets/maternity/maternity_views.dart';
import '../../workspace/widgets/remembers_portal_view.dart';
import '../controllers/dashboard_controller.dart';
import '../controllers/ward_order_signals_controller.dart';
import '../widgets/stale_visits_notice.dart';
import '../widgets/er_visit_card.dart';
import '../widgets/schedule_visit_dialog.dart';

/// The ER board: everyone in the ER now, sickest first, or one day's
/// arrivals. Which visits, in what order and what is counted are ErBoard's
/// rules; this draws them.
class ErPortalTab extends StatefulWidget {
  const ErPortalTab({super.key});

  @override
  State<ErPortalTab> createState() => _ErPortalTabState();
}

class _ErPortalTabState extends State<ErPortalTab> with RemembersPortalView {
  final DashboardController dashCtrl = Get.find<DashboardController>();
  final PatientController patientCtrl = Get.find<PatientController>();

  ErBoardQuery _query = const ErBoardQuery();
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _searchDebounce;
  bool _urlSynced = false;

  /// The board's clock: stays and "today" move on each minute.
  DateTime _now = DateTime.now();
  Timer? _tick;

  /// The hospital's offset from UTC (hospital_settings.time_zone); until it
  /// is read, the device's clock stands in.
  Duration? _offset;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
    _loadClock();
    // Each card's orders - new results, unseen and overdue orders, a
    // disposition waiting to be carried out - while the board is on screen.
    WardOrderSignalsController.retain(ServiceType.er);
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
    // The search box is not in the URL: it is usually a patient's name.
    _searchCtrl.text = portalMemory.search;
    var params = const <String, String>{};
    try {
      params = GoRouterState.of(context).uri.queryParameters;
    } catch (_) {
      // Not under a route (a widget test).
    }
    _query = ErBoardQuery.fromParams(params, search: portalMemory.search.trim());
  }

  @override
  void dispose() {
    WardOrderSignalsController.release(ServiceType.er);
    _tick?.cancel();
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _setQuery(ErBoardQuery query) {
    setState(() => _query = query);
    final params = query.toParams();
    try {
      context.replace(
        Uri(path: Routes.ER_PORTAL, queryParameters: params.isEmpty ? null : params).toString(),
      );
    } catch (_) {
      // Not under a router (a widget test): the board still narrows.
    }
  }

  void _onSearch(String value) {
    portalMemory.search = value;
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted && value.trim() != _query.search) {
        setState(() => _query = _query.copyWith(search: value.trim()));
      }
    });
  }

  Future<void> _pickDay() async {
    final today = ErBoard.today(_now, _offset);
    final picked = await showBoardDateTimePicker(
      context: context,
      pickerType: DateTimePickerType.date,
      initialDate: _query.day ?? today,
      maximumDate: today,
    );
    if (picked != null) {
      _setQuery(_query.copyWith(day: DateTime(picked.year, picked.month, picked.day)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final phone = constraints.maxWidth < AppBreakpoints.phone;
        return Obx(() {
          final encounters = dashCtrl.allEncounters.toList();
          final patientsById = Map.of(patientCtrl.patientsById);
          final today = ErBoard.today(_now, _offset);
          final day = _query.day ?? today;
          final rows = ErBoard.rows(
            encounters,
            patientsById: patientsById,
            query: _query,
            now: _now,
            offset: _offset,
            me: Get.find<AuthController>().user.value?.uid,
          );
          return CustomScrollView(
            controller: rememberedScroll('page'),
            slivers: [
              SliverPadding(
                padding: AppInsets.pageFor(constraints.maxWidth).copyWith(bottom: 0),
                sliver: SliverList.list(
                  children: [
                    _header(),
                    const SizedBox(height: AppSpacing.lg),
                    _toolbar(
                      phone: phone,
                      counts: ErBoard.viewCounts(encounters, day: day, now: _now, offset: _offset),
                      day: day,
                      today: today,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    // A maternity line's view leads with who is in labour.
                    if (patientCtrl.serviceLineById(_query.line)?.usesMaternityRecords == true) ...[
                      const LabourBoard(),
                      const SizedBox(height: AppSpacing.lg),
                    ],
                    ...() {
                      final summary = ErBoard.summary(rows);
                      final stale = summary.overADay;
                      return [
                        _stats(summary, phone: phone),
                        if (_query.view == ErBoardView.now && stale > 0) ...[
                          const SizedBox(height: AppSpacing.lg),
                          StaleVisitsNotice(
                            key: const Key('er-stale-visits'),
                            title: stale == 1
                                ? '1 patient has been in the ER for more than a day'
                                : '$stale patients have been in the ER for more than a day',
                            message: 'They may have left or moved without the visit being '
                                'closed. Check each one: carry out its disposition, or close '
                                'it as opened in error.',
                          ),
                        ],
                      ];
                    }(),
                    const SizedBox(height: AppSpacing.xl),
                    Text(
                      _query.view == ErBoardView.now
                          ? 'In the ER now, sickest first'
                          : 'Arrivals on ${DateFormat('EEEE d MMMM yyyy').format(day)}',
                      style: context.text.sectionTitle,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (rows.isEmpty) _empty(),
                  ],
                ),
              ),
              // One feed for the care prompts every visit shown still owes,
              // and one for each visit's latest primary survey.
              LatestPrimarySurveysBuilder(
                encounterIds: [for (final r in rows) r.encounter.id],
                builder: (context, surveys) => CarePromptsDueBuilder(
                  encounterIds: [for (final r in rows) r.encounter.id],
                  builder: (context, due) {
                    final entries = _entries(rows, encounters, due, surveys);
                    return SliverPadding(
                      padding: AppInsets.pageFor(constraints.maxWidth).copyWith(top: 0),
                      sliver: SliverList.builder(
                        itemCount: entries.length,
                        itemBuilder: (context, i) => entries[i].build(context, phone),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        });
      },
    );
  }

  /// The rows as the list draws them: under a header per room once rooms
  /// are set up (and the board is not narrowed to one), in the board's
  /// order within each.
  List<_Entry> _entries(
    List<CasualtyRow> rows,
    List<ClinicalService> encounters,
    Map<String, CheckpointDueSummary> due,
    Map<String, PrimarySurvey> surveys,
  ) {
    final rooms = patientCtrl.erRooms.toList()
      ..sort((a, b) => a.sortOrder != b.sortOrder ? a.sortOrder.compareTo(b.sortOrder) : a.name.compareTo(b.name));
    if (_query.room != null || !rooms.any((r) => r.isActive)) {
      return [
        for (final r in rows) _RowEntry(r, _now, due[r.encounter.id], surveys[r.encounter.id]),
      ];
    }
    final occupancy = CareUnitRouter.erRoomOccupancy(encounters);
    final entries = <_Entry>[];
    for (final room in rooms) {
      final inRoom = rows.where((r) => r.encounter.erRoomId == room.id).toList();
      if (inRoom.isEmpty) continue;
      entries.add(_RoomHeader(
        name: room.label,
        color: room.displayColor,
        visits: inRoom.length,
        occupied: occupancy[room.id] ?? 0,
        capacity: room.capacity,
      ));
      entries.addAll(inRoom.map((r) => _RowEntry(r, _now, due[r.encounter.id], surveys[r.encounter.id])));
    }
    final unassigned = rows.where((r) => !rooms.any((room) => room.id == r.encounter.erRoomId)).toList();
    if (unassigned.isNotEmpty) {
      entries.add(_RoomHeader(name: 'Not assigned to a room', color: null, visits: unassigned.length));
      entries.addAll(unassigned.map((r) => _RowEntry(r, _now, due[r.encounter.id], surveys[r.encounter.id])));
    }
    return entries;
  }

  Widget _header() {
    final canRegister = Get.find<AuthController>().can(AppPermissions.createEncounter);
    return AppPageHeader(
      title: 'Emergency Room (ER)',
      subtitle: 'Who is in the ER now, sickest first, and each day\'s arrivals.',
      icon: LucideIcons.shieldAlert,
      color: context.colors.danger,
      actions: [
        // Only for whoever may open an encounter: the database refuses
        // anybody else.
        if (canRegister)
          FilledButton.icon(
            key: const Key('er-new-visit'),
            onPressed: () => showScheduleVisitDialog(context, initialServiceType: ServiceType.er),
            icon: const Icon(LucideIcons.plus, size: AppDimensions.iconSm),
            label: const Text('New ER Visit'),
          ),
      ],
    );
  }

  Widget _toolbar({
    required bool phone,
    required Map<ErBoardView, int> counts,
    required DateTime day,
    required DateTime today,
  }) {
    final colors = context.colors;
    final viewSwitch = AppTabBar<ErBoardView>(
      tabKey: const Key('er-view'),
      fitContent: !phone,
      selectedValue: _query.view,
      items: [
        for (final v in ErBoardView.values)
          AppTabItem(
            value: v,
            label: v.label,
            customTab: Text(
              v == ErBoardView.day ? v.label : '${v.label} · ${counts[v] ?? 0}',
              key: Key('er-view-${v.name}'),
            ),
          ),
      ],
      onSelected: (v) => _setQuery(_query.copyWith(view: v)),
    );

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.md,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              viewSwitch,
              if (_query.view == ErBoardView.day)
                OutlinedButton.icon(
                  key: const Key('er-pick-day'),
                  onPressed: _pickDay,
                  icon: const Icon(LucideIcons.calendar, size: AppDimensions.iconSm),
                  label: Text(day == today ? 'Today' : DateFormat('d MMM yyyy').format(day)),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          LayoutBuilder(builder: (context, constraints) {
            final search = AppSearchField(
              controller: _searchCtrl,
              hintText: 'Search by patient, complaint, Visit ID or casualty tag',
              onChanged: _onSearch,
            );
            final filters = Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _filterMenu(colors),
                if (_query.isNarrowed)
                  TextButton.icon(
                    key: const Key('er-reset'),
                    onPressed: _clearAll,
                    icon: const Icon(LucideIcons.funnelX, size: AppDimensions.iconSm),
                    label: const Text('Clear all'),
                  ),
              ],
            );
            // The width the row needs grows with the text in it.
            if (constraints.maxWidth / AppDimensions.textFactor(context) < AppBreakpoints.compact) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [search, const SizedBox(height: AppSpacing.md), filters],
              );
            }
            return Row(
              children: [
                Expanded(child: search),
                const SizedBox(width: AppSpacing.md),
                filters,
              ],
            );
          }),
          ..._activeFilters(colors),
        ],
      ),
    );
  }

  void _clearAll() {
    _searchDebounce?.cancel();
    _searchCtrl.clear();
    portalMemory.search = '';
    _setQuery(_query.cleared);
  }

  List<ErRoom> get _rooms => patientCtrl.erRooms.where((r) => r.isActive).toList()
    ..sort((a, b) => a.sortOrder != b.sortOrder ? a.sortOrder.compareTo(b.sortOrder) : a.name.compareTo(b.name));

  List<ServiceLine> get _lines => patientCtrl.serviceLines.where((l) => l.isActive).toList()
    ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

  /// The chosen room's name; null when none is chosen.
  String? _roomName(List<ErRoom> rooms) => switch (_query.room) {
        null => null,
        'none' => 'Not assigned to a room',
        final id => rooms.where((r) => r.id == id).firstOrNull?.name ?? 'A room no longer in use',
      };

  /// The chosen service line's name; null when none is chosen.
  String? _lineName(List<ServiceLine> lines) => switch (_query.line) {
        null => null,
        'general' => 'General',
        final id => lines.where((l) => l.id == id).firstOrNull?.name ?? 'A line no longer in use',
      };

  /// Every filter in one menu: who, triage, room and service line. Room and
  /// line are offered once either is set up.
  Widget _filterMenu(AppColors colors) {
    final rooms = _rooms;
    final lines = _lines;
    final on = [
      _query.mine,
      _query.notSeen,
      _query.triage != null,
      _query.room != null,
      _query.line != null,
    ].where((f) => f).length;

    return MenuAnchor(
      menuChildren: [
        CheckboxMenuButton(
          key: const Key('er-filter-mine'),
          value: _query.mine,
          closeOnActivate: false,
          onChanged: (_) => _setQuery(_query.copyWith(mine: !_query.mine)),
          child: const Text('My patients'),
        ),
        CheckboxMenuButton(
          key: const Key('er-filter-not-seen'),
          value: _query.notSeen,
          closeOnActivate: false,
          onChanged: (_) => _setQuery(_query.copyWith(notSeen: !_query.notSeen)),
          child: const Text('Not yet seen'),
        ),
        const Divider(height: AppSpacing.sm),
        SubmenuButton(
          key: const Key('er-filter-triage'),
          leadingIcon: const Icon(LucideIcons.siren, size: AppDimensions.iconSm),
          menuChildren: [
            _option(
              key: const Key('er-triage-any'),
              label: 'Any triage',
              selected: _query.triage == null,
              onPressed: () => _setQuery(_query.copyWith(clearTriage: true)),
            ),
            for (final t in ErTriageLevel.values)
              _option(
                key: Key('er-triage-${t.name}'),
                label: '${t.shortName} · ${t.displayName}',
                color: t.color,
                selected: _query.triage == t,
                onPressed: () => _setQuery(_query.copyWith(triage: t)),
              ),
          ],
          child: Text(_query.triage == null ? 'Triage' : 'Triage: ${_query.triage!.displayName}'),
        ),
        if (rooms.isNotEmpty || _query.room != null)
          SubmenuButton(
            key: const Key('er-filter-room'),
            leadingIcon: const Icon(LucideIcons.doorOpen, size: AppDimensions.iconSm),
            menuChildren: [
              _option(
                key: const Key('er-room-any'),
                label: 'Every room',
                selected: _query.room == null,
                onPressed: () => _setQuery(_query.copyWith(clearRoom: true)),
              ),
              for (final r in rooms)
                _option(
                  key: Key('er-room-${r.id}'),
                  label: r.name,
                  color: r.displayColor,
                  selected: _query.room == r.id,
                  onPressed: () => _setQuery(_query.copyWith(room: r.id)),
                ),
              _option(
                key: const Key('er-room-none'),
                label: 'Not assigned to a room',
                selected: _query.room == 'none',
                onPressed: () => _setQuery(_query.copyWith(room: 'none')),
              ),
            ],
            child: Text(_query.room == null ? 'Room' : 'Room: ${_roomName(rooms)}'),
          ),
        if (lines.isNotEmpty || _query.line != null)
          SubmenuButton(
            key: const Key('er-filter-line'),
            leadingIcon: const Icon(LucideIcons.network, size: AppDimensions.iconSm),
            menuChildren: [
              _option(
                key: const Key('er-line-any'),
                label: 'Every service line',
                selected: _query.line == null,
                onPressed: () => _setQuery(_query.copyWith(clearLine: true)),
              ),
              _option(
                key: const Key('er-line-general'),
                label: 'General',
                selected: _query.line == 'general',
                onPressed: () => _setQuery(_query.copyWith(line: 'general')),
              ),
              for (final l in lines)
                _option(
                  key: Key('er-line-${l.id}'),
                  label: l.name,
                  color: l.displayColor,
                  selected: _query.line == l.id,
                  onPressed: () => _setQuery(_query.copyWith(line: l.id)),
                ),
            ],
            child: Text(_query.line == null ? 'Service line' : 'Service line: ${_lineName(lines)}'),
          ),
      ],
      builder: (context, controller, _) => OutlinedButton.icon(
        key: const Key('er-filters'),
        onPressed: () => controller.isOpen ? controller.close() : controller.open(),
        style: on == 0
            ? null
            : OutlinedButton.styleFrom(
                foregroundColor: colors.accent,
                side: BorderSide(color: colors.accent),
              ),
        icon: const Icon(LucideIcons.listFilter, size: AppDimensions.iconSm),
        label: Text(on == 0 ? 'Filters' : 'Filters · $on'),
      ),
    );
  }

  /// One choice in a filter's submenu; the chosen one is ticked.
  Widget _option({
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback onPressed,
    Color? color,
  }) {
    final colors = context.colors;
    return MenuItemButton(
      key: key,
      onPressed: onPressed,
      leadingIcon: Icon(
        selected ? LucideIcons.circleCheck : LucideIcons.circle,
        size: AppDimensions.iconSm,
        color: color ?? (selected ? colors.accent : colors.textMuted),
      ),
      child: Text(
        label,
        style: selected ? const TextStyle(fontWeight: FontWeight.w600) : null,
      ),
    );
  }

  /// The filters in force, each with a cross to let it go, so a narrowed
  /// board says so without opening the menu.
  List<Widget> _activeFilters(AppColors colors) {
    final rooms = _rooms;
    final lines = _lines;
    final chips = [
      if (_query.mine)
        _activeChip(
          key: const Key('er-active-mine'),
          label: 'My patients',
          color: colors.accent,
          onDeleted: () => _setQuery(_query.copyWith(mine: false)),
        ),
      if (_query.notSeen)
        _activeChip(
          key: const Key('er-active-not-seen'),
          label: 'Not yet seen',
          color: colors.warning,
          onDeleted: () => _setQuery(_query.copyWith(notSeen: false)),
        ),
      if (_query.triage case final t?)
        _activeChip(
          key: const Key('er-active-triage'),
          label: '${t.shortName} · ${t.displayName}',
          color: t.color,
          onDeleted: () => _setQuery(_query.copyWith(clearTriage: true)),
        ),
      if (_roomName(rooms) case final name?)
        _activeChip(
          key: const Key('er-active-room'),
          label: name,
          color: rooms.where((r) => r.id == _query.room).firstOrNull?.displayColor ?? colors.textMuted,
          onDeleted: () => _setQuery(_query.copyWith(clearRoom: true)),
        ),
      if (_lineName(lines) case final name?)
        _activeChip(
          key: const Key('er-active-line'),
          label: name,
          color: lines.where((l) => l.id == _query.line).firstOrNull?.displayColor ?? colors.textMuted,
          onDeleted: () => _setQuery(_query.copyWith(clearLine: true)),
        ),
    ];
    if (chips.isEmpty) return const [];
    return [
      const SizedBox(height: AppSpacing.md),
      Wrap(spacing: AppSpacing.sm, runSpacing: AppSpacing.sm, children: chips),
    ];
  }

  /// A filter in force: its colour, its name and a cross.
  Widget _activeChip({
    required Key key,
    required String label,
    required Color color,
    required VoidCallback onDeleted,
  }) {
    final colors = context.colors;
    return InputChip(
      key: key,
      label: Text(label),
      avatar: Icon(LucideIcons.circle, size: AppDimensions.iconXs, color: color),
      onDeleted: onDeleted,
      deleteIcon: const Icon(LucideIcons.x, size: AppDimensions.iconXs),
      deleteButtonTooltipMessage: 'Remove this filter',
      labelStyle: context.text.bodySmall.copyWith(fontWeight: FontWeight.w600, color: colors.textPrimary),
      color: AppChip.fill(context, unselected: color.withValues(alpha: 0.16)),
      side: BorderSide(color: color),
      visualDensity: VisualDensity.compact,
    );
  }

  Widget _stats(ErBoardSummary s, {required bool phone}) {
    final colors = context.colors;
    String median(Duration? d) => d == null ? '—' : ErBoard.formatStay(d);
    final tiles = _query.view == ErBoardView.now
        ? [
            AppStatCard(
              compact: true,
              key: const Key('er-stat-in'),
              title: 'In the ER',
              value: '${s.total}',
              icon: LucideIcons.activity,
              color: colors.danger,
            ),
            AppStatCard(
              compact: true,
              key: const Key('er-stat-not-seen'),
              title: 'Not yet seen',
              value: '${s.notSeen}',
              icon: LucideIcons.stethoscope,
              color: colors.warning,
            ),
            AppStatCard(
              compact: true,
              key: const Key('er-stat-untriaged'),
              title: 'Not yet triaged',
              value: '${s.untriaged}',
              icon: LucideIcons.circleHelp,
              color: colors.warning,
            ),
            AppStatCard(
              compact: true,
              key: const Key('er-stat-long'),
              title: 'In the ER over 4 h',
              value: '${s.longStays}',
              icon: LucideIcons.hourglass,
              color: colors.info,
            ),
          ]
        : [
            AppStatCard(
              compact: true,
              key: const Key('er-stat-arrived'),
              title: 'Arrived',
              value: '${s.total}',
              icon: LucideIcons.doorOpen,
              color: colors.info,
              subtitle: '${s.stillIn} still in, ${s.left} left',
            ),
            AppStatCard(
              compact: true,
              key: const Key('er-stat-to-doctor'),
              title: 'Door to doctor (median)',
              value: median(s.medianToDoctor),
              icon: LucideIcons.stethoscope,
              color: colors.warning,
            ),
            AppStatCard(
              compact: true,
              key: const Key('er-stat-stay'),
              title: 'Stay of those who left (median)',
              value: median(s.medianStay),
              icon: LucideIcons.hourglass,
              color: colors.success,
            ),
          ];
    if (phone) {
      // Two to a row when they fit at the user's text size: one to a row,
      // the four filled a phone's first screen before any patient showed.
      return LayoutBuilder(
        builder: (context, constraints) {
          final pairs = constraints.maxWidth / AppDimensions.textFactor(context) >= 320;
          final width = pairs
              ? (constraints.maxWidth - AppSpacing.sm) / 2
              : constraints.maxWidth;
          return Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final tile in tiles) SizedBox(width: width, child: tile),
            ],
          );
        },
      );
    }
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < tiles.length; i++) ...[
            if (i > 0) const SizedBox(width: AppSpacing.md),
            Expanded(child: tiles[i]),
          ],
        ],
      ),
    );
  }

  Widget _empty() {
    final now = _query.view == ErBoardView.now;
    return AppEmptyState.card(
      icon: LucideIcons.stethoscope,
      title: _query.isNarrowed
          ? 'Nobody matches'
          : (now ? 'Nobody is in the ER' : 'Nobody arrived that day'),
      message: _query.isNarrowed ? 'Clear the filters to see the whole board.' : null,
    );
  }
}

/// One line of the board's list.
sealed class _Entry {
  const _Entry();
  Widget build(BuildContext context, bool phone);
}

class _RowEntry extends _Entry {
  final CasualtyRow row;
  final DateTime now;
  final CheckpointDueSummary? carePrompts;
  final PrimarySurvey? latestSurvey;
  const _RowEntry(this.row, this.now, this.carePrompts, this.latestSurvey);

  @override
  Widget build(BuildContext context, bool phone) => Padding(
        key: ValueKey('er-row-${row.encounter.id}'),
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        child: ErVisitCard(
          visit: row.encounter,
          patient: row.patient,
          isMobile: phone,
          now: now,
          carePrompts: carePrompts,
          latestSurvey: latestSurvey,
        ),
      );
}

class _RoomHeader extends _Entry {
  final String name;
  final Color? color;
  final int visits;
  final int occupied;
  final int capacity;

  const _RoomHeader({
    required this.name,
    required this.color,
    required this.visits,
    this.occupied = 0,
    this.capacity = 0,
  });

  @override
  Widget build(BuildContext context, bool phone) {
    final colors = context.colors;
    final full = capacity > 0 && occupied >= capacity;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs, bottom: AppSpacing.smPlus),
      child: Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.xxs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Icon(LucideIcons.circle, size: AppDimensions.iconXs, color: color ?? colors.textMuted),
          Text(name, style: context.text.cardTitle),
          Text(
            '$visits visit${visits == 1 ? '' : 's'}'
            '${capacity > 0 ? '  ·  now $occupied/$capacity' : ''}',
            style: context.text.caption.copyWith(
              color: full ? colors.danger : colors.textMuted,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
