import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:intl/intl.dart';
import 'package:syncfusion_flutter_core/theme.dart';
import 'package:syncfusion_flutter_datepicker/datepicker.dart';
import '../controllers/surgery_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/operation_theater.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../app/routes/app_routes.dart';
import '../../dashboard/controllers/dashboard_controller.dart';
import 'package:fieldhospital/ui/design_system/design_system.dart';
import '../../patient/widgets/consents/consent_gate.dart';
import '../../workspace/widgets/remembers_portal_view.dart';

class SurgeryCalendarView extends StatefulWidget {
  const SurgeryCalendarView({super.key});

  @override
  State<SurgeryCalendarView> createState() => _SurgeryCalendarViewState();
}

class _SurgeryCalendarViewState extends State<SurgeryCalendarView>
    with RemembersPortalView {
  final SurgeryController _surgeryCtrl = Get.find<SurgeryController>();
  final PatientController _patientCtrl = Get.find<PatientController>();

  DateTime? _selectedDay = DateTime.now();
  DateTime? _selectedEndDay;
  bool _urlSynced = false;

  // Filter for Pipeline Column 1 (Scheduled & Queue)
  String _scheduledQueueOtFilter =
      'all'; // 'all', 'unassigned', or specific OT ID

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_urlSynced) {
      _urlSynced = true;
      // The search lives on the shared SurgeryController, so it outlives this
      // screen; the box is put back to match it from the tab, whose memory a
      // sign-out clears.
      _searchController.text = portalMemory.search;
      _surgeryCtrl.setSearchQuery(portalMemory.search);
      try {
        final queryParams = GoRouterState.of(context).uri.queryParameters;
        if (queryParams['board'] == 'matrix') _liveViewMode = 1;
        if (queryParams.containsKey('date')) {
          final parsed = DateTime.tryParse(queryParams['date']!);
          final parsedEnd = queryParams.containsKey('endDate')
              ? DateTime.tryParse(queryParams['endDate']!)
              : null;
          if (parsed != null) {
            _selectedDay = parsed;
            _selectedEndDay = parsedEnd;
            final opStart = SurgeryController.getOperationalDayStart();
            if (parsedEnd == null && DateUtils.isSameDay(parsed, opStart)) {
              _primaryWorkspace = 0;
              _surgeryCtrl.setLiveTodayFilter();
            } else {
              _primaryWorkspace = 1;
              _surgeryCtrl.setDateRangeFilter(parsed, parsedEnd);
            }
          } else {
            _selectedDay = null;
            _selectedEndDay = null;
            _surgeryCtrl.setDateRangeFilter(null, null);
            _primaryWorkspace = 1;
          }
        } else {
          _selectedDay = SurgeryController.getOperationalDayStart();
          _selectedEndDay = null;
          _primaryWorkspace = 0;
          if (Get.isRegistered<DashboardController>()) {
            Get.find<DashboardController>().otSelectedDay = _selectedDay;
          }
          _surgeryCtrl.setLiveTodayFilter();
        }
      } catch (_) {}
    }
  }

  void _updateUrl() {
    final params = <String, String>{};
    if (_selectedDay != null) {
      params['date'] = DateFormat('yyyy-MM-dd').format(_selectedDay!);
      if (_selectedEndDay != null) {
        params['endDate'] = DateFormat('yyyy-MM-dd').format(_selectedEndDay!);
      }
    }
    if (_liveViewMode == 1) params['board'] = 'matrix';

    final uri = Uri(
      path: Routes.OT_PORTAL,
      queryParameters: params.isEmpty ? null : params,
    );
    context.replace(uri.toString());
  }

  @override
  void initState() {
    super.initState();
    _selectedDay = SurgeryController.getOperationalDayStart();
    _selectedEndDay = null;
    if (Get.isRegistered<DashboardController>()) {
      Get.find<DashboardController>().otSelectedDay = _selectedDay;
    }
    _surgeryCtrl.setLiveTodayFilter();
  }

  int _primaryWorkspace =
      0; // 0: Live OR Operations (Today), 1: Schedule Registry & Archive
  int _liveViewMode = 0; // 0: Pipeline (Kanban), 1: Theater & PACU Matrix
  final TextEditingController _searchController = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      body: Column(
        children: [
          // The page header every portal opens with, rather than a Material
          // app bar no other portal has.
          const Padding(
            padding: EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, AppSpacing.xs),
            child: AppPageHeader(
              title: 'Operating Theatre (OT)',
              subtitle: 'Today\'s cases from the queue to recovery, and the theatre schedule.',
              icon: LucideIcons.scissors,
            ),
          ),
          // Top Primary Workspace Selector
          _buildWorkspaceSwitcher(context, isDark),

          // Workspace Body
          Expanded(
            child: _primaryWorkspace == 0
                ? _buildLiveOperationsWorkspace(context, isDark)
                : _buildScheduleRegistryWorkspace(context, isDark),
          ),
        ],
      ),
    );
  }

  Widget _buildWorkspaceSwitcher(BuildContext context, bool isDark) {
    final theme = Theme.of(context);

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Row(
        children: [
          // Tab 1: Live OR Operations (Today)
          Expanded(
            child: InkWell(
              onTap: () {
                setState(() {
                  _primaryWorkspace = 0;
                  _selectedDay = SurgeryController.getOperationalDayStart();
                  _selectedEndDay = null;
                  if (Get.isRegistered<DashboardController>()) {
                    Get.find<DashboardController>().otSelectedDay =
                        _selectedDay;
                  }
                  _surgeryCtrl.setLiveTodayFilter();
                });
                _updateUrl();
              },
              borderRadius: BorderRadius.circular(10),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: BoxDecoration(
                  color: _primaryWorkspace == 0
                      ? (isDark ? const Color(0xFF0F172A) : Colors.white)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: _primaryWorkspace == 0 && !isDark
                      ? [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.06),
                            blurRadius: 4,
                            offset: const Offset(0, 2),
                          ),
                        ]
                      : null,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        color: Color(0xFF10B981),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Live View (Today)',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: _primaryWorkspace == 0
                            ? FontWeight.bold
                            : FontWeight.w600,
                        color: _primaryWorkspace == 0
                            ? (isDark ? Colors.white : const Color(0xFF0F172A))
                            : (isDark ? Colors.white60 : Colors.black54),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Tab 2: Schedule Registry & Archive
          Expanded(
            child: InkWell(
              onTap: () {
                setState(() {
                  _primaryWorkspace = 1;
                  _surgeryCtrl.setDateRangeFilter(
                    _selectedDay,
                    _selectedEndDay,
                  );
                });
              },
              borderRadius: BorderRadius.circular(10),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: BoxDecoration(
                  color: _primaryWorkspace == 1
                      ? (isDark ? const Color(0xFF0F172A) : Colors.white)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: _primaryWorkspace == 1 && !isDark
                      ? [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.06),
                            blurRadius: 4,
                            offset: const Offset(0, 2),
                          ),
                        ]
                      : null,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      LucideIcons.search,
                      size: 15,
                      color: _primaryWorkspace == 1
                          ? theme.colorScheme.primary
                          : (isDark ? Colors.white60 : Colors.black54),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Schedule Registry & Archive',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: _primaryWorkspace == 1
                            ? FontWeight.bold
                            : FontWeight.w600,
                        color: _primaryWorkspace == 1
                            ? (isDark ? Colors.white : const Color(0xFF0F172A))
                            : (isDark ? Colors.white60 : Colors.black54),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------
  // WORKSPACE 1: LIVE OR OPERATIONS (TODAY)
  // -------------------------------------------------------------
  Widget _buildLiveOperationsWorkspace(BuildContext context, bool isDark) {
    final opStart = SurgeryController.getOperationalDayStart();

    return Column(
      children: [
        // Live Control Bar
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 6.0),
          child: Row(
            children: [
              // Live Today Badge
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E293B) : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      LucideIcons.radio,
                      size: 14,
                      color: Color(0xFF10B981),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          DateFormat('EEEE, MMMM d, yyyy').format(opStart),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: isDark
                                ? Colors.white
                                : const Color(0xFF0F172A),
                          ),
                        ),
                        Text(
                          'OT Shift: 08:00 AM – 08:00 AM (+1d)',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: isDark
                                ? const Color(0xFF10B981)
                                : const Color(0xFF059669),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),

              // Live View Switcher (Pipeline vs Theaters & PACU)
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF1E293B)
                      : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildLiveTabButton(
                      0,
                      LucideIcons.columns3,
                      'Pipeline',
                      isDark,
                    ),
                    _buildLiveTabButton(
                      1,
                      LucideIcons.layoutGrid,
                      'Theatres & PACU',
                      isDark,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        // Live Real-Time Stats Overview Bar
        _buildStatsOverview(context, isDark),

        // Main Live Operational Content
        Expanded(
          child: _liveViewMode == 0
              ? _buildPipelineView(context, isDark)
              : Obx(() => _buildTheatersAndPACUMatrixView(context, isDark)),
        ),
      ],
    );
  }

  // -------------------------------------------------------------
  // WORKSPACE 2: SCHEDULE REGISTRY & ARCHIVE
  // -------------------------------------------------------------
  Widget _buildScheduleRegistryWorkspace(BuildContext context, bool isDark) {
    return Column(
      children: [
        // Top Date Selector & Quick Range Presets
        _buildDateSelector(context, isDark),

        // Search & Room Filter Row
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 4.0),
          child: Row(
            children: [
              // Free-Text Search Input
              Expanded(
                flex: 3,
                child: Container(
                  // 42px at 100%; taller, not clipped, as the text grows.
                  constraints: const BoxConstraints(minHeight: 42),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E293B) : Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFE2E8F0),
                    ),
                  ),
                  child: TextField(
                    controller: _searchController,
                    onChanged: (val) {
                      portalMemory.search = val;
                      _surgeryCtrl.setSearchQuery(val);
                    },
                    style: const TextStyle(fontSize: 13),
                    textAlignVertical: TextAlignVertical.center,
                    decoration: InputDecoration(
                      isDense: true,
                      prefixIconConstraints: _fieldIconBox(context, 40),
                      suffixIconConstraints: _fieldIconBox(context, 40),
                      hintText: 'Search by patient, procedure, surgeon...',
                      hintStyle: TextStyle(
                        fontSize: 13,
                        color: isDark ? Colors.white38 : Colors.black38,
                      ),
                      prefixIcon: const Icon(LucideIcons.search, size: 16),
                      suffixIcon: _searchController.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(LucideIcons.x, size: 14),
                              onPressed: () {
                                _searchController.clear();
                                portalMemory.search = '';
                                _surgeryCtrl.setSearchQuery('');
                              },
                            )
                          : null,
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),

              // OT Room Dropdown Filter
              Expanded(flex: 2, child: _buildRoomDropdown(context, isDark)),
            ],
          ),
        ),

        // Main Search / Grouped Registry Content
        Expanded(child: Obx(() => _buildListView(context, isDark))),
      ],
    );
  }

  Widget _buildLiveTabButton(
    int mode,
    IconData icon,
    String label,
    bool isDark,
  ) {
    final isSelected = _liveViewMode == mode;
    final theme = Theme.of(context);

    return InkWell(
      onTap: () {
        setState(() => _liveViewMode = mode);
        _updateUrl();
      },
      borderRadius: BorderRadius.circular(8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected
              ? (isDark ? theme.colorScheme.primary : Colors.white)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          boxShadow: isSelected && !isDark
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: isSelected
                  ? (isDark ? Colors.white : theme.colorScheme.primary)
                  : (isDark ? Colors.white60 : Colors.black54),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                color: isSelected
                    ? (isDark ? Colors.white : theme.colorScheme.primary)
                    : (isDark ? Colors.white70 : Colors.black87),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRoomDropdown(BuildContext context, bool isDark) {
    final theme = Theme.of(context);

    return Obx(() {
      final ots = _surgeryCtrl.operationTheaters;
      final selectedRoomId = _surgeryCtrl.filterRoom.value;

      return Container(
        constraints: const BoxConstraints(minHeight: 42),
        padding: const EdgeInsets.symmetric(horizontal: 14.0),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            // Dense, so the box is 42px at 100% and grows with the text.
            isDense: true,
            value: selectedRoomId.isEmpty ? null : selectedRoomId,
            hint: const Row(
              children: [
                Icon(LucideIcons.filter, size: 15, color: Colors.grey),
                SizedBox(width: 8),
                Text(
                  'All Operation Theaters',
                  style: TextStyle(color: Colors.grey, fontSize: 13),
                ),
              ],
            ),
            icon: const Icon(LucideIcons.chevronDown, size: 16),
            isExpanded: true,
            dropdownColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            items: [
              DropdownMenuItem<String>(
                value: null,
                child: Row(
                  children: [
                    Icon(
                      LucideIcons.list,
                      size: 15,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'All Operation Theaters',
                      style: TextStyle(fontSize: 13),
                    ),
                  ],
                ),
              ),
              ...ots.map(
                (ot) => DropdownMenuItem<String>(
                  value: ot.id,
                  child: Row(
                    children: [
                      Icon(
                        LucideIcons.hotel,
                        size: 15,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${ot.name} (${ot.code})',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            onChanged: (val) {
              _surgeryCtrl.setRoomFilter(val ?? '');
            },
          ),
        ),
      );
    });
  }

  Widget _buildStatsOverview(BuildContext context, bool isDark) {
    return Obx(() {
      final scheduled = _surgeryCtrl.scheduledSurgeries.length;
      final called = _surgeryCtrl.calledSurgeries.length;
      final preOp = _surgeryCtrl.preOpSurgeries.length;
      final inOT = _surgeryCtrl.inOTSurgeries.length;
      final pacu = _surgeryCtrl.pacuSurgeries.length;
      final completed = _surgeryCtrl.completedSurgeries.length;

      return Container(
        margin: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 4.0),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _buildStatPill(
                'Scheduled',
                scheduled,
                const Color(0xFF3B82F6),
                LucideIcons.calendar,
                isDark,
              ),
              const SizedBox(width: 8),
              _buildStatPill(
                'Called',
                called,
                const Color(0xFF2563EB),
                LucideIcons.bell,
                isDark,
              ),
              const SizedBox(width: 8),
              _buildStatPill(
                'Pre-Op Holding',
                preOp,
                const Color(0xFF0891B2),
                LucideIcons.bed,
                isDark,
              ),
              const SizedBox(width: 8),
              _buildStatPill(
                'In OT Room',
                inOT,
                const Color(0xFF0D9488),
                LucideIcons.activity,
                isDark,
                isHighlight: inOT > 0,
              ),
              const SizedBox(width: 8),
              _buildStatPill(
                'Post-Op PACU',
                pacu,
                const Color(0xFF8B5CF6),
                LucideIcons.heartPulse,
                isDark,
                isHighlight: pacu > 0,
              ),
              const SizedBox(width: 8),
              _buildStatPill(
                'Completed',
                completed,
                const Color(0xFF10B981),
                LucideIcons.checkCircle2,
                isDark,
              ),
            ],
          ),
        ),
      );
    });
  }

  Widget _buildStatPill(
    String label,
    int count,
    Color color,
    IconData icon,
    bool isDark, {
    bool isHighlight = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.15 : 0.08),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isHighlight ? color : color.withValues(alpha: 0.3),
          width: isHighlight ? 1.5 : 1.0,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.white70 : Colors.black87,
            ),
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '$count',
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w900,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _onDateSelected(DateTime? selectedDate, {DateTime? endDate}) {
    setState(() {
      _selectedDay = selectedDate;
      _selectedEndDay = endDate;
      if (Get.isRegistered<DashboardController>()) {
        Get.find<DashboardController>().otSelectedDay = selectedDate;
      }
      _surgeryCtrl.setDateRangeFilter(selectedDate, endDate);
    });
    _updateUrl();
  }

  void _showDateRangePickerModal(BuildContext context, bool isDark) {
    DateRangePickerSelectionMode mode = _selectedEndDay != null
        ? DateRangePickerSelectionMode.range
        : DateRangePickerSelectionMode.single;
    DateTime? tempSingleDate = _selectedDay ?? DateTime.now();
    PickerDateRange? tempRange = PickerDateRange(
      _selectedDay ?? DateTime.now(),
      _selectedEndDay ??
          (_selectedDay ?? DateTime.now()).add(const Duration(days: 6)),
    );

    showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final theme = Theme.of(context);

            return AlertDialog(
              backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              titlePadding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              contentPadding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              actionsPadding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              title: Row(
                children: [
                  Icon(
                    LucideIcons.calendarRange,
                    size: 20,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'Select Date Filter',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const Spacer(),
                  AppTabBar<DateRangePickerSelectionMode>(
                    selectedValue: mode,
                    items: const [
                      AppTabItem(
                        value: DateRangePickerSelectionMode.single,
                        label: 'Single Date',
                        icon: LucideIcons.calendar,
                      ),
                      AppTabItem(
                        value: DateRangePickerSelectionMode.range,
                        label: 'Date Range',
                        icon: LucideIcons.calendarRange,
                      ),
                    ],
                    onSelected: (newMode) {
                      setModalState(() {
                        mode = newMode;
                      });
                    },
                  ),
                ],
              ),
              content: SizedBox(
                width: 480,
                height: 420,
                child: Column(
                  children: [
                    const SizedBox(height: 8),
                    // Quick Preset Chips
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          ActionChip(
                            label: const Text(
                              'Today',
                              style: TextStyle(fontSize: 12),
                            ),
                            avatar: const Icon(
                              LucideIcons.calendarCheck,
                              size: 14,
                            ),
                            backgroundColor: isDark
                                ? const Color(0xFF0F172A)
                                : const Color(0xFFF1F5F9),
                            surfaceTintColor: Colors.transparent,
                            side: BorderSide(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFE2E8F0),
                            ),
                            onPressed: () {
                              _onDateSelected(DateTime.now());
                              Navigator.pop(dialogContext);
                            },
                          ),
                          const SizedBox(width: 6),
                          ActionChip(
                            label: const Text(
                              'Tomorrow',
                              style: TextStyle(fontSize: 12),
                            ),
                            backgroundColor: isDark
                                ? const Color(0xFF0F172A)
                                : const Color(0xFFF1F5F9),
                            surfaceTintColor: Colors.transparent,
                            side: BorderSide(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFE2E8F0),
                            ),
                            onPressed: () {
                              _onDateSelected(
                                DateTime.now().add(const Duration(days: 1)),
                              );
                              Navigator.pop(dialogContext);
                            },
                          ),
                          const SizedBox(width: 6),
                          ActionChip(
                            label: const Text(
                              'Next 7 Days',
                              style: TextStyle(fontSize: 12),
                            ),
                            backgroundColor: isDark
                                ? const Color(0xFF0F172A)
                                : const Color(0xFFF1F5F9),
                            surfaceTintColor: Colors.transparent,
                            side: BorderSide(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFE2E8F0),
                            ),
                            onPressed: () {
                              final now = DateTime.now();
                              _onDateSelected(
                                now,
                                endDate: now.add(const Duration(days: 6)),
                              );
                              Navigator.pop(dialogContext);
                            },
                          ),
                          const SizedBox(width: 6),
                          ActionChip(
                            label: const Text(
                              'This Month',
                              style: TextStyle(fontSize: 12),
                            ),
                            backgroundColor: isDark
                                ? const Color(0xFF0F172A)
                                : const Color(0xFFF1F5F9),
                            surfaceTintColor: Colors.transparent,
                            side: BorderSide(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFE2E8F0),
                            ),
                            onPressed: () {
                              final now = DateTime.now();
                              final start = DateTime(now.year, now.month, 1);
                              final end = DateTime(now.year, now.month + 1, 0);
                              _onDateSelected(start, endDate: end);
                              Navigator.pop(dialogContext);
                            },
                          ),
                          const SizedBox(width: 6),
                          ActionChip(
                            label: const Text(
                              'All Dates',
                              style: TextStyle(fontSize: 12),
                            ),
                            avatar: const Icon(
                              LucideIcons.listFilter,
                              size: 14,
                            ),
                            backgroundColor: isDark
                                ? const Color(0xFF0F172A)
                                : const Color(0xFFF1F5F9),
                            surfaceTintColor: Colors.transparent,
                            side: BorderSide(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFE2E8F0),
                            ),
                            onPressed: () {
                              _onDateSelected(null);
                              Navigator.pop(dialogContext);
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: SfDateRangePickerTheme(
                        data: SfDateRangePickerThemeData(
                          backgroundColor: isDark
                              ? const Color(0xFF1E293B)
                              : Colors.white,
                          headerBackgroundColor: isDark
                              ? const Color(0xFF1E293B)
                              : Colors.white,
                          viewHeaderBackgroundColor: isDark
                              ? const Color(0xFF1E293B)
                              : Colors.white,
                        ),
                        child: SfDateRangePicker(
                          key: ValueKey(mode),
                          backgroundColor: isDark
                              ? const Color(0xFF1E293B)
                              : Colors.white,
                          view: DateRangePickerView.month,
                          selectionMode: mode,
                          selectionColor: AppTheme.action,
                          startRangeSelectionColor: AppTheme.action,
                          endRangeSelectionColor: AppTheme.action,
                          rangeSelectionColor: AppTheme.action.withValues(alpha: 0.15),
                          todayHighlightColor: AppTheme.action,
                          selectionTextStyle: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                          rangeTextStyle: TextStyle(
                            color: isDark
                                ? Colors.white
                                : const Color(0xFF0F172A),
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                          initialSelectedDate: tempSingleDate,
                          initialSelectedRange: tempRange,
                          showNavigationArrow: true,
                          headerStyle: DateRangePickerHeaderStyle(
                            backgroundColor: isDark
                                ? const Color(0xFF1E293B)
                                : Colors.white,
                            textStyle: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                          monthViewSettings: DateRangePickerMonthViewSettings(
                            firstDayOfWeek: 1,
                            viewHeaderStyle: DateRangePickerViewHeaderStyle(
                              backgroundColor: isDark
                                  ? const Color(0xFF1E293B)
                                  : Colors.white,
                              textStyle: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: isDark ? Colors.white60 : Colors.black54,
                              ),
                            ),
                          ),
                          monthCellStyle: DateRangePickerMonthCellStyle(
                            textStyle: TextStyle(
                              color: isDark ? Colors.white70 : Colors.black87,
                              fontSize: 13,
                            ),
                            todayTextStyle: const TextStyle(
                              color: AppTheme.action,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                          onSelectionChanged:
                              (DateRangePickerSelectionChangedArgs args) {
                                if (mode ==
                                        DateRangePickerSelectionMode.single &&
                                    args.value is DateTime) {
                                  tempSingleDate = args.value as DateTime;
                                } else if (mode ==
                                        DateRangePickerSelectionMode.range &&
                                    args.value is PickerDateRange) {
                                  tempRange = args.value as PickerDateRange;
                                }
                              },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cancel'),
                ),
                ElevatedButton.icon(
                  onPressed: () {
                    if (mode == DateRangePickerSelectionMode.single) {
                      _onDateSelected(tempSingleDate ?? DateTime.now());
                    } else {
                      final start = tempRange?.startDate ?? DateTime.now();
                      final end = tempRange?.endDate ?? start;
                      _onDateSelected(start, endDate: end);
                    }
                    Navigator.pop(dialogContext);
                  },
                  icon: const Icon(LucideIcons.check, size: 16),
                  label: const Text('Apply Filter'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildDateSelector(BuildContext context, bool isDark) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final isRange = _selectedEndDay != null && _selectedDay != null;
    final isToday =
        !isRange &&
        _selectedDay != null &&
        _selectedDay!.year == now.year &&
        _selectedDay!.month == now.month &&
        _selectedDay!.day == now.day;
    final isAllDates = _selectedDay == null;

    String dateText;
    if (_selectedDay == null) {
      dateText = 'Showing All Dates';
    } else if (isRange) {
      dateText =
          '${DateFormat("MMM d, yyyy").format(_selectedDay!)} - ${DateFormat("MMM d, yyyy").format(_selectedEndDay!)}';
    } else {
      dateText = DateFormat('EEEE, MMMM d, yyyy').format(_selectedDay!);
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Row(
        children: [
          // Step Backward
          IconButton(
            tooltip: isRange ? 'Previous Period' : 'Previous Day',
            icon: const Icon(LucideIcons.chevronLeft, size: 18),
            visualDensity: VisualDensity.compact,
            onPressed: () {
              final current = _selectedDay ?? DateTime.now();
              if (isRange) {
                final days = _selectedEndDay!.difference(current).inDays + 1;
                _onDateSelected(
                  current.subtract(Duration(days: days)),
                  endDate: _selectedEndDay!.subtract(Duration(days: days)),
                );
              } else {
                _onDateSelected(current.subtract(const Duration(days: 1)));
              }
            },
          ),
          const SizedBox(width: 4),

          // Interactive Syncfusion Date Picker Trigger Button
          Expanded(
            child: InkWell(
              onTap: () => _showDateRangePickerModal(context, isDark),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF0F172A)
                      : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      isRange
                          ? LucideIcons.calendarRange
                          : LucideIcons.calendar,
                      size: 16,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        dateText,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: isDark
                              ? Colors.white
                              : const Color(0xFF0F172A),
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (isToday) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primary.withValues(
                            alpha: 0.15,
                          ),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'TODAY',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ),
                    ],
                    if (isRange) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.purple.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '${_selectedEndDay!.difference(_selectedDay!).inDays + 1} DAYS',
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                            color: Colors.purple,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(width: 6),
                    Icon(
                      LucideIcons.chevronDown,
                      size: 14,
                      color: Colors.grey.shade500,
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),

          // Step Forward
          IconButton(
            tooltip: isRange ? 'Next Period' : 'Next Day',
            icon: const Icon(LucideIcons.chevronRight, size: 18),
            visualDensity: VisualDensity.compact,
            onPressed: () {
              final current = _selectedDay ?? DateTime.now();
              if (isRange) {
                final days = _selectedEndDay!.difference(current).inDays + 1;
                _onDateSelected(
                  current.add(Duration(days: days)),
                  endDate: _selectedEndDay!.add(Duration(days: days)),
                );
              } else {
                _onDateSelected(current.add(const Duration(days: 1)));
              }
            },
          ),
          const SizedBox(width: 8),

          // Quick Action: Today
          OutlinedButton.icon(
            onPressed: isToday ? null : () => _onDateSelected(DateTime.now()),
            icon: const Icon(LucideIcons.calendarCheck, size: 14),
            label: const Text('Today', style: TextStyle(fontSize: 12)),
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            ),
          ),
          const SizedBox(width: 6),

          // Quick Action: All Dates / Filter Reset
          if (!isAllDates)
            TextButton(
              onPressed: () => _onDateSelected(null),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              ),
              child: const Text('All Dates', style: TextStyle(fontSize: 12)),
            ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------
  // VIEW MODE 0: WORKFLOW PIPELINE (KANBAN BOARD)
  // -------------------------------------------------------------
  List<SurgeryActionOrder> _getFilteredScheduledQueue(
    List<SurgeryActionOrder> rawScheduled,
  ) {
    var list = rawScheduled;

    // OT Filter
    if (_scheduledQueueOtFilter != 'all') {
      if (_scheduledQueueOtFilter == 'unassigned') {
        list = list
            .where((s) => s.operatingRoom == null || s.operatingRoom!.isEmpty)
            .toList();
      } else {
        list = list.where((s) {
          if (s.operatingRoom == _scheduledQueueOtFilter) return true;
          final matchedOT = _surgeryCtrl.operationTheaters.firstWhereOrNull(
            (ot) => ot.id == s.operatingRoom,
          );
          return matchedOT?.id == _scheduledQueueOtFilter ||
              matchedOT?.name == _scheduledQueueOtFilter ||
              matchedOT?.code == _scheduledQueueOtFilter;
        }).toList();
      }
    }

    return list;
  }

  Widget _buildPipelineView(BuildContext context, bool isDark) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return Obx(() {
          final scheduledFiltered = _getFilteredScheduledQueue(
            _surgeryCtrl.scheduledSurgeries,
          );

          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(16.0),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: constraints.maxHeight - 32,
                maxHeight: constraints.maxHeight - 32,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildScheduledKanbanColumn(
                    title: '1. Scheduled & Queue',
                    icon: LucideIcons.calendar,
                    color: const Color(0xFF3B82F6),
                    surgeries: scheduledFiltered,
                    isDark: isDark,
                    nextActionLabel: 'Call to Recovery',
                    nextActionIcon: LucideIcons.bell,
                    onNextAction: (s) => _surgeryCtrl.callPatientToRecovery(s),
                  ),
                  const SizedBox(width: 14),
                  _buildKanbanColumn(
                    title: '2. Called (En Route)',
                    icon: LucideIcons.bell,
                    color: const Color(0xFF2563EB),
                    surgeries: _surgeryCtrl.calledSurgeries,
                    isDark: isDark,
                    nextActionLabel: 'Check In to Pre-Op',
                    nextActionIcon: LucideIcons.bed,
                    onNextAction: (s) => _surgeryCtrl.checkInToPreOp(s),
                  ),
                  const SizedBox(width: 14),
                  _buildKanbanColumn(
                    title: '3. Pre-Op Holding',
                    icon: LucideIcons.bed,
                    color: const Color(0xFF0891B2),
                    surgeries: _surgeryCtrl.preOpSurgeries,
                    isDark: isDark,
                    nextActionLabel: 'Wheels In (OT)',
                    nextActionIcon: LucideIcons.play,
                    onNextAction: (s) => _sendPatientToOT(context, s),
                  ),
                  const SizedBox(width: 14),
                  _buildKanbanColumn(
                    title: '4. In Operation Theater',
                    icon: LucideIcons.activity,
                    color: const Color(0xFF0D9488),
                    surgeries: _surgeryCtrl.inOTSurgeries,
                    isDark: isDark,
                    nextActionLabel: 'Transfer to PACU',
                    nextActionIcon: LucideIcons.heartPulse,
                    onNextAction: (s) => _surgeryCtrl.transferToPACU(s),
                  ),
                  const SizedBox(width: 14),
                  _buildKanbanColumn(
                    title: '5. Post-Op PACU',
                    icon: LucideIcons.heartPulse,
                    color: const Color(0xFF8B5CF6),
                    surgeries: _surgeryCtrl.pacuSurgeries,
                    isDark: isDark,
                    nextActionLabel: 'Handover to Ward',
                    nextActionIcon: LucideIcons.checkCircle2,
                    onNextAction: (s) => _surgeryCtrl.dischargeFromPACU(s),
                  ),
                  const SizedBox(width: 14),
                  _buildKanbanColumn(
                    title: '6. Completed',
                    icon: LucideIcons.checkCircle2,
                    color: const Color(0xFF10B981),
                    surgeries: _surgeryCtrl.completedSurgeries,
                    isDark: isDark,
                    nextActionLabel: null,
                    nextActionIcon: null,
                    onNextAction: null,
                  ),
                ],
              ),
            ),
          );
        });
      },
    );
  }

  Widget _buildScheduledKanbanColumn({
    required String title,
    required IconData icon,
    required Color color,
    required List<SurgeryActionOrder> surgeries,
    required bool isDark,
    String? nextActionLabel,
    IconData? nextActionIcon,
    void Function(SurgeryActionOrder)? onNextAction,
  }) {
    final ots = _surgeryCtrl.operationTheaters;
    final isSpecificOtSelected =
        _scheduledQueueOtFilter != 'all' &&
        _scheduledQueueOtFilter != 'unassigned';

    return Container(
      width: 330,
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF1E293B).withValues(alpha: 0.7)
            : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Column Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: color.withValues(alpha: isDark ? 0.15 : 0.08),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(16),
              ),
              border: Border(
                bottom: BorderSide(color: color.withValues(alpha: 0.3)),
              ),
            ),
            child: Row(
              children: [
                Icon(icon, size: 16, color: color),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${surgeries.length}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Sub-bar Filter: Specific OT
          Container(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            decoration: BoxDecoration(
              color: isDark
                  ? const Color(0xFF0F172A).withValues(alpha: 0.5)
                  : const Color(0xFFF1F5F9).withValues(alpha: 0.8),
              border: Border(
                bottom: BorderSide(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0),
                  width: 1,
                ),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // OT Selector
                Row(
                  children: [
                    Text(
                      'Theater:',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: isDark
                            ? Colors.white60
                            : const Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Container(
                        height: 28,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF1E293B)
                              : Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFCBD5E1),
                            width: 0.8,
                          ),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            value: _scheduledQueueOtFilter,
                            isDense: true,
                            isExpanded: true,
                            icon: Icon(
                              LucideIcons.chevronDown,
                              size: 13,
                              color: isDark
                                  ? Colors.white60
                                  : const Color(0xFF64748B),
                            ),
                            dropdownColor: isDark
                                ? const Color(0xFF1E293B)
                                : Colors.white,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                            ),
                            items: [
                              const DropdownMenuItem(
                                value: 'all',
                                child: Text('All Theaters (All OTs)'),
                              ),
                              ...ots.map(
                                (ot) => DropdownMenuItem(
                                  value: ot.id,
                                  child: Text(
                                    '${ot.name}${ot.code.isNotEmpty ? " (${ot.code})" : ""}',
                                  ),
                                ),
                              ),
                              const DropdownMenuItem(
                                value: 'unassigned',
                                child: Text('Unassigned OT'),
                              ),
                            ],
                            onChanged: (val) {
                              if (val != null) {
                                setState(() {
                                  _scheduledQueueOtFilter = val;
                                });
                              }
                            },
                          ),
                        ),
                      ),
                    ),
                  ],
                ),

                // 3. Drag-and-Drop Guidance Banner when specific OT is selected
                if (isSpecificOtSelected) ...[
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.actionBright.withValues(alpha: isDark ? 0.2 : 0.1),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: AppTheme.actionBright.withValues(alpha: 0.35),
                        width: 0.8,
                      ),
                    ),
                    child: const Row(
                      children: [
                        Icon(
                          LucideIcons.arrowUpDown,
                          size: 11,
                          color: AppTheme.actionBright,
                        ),
                        SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            'Drag handle to reorder queue priority',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.actionBright,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),

          // Cards list / Empty State
          Expanded(
            child: surgeries.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20.0),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            icon,
                            size: 28,
                            color: Colors.grey.withValues(alpha: 0.35),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'No scheduled surgeries match filters',
                            style: TextStyle(
                              fontSize: 11,
                              color: isDark ? Colors.white38 : Colors.black38,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  )
                : isSpecificOtSelected
                ? Theme(
                    data: Theme.of(context).copyWith(
                      canvasColor: Colors.transparent,
                      shadowColor: Colors.transparent,
                    ),
                    child: ReorderableListView.builder(
                      padding: const EdgeInsets.all(12),
                      buildDefaultDragHandles: false,
                      itemCount: surgeries.length,
                      onReorder: (oldIndex, newIndex) {
                        if (newIndex > oldIndex) newIndex -= 1;
                        if (oldIndex == newIndex) return;

                        final reordered = List<SurgeryActionOrder>.from(
                          surgeries,
                        );
                        final item = reordered.removeAt(oldIndex);
                        reordered.insert(newIndex, item);

                        _surgeryCtrl.reorderOTSurgeries(reordered);
                      },
                      itemBuilder: (context, index) {
                        final surgery = surgeries[index];
                        final patient = _patientCtrl.patients.firstWhereOrNull(
                          (p) => p.id == surgery.patientId,
                        );

                        return Container(
                          key: ValueKey(surgery.id),
                          margin: const EdgeInsets.only(bottom: 10),
                          child: _buildKanbanCard(
                            context,
                            surgery,
                            patient,
                            color,
                            isDark,
                            nextActionLabel,
                            nextActionIcon,
                            onNextAction,
                            isReorderable: true,
                            queueIndex: index + 1,
                          ),
                        );
                      },
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(12),
                    itemCount: surgeries.length,
                    separatorBuilder: (c, i) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final surgery = surgeries[index];
                      final patient = _patientCtrl.patients.firstWhereOrNull(
                        (p) => p.id == surgery.patientId,
                      );

                      return _buildKanbanCard(
                        context,
                        surgery,
                        patient,
                        color,
                        isDark,
                        nextActionLabel,
                        nextActionIcon,
                        onNextAction,
                        queueIndex: index + 1,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildKanbanColumn({
    required String title,
    required IconData icon,
    required Color color,
    required List<SurgeryActionOrder> surgeries,
    required bool isDark,
    String? nextActionLabel,
    IconData? nextActionIcon,
    void Function(SurgeryActionOrder)? onNextAction,
  }) {
    return Container(
      width: 320,
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF1E293B).withValues(alpha: 0.7)
            : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Column Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: color.withValues(alpha: isDark ? 0.15 : 0.08),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(16),
              ),
              border: Border(
                bottom: BorderSide(color: color.withValues(alpha: 0.3)),
              ),
            ),
            child: Row(
              children: [
                Icon(icon, size: 16, color: color),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${surgeries.length}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Cards list / Empty State filling remaining vertical height
          Expanded(
            child: surgeries.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20.0),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            icon,
                            size: 28,
                            color: Colors.grey.withValues(alpha: 0.35),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'No patients in this stage',
                            style: TextStyle(
                              fontSize: 11,
                              color: isDark ? Colors.white38 : Colors.black38,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(12),
                    itemCount: surgeries.length,
                    separatorBuilder: (c, i) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final surgery = surgeries[index];
                      final patient = _patientCtrl.patients.firstWhereOrNull(
                        (p) => p.id == surgery.patientId,
                      );

                      return _buildKanbanCard(
                        context,
                        surgery,
                        patient,
                        color,
                        isDark,
                        nextActionLabel,
                        nextActionIcon,
                        onNextAction,
                        queueIndex: index + 1,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  String _getStageDwellTime(SurgeryStatus status, SurgeryActionOrder surgery) {
    final now = DateTime.now();
    switch (status) {
      case SurgeryStatus.pending:
      case SurgeryStatus.scheduled:
        if (surgery.isTimeTBD) return 'Queue (TBD)';
        return 'Sched: ${DateFormat('HH:mm').format(surgery.scheduledDateTime)}';
      case SurgeryStatus.called:
        if (surgery.calledAt != null) {
          final diff = now.difference(surgery.calledAt!);
          return 'En Route: ${diff.inMinutes}m';
        }
        return 'Called: ${DateFormat('HH:mm').format(surgery.updatedAt)}';
      case SurgeryStatus.preOpCheckedIn:
        if (surgery.preOpCheckedInAt != null) {
          final diff = now.difference(surgery.preOpCheckedInAt!);
          final mins = diff.inMinutes;
          return mins >= 60
              ? 'Pre-Op: ${diff.inHours}h ${mins % 60}m'
              : 'Pre-Op: ${mins}m';
        }
        return 'Pre-Op: ${DateFormat('HH:mm').format(surgery.updatedAt)}';
      case SurgeryStatus.inProgress:
        if (surgery.wheelsInAt != null) {
          final diff = now.difference(surgery.wheelsInAt!);
          final mins = diff.inMinutes;
          return mins >= 60
              ? 'In OT: ${diff.inHours}h ${mins % 60}m'
              : 'In OT: ${mins}m';
        }
        return 'OT: ${DateFormat('HH:mm').format(surgery.updatedAt)}';
      case SurgeryStatus.postOpRecovery:
        if (surgery.pacuArrivedAt != null) {
          final diff = now.difference(surgery.pacuArrivedAt!);
          final mins = diff.inMinutes;
          return mins >= 60
              ? 'PACU: ${diff.inHours}h ${mins % 60}m'
              : 'PACU: ${mins}m';
        }
        return 'PACU: ${DateFormat('HH:mm').format(surgery.updatedAt)}';
      case SurgeryStatus.completed:
        return 'Done: ${DateFormat('HH:mm').format(surgery.dischargedAt ?? surgery.updatedAt)}';
      case SurgeryStatus.cancelled:
        return 'Cancelled';
      case SurgeryStatus.postponed:
        return 'Postponed';
    }
  }

  bool _isStageDwellOvertime(SurgeryStatus status, SurgeryActionOrder surgery) {
    final now = DateTime.now();
    switch (status) {
      case SurgeryStatus.called:
        return surgery.calledAt != null &&
            now.difference(surgery.calledAt!).inMinutes > 30;
      case SurgeryStatus.preOpCheckedIn:
        return surgery.preOpCheckedInAt != null &&
            now.difference(surgery.preOpCheckedInAt!).inMinutes > 90;
      case SurgeryStatus.inProgress:
        return surgery.wheelsInAt != null &&
            now.difference(surgery.wheelsInAt!).inHours >= 3;
      case SurgeryStatus.postOpRecovery:
        return surgery.pacuArrivedAt != null &&
            now.difference(surgery.pacuArrivedAt!).inMinutes > 120;
      default:
        return false;
    }
  }

  Widget _buildKanbanCard(
    BuildContext context,
    SurgeryActionOrder surgery,
    Patient? patient,
    Color stageColor,
    bool isDark,
    String? nextActionLabel,
    IconData? nextActionIcon,
    void Function(SurgeryActionOrder)? onNextAction, {
    bool isReorderable = false,
    int? queueIndex,
  }) {
    final patientName = patient?.name ?? 'Unknown Patient';
    final roomName = _getRoomDisplayName(surgery.operatingRoom);
    final statusEnum = SurgeryStatus.fromString(surgery.status);
    final dwellTimeStr = _getStageDwellTime(statusEnum, surgery);
    final isDwellOvertime = _isStageDwellOvertime(statusEnum, surgery);
    final urgencyColor = surgery.urgencyColor;
    final scheduledHour = surgery.scheduledDateTime.hour;
    final isMorningShift = scheduledHour >= 8 && scheduledHour < 20;
    final shiftName = isMorningShift ? 'Morning' : 'Evening';

    Color genderColor = const Color(0xFF64748B);
    if (patient?.gender == Gender.male) {
      genderColor = const Color(0xFF2563EB);
    } else if (patient?.gender == Gender.female) {
      genderColor = const Color(0xFFE11D48);
    } else if (patient?.gender == Gender.other) {
      genderColor = const Color(0xFF8B5CF6);
    }
    final genderSymbol = patient?.gender.symbol ?? '';

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _openSurgicalDossier(context, surgery),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.05),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  width: 5,
                  decoration: BoxDecoration(color: urgencyColor),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            if (queueIndex != null || surgery.sequence > 0) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(
                                    0xFF3B82F6,
                                  ).withValues(alpha: isDark ? 0.25 : 0.12),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: const Color(
                                      0xFF3B82F6,
                                    ).withValues(alpha: 0.5),
                                    width: 0.8,
                                  ),
                                ),
                                child: Text(
                                  '#${queueIndex ?? surgery.sequence}',
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFF3B82F6),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                            ],
                            Expanded(
                              child: Text(
                                patientName,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: isDark
                                      ? Colors.white
                                      : const Color(0xFF0F172A),
                                  letterSpacing: -0.2,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 6),
                            if (genderSymbol.isNotEmpty) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: genderColor.withValues(
                                    alpha: isDark ? 0.22 : 0.10,
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: genderColor.withValues(alpha: 0.4),
                                    width: 0.8,
                                  ),
                                ),
                                child: Text(
                                  genderSymbol,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w900,
                                    color: genderColor,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 3),
                            ],
                            if (patient?.age != null) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(
                                          0xFF334155,
                                        ).withValues(alpha: 0.5)
                                      : const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: isDark
                                        ? const Color(0xFF475569)
                                        : const Color(0xFFCBD5E1),
                                    width: 0.8,
                                  ),
                                ),
                                child: Text(
                                  '${patient!.age}y',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: isDark
                                        ? Colors.white70
                                        : const Color(0xFF475569),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                            ],
                            if (patient?.bloodGroup != null &&
                                patient!.bloodGroup!.trim().isNotEmpty) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4.5,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? Colors.red.shade900.withValues(
                                          alpha: 0.3,
                                        )
                                      : Colors.red.shade50,
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(
                                    color: Colors.red.shade400.withValues(
                                      alpha: 0.5,
                                    ),
                                    width: 0.6,
                                  ),
                                ),
                                child: Text(
                                  // Reported, not the blood bank's confirmed
                                  // group. Saying so costs a word and stops
                                  // this chip being read as a compatibility
                                  // decision someone already made.
                                  '${patient.bloodGroup!.trim()} reported',
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                    color: isDark
                                        ? Colors.red.shade300
                                        : Colors.red.shade700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                            ],
                            if (_surgeryCtrl.isShiftCarryover(surgery)) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.amber.withValues(
                                    alpha: isDark ? 0.25 : 0.12,
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: Colors.amber.shade700.withValues(
                                      alpha: 0.5,
                                    ),
                                    width: 0.8,
                                  ),
                                ),
                                child: Icon(
                                  LucideIcons.history,
                                  size: 16,
                                  color: isDark
                                      ? Colors.amber.shade300
                                      : Colors.amber.shade800,
                                ),
                              ),
                              const SizedBox(width: 4),
                            ],
                            if (isReorderable && queueIndex != null) ...[
                              ReorderableDragStartListener(
                                index: queueIndex - 1,
                                child: MouseRegion(
                                  cursor: SystemMouseCursors.grab,
                                  child: Container(
                                    padding: const EdgeInsets.all(3),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? const Color(
                                              0xFF334155,
                                            ).withValues(alpha: 0.8)
                                          : const Color(0xFFE2E8F0),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Icon(
                                      LucideIcons.gripVertical,
                                      size: 13,
                                      color: isDark
                                          ? Colors.white70
                                          : const Color(0xFF475569),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          surgery.displayProcedureNames.isNotEmpty
                              ? surgery.displayProcedureNames
                              : 'Unspecified Surgery',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: isDark
                                ? Colors.blue.shade300
                                : const Color(0xFF1E3A8A),
                            height: 1.25,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 7),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _consentBadgeFor(surgery),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2.5,
                              ),
                              decoration: BoxDecoration(
                                color: urgencyColor.withValues(
                                  alpha: isDark ? 0.22 : 0.12,
                                ),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: urgencyColor.withValues(alpha: 0.4),
                                  width: 0.8,
                                ),
                              ),
                              child: Text(
                                surgery.urgencyDisplay.toUpperCase(),
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  color: urgencyColor,
                                  letterSpacing: 0.2,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2.5,
                              ),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(
                                        0xFF334155,
                                      ).withValues(alpha: 0.5)
                                    : const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: isDark
                                      ? const Color(0xFF475569)
                                      : const Color(0xFFCBD5E1),
                                  width: 0.8,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    LucideIcons.doorClosed,
                                    size: 11,
                                    color: isDark
                                        ? Colors.white70
                                        : const Color(0xFF475569),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    roomName,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: isDark
                                          ? Colors.white70
                                          : const Color(0xFF334155),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2.5,
                              ),
                              decoration: BoxDecoration(
                                color: isMorningShift
                                    ? (isDark
                                          ? Colors.amber.shade900.withValues(
                                              alpha: 0.22,
                                            )
                                          : const Color(0xFFFFFBEB))
                                    : (isDark
                                          ? Colors.indigo.shade900.withValues(
                                              alpha: 0.22,
                                            )
                                          : const Color(0xFFEEF2FF)),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: isMorningShift
                                      ? (isDark
                                            ? Colors.amber.shade700.withValues(
                                                alpha: 0.5,
                                              )
                                            : Colors.amber.shade400.withValues(
                                                alpha: 0.7,
                                              ))
                                      : (isDark
                                            ? Colors.indigo.shade700.withValues(
                                                alpha: 0.5,
                                              )
                                            : Colors.indigo.shade400.withValues(
                                                alpha: 0.7,
                                              )),
                                  width: 0.8,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    isMorningShift
                                        ? LucideIcons.sun
                                        : LucideIcons.moon,
                                    size: 11,
                                    color: isMorningShift
                                        ? (isDark
                                              ? Colors.amber.shade300
                                              : Colors.amber.shade800)
                                        : (isDark
                                              ? Colors.indigo.shade300
                                              : Colors.indigo.shade800),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    shiftName,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: isMorningShift
                                          ? (isDark
                                                ? Colors.amber.shade300
                                                : Colors.amber.shade800)
                                          : (isDark
                                                ? Colors.indigo.shade300
                                                : Colors.indigo.shade800),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (surgery.isDamageControl) ...[
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? Colors.red.shade900.withValues(alpha: 0.25)
                                  : const Color(0xFFFEF2F2),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: Colors.red.shade400.withValues(
                                  alpha: 0.6,
                                ),
                                width: 0.8,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  LucideIcons.shieldAlert,
                                  size: 12,
                                  color: Colors.red,
                                ),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(
                                    'DCS: ${surgery.effectiveDamageControl.phase.replaceAll('_', ' ').toUpperCase()}'
                                    '${surgery.effectiveDamageControl.packsRetained > 0 ? " • ${surgery.effectiveDamageControl.packsRetained} Packs" : ""}',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: isDark
                                          ? Colors.red.shade200
                                          : Colors.red.shade900,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        // if (patient?.hasKnownAllergies == true) ...[
                        //   const SizedBox(height: 4),
                        //   Container(
                        //     padding: const EdgeInsets.symmetric(
                        //       horizontal: 6,
                        //       vertical: 2,
                        //     ),
                        //     decoration: BoxDecoration(
                        //       color: isDark
                        //           ? Colors.orange.shade900.withValues(
                        //               alpha: 0.22,
                        //             )
                        //           : const Color(0xFFFFFBEB),
                        //       borderRadius: BorderRadius.circular(4),
                        //       border: Border.all(
                        //         color: Colors.orange.shade400.withValues(
                        //           alpha: 0.5,
                        //         ),
                        //         width: 0.7,
                        //       ),
                        //     ),
                        //     child: Row(
                        //       mainAxisSize: MainAxisSize.min,
                        //       children: [
                        //         Icon(
                        //           LucideIcons.triangleAlert,
                        //           size: 10.5,
                        //           color: Colors.orange.shade700,
                        //         ),
                        //         const SizedBox(width: 4),
                        //         Flexible(
                        //           child: Text(
                        //             'Allergy: ${patient!.allergiesDisplay}',
                        //             style: TextStyle(
                        //               fontSize: 10,
                        //               fontWeight: FontWeight.w700,
                        //               color: isDark
                        //                   ? Colors.orange.shade200
                        //                   : Colors.orange.shade900,
                        //             ),
                        //             maxLines: 1,
                        //             overflow: TextOverflow.ellipsis,
                        //           ),
                        //         ),
                        //       ],
                        //     ),
                        //   ),
                        // ],
                        if (surgery.surgeonName.isNotEmpty ||
                            dwellTimeStr.isNotEmpty ||
                            (surgery.anesthesiaType != null &&
                                surgery.anesthesiaType!.trim().isNotEmpty)) ...[
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (surgery.surgeonName.isNotEmpty)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? const Color(
                                            0xFF334155,
                                          ).withValues(alpha: 0.35)
                                        : const Color(0xFFF1F5F9),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: isDark
                                          ? const Color(0xFF475569)
                                          : const Color(0xFFE2E8F0),
                                      width: 0.6,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        LucideIcons.user,
                                        size: 10.5,
                                        color: isDark
                                            ? Colors.white70
                                            : const Color(0xFF475569),
                                      ),
                                      const SizedBox(width: 4),
                                      ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 120,
                                        ),
                                        child: Text(
                                          surgery.surgeonName,
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w500,
                                            color: isDark
                                                ? Colors.white70
                                                : const Color(0xFF334155),
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2.5,
                                ),
                                decoration: BoxDecoration(
                                  color: isDwellOvertime
                                      ? Colors.amber.withValues(
                                          alpha: isDark ? 0.25 : 0.15,
                                        )
                                      : stageColor.withValues(
                                          alpha: isDark ? 0.2 : 0.08,
                                        ),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: isDwellOvertime
                                        ? Colors.amber.shade700.withValues(
                                            alpha: 0.5,
                                          )
                                        : stageColor.withValues(alpha: 0.35),
                                    width: 0.8,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      isDwellOvertime
                                          ? LucideIcons.timerReset
                                          : LucideIcons.clock,
                                      size: 10.5,
                                      color: isDwellOvertime
                                          ? (isDark
                                                ? Colors.amber.shade300
                                                : Colors.amber.shade900)
                                          : stageColor,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      dwellTimeStr,
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: isDwellOvertime
                                            ? (isDark
                                                  ? Colors.amber.shade300
                                                  : Colors.amber.shade900)
                                            : (isDark
                                                  ? stageColor.withValues(
                                                      alpha: 0.9,
                                                    )
                                                  : stageColor),
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              // Anesthesia Chip
                              if (surgery.anesthesiaType != null &&
                                  surgery.anesthesiaType!.trim().isNotEmpty)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? const Color(
                                            0xFF334155,
                                          ).withValues(alpha: 0.35)
                                        : const Color(0xFFF1F5F9),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: isDark
                                          ? const Color(0xFF475569)
                                          : const Color(0xFFE2E8F0),
                                      width: 0.6,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        LucideIcons.stethoscope,
                                        size: 10.5,
                                        color: isDark
                                            ? Colors.white70
                                            : const Color(0xFF475569),
                                      ),
                                      const SizedBox(width: 4),
                                      ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 90,
                                        ),
                                        child: Text(
                                          surgery.anesthesiaType!.trim(),
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w500,
                                            color: isDark
                                                ? Colors.white70
                                                : const Color(0xFF334155),
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ],

                        // Row 5: Action Footer (One-Click Progression + 3-Dots Action Menu)
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            if (nextActionLabel != null &&
                                onNextAction != null) ...[
                              Expanded(
                                child: ElevatedButton.icon(
                                  onPressed: () => onNextAction(surgery),
                                  icon: Icon(
                                    nextActionIcon ?? LucideIcons.arrowRight,
                                    size: 13,
                                  ),
                                  label: Text(
                                    nextActionLabel,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.1,
                                    ),
                                  ),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: stageColor,
                                    foregroundColor: Colors.white,
                                    elevation: 0,
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 8,
                                      horizontal: 8,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                            ] else ...[
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () =>
                                      _openSurgicalDossier(context, surgery),
                                  icon: const Icon(
                                    LucideIcons.fileText,
                                    size: 13,
                                  ),
                                  label: const Text(
                                    'Open Dossier',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: isDark
                                        ? Colors.white70
                                        : const Color(0xFF475569),
                                    side: BorderSide(
                                      color: isDark
                                          ? const Color(0xFF334155)
                                          : const Color(0xFFCBD5E1),
                                      width: 1,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 8,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                            ],
                            Container(
                              height: 32,
                              width: 32,
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(
                                        0xFF334155,
                                      ).withValues(alpha: 0.3)
                                    : const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: isDark
                                      ? const Color(0xFF334155)
                                      : const Color(0xFFCBD5E1),
                                  width: 1,
                                ),
                              ),
                              child: _buildCardActionMenu(
                                context,
                                surgery,
                                isDark,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // -------------------------------------------------------------
  // VIEW MODE 1: THEATERS & RECOVERY MATRIX VIEW
  // -------------------------------------------------------------
  Widget _buildTheatersAndPACUMatrixView(BuildContext context, bool isDark) {
    final ots = _surgeryCtrl.operationTheaters;
    final preOpSurgeries = _surgeryCtrl.preOpSurgeries;
    final pacuSurgeries = _surgeryCtrl.pacuSurgeries;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Section Title: Active Operation Theaters
          Row(
            children: [
              const Icon(LucideIcons.hotel, size: 18, color: Color(0xFF0D9488)),
              const SizedBox(width: 8),
              const Text(
                'Operation Theaters (Live Room Status)',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 12),

          if (ots.isEmpty)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Center(
                child: Text('No Operation Theaters configured.'),
              ),
            )
          else
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 480,
                mainAxisExtent: AppDimensions.scaled(context, 260),
                crossAxisSpacing: 14,
                mainAxisSpacing: 14,
              ),
              itemCount: ots.length,
              itemBuilder: (context, index) {
                final ot = ots[index];
                final activeSurgery = _surgeryCtrl.getActiveSurgeryForOT(ot.id);
                final upcoming = _surgeryCtrl.getUpcomingForOT(ot.id);

                return _buildOTMatrixCard(
                  context,
                  ot,
                  activeSurgery,
                  upcoming,
                  isDark,
                );
              },
            ),

          const SizedBox(height: 24),

          // Section Title: Recovery Unit (Pre-Op & Post-Op PACU)
          Row(
            children: [
              const Icon(
                LucideIcons.heartPulse,
                size: 18,
                color: Color(0xFF8B5CF6),
              ),
              const SizedBox(width: 8),
              const Text(
                'Recovery Room Unit (Pre-Op Holding & PACU)',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 12),

          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Pre-Op Holding Bay
              Expanded(
                child: _buildRecoveryBayPanel(
                  title: 'Pre-Op Holding Bay',
                  badge: 'Checked-In (${preOpSurgeries.length})',
                  icon: LucideIcons.bed,
                  color: const Color(0xFF0891B2),
                  surgeries: preOpSurgeries,
                  isDark: isDark,
                  actionLabel: 'Wheels In (OT)',
                  actionIcon: LucideIcons.play,
                  onAction: (s) => _sendPatientToOT(context, s),
                ),
              ),
              const SizedBox(width: 14),

              // Post-Op PACU Bay
              Expanded(
                child: _buildRecoveryBayPanel(
                  title: 'Post-Op PACU Bay',
                  badge: 'In Recovery (${pacuSurgeries.length})',
                  icon: LucideIcons.heartPulse,
                  color: const Color(0xFF8B5CF6),
                  surgeries: pacuSurgeries,
                  isDark: isDark,
                  actionLabel: 'Handover to Ward',
                  actionIcon: LucideIcons.checkCircle2,
                  onAction: (s) => _surgeryCtrl.dischargeFromPACU(s),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildOTMatrixCard(
    BuildContext context,
    OperationTheater ot,
    SurgeryActionOrder? activeSurgery,
    List<SurgeryActionOrder> upcoming,
    bool isDark,
  ) {
    final isOccupied = activeSurgery != null;
    final statusColor = isOccupied
        ? const Color(0xFF0D9488)
        : const Color(0xFF64748B);

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isOccupied
              ? statusColor
              : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
          width: isOccupied ? 2.0 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: isOccupied
                ? statusColor.withValues(alpha: 0.15)
                : Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // OT Card Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: isDark ? 0.2 : 0.08),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(14),
              ),
              border: Border(
                bottom: BorderSide(color: statusColor.withValues(alpha: 0.3)),
              ),
            ),
            child: Row(
              children: [
                Icon(LucideIcons.hotel, size: 16, color: statusColor),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${ot.name} (${ot.code})',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    isOccupied ? 'OCCUPIED • IN SURGERY' : 'AVAILABLE / READY',
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Active Surgery Details or Empty State
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: isOccupied
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                activeSurgery.operationName ?? 'Active Surgery',
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w900,
                                  color: Color(0xFF0D9488),
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (_surgeryCtrl.isShiftCarryover(
                              activeSurgery,
                            )) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.amber.withValues(
                                    alpha: isDark ? 0.22 : 0.12,
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: Colors.amber.shade700.withValues(
                                      alpha: 0.5,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  'CARRYOVER',
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w900,
                                    color: isDark
                                        ? Colors.amber.shade300
                                        : Colors.amber.shade800,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Surgeon: ${activeSurgery.surgeonName} • Anesthesia: ${activeSurgery.anesthesiaType ?? "General"}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Colors.grey,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            ElevatedButton.icon(
                              onPressed: () =>
                                  _surgeryCtrl.transferToPACU(activeSurgery),
                              icon: const Icon(
                                LucideIcons.heartPulse,
                                size: 12,
                              ),
                              label: const Text(
                                'Transfer to PACU',
                                style: TextStyle(fontSize: 11),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF8B5CF6),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              onPressed: () =>
                                  _openSurgicalDossier(context, activeSurgery),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                              ),
                              icon: const Icon(
                                LucideIcons.folderHeart,
                                size: 12,
                              ),
                              label: const Text(
                                'Dossier',
                                style: TextStyle(fontSize: 11),
                              ),
                            ),
                          ],
                        ),
                        const Spacer(),
                        if (upcoming.isNotEmpty)
                          Text(
                            'Up Next: ${upcoming.first.operationName}',
                            style: const TextStyle(
                              fontSize: 10,
                              fontStyle: FontStyle.italic,
                              color: Colors.grey,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          LucideIcons.checkCircle,
                          size: 28,
                          color: Colors.grey.withValues(alpha: 0.4),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Theater is currently available',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                        if (upcoming.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            'Next scheduled case: ${upcoming.first.operationName}',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecoveryBayPanel({
    required String title,
    required String badge,
    required IconData icon,
    required Color color,
    required List<SurgeryActionOrder> surgeries,
    required bool isDark,
    required String actionLabel,
    required IconData actionIcon,
    required void Function(SurgeryActionOrder) onAction,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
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
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: color.withValues(alpha: 0.3)),
                ),
                child: Text(
                  badge,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (surgeries.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24.0),
              child: Center(
                child: Text(
                  'No patients currently in this bay.',
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? Colors.white38 : Colors.black38,
                  ),
                ),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: surgeries.length,
              separatorBuilder: (c, i) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final s = surgeries[index];
                final p = _patientCtrl.patients.firstWhereOrNull(
                  (pat) => pat.id == s.patientId,
                );

                return Container(
                  padding: const EdgeInsets.all(10),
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
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    p?.name ?? 'Patient',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (_surgeryCtrl.isShiftCarryover(s)) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5,
                                      vertical: 1,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.amber.withValues(
                                        alpha: isDark ? 0.22 : 0.12,
                                      ),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      'Carryover',
                                      style: TextStyle(
                                        fontSize: 9,
                                        fontWeight: FontWeight.w800,
                                        color: isDark
                                            ? Colors.amber.shade300
                                            : Colors.amber.shade800,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            Text(
                              s.operationName ?? 'Procedure',
                              style: TextStyle(
                                fontSize: 11,
                                color: color,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            _consentBadgeFor(s),
                          ],
                        ),
                      ),
                      ElevatedButton.icon(
                        onPressed: () => onAction(s),
                        icon: Icon(actionIcon, size: 11),
                        label: Text(
                          actionLabel,
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: color,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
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

  // -------------------------------------------------------------
  // VIEW MODE 2: SCHEDULE QUEUE LIST
  // -------------------------------------------------------------
  Widget _buildListView(BuildContext context, bool isDark) {
    final list = _surgeryCtrl.filteredSurgeries.toList();
    final theme = Theme.of(context);

    if (list.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              LucideIcons.clipboardList,
              size: 64,
              color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
            ),
            const SizedBox(height: 16),
            Text(
              'No Scheduled Surgeries Found',
              style: theme.textTheme.titleLarge?.copyWith(
                color: isDark ? Colors.white60 : Colors.black45,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Try choosing another date or clearing filters.',
              style: TextStyle(color: Colors.grey),
            ),
          ],
        ),
      );
    }

    // Sort all surgeries reverse-chronologically (most recent on top)
    list.sort((a, b) => b.scheduledDateTime.compareTo(a.scheduledDateTime));

    // Group surgeries by date (ignoring time)
    final Map<DateTime, List<SurgeryActionOrder>> grouped = {};
    for (final s in list) {
      final sched = s.scheduledDateTime;
      final dayKey = DateTime(sched.year, sched.month, sched.day);
      grouped.putIfAbsent(dayKey, () => []).add(s);
    }

    // Most recent date groups on top
    final sortedDates = grouped.keys.toList()..sort((a, b) => b.compareTo(a));
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));

    return ListView.builder(
      controller: rememberedScroll('registry'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      itemCount: sortedDates.length,
      itemBuilder: (context, dateIndex) {
        final dateKey = sortedDates[dateIndex];
        final daySurgeries = grouped[dateKey]!
          ..sort((a, b) => b.scheduledDateTime.compareTo(a.scheduledDateTime));
        final isDayToday = dateKey.isAtSameMomentAs(today);
        final isDayTomorrow = dateKey.isAtSameMomentAs(tomorrow);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Date Group Header
            Container(
              margin: EdgeInsets.only(top: dateIndex == 0 ? 0 : 16, bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: isDayToday
                    ? theme.colorScheme.primary.withValues(
                        alpha: isDark ? 0.2 : 0.08,
                      )
                    : (isDark
                          ? const Color(0xFF1E293B)
                          : const Color(0xFFF1F5F9)),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isDayToday
                      ? theme.colorScheme.primary.withValues(alpha: 0.3)
                      : (isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFE2E8F0)),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    LucideIcons.calendar,
                    size: 16,
                    color: isDayToday
                        ? theme.colorScheme.primary
                        : (isDark ? Colors.white70 : Colors.black87),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    DateFormat('EEEE, MMMM d, yyyy').format(dateKey),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: isDayToday
                          ? theme.colorScheme.primary
                          : (isDark ? Colors.white : const Color(0xFF0F172A)),
                    ),
                  ),
                  if (isDayToday) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        'TODAY',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ] else if (isDayTomorrow) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.purple.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        'TOMORROW',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w900,
                          color: Colors.purple,
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF0F172A) : Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                    child: Text(
                      '${daySurgeries.length} ${daySurgeries.length == 1 ? "Operation" : "Operations"}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: isDark
                            ? Colors.white70
                            : const Color(0xFF475569),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // Operations List for this Date
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: daySurgeries.length,
              separatorBuilder: (c, i) => const SizedBox(height: 10),
              itemBuilder: (context, itemIndex) {
                final surgery = daySurgeries[itemIndex];
                return _SurgeryQueueCard(
                  surgery: surgery,
                  onTap: () => _openSurgicalDossier(context, surgery),
                );
              },
            ),
          ],
        );
      },
    );
  }

  void _openSurgicalDossier(
    BuildContext context,
    SurgeryActionOrder surgery, {
    int initialTabIndex = 0,
  }) {
    final currentUri = GoRouterState.of(context).uri;
    final queryParams = Map<String, String>.from(currentUri.queryParameters);
    if (initialTabIndex > 0) {
      queryParams['tab'] = initialTabIndex.toString();
    } else {
      queryParams.remove('tab');
    }

    final targetUri = Uri(
      path: '${Routes.OT_PORTAL}/dossier/${surgery.id}',
      queryParameters: queryParams.isEmpty ? null : queryParams,
    );

    context.push(targetUri.toString(), extra: surgery);
  }
}

class _SurgeryQueueCard extends StatefulWidget {
  final SurgeryActionOrder surgery;
  final VoidCallback onTap;

  const _SurgeryQueueCard({required this.surgery, required this.onTap});

  @override
  State<_SurgeryQueueCard> createState() => _SurgeryQueueCardState();
}

class _SurgeryQueueCardState extends State<_SurgeryQueueCard> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surgery = widget.surgery;
    final surgeryCtrl = Get.find<SurgeryController>();
    final patientCtrl = Get.find<PatientController>();
    final patient = patientCtrl.patients.firstWhereOrNull(
      (p) => p.id == surgery.patientId,
    );
    final encounter = patientCtrl.allEncounters.firstWhereOrNull(
      (e) => e.id == surgery.encounterId,
    );

    final patientName = patient?.name ?? 'Unknown Patient';
    final patientAge = patient?.ageString;
    final bookingUser = surgery.requestedBy.isNotEmpty
        ? Get.find<AuthController>().getUserName(
            surgery.requestedById ?? surgery.requestedBy,
          )
        : null;

    // Extract Ward Code and Bed directly from linked Encounter ID
    String? wardDisplay;
    if (encounter != null) {
      final w = encounter.wardNumber;
      final b = encounter.bedNumber;

      String wardCodeOrName = w ?? '';
      if (w != null && w.isNotEmpty) {
        final matchedWard = patientCtrl.wards.firstWhereOrNull(
          (ward) =>
              ward.id == w ||
              ward.name.toLowerCase() == w.toLowerCase() ||
              ward.code.toLowerCase() == w.toLowerCase() ||
              w.toLowerCase().contains(ward.name.toLowerCase()) ||
              w.toLowerCase().contains(ward.code.toLowerCase()),
        );
        if (matchedWard != null && matchedWard.code.isNotEmpty) {
          wardCodeOrName = matchedWard.code;
        }
      }

      if (wardCodeOrName.isNotEmpty && b != null && b.isNotEmpty) {
        wardDisplay = b.toLowerCase().startsWith('bed')
            ? '$wardCodeOrName ($b)'
            : '$wardCodeOrName (B$b)';
      } else if (wardCodeOrName.isNotEmpty) {
        wardDisplay = wardCodeOrName;
      } else if (b != null && b.isNotEmpty) {
        wardDisplay = b.toLowerCase().startsWith('bed') ? b : 'B$b';
      }
    }
    wardDisplay ??= 'IPD';

    final timeFormatted = DateFormat('HH:mm').format(surgery.scheduledDateTime);
    final dateFormatted = DateFormat(
      'MMM dd',
    ).format(surgery.scheduledDateTime);
    final statusEnum = SurgeryStatus.fromString(surgery.status);
    final statusColor = _getStatusColor(statusEnum);
    final statusIcon = _getStatusIcon(statusEnum);

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: isDark
                ? (_isHovered
                      ? const Color(0xFF26334D)
                      : const Color(0xFF1E293B))
                : (_isHovered ? const Color(0xFFF8FAFC) : Colors.white),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: _isHovered
                  ? statusColor.withValues(alpha: 0.5)
                  : (isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0)),
              width: _isHovered ? 1.5 : 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: _isHovered
                    ? statusColor.withValues(alpha: 0.12)
                    : Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
                blurRadius: _isHovered ? 16 : 8,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 1. Left Gradient Status Bar
                  Container(
                    width: 6,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          statusColor,
                          statusColor.withValues(alpha: 0.6),
                        ],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                    ),
                  ),

                  // 2. OT Room & Priority Side Accent Box (Clickable to Reassign)
                  Tooltip(
                    message: "Click to re-assign OT room & priority order",
                    child: InkWell(
                      onTap: () => _showQuickReassignDialog(context, surgery),
                      child: Container(
                        width: 98,
                        padding: const EdgeInsets.symmetric(
                          vertical: 10,
                          horizontal: 6,
                        ),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(
                            alpha: isDark ? 0.12 : 0.06,
                          ),
                          border: Border(
                            right: BorderSide(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFF1F5F9),
                            ),
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            // 1. Prominent OT Room Header
                            Icon(
                              LucideIcons.doorClosed,
                              size: 15,
                              color: isDark
                                  ? const Color(0xFF93C5FD)
                                  : const Color(0xFF1E40AF),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              _getRoomDisplayName(surgery.operatingRoom),
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -0.3,
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF0F172A),
                              ),
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 8),

                            // 2. Queue Sequence Tag (#1, #2, ...)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(
                                  0xFF3B82F6,
                                ).withValues(alpha: isDark ? 0.25 : 0.12),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(
                                    0xFF3B82F6,
                                  ).withValues(alpha: 0.5),
                                ),
                              ),
                              child: Text(
                                '#${surgery.sequence > 0 ? surgery.sequence : 1}',
                                style: const TextStyle(
                                  color: Color(0xFF3B82F6),
                                  fontWeight: FontWeight.w900,
                                  fontSize: 10.5,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            // Urgency Pill (Elective, Urgent, Emergency)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: surgery.urgencyColor.withValues(
                                  alpha: isDark ? 0.22 : 0.12,
                                ),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: surgery.urgencyColor.withValues(
                                    alpha: 0.4,
                                  ),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    surgery.urgencyDisplay,
                                    style: TextStyle(
                                      color: surgery.urgencyColor,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 10.5,
                                    ),
                                  ),
                                  const SizedBox(width: 3),
                                  Icon(
                                    LucideIcons.pencil,
                                    size: 9,
                                    color: surgery.urgencyColor,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // 3. Card Body & Details
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Header Row: Time Badge & Status Pill
                          Row(
                            children: [
                              // Time & Date Pill
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: statusColor.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: statusColor.withValues(alpha: 0.3),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      LucideIcons.clock,
                                      size: 11,
                                      color: statusColor,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      '$timeFormatted • $dateFormatted',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: statusColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Spacer(),

                              // Status Pill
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
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      statusIcon,
                                      size: 12,
                                      color: statusColor,
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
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
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),

                          // Operation Name Title
                          Text(
                            surgery.operationName ?? 'Unspecified Procedure',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                              height: 1.2,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                            ),
                          ),

                          // Pre-Op Diagnosis Callout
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
                                    surgery.preOpDiagnosis!,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: isDark
                                          ? const Color(0xFFCBD5E1)
                                          : const Color(0xFF475569),
                                      fontStyle: FontStyle.italic,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                _buildCardActionMenu(context, surgery, isDark),
                              ],
                            ),
                          ],

                          const SizedBox(height: 10),

                          // Patient, Ward, Age, Booking User & Staff Metadata Bar
                          Wrap(
                            spacing: 12,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              _consentBadgeFor(surgery),
                              // Patient Badge
                              _buildMetaBadge(
                                icon: LucideIcons.user,
                                label: 'Patient',
                                value: patientName,
                                isBoldValue: true,
                                isDark: isDark,
                              ),

                              // Age Badge
                              if (patientAge != null)
                                _buildMetaBadge(
                                  icon: LucideIcons.calendar,
                                  label: 'Age',
                                  value: patientAge,
                                  isDark: isDark,
                                ),

                              // Ward & Bed Badge (from Encounter)
                              _buildMetaBadge(
                                icon: LucideIcons.bedDouble,
                                label: 'Location',
                                value: wardDisplay,
                                isDark: isDark,
                              ),

                              // Booking User Badge
                              if (bookingUser != null)
                                _buildMetaBadge(
                                  icon: LucideIcons.userCheck,
                                  label: 'Booked By',
                                  value: bookingUser,
                                  isDark: isDark,
                                ),

                              // Surgeon Badge
                              _buildMetaBadge(
                                icon: LucideIcons.scissors,
                                label: 'Surgeon',
                                value: surgery.surgeonName,
                                isDark: isDark,
                              ),

                              // Anesthesia Doctor if present
                              if (surgery.effectiveAnesthesiaDoctor.isNotEmpty)
                                _buildMetaBadge(
                                  icon: LucideIcons.stethoscope,
                                  label: 'Anesthesia',
                                  value: surgery.effectiveAnesthesiaDoctor,
                                  isDark: isDark,
                                ),
                            ],
                          ),

                          // Quick Stage Action Button in List Card
                          if (statusEnum == SurgeryStatus.pending ||
                              statusEnum == SurgeryStatus.scheduled) ...[
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: ElevatedButton.icon(
                                onPressed: () =>
                                    surgeryCtrl.callPatientToRecovery(surgery),
                                icon: const Icon(LucideIcons.bell, size: 12),
                                label: const Text(
                                  'Call Patient to Recovery',
                                  style: TextStyle(fontSize: 11),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppTheme.action,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                ),
                              ),
                            ),
                          ] else if (statusEnum == SurgeryStatus.called) ...[
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: ElevatedButton.icon(
                                onPressed: () =>
                                    surgeryCtrl.checkInToPreOp(surgery),
                                icon: const Icon(LucideIcons.bed, size: 12),
                                label: const Text(
                                  'Check-In to Pre-Op Holding',
                                  style: TextStyle(fontSize: 11),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF0891B2),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                ),
                              ),
                            ),
                          ] else if (statusEnum ==
                              SurgeryStatus.preOpCheckedIn) ...[
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: ElevatedButton.icon(
                                onPressed: () =>
                                    _sendPatientToOT(context, surgery),
                                icon: const Icon(LucideIcons.play, size: 12),
                                label: const Text(
                                  'Wheels In (Transfer to OT)',
                                  style: TextStyle(fontSize: 11),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF0D9488),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                ),
                              ),
                            ),
                          ] else if (statusEnum ==
                              SurgeryStatus.inProgress) ...[
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: ElevatedButton.icon(
                                onPressed: () =>
                                    surgeryCtrl.transferToPACU(surgery),
                                icon: const Icon(
                                  LucideIcons.heartPulse,
                                  size: 12,
                                ),
                                label: const Text(
                                  'Transfer to PACU / Recovery',
                                  style: TextStyle(fontSize: 11),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF8B5CF6),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                ),
                              ),
                            ),
                          ] else if (statusEnum ==
                              SurgeryStatus.postOpRecovery) ...[
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: ElevatedButton.icon(
                                onPressed: () =>
                                    surgeryCtrl.dischargeFromPACU(surgery),
                                icon: const Icon(
                                  LucideIcons.checkCircle2,
                                  size: 12,
                                ),
                                label: const Text(
                                  'Handover to Ward (Complete)',
                                  style: TextStyle(fontSize: 11),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF10B981),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                ),
                              ),
                            ),
                          ],

                          // Special Status Alert Strips
                          if (SurgeryStatus.fromString(surgery.status) ==
                                  SurgeryStatus.postponed &&
                              surgery.postponementReason != null) ...[
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(
                                  0xFF64748B,
                                ).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(
                                    0xFF64748B,
                                  ).withValues(alpha: 0.3),
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    LucideIcons.calendarClock,
                                    size: 13,
                                    color: Color(0xFF64748B),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      'Postponed: ${surgery.postponementReason ?? "N/A"}',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF64748B),
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],

                          if (SurgeryStatus.fromString(surgery.status) ==
                                  SurgeryStatus.cancelled &&
                              surgery.cancelReason != null) ...[
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(
                                  0xFFEF4444,
                                ).withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(8),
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
                                    size: 13,
                                    color: Color(0xFFEF4444),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      'Cancelled: ${surgery.cancelReason}',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFFEF4444),
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],

                          if (SurgeryStatus.fromString(surgery.status) ==
                              SurgeryStatus.completed) ...[
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(
                                  0xFF10B981,
                                ).withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    LucideIcons.checkCircle2,
                                    size: 12,
                                    color: Color(0xFF10B981),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      'Completed • Position: ${surgery.patientPosition ?? 'Supine'} • ${surgery.anesthesiaType ?? 'General Anesthesia'}',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF059669),
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),

                  // Right Chevron Action Indicator
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: _isHovered
                              ? statusColor.withValues(alpha: 0.15)
                              : Colors.transparent,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          LucideIcons.chevronRight,
                          size: 18,
                          color: _isHovered
                              ? statusColor
                              : (isDark ? Colors.grey[600] : Colors.grey[400]),
                        ),
                      ),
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

  Widget _buildMetaBadge({
    required IconData icon,
    required String label,
    required String value,
    bool isBoldValue = false,
    required bool isDark,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          icon,
          size: 12,
          color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
        ),
        const SizedBox(width: 4),
        Text(
          '$label: ',
          style: TextStyle(
            fontSize: 11,
            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 11,
            fontWeight: isBoldValue ? FontWeight.w700 : FontWeight.w600,
            color: isDark ? Colors.white : const Color(0xFF1E293B),
          ),
        ),
      ],
    );
  }
}

