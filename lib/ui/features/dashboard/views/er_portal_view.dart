import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:board_datetime_picker/board_datetime_picker.dart';

import '../controllers/dashboard_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../app/routes/app_routes.dart';
import '../widgets/schedule_visit_dialog.dart';
import '../widgets/er_visit_card.dart';
import '../../../../data/models/care_unit_routing.dart';
import '../../patient/widgets/maternity/maternity_views.dart';

class ErPortalTab extends StatefulWidget {
  const ErPortalTab({super.key});

  @override
  State<ErPortalTab> createState() => _ErPortalTabState();
}

class _ErPortalTabState extends State<ErPortalTab> {
  final DashboardController dashCtrl = Get.find<DashboardController>();
  final PatientController patientCtrl = Get.find<PatientController>();

  late DateTime selectedDate;
  ErTriageLevel? selectedTriageFilter;

  // Room ('none' = not assigned) and service line ('general' = on none)
  // filters; null shows all.
  String? _roomFilter;
  String? _lineFilter;
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  bool _urlSynced = false;
  late final ScrollController _scrollController;

  Timer? _searchDebounce;
  Timer? _urlDebounce;

  @override
  void initState() {
    super.initState();
    selectedDate = dashCtrl.erSelectedDate;
    selectedTriageFilter = dashCtrl.erSelectedTriageFilter;
    _searchQuery = dashCtrl.erSearchQuery;
    _searchCtrl.text = _searchQuery;

    _scrollController = ScrollController(
      initialScrollOffset: dashCtrl.erScrollOffset,
    );
    _scrollController.addListener(_onScroll);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients && dashCtrl.erScrollOffset > 0) {
        final maxScroll = _scrollController.position.maxScrollExtent;
        final target = dashCtrl.erScrollOffset.clamp(0.0, maxScroll);
        if ((_scrollController.offset - target).abs() > 1.0) {
          _scrollController.jumpTo(target);
        }
      }
    });
  }

  void _onScroll() {
    if (_scrollController.hasClients) {
      dashCtrl.erScrollOffset = _scrollController.offset;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_urlSynced) {
      _urlSynced = true;
      try {
        final queryParams = GoRouterState.of(context).uri.queryParameters;
        if (queryParams.containsKey('date')) {
          final parsed = DateTime.tryParse(queryParams['date']!);
          if (parsed != null) {
            selectedDate = parsed;
            dashCtrl.erSelectedDate = parsed;
          }
        }
        if (queryParams.containsKey('triage')) {
          final triageName = queryParams['triage'];
          final match = ErTriageLevel.values.firstWhereOrNull((t) => t.name == triageName);
          if (match != null) {
            selectedTriageFilter = match;
            dashCtrl.erSelectedTriageFilter = match;
          }
        }
        if (queryParams.containsKey('q')) {
          _searchQuery = queryParams['q']!;
          _searchCtrl.text = _searchQuery;
          dashCtrl.erSearchQuery = _searchQuery;
        }
        _roomFilter = queryParams['room'];
        _lineFilter = queryParams['line'];
      } catch (_) {}
    }
  }

  void _updateUrl() {
    final params = <String, String>{};
    params['date'] = DateFormat('yyyy-MM-dd').format(selectedDate);
    if (_searchQuery.isNotEmpty) {
      params['q'] = _searchQuery;
    }
    if (selectedTriageFilter != null) {
      params['triage'] = selectedTriageFilter!.name;
    }
    if (_roomFilter != null) params['room'] = _roomFilter!;
    if (_lineFilter != null) params['line'] = _lineFilter!;

    final uri = Uri(path: Routes.ER_PORTAL, queryParameters: params);
    context.replace(uri.toString());
  }

  void _scheduleUpdateUrl() {
    _urlDebounce?.cancel();
    _urlDebounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted) _updateUrl();
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _urlDebounce?.cancel();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _selectDate(BuildContext context) async {
    final DateTime? picked = await showBoardDateTimePicker(
      context: context,
      pickerType: DateTimePickerType.date,
      initialDate: selectedDate,
    );
    if (picked != null && picked != selectedDate) {
      setState(() {
        selectedDate = picked;
        dashCtrl.erSelectedDate = picked;
      });
      _updateUrl();
    }
  }

  List<ClinicalService> _getFilteredVisits() {
    final patientsById = patientCtrl.patientsById;
    final q = _searchQuery.toLowerCase();

    final erVisits = dashCtrl.allEncounters.where((e) {
      if (e.type != ServiceType.er) return false;
      final visitDate = e.timestamp;
      final isDateMatch =
          visitDate.year == selectedDate.year &&
          visitDate.month == selectedDate.month &&
          visitDate.day == selectedDate.day;

      if (!isDateMatch) return false;

      if (selectedTriageFilter != null &&
          e.triageLevel != selectedTriageFilter) {
        return false;
      }
      if (_roomFilter != null && (e.erRoomId ?? 'none') != _roomFilter) {
        return false;
      }
      if (_lineFilter != null &&
          (e.serviceLineId ?? 'general') != _lineFilter) {
        return false;
      }

      if (q.isNotEmpty) {
        final patient = patientsById[e.patientId];
        final name = patient?.name.toLowerCase() ?? '';
        final icrc = e.icrcId?.toLowerCase() ?? '';
        final casualty = e.casualtyTag?.toLowerCase() ?? '';
        return name.contains(q) || icrc.contains(q) || casualty.contains(q);
      }

      return true;
    }).toList();

    erVisits.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return erVisits;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 640;
        final isMobileMetrics = constraints.maxWidth < 850;

        return SingleChildScrollView(
          controller: _scrollController,
          padding: EdgeInsets.all(isMobile ? 16 : 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ── 1. TOP HEADER & NEW ADMISSION ACTION ─────────────────────
              _buildTopHeader(context, theme, isDark),
              const SizedBox(height: 20),

              // ── 2. SEARCH & TRIAGE FILTER TOOLBAR ───────────────────────
              _buildFilterToolbar(context, theme, isDark),
              const SizedBox(height: 20),

                // A maternity line's view leads with who is in labour.
                if (patientCtrl.serviceLineById(_lineFilter)?.usesMaternityRecords == true) ...[
                  const Padding(
                    padding: EdgeInsets.only(bottom: 20),
                    child: LabourBoard(),
                  ),
                ],

                // ── 3. METRICS CARDS ─────────────────────────────────────────
                Obx(() {
                  final visits = _getFilteredVisits();
                  final totalVisits = visits.length;
                  final activeVisits = visits
                      .where((e) => e.dischargeDateTime == null)
                      .length;
                  final dischargedVisits = visits
                      .where((e) => e.dischargeDateTime != null)
                      .length;

                  final card1 = _buildMetricCard(
                    theme,
                    isDark,
                    title: 'Total ER Admissions',
                    value: totalVisits.toString(),
                    icon: LucideIcons.shieldAlert,
                    color: const Color(0xFFEF4444),
                  );
                  final card2 = _buildMetricCard(
                    theme,
                    isDark,
                    title: 'Active ER Cases',
                    value: activeVisits.toString(),
                    icon: LucideIcons.activity,
                    color: const Color(0xFFF59E0B),
                  );
                  final card3 = _buildMetricCard(
                    theme,
                    isDark,
                    title: 'Discharged / Referred',
                    value: dischargedVisits.toString(),
                    icon: LucideIcons.doorOpen,
                    color: const Color(0xFF10B981),
                  );

                  if (isMobileMetrics) {
                    return Column(
                      children: [
                        card1,
                        const SizedBox(height: 10),
                        card2,
                        const SizedBox(height: 10),
                        card3,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: card1),
                      const SizedBox(width: 16),
                      Expanded(child: card2),
                      const SizedBox(width: 16),
                      Expanded(child: card3),
                    ],
                  );
                }),
                SizedBox(height: isMobile ? 20 : 28),

                // ── 4. SECTION TITLE WITH DATE SELECTION ─────────────────────
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'ER Consultations for ${DateFormat('MMMM dd, yyyy').format(selectedDate)}',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () => _selectDate(context),
                      icon: const Icon(LucideIcons.calendar, size: 16),
                      label: Text(
                        DateFormat('MMM dd, yyyy').format(selectedDate),
                        style: const TextStyle(fontSize: 12),
                      ),
                      style: OutlinedButton.styleFrom(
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

                const SizedBox(height: 16),
                Obx(() {
                  final visits = _getFilteredVisits();
                  if (visits.isEmpty) {
                    return _buildEmptyState(theme, isDark);
                  }
                  return _buildVisitList(theme, isDark, visits, isMobile);
                }),
              ],
            ),
          );
        },
      );
    }

  // ── 1. TOP HEADER ─────────────────────────────────────────────────────────
  Widget _buildTopHeader(BuildContext context, ThemeData theme, bool isDark) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 640;
        final titleWidget = Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFEF4444).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                LucideIcons.shieldAlert,
                color: Color(0xFFEF4444),
                size: 24,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Emergency Room (ER) Portal',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      fontSize: isMobile ? 20 : 24,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Manage ER admissions, triage prioritization, and active emergency consultations.',
                    style: TextStyle(color: Colors.grey, fontSize: 13),
                  ),
                ],
              ),
            ),
          ],
        );

        final actionBtn = ElevatedButton.icon(
          onPressed: () => showScheduleVisitDialog(
            context,
            initialServiceType: ServiceType.er,
          ),
          icon: const Icon(LucideIcons.plus, size: 18),
          label: const Text('New ER Admission'),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFFEF4444),
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            elevation: 2,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );

        if (isMobile) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              titleWidget,
              const SizedBox(height: 16),
              SizedBox(width: double.infinity, child: actionBtn),
            ],
          );
        }

        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: titleWidget),
            const SizedBox(width: 16),
            actionBtn,
          ],
        );
      },
    );
  }

  // ── 2. FILTER & TOOLBAR ───────────────────────────────────────────────────
  Widget _buildFilterToolbar(
    BuildContext context,
    ThemeData theme,
    bool isDark,
  ) {
    final hasActiveFilter = selectedTriageFilter != null ||
        _searchQuery.isNotEmpty ||
        _roomFilter != null ||
        _lineFilter != null;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (val) {
                    _searchDebounce?.cancel();
                    _searchDebounce = Timer(const Duration(milliseconds: 250), () {
                      final query = val.trim();
                      if (mounted && query != _searchQuery) {
                        setState(() {
                          _searchQuery = query;
                          dashCtrl.erSearchQuery = query;
                        });
                        _scheduleUpdateUrl();
                      }
                    });
                  },
                  decoration: InputDecoration(
                    hintText:
                        'Search by patient name, ICRC ID, complaint, or diagnosis...',
                    hintStyle: TextStyle(fontSize: 13, color: Colors.grey[400]),
                    prefixIcon: const Icon(LucideIcons.search, size: 18),
                    suffixIcon: _searchCtrl.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(LucideIcons.x, size: 16),
                            onPressed: () {
                              _searchDebounce?.cancel();
                              _searchCtrl.clear();
                              setState(() {
                                _searchQuery = '';
                                dashCtrl.erSearchQuery = '';
                              });
                              _updateUrl();
                            },
                          )
                        : null,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    filled: true,
                    fillColor: isDark
                        ? const Color(0xFF0F172A)
                        : const Color(0xFFF8FAFC),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(
                        color: isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(
                        color: isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                  ),
                ),
              ),
              if (hasActiveFilter) ...[
                const SizedBox(width: 10),
                TextButton.icon(
                  onPressed: () {
                    _searchDebounce?.cancel();
                    _urlDebounce?.cancel();
                    _searchCtrl.clear();
                    setState(() {
                      _searchQuery = '';
                      selectedTriageFilter = null;
                      _roomFilter = null;
                      _lineFilter = null;
                      dashCtrl.erSearchQuery = '';
                      dashCtrl.erSelectedTriageFilter = null;
                    });
                    _updateUrl();
                  },
                  icon: const Icon(LucideIcons.rotateCcw, size: 14),
                  label: const Text('Reset', style: TextStyle(fontSize: 12)),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildTriageFilterChip(
                  label: 'All Triage',
                  isSelected: selectedTriageFilter == null,
                  onTap: () {
                    setState(() {
                      selectedTriageFilter = null;
                      dashCtrl.erSelectedTriageFilter = null;
                    });
                    _updateUrl();
                  },
                  isDark: isDark,
                ),
                const SizedBox(width: 8),
                ...ErTriageLevel.values.map((triage) {
                  final isSelected = selectedTriageFilter == triage;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _buildTriageFilterChip(
                      label: '${triage.shortName} (${triage.displayName})',
                      isSelected: isSelected,
                      color: triage.color,
                      onTap: () {
                        setState(() {
                          selectedTriageFilter = isSelected ? null : triage;
                          dashCtrl.erSelectedTriageFilter = selectedTriageFilter;
                        });
                        _updateUrl();
                      },
                      isDark: isDark,
                    ),
                  );
                }),
              ],
            ),
          ),
          _buildCareUnitFilters(isDark),
        ],
      ),
    );
  }

  /// Room and service-line filters; nothing until either is configured.
  Widget _buildCareUnitFilters(bool isDark) {
    final rooms = patientCtrl.erRooms.where((r) => r.isActive).toList()
      ..sort((a, b) => a.sortOrder != b.sortOrder
          ? a.sortOrder.compareTo(b.sortOrder)
          : a.name.compareTo(b.name));
    final lines = patientCtrl.serviceLines.where((l) => l.isActive).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    if (rooms.isEmpty && lines.isEmpty) return const SizedBox.shrink();

    Widget chip(String label, bool selected, Color? color, VoidCallback onTap) {
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: color == null
            ? _buildTriageFilterChip(
                label: label, isSelected: selected, onTap: onTap, isDark: isDark)
            : _buildTriageFilterChip(
                label: label,
                isSelected: selected,
                color: color,
                onTap: onTap,
                isDark: isDark),
      );
    }

    void setRoom(String? value) {
      setState(() => _roomFilter = value);
      _updateUrl();
    }

    void setLine(String? value) {
      setState(() => _lineFilter = value);
      _updateUrl();
    }

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            if (rooms.isNotEmpty) ...[
              chip('All Rooms', _roomFilter == null, null, () => setRoom(null)),
              for (final r in rooms)
                chip(r.name, _roomFilter == r.id, r.displayColor,
                    () => setRoom(_roomFilter == r.id ? null : r.id)),
              chip('Not assigned', _roomFilter == 'none', null,
                  () => setRoom(_roomFilter == 'none' ? null : 'none')),
            ],
            if (rooms.isNotEmpty && lines.isNotEmpty)
              const SizedBox(height: 24, child: VerticalDivider(width: 16)),
            if (lines.isNotEmpty) ...[
              chip('All Lines', _lineFilter == null, null, () => setLine(null)),
              chip('General', _lineFilter == 'general', null,
                  () => setLine(_lineFilter == 'general' ? null : 'general')),
              for (final l in lines)
                chip(l.name, _lineFilter == l.id, l.displayColor,
                    () => setLine(_lineFilter == l.id ? null : l.id)),
            ],
          ],
        ),
      ),
    );
  }

  /// The day's visits, grouped by ER room once rooms are configured.
  Widget _buildVisitList(
    ThemeData theme,
    bool isDark,
    List<ClinicalService> visits,
    bool isMobile,
  ) {
    Widget card(ClinicalService visit) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: ErVisitCard(
            visit: visit,
            patient: patientCtrl.patients.firstWhereOrNull(
              (p) => p.id == visit.patientId,
            ),
            isMobile: isMobile,
          ),
        );

    final rooms = patientCtrl.erRooms.toList()
      ..sort((a, b) => a.sortOrder != b.sortOrder
          ? a.sortOrder.compareTo(b.sortOrder)
          : a.name.compareTo(b.name));
    if (_roomFilter != null || !rooms.any((r) => r.isActive)) {
      return Column(children: visits.map(card).toList());
    }

    final occupancy = CareUnitRouter.erRoomOccupancy(patientCtrl.allEncounters);
    final sections = <Widget>[];
    for (final room in rooms) {
      final inRoom = visits.where((v) => v.erRoomId == room.id).toList();
      if (inRoom.isEmpty) continue;
      sections.add(_buildRoomHeader(
        isDark,
        name: room.name,
        color: room.displayColor,
        visits: inRoom.length,
        occupied: occupancy[room.id] ?? 0,
        capacity: room.capacity,
      ));
      sections.addAll(inRoom.map(card));
    }
    final unassigned = visits
        .where((v) => v.erRoomId == null || !rooms.any((r) => r.id == v.erRoomId))
        .toList();
    if (unassigned.isNotEmpty) {
      sections.add(_buildRoomHeader(isDark,
          name: 'Not assigned to a room', color: null, visits: unassigned.length));
      sections.addAll(unassigned.map(card));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: sections);
  }

  Widget _buildRoomHeader(
    bool isDark, {
    required String name,
    required Color? color,
    required int visits,
    int occupied = 0,
    int capacity = 0,
  }) {
    final accent = color ?? Colors.grey;
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 10),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              name,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: isDark ? const Color(0xFFF1F5F9) : const Color(0xFF1E293B),
              ),
            ),
          ),
          Text(
            '$visits visit${visits == 1 ? '' : 's'}'
            '${capacity > 0 ? '  •  now $occupied/$capacity' : ''}',
            style: TextStyle(
              fontSize: 12,
              color: capacity > 0 && occupied >= capacity ? Colors.redAccent : Colors.grey,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTriageFilterChip({
    required String label,
    required bool isSelected,
    Color? color,
    required VoidCallback onTap,
    required bool isDark,
  }) {
    final chipColor = color ?? const Color(0xFF64748B);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected
              ? chipColor
              : (isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9)),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected
                ? chipColor
                : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
            color: isSelected
                ? Colors.white
                : (isDark ? Colors.grey[300] : Colors.grey[800]),
          ),
        ),
      ),
    );
  }

  Widget _buildMetricCard(
    ThemeData theme,
    bool isDark, {
    required String title,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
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
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 24),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: Colors.grey,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(ThemeData theme, bool isDark) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 40.0),
        child: Column(
          children: [
            Icon(LucideIcons.stethoscope, size: 48, color: Colors.grey[400]),
            const SizedBox(height: 16),
            Text(
              'No ER Consultations',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'There are no emergency room consultations for the selected date/filter.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }
}