void _showQuickReassignDialog(
  BuildContext context,
  SurgeryActionOrder surgery,
) {
  final surgeryCtrl = Get.find<SurgeryController>();
  String selectedRoom = surgery.operatingRoom ?? '';
  int selectedSequence = surgery.sequence > 0 ? surgery.sequence : 1;
  bool isDark = Theme.of(context).brightness == Brightness.dark;

  bool isSaving = false;

  showDialog(
    context: context,
    builder: (dialogCtx) {
      return StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.action.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    LucideIcons.arrowUpDown,
                    color: AppTheme.action,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Reassign OT Room & Sequence Order',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        surgery.operationName ?? 'Surgery',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark
                              ? Colors.grey[400]
                              : const Color(0xFF64748B),
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Section 1: OT Room Selector
                  const Text(
                    'Operating Theater (OT Room)',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: () {
                      if (selectedRoom.isEmpty) return '';
                      final ots = surgeryCtrl.operationTheaters;
                      if (ots.any((ot) => ot.id == selectedRoom))
                        return selectedRoom;
                      final match = ots.firstWhereOrNull(
                        (ot) =>
                            ot.name.toLowerCase() ==
                                selectedRoom.toLowerCase() ||
                            ot.code.toLowerCase() == selectedRoom.toLowerCase(),
                      );
                      return match?.id ?? '';
                    }(),
                    decoration: InputDecoration(
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      filled: true,
                      fillColor: isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF8FAFC),
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('Unassigned / Decided Later'),
                      ),
                      ...surgeryCtrl.operationTheaters.map(
                        (ot) => DropdownMenuItem(
                          value: ot.id,
                          child: Text('${ot.name} (${ot.code})'),
                        ),
                      ),
                    ],
                    onChanged: (val) {
                      setDialogState(() => selectedRoom = val ?? '');
                    },
                  ),
                  const SizedBox(height: 18),

                  // Section 2: Queue Sequence Order
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Queue Sequence (Order)',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'Position #$selectedSequence',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.action,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Sequence defines the scheduled order of surgeries in the selected OT (#1, #2, #3...).',
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark ? Colors.grey[400] : Colors.grey[600],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      IconButton(
                        onPressed: selectedSequence > 1
                            ? () => setDialogState(() => selectedSequence--)
                            : null,
                        icon: const Icon(LucideIcons.minusCircle),
                        color: const Color(0xFFEF4444),
                      ),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color: AppTheme.action.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: AppTheme.action.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Text(
                            'Order #$selectedSequence',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.action,
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () =>
                            setDialogState(() => selectedSequence++),
                        icon: const Icon(LucideIcons.plusCircle),
                        color: const Color(0xFF10B981),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSaving
                    ? null
                    : () => Navigator.of(dialogCtx).pop(),
                child: const Text('Cancel'),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.action,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: isSaving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(LucideIcons.check, size: 16),
                label: const Text('Save Changes'),
                onPressed: isSaving
                    ? null
                    : () async {
                        setDialogState(() => isSaving = true);
                        try {
                          await surgeryCtrl.updateSurgeryRoomAndSequence(
                            surgery,
                            operatingRoom: selectedRoom,
                            sequence: selectedSequence,
                          );
                          if (dialogCtx.mounted) {
                            Navigator.of(dialogCtx).pop();
                          }
                        } finally {
                          if (dialogCtx.mounted) {
                            setDialogState(() => isSaving = false);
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

/// Initiates sending a patient to the Operating Theater with validations:
/// 1. If unassigned OT, prompts user to choose an OT.
/// 2. If assigned OT is holding an active case, stops the action with an informative dialog.
void _sendPatientToOT(BuildContext context, SurgeryActionOrder surgery) {
  final surgeryCtrl = Get.find<SurgeryController>();
  final currentRoom = (surgery.operatingRoom ?? '').trim();
  final hasAssignedOT =
      currentRoom.isNotEmpty &&
      currentRoom.toLowerCase() != 'tbd' &&
      currentRoom.toLowerCase() != 'unassigned';

  if (!hasAssignedOT) {
    _showChooseOTAndTransferDialog(context, surgery);
    return;
  }

  final occupying = surgeryCtrl.getOccupyingSurgeryForOT(
    currentRoom,
    excludeSurgeryId: surgery.id,
  );

  if (occupying != null) {
    _showOTOccupiedInfoDialog(context, surgery, currentRoom, occupying);
    return;
  }

  surgeryCtrl.transferToOT(surgery, operatingRoom: currentRoom);
}

/// Displays an informative dialog when the assigned OT is currently holding another patient,
/// stopping the action while giving the user options to close or pick another available OT.
void _showOTOccupiedInfoDialog(
  BuildContext context,
  SurgeryActionOrder surgery,
  String room,
  SurgeryActionOrder occupyingSurgery,
) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final patientCtrl = Get.find<PatientController>();
  final occupyingPatient = patientCtrl.patients.firstWhereOrNull(
    (p) => p.id == occupyingSurgery.patientId,
  );
  final occupyingPatientName =
      occupyingPatient?.name ?? 'Patient (ID: ${occupyingSurgery.patientId})';
  final roomName = _getRoomDisplayName(room);

  String wheelsInText = 'In progress';
  if (occupyingSurgery.wheelsInAt != null) {
    final timeStr = DateFormat('HH:mm').format(occupyingSurgery.wheelsInAt!);
    final diff = DateTime.now().difference(occupyingSurgery.wheelsInAt!);
    final mins = diff.inMinutes;
    final hours = diff.inHours;
    final dwellStr = hours > 0 ? '${hours}h ${mins % 60}m' : '${mins}m';
    wheelsInText = '$timeStr ($dwellStr ago)';
  }

  showDialog(
    context: context,
    builder: (dialogCtx) {
      return AlertDialog(
        backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFD97706).withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                LucideIcons.alertTriangle,
                color: Color(0xFFD97706),
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Operating Theater Occupied',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  Text(
                    'Action stopped — OT currently holding a patient',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFFD97706),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Cannot transfer patient to $roomName because this Operating Theater is currently holding an active surgical case.',
                style: TextStyle(
                  fontSize: 13,
                  color: isDark ? Colors.grey[300] : const Color(0xFF334155),
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 14),

              // Active Surgery Details Box
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF0F172A)
                      : const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFFDE68A),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(
                              0xFF0D9488,
                            ).withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: const Color(
                                0xFF0D9488,
                              ).withValues(alpha: 0.5),
                              width: 0.8,
                            ),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                LucideIcons.activity,
                                size: 10,
                                color: Color(0xFF0D9488),
                              ),
                              SizedBox(width: 4),
                              Text(
                                'ACTIVE CASE IN OT',
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w900,
                                  color: Color(0xFF0D9488),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Spacer(),
                        Text(
                          roomName,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: isDark
                                ? Colors.white70
                                : const Color(0xFF0F172A),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        const Icon(
                          LucideIcons.user,
                          size: 13,
                          color: Colors.grey,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            occupyingPatientName,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const Icon(
                          LucideIcons.stethoscope,
                          size: 13,
                          color: Colors.grey,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            occupyingSurgery.procedureName.isNotEmpty
                                ? occupyingSurgery.procedureName
                                : 'Surgical Procedure',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: isDark
                                  ? Colors.grey[300]
                                  : const Color(0xFF334155),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const Icon(
                          LucideIcons.clock,
                          size: 13,
                          color: Colors.grey,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Wheels In: $wheelsInText',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: isDark
                                  ? Colors.grey[400]
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              Text(
                'Please wait until the active case is transferred to PACU, or reassign this patient to an available Operating Theater.',
                style: TextStyle(
                  fontSize: 12,
                  color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('Close'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.action,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(LucideIcons.doorOpen, size: 15),
            label: const Text('Choose Another OT'),
            onPressed: () {
              Navigator.of(dialogCtx).pop();
              _showChooseOTAndTransferDialog(context, surgery);
            },
          ),
        ],
      );
    },
  );
}

/// Allows user to select an Operating Theater for an unassigned surgery
/// or pick a new OT when the assigned one is occupied.
void _showChooseOTAndTransferDialog(
  BuildContext context,
  SurgeryActionOrder surgery,
) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final surgeryCtrl = Get.find<SurgeryController>();
  final patientCtrl = Get.find<PatientController>();
  final patient = patientCtrl.patients.firstWhereOrNull(
    (p) => p.id == surgery.patientId,
  );
  final patientName = patient?.name ?? 'Patient';

  String? selectedOTId;
  final ots = surgeryCtrl.operationTheaters;

  // If current room matches an available OT, preselect it
  if (surgery.operatingRoom != null &&
      surgery.operatingRoom!.isNotEmpty &&
      surgery.operatingRoom!.toLowerCase() != 'tbd' &&
      surgery.operatingRoom!.toLowerCase() != 'unassigned') {
    final currentOccupied = surgeryCtrl.isOTHoldingPatient(
      surgery.operatingRoom!,
      excludeSurgeryId: surgery.id,
    );
    if (!currentOccupied) {
      final matched = ots.firstWhereOrNull(
        (ot) =>
            ot.id == surgery.operatingRoom ||
            ot.name.toLowerCase() == surgery.operatingRoom!.toLowerCase() ||
            ot.code.toLowerCase() == surgery.operatingRoom!.toLowerCase(),
      );
      selectedOTId = matched?.id ?? surgery.operatingRoom;
    }
  }

  // If still not selected, select the first available OT
  if (selectedOTId == null && ots.isNotEmpty) {
    final firstAvailable = ots.firstWhereOrNull(
      (ot) =>
          !surgeryCtrl.isOTHoldingPatient(ot.id, excludeSurgeryId: surgery.id),
    );
    selectedOTId = firstAvailable?.id ?? ots.first.id;
  }

  final customRoomController = TextEditingController(
    text: selectedOTId ?? (surgery.operatingRoom ?? ''),
  );

  bool isTransferring = false;

  showDialog(
    context: context,
    builder: (dialogCtx) {
      return StatefulBuilder(
        builder: (context, setDialogState) {
          final isHolding =
              selectedOTId != null &&
              surgeryCtrl.isOTHoldingPatient(
                selectedOTId!,
                excludeSurgeryId: surgery.id,
              );
          final occupying = selectedOTId != null
              ? surgeryCtrl.getOccupyingSurgeryForOT(
                  selectedOTId!,
                  excludeSurgeryId: surgery.id,
                )
              : null;

          return AlertDialog(
            backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    LucideIcons.doorOpen,
                    color: Color(0xFF0D9488),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Select Operating Theater',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'Assign OT & Send Patient to Surgery',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: isDark
                              ? Colors.grey[400]
                              : const Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Patient & Procedure Mini Card
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF0F172A)
                            : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            LucideIcons.userCheck,
                            size: 16,
                            color: AppTheme.action,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  patientName,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  surgery.procedureName.isNotEmpty
                                      ? surgery.procedureName
                                      : 'Surgery',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: isDark
                                        ? Colors.grey[400]
                                        : const Color(0xFF64748B),
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    const Text(
                      'Available Operating Theaters:',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),

                    if (ots.isNotEmpty) ...[
                      ...ots.map((ot) {
                        final occupied = surgeryCtrl.isOTHoldingPatient(
                          ot.id,
                          excludeSurgeryId: surgery.id,
                        );
                        final activeCase = occupied
                            ? surgeryCtrl.getOccupyingSurgeryForOT(
                                ot.id,
                                excludeSurgeryId: surgery.id,
                              )
                            : null;
                        final isSelected = selectedOTId == ot.id;

                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? AppTheme.action.withValues(alpha: isDark ? 0.2 : 0.08)
                                : (isDark
                                      ? const Color(
                                          0xFF0F172A,
                                        ).withValues(alpha: 0.5)
                                      : Colors.white),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isSelected
                                  ? AppTheme.action
                                  : (isDark
                                        ? const Color(0xFF334155)
                                        : const Color(0xFFE2E8F0)),
                              width: isSelected ? 1.5 : 1.0,
                            ),
                          ),
                          child: InkWell(
                            onTap: () {
                              setDialogState(() {
                                selectedOTId = ot.id;
                                customRoomController.text = ot.name;
                              });
                            },
                            borderRadius: BorderRadius.circular(10),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    isSelected
                                        ? LucideIcons.checkCircle2
                                        : LucideIcons.circle,
                                    size: 18,
                                    color: isSelected
                                        ? AppTheme.action
                                        : (isDark
                                              ? Colors.grey[600]
                                              : Colors.grey[400]),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Text(
                                              ot.name,
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: isSelected
                                                    ? FontWeight.bold
                                                    : FontWeight.w600,
                                                color: isDark
                                                    ? Colors.white
                                                    : const Color(0xFF0F172A),
                                              ),
                                            ),
                                            if (ot.code.isNotEmpty) ...[
                                              const SizedBox(width: 6),
                                              Text(
                                                '(${ot.code})',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: isDark
                                                      ? Colors.grey[400]
                                                      : const Color(0xFF64748B),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                        if (occupied && activeCase != null) ...[
                                          const SizedBox(height: 2),
                                          Text(
                                            'In use: ${activeCase.procedureName}',
                                            style: const TextStyle(
                                              fontSize: 11,
                                              color: Color(0xFFD97706),
                                              fontWeight: FontWeight.w500,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: occupied
                                          ? const Color(
                                              0xFFD97706,
                                            ).withValues(alpha: 0.15)
                                          : const Color(
                                              0xFF10B981,
                                            ).withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: occupied
                                            ? const Color(
                                                0xFFD97706,
                                              ).withValues(alpha: 0.5)
                                            : const Color(
                                                0xFF10B981,
                                              ).withValues(alpha: 0.5),
                                        width: 0.8,
                                      ),
                                    ),
                                    child: Text(
                                      occupied
                                          ? 'Holding Patient'
                                          : 'Available',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        color: occupied
                                            ? const Color(0xFFD97706)
                                            : const Color(0xFF10B981),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }),
                    ] else ...[
                      // Manual room input fallback
                      TextField(
                        controller: customRoomController,
                        decoration: InputDecoration(
                          labelText: 'Operating Theater Name',
                          hintText: 'e.g. OT-1, Major OT',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          isDense: true,
                        ),
                        onChanged: (val) {
                          setDialogState(() {
                            selectedOTId = val.trim();
                          });
                        },
                      ),
                    ],

                    if (isHolding && occupying != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(
                            0xFFD97706,
                          ).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: const Color(
                              0xFFD97706,
                            ).withValues(alpha: 0.4),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              LucideIcons.alertTriangle,
                              size: 16,
                              color: Color(0xFFD97706),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Selected OT is currently holding another patient (${occupying.procedureName}). Please select an available OT to proceed.',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFFD97706),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isTransferring
                    ? null
                    : () => Navigator.of(dialogCtx).pop(),
                child: const Text('Cancel'),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0D9488),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: isTransferring
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(LucideIcons.play, size: 16),
                label: const Text('Transfer to OT'),
                onPressed:
                    (isTransferring ||
                        selectedOTId == null ||
                        selectedOTId!.trim().isEmpty ||
                        isHolding)
                    ? null
                    : () async {
                        setDialogState(() => isTransferring = true);
                        try {
                          final success = await surgeryCtrl.transferToOT(
                            surgery,
                            operatingRoom: selectedOTId,
                          );
                          if (success && dialogCtx.mounted) {
                            Navigator.of(dialogCtx).pop();
                          }
                        } finally {
                          if (dialogCtx.mounted) {
                            setDialogState(() => isTransferring = false);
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

Widget _buildCardActionMenu(
  BuildContext context,
  SurgeryActionOrder surgery,
  bool isDark,
) {
  final status = SurgeryStatus.fromString(surgery.status);
  final canRevert =
      status != SurgeryStatus.scheduled && status != SurgeryStatus.pending;

  return PopupMenuButton<String>(
    icon: Icon(
      LucideIcons.moreVertical,
      size: 15,
      color: isDark ? Colors.white60 : Colors.black54,
    ),
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints(minWidth: 210),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(
        color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
      ),
    ),
    color: isDark ? const Color(0xFF1E293B) : Colors.white,
    elevation: 8,
    onSelected: (val) {
      if (val == 'revert') {
        _showRevertStageDialog(context, surgery);
      } else if (val == 'postpone') {
        _showPostponeSurgeryDialog(context, surgery);
      } else if (val == 'cancel') {
        _showCancelSurgeryDialog(context, surgery);
      } else if (val == 'reassign') {
        _showQuickReassignDialog(context, surgery);
      }
    },
    itemBuilder: (ctx) => [
      if (canRevert)
        PopupMenuItem(
          value: 'revert',
          child: Row(
            children: [
              const Icon(
                LucideIcons.rotateCcw,
                size: 14,
                color: Color(0xFFF59E0B),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _getRevertLabel(status),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFF59E0B),
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      const PopupMenuItem(
        value: 'reassign',
        child: Row(
          children: [
            Icon(LucideIcons.doorClosed, size: 14, color: AppTheme.action),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Reassign OT & Queue Order',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
      const PopupMenuItem(
        value: 'postpone',
        child: Row(
          children: [
            Icon(LucideIcons.calendarClock, size: 14, color: Color(0xFF0284C7)),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Postpone Surgery...',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF0284C7),
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
      const PopupMenuItem(
        value: 'cancel',
        child: Row(
          children: [
            Icon(LucideIcons.xCircle, size: 14, color: Color(0xFFEF4444)),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Cancel Operation...',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFFEF4444),
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

String _getRevertLabel(SurgeryStatus status) {
  switch (status) {
    case SurgeryStatus.called:
      return 'Undo (Back to Scheduled)';
    case SurgeryStatus.preOpCheckedIn:
      return 'Undo (Back to Called)';
    case SurgeryStatus.inProgress:
      return 'Undo (Back to Pre-Op)';
    case SurgeryStatus.postOpRecovery:
      return 'Undo (Back to OT)';
    case SurgeryStatus.completed:
      return 'Undo (Back to PACU)';
    case SurgeryStatus.cancelled:
    case SurgeryStatus.postponed:
      return 'Reopen / Return to Queue';
    default:
      return 'Undo Stage';
  }
}

void _showRevertStageDialog(BuildContext context, SurgeryActionOrder surgery) {
  final surgeryCtrl = Get.find<SurgeryController>();
  final status = SurgeryStatus.fromString(surgery.status);
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final currentStageName = status.displayName;
  final targetStageLabel = _getRevertLabel(status);

  showDialog(
    context: context,
    builder: (ctx) {
      bool isSaving = false;
      return StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    LucideIcons.rotateCcw,
                    color: Color(0xFFF59E0B),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                const Text(
                  'Confirm Stage Undo',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Are you sure you want to revert this case back to the previous workflow step?',
                  style: TextStyle(
                    fontSize: 13,
                    color: isDark ? Colors.white70 : Colors.black87,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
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
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            LucideIcons.scissors,
                            size: 13,
                            color: Colors.grey,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              surgery.procedureName.isNotEmpty
                                  ? surgery.procedureName
                                  : 'Surgical Procedure',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Text(
                            'Current: ',
                            style: TextStyle(
                              fontSize: 12,
                              color: isDark ? Colors.white54 : Colors.grey[600],
                            ),
                          ),
                          Text(
                            currentStageName,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFFEF4444),
                            ),
                          ),
                          const SizedBox(width: 6),
                          const Icon(
                            LucideIcons.arrowRight,
                            size: 12,
                            color: Colors.grey,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Target: ',
                            style: TextStyle(
                              fontSize: 12,
                              color: isDark ? Colors.white54 : Colors.grey[600],
                            ),
                          ),
                          Flexible(
                            child: Text(
                              targetStageLabel
                                  .replaceAll('Undo (', '')
                                  .replaceAll(')', ''),
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF10B981),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: isSaving ? null : () => Navigator.of(ctx).pop(),
                child: const Text('Cancel'),
              ),
              ElevatedButton.icon(
                onPressed: isSaving
                    ? null
                    : () async {
                        setDialogState(() => isSaving = true);
                        Navigator.of(ctx).pop();
                        await surgeryCtrl.revertSurgeryStage(surgery);
                      },
                icon: const Icon(LucideIcons.rotateCcw, size: 14),
                label: const Text('Confirm Undo'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFF59E0B),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ],
          );
        },
      );
    },
  );
}

void _showCancelSurgeryDialog(
  BuildContext context,
  SurgeryActionOrder surgery,
) {
  final surgeryCtrl = Get.find<SurgeryController>();
  final isDark = Theme.of(context).brightness == Brightness.dark;
  String selectedReason = 'Patient Condition Deteriorated';
  final notesController = TextEditingController();
  final reasonOptions = [
    'Patient Condition Deteriorated',
    'Patient Refused / Unavailable',
    'Preempted by Emergency P1 Case',
    'Lack of Blood / Surgical Consumables',
    'Equipment or Facility Malfunction',
    'Other (specified in notes)',
  ];

  showDialog(
    context: context,
    builder: (ctx) {
      bool isSaving = false;
      return StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEF4444).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    LucideIcons.xCircle,
                    color: Color(0xFFEF4444),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'Cancel Surgical Operation',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Please select the primary clinical reason for cancelling this procedure:',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? Colors.white70 : Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 12),
                  ...reasonOptions.map((reason) {
                    final isSelected = selectedReason == reason;
                    return InkWell(
                      onTap: () =>
                          setDialogState(() => selectedReason = reason),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? const Color(
                                  0xFFEF4444,
                                ).withValues(alpha: isDark ? 0.2 : 0.08)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: isSelected
                                ? const Color(0xFFEF4444)
                                : (isDark
                                      ? const Color(0xFF334155)
                                      : const Color(0xFFE2E8F0)),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              isSelected
                                  ? LucideIcons.checkCircle2
                                  : LucideIcons.circle,
                              size: 15,
                              color: isSelected
                                  ? const Color(0xFFEF4444)
                                  : Colors.grey,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                reason,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: isSelected
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                  color: isSelected
                                      ? const Color(0xFFEF4444)
                                      : (isDark
                                            ? Colors.white
                                            : Colors.black87),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                  const SizedBox(height: 10),
                  TextField(
                    controller: notesController,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: 'Additional Notes / Justification',
                      hintText: 'Enter clinical justification...',
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSaving ? null : () => Navigator.of(ctx).pop(),
                child: const Text('Dismiss'),
              ),
              ElevatedButton.icon(
                onPressed: isSaving
                    ? null
                    : () async {
                        final fullReason =
                            notesController.text.trim().isNotEmpty
                            ? '$selectedReason - ${notesController.text.trim()}'
                            : selectedReason;
                        setDialogState(() => isSaving = true);
                        Navigator.of(ctx).pop();
                        await surgeryCtrl.cancelSurgery(
                          surgery,
                          reason: fullReason,
                        );
                      },
                icon: const Icon(LucideIcons.xCircle, size: 14),
                label: const Text('Cancel Operation'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFEF4444),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ],
          );
        },
      );
    },
  );
}

void _showPostponeSurgeryDialog(
  BuildContext context,
  SurgeryActionOrder surgery,
) {
  final surgeryCtrl = Get.find<SurgeryController>();
  final authCtrl = Get.find<AuthController>();
  final isDark = Theme.of(context).brightness == Brightness.dark;
  DateTime newDate = surgery.scheduledDateTime.add(const Duration(days: 1));
  TimeOfDay newTime = TimeOfDay.fromDateTime(surgery.scheduledDateTime);
  String selectedReason = 'OR Schedule Overrun / Time Exceeded';
  final notesController = TextEditingController();
  final reasonOptions = [
    'OR Schedule Overrun / Time Exceeded',
    'Pre-Op Medical Optimization Required',
    'Surgeon / Team Unavailable',
    'Patient NPO Violation',
    'Other Reason',
  ];

  showDialog(
    context: context,
    builder: (ctx) {
      bool isSaving = false;
      return StatefulBuilder(
        builder: (context, setDialogState) {
          final formattedDate = DateFormat('EEE, MMM dd, yyyy').format(newDate);
          final formattedTime =
              '${newTime.hour.toString().padLeft(2, '0')}:${newTime.minute.toString().padLeft(2, '0')}';

          return AlertDialog(
            backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0284C7).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    LucideIcons.calendarClock,
                    color: Color(0xFF0284C7),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'Postpone & Reschedule Surgery',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Select new date and scheduled time:',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white70 : Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        avatar: const Icon(
                          LucideIcons.sun,
                          size: 13,
                          color: Color(0xFFEA580C),
                        ),
                        label: const Text(
                          'Morning (08:00)',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        selected: newTime.hour == 8 && newTime.minute == 0,
                        color: AppChip.fill(context, selected: AppColors.tint(const Color(0xFFEA580C))),
                        side: BorderSide(
                          color: (newTime.hour == 8 && newTime.minute == 0)
                              ? const Color(0xFFEA580C)
                              : Colors.grey.shade300,
                        ),
                        onSelected: (val) {
                          if (val) {
                            setDialogState(
                              () =>
                                  newTime = const TimeOfDay(hour: 8, minute: 0),
                            );
                          }
                        },
                      ),
                      ChoiceChip(
                        avatar: const Icon(
                          LucideIcons.sunset,
                          size: 13,
                          color: Color(0xFF4F46E5),
                        ),
                        label: const Text(
                          'Evening (16:00)',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        selected: newTime.hour == 16 && newTime.minute == 0,
                        color: AppChip.fill(context, selected: AppColors.tint(const Color(0xFF4F46E5))),
                        side: BorderSide(
                          color: (newTime.hour == 16 && newTime.minute == 0)
                              ? const Color(0xFF4F46E5)
                              : Colors.grey.shade300,
                        ),
                        onSelected: (val) {
                          if (val) {
                            setDialogState(
                              () => newTime = const TimeOfDay(
                                hour: 16,
                                minute: 0,
                              ),
                            );
                          }
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: newDate,
                              firstDate: DateTime.now(),
                              lastDate: DateTime.now().add(
                                const Duration(days: 90),
                              ),
                            );
                            if (picked != null) {
                              setDialogState(() => newDate = picked);
                            }
                          },
                          icon: const Icon(LucideIcons.calendar, size: 14),
                          label: Text(
                            formattedDate,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final pickedTime = await showTimePicker(
                            context: context,
                            initialTime: newTime,
                          );
                          if (pickedTime != null) {
                            setDialogState(() => newTime = pickedTime);
                          }
                        },
                        icon: const Icon(LucideIcons.clock, size: 14),
                        label: Text(
                          formattedTime,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Reason for postponement:',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white70 : Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ...reasonOptions.map((reason) {
                    final isSelected = selectedReason == reason;
                    return InkWell(
                      onTap: () =>
                          setDialogState(() => selectedReason = reason),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? const Color(
                                  0xFF0284C7,
                                ).withValues(alpha: isDark ? 0.2 : 0.08)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: isSelected
                                ? const Color(0xFF0284C7)
                                : (isDark
                                      ? const Color(0xFF334155)
                                      : const Color(0xFFE2E8F0)),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              isSelected
                                  ? LucideIcons.checkCircle2
                                  : LucideIcons.circle,
                              size: 15,
                              color: isSelected
                                  ? const Color(0xFF0284C7)
                                  : Colors.grey,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                reason,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: isSelected
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                  color: isSelected
                                      ? const Color(0xFF0284C7)
                                      : (isDark
                                            ? Colors.white
                                            : Colors.black87),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                  const SizedBox(height: 10),
                  TextField(
                    controller: notesController,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: 'Additional Notes',
                      hintText: 'Enter clinical justification...',
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSaving ? null : () => Navigator.of(ctx).pop(),
                child: const Text('Dismiss'),
              ),
              ElevatedButton.icon(
                onPressed: isSaving
                    ? null
                    : () async {
                        final fullReason =
                            notesController.text.trim().isNotEmpty
                            ? '$selectedReason - ${notesController.text.trim()}'
                            : selectedReason;
                        final combinedDateTime = DateTime(
                          newDate.year,
                          newDate.month,
                          newDate.day,
                          newTime.hour,
                          newTime.minute,
                        );
                        final provider =
                            authCtrl.user.value?.name ?? 'Clinician';
                        setDialogState(() => isSaving = true);
                        Navigator.of(ctx).pop();
                        await surgeryCtrl.postponeSurgery(
                          surgery,
                          newDate: combinedDateTime,
                          reason: fullReason,
                          providerName: provider,
                        );
                      },
                icon: const Icon(LucideIcons.calendarClock, size: 14),
                label: const Text('Postpone & Reschedule'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0284C7),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ],
          );
        },
      );
    },
  );
}

Color _getStatusColor(SurgeryStatus status) {
  switch (status) {
    case SurgeryStatus.pending:
      return const Color(0xFFF59E0B);
    case SurgeryStatus.scheduled:
      return const Color(0xFF3B82F6);
    case SurgeryStatus.called:
      return const Color(0xFF2563EB);
    case SurgeryStatus.preOpCheckedIn:
      return const Color(0xFF0891B2); // Cyan / Holding
    case SurgeryStatus.inProgress:
      return const Color(0xFF0D9488); // Teal / In OT
    case SurgeryStatus.postOpRecovery:
      return const Color(0xFF8B5CF6); // Violet / PACU
    case SurgeryStatus.completed:
      return const Color(0xFF10B981);
    case SurgeryStatus.cancelled:
      return const Color(0xFFEF4444);
    case SurgeryStatus.postponed:
      return const Color(0xFF64748B);
  }
}

IconData _getStatusIcon(SurgeryStatus status) {
  switch (status) {
    case SurgeryStatus.pending:
      return LucideIcons.clock;
    case SurgeryStatus.scheduled:
      return LucideIcons.calendar;
    case SurgeryStatus.called:
      return LucideIcons.bell;
    case SurgeryStatus.preOpCheckedIn:
      return LucideIcons.bed;
    case SurgeryStatus.inProgress:
      return LucideIcons.activity;
    case SurgeryStatus.postOpRecovery:
      return LucideIcons.heartPulse;
    case SurgeryStatus.completed:
      return LucideIcons.checkCircle2;
    case SurgeryStatus.cancelled:
      return LucideIcons.xCircle;
    case SurgeryStatus.postponed:
      return LucideIcons.calendarClock;
  }
}

String _getRoomDisplayName(String? room) {
  if (room == null || room.isEmpty) return 'Unassigned';
  final surgeryCtrl = Get.find<SurgeryController>();
  final ot = surgeryCtrl.operationTheaters.firstWhereOrNull(
    (o) => o.id == room,
  );
  return ot != null ? ot.name : room;
}

/// The box a compact field's prefix or suffix icon sits in: the usual
/// density-adjusted width, and exactly [height] tall, so the icon does not
/// force a 40/48px row. The field then keeps its designed height at 100% text
/// and only grows when the text does.
BoxConstraints _fieldIconBox(BuildContext context, double height) =>
    BoxConstraints(
      minWidth: kMinInteractiveDimension +
          Theme.of(context).visualDensity.baseSizeAdjustment.dx,
      minHeight: height,
      maxHeight: height,
    );


/// Where a case stands for consent, on the board: before theatre, and an
/// emergency override still waiting for its second doctor after it.
Widget _consentBadgeFor(SurgeryActionOrder surgery) {
  const beforeTheatre = {'pending', 'scheduled', 'called', 'preOpCheckedIn'};
  return Obx(() {
    final standing = Get.find<SurgeryController>().consentFor(surgery);
    final show =
        beforeTheatre.contains(surgery.status) ||
        (standing.record?.awaitsCosign ?? false);
    return show ? ConsentBadge(standing) : const SizedBox.shrink();
  });
}
