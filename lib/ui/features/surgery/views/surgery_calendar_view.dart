import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:get/get.dart';
import 'package:easy_date_timeline/easy_date_timeline.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:intl/intl.dart';
import 'package:board_datetime_picker/board_datetime_picker.dart';
import '../controllers/surgery_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/user_profile.dart';
import '../../../../data/models/operation_theater.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../app/routes/app_routes.dart';
import '../../patient/widgets/clinical_plan_dialog.dart';
import '../../dashboard/controllers/dashboard_controller.dart';

class SurgeryCalendarView extends StatefulWidget {
  const SurgeryCalendarView({super.key});

  @override
  State<SurgeryCalendarView> createState() => _SurgeryCalendarViewState();
}

class _SurgeryCalendarViewState extends State<SurgeryCalendarView> {
  final SurgeryController _surgeryCtrl = Get.find<SurgeryController>();
  final PatientController _patientCtrl = Get.find<PatientController>();
  final AuthController _authCtrl = Get.find<AuthController>();

  DateTime? _selectedDay = DateTime.now();
  bool _urlSynced = false;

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
            _selectedDay = parsed;
            _surgeryCtrl.setDateFilter(parsed);
          }
        }
      } catch (_) {}
    }
  }

  void _updateUrl() {
    final params = <String, String>{};
    if (_selectedDay != null) {
      params['date'] = DateFormat('yyyy-MM-dd').format(_selectedDay!);
    }

    final uri = Uri(
      path: Routes.OT_PORTAL,
      queryParameters: params.isEmpty ? null : params,
    );
    context.replace(uri.toString());
  }

  @override
  void initState() {
    super.initState();
    if (Get.isRegistered<DashboardController>()) {
      _selectedDay = Get.find<DashboardController>().otSelectedDay;
    }
    _surgeryCtrl.setDateFilter(_selectedDay);
  }

  int _viewMode = 0; // 0: Pipeline (Kanban), 1: Theater & PACU Matrix, 2: Schedule List

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text('OT Portal & Surgical Workflow'),
        actions: [
          IconButton(
            icon: const Icon(LucideIcons.filterX),
            tooltip: 'Clear Filters',
            onPressed: () {
              setState(() {
                _selectedDay = null;
                if (Get.isRegistered<DashboardController>()) {
                  Get.find<DashboardController>().otSelectedDay = null;
                }
                _surgeryCtrl.clearFilters();
              });
              _updateUrl();
            },
          ),
        ],
      ),
      body: Column(
        children: [
          // 1. EasyDateTimeLine at top
          Container(
            padding: const EdgeInsets.only(bottom: 16),
            margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isDark
                    ? const Color(0xFF334155)
                    : const Color(0xFFE2E8F0),
              ),
            ),
            child: EasyDateTimeLine(
              initialDate: _selectedDay ?? DateTime.now(),
              onDateChange: (selectedDate) {
                setState(() {
                  _selectedDay = selectedDate;
                  if (Get.isRegistered<DashboardController>()) {
                    Get.find<DashboardController>().otSelectedDay =
                        selectedDate;
                  }
                  _surgeryCtrl.setDateFilter(selectedDate);
                });
                _updateUrl();
              },
              activeColor: theme.colorScheme.primary,
              locale: "en_US",
              headerProps: const EasyHeaderProps(
                monthPickerType: MonthPickerType.switcher,
                dateFormatter: DateFormatter.fullDateDMonthAsStrY(),
              ),
              dayProps: EasyDayProps(
                height: 72.0,
                width: 60.0,
                dayStructure: DayStructure.dayNumDayStr,
                inactiveDayStyle: DayStyle(
                  dayNumStyle: TextStyle(
                    color: isDark ? Colors.white70 : Colors.black87,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                  dayStrStyle: TextStyle(
                    color: isDark ? Colors.white30 : Colors.black38,
                    fontSize: 11,
                  ),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF0F172A)
                        : const Color(0xFFF8FAFC),
                    borderRadius: const BorderRadius.all(Radius.circular(12)),
                  ),
                ),
                activeDayStyle: DayStyle(
                  dayNumStyle: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                  dayStrStyle: const TextStyle(
                    color: Colors.white70,
                    fontSize: 11,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary,
                    borderRadius: const BorderRadius.all(Radius.circular(12)),
                    boxShadow: [
                      BoxShadow(
                        color: theme.colorScheme.primary.withValues(alpha: 0.4),
                        blurRadius: 8,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                ),
                todayStyle: DayStyle(
                  dayNumStyle: TextStyle(
                    color: theme.colorScheme.primary,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                  dayStrStyle: TextStyle(
                    color: theme.colorScheme.primary,
                    fontSize: 11,
                  ),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E293B) : Colors.white,
                    borderRadius: const BorderRadius.all(Radius.circular(12)),
                    border: Border.all(
                      color: theme.colorScheme.primary.withValues(alpha: 0.5),
                      width: 1.5,
                    ),
                  ),
                ),
              ),
            ),
          ),

          // 2. Stats Overview Bar
          _buildStatsOverview(context, isDark),

          // 3. View Switcher & Filters Bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 6.0),
            child: Row(
              children: [
                // View Mode Switcher
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildViewTabButton(0, LucideIcons.columns3, 'Pipeline', isDark),
                      _buildViewTabButton(1, LucideIcons.layoutGrid, 'Theaters & PACU', isDark),
                      _buildViewTabButton(2, LucideIcons.list, 'Schedule List', isDark),
                    ],
                  ),
                ),
                const SizedBox(width: 12),

                // OT Selector Filter
                Expanded(
                  child: Obx(() {
                    final ots = _surgeryCtrl.operationTheaters;
                    final selectedRoomId = _surgeryCtrl.filterRoom.value;

                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14.0),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1E293B) : Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0),
                        ),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: selectedRoomId.isEmpty ? null : selectedRoomId,
                          hint: const Row(
                            children: [
                              Icon(LucideIcons.filter, size: 15, color: Colors.grey),
                              SizedBox(width: 8),
                              Text('All Operation Theaters', style: TextStyle(color: Colors.grey, fontSize: 13)),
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
                                  Icon(LucideIcons.list, size: 15, color: theme.colorScheme.primary),
                                  const SizedBox(width: 8),
                                  const Text('All Operation Theaters', style: TextStyle(fontSize: 13)),
                                ],
                              ),
                            ),
                            ...ots.map(
                              (ot) => DropdownMenuItem<String>(
                                value: ot.id,
                                child: Row(
                                  children: [
                                    Icon(LucideIcons.hotel, size: 15, color: theme.colorScheme.primary),
                                    const SizedBox(width: 8),
                                    Text('${ot.name} (${ot.code})', style: const TextStyle(fontSize: 13)),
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
                  }),
                ),
              ],
            ),
          ),

          // 4. Main Body Content (Pipeline / Matrix / List)
          Expanded(
            child: Obx(() {
              if (_viewMode == 0) {
                return _buildPipelineView(context, isDark);
              } else if (_viewMode == 1) {
                return _buildTheatersAndPACUMatrixView(context, isDark);
              } else {
                return _buildListView(context, isDark);
              }
            }),
          ),
        ],
      ),
    );
  }

  Widget _buildViewTabButton(int mode, IconData icon, String label, bool isDark) {
    final isSelected = _viewMode == mode;
    final theme = Theme.of(context);

    return InkWell(
      onTap: () => setState(() => _viewMode = mode),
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
              _buildStatPill('Scheduled', scheduled, const Color(0xFF3B82F6), LucideIcons.calendar, isDark),
              const SizedBox(width: 8),
              _buildStatPill('Called', called, const Color(0xFF2563EB), LucideIcons.bell, isDark),
              const SizedBox(width: 8),
              _buildStatPill('Pre-Op Holding', preOp, const Color(0xFF0891B2), LucideIcons.bed, isDark),
              const SizedBox(width: 8),
              _buildStatPill('In OT Room', inOT, const Color(0xFF0D9488), LucideIcons.activity, isDark, isHighlight: inOT > 0),
              const SizedBox(width: 8),
              _buildStatPill('Post-Op PACU', pacu, const Color(0xFF8B5CF6), LucideIcons.heartPulse, isDark, isHighlight: pacu > 0),
              const SizedBox(width: 8),
              _buildStatPill('Completed', completed, const Color(0xFF10B981), LucideIcons.checkCircle2, isDark),
            ],
          ),
        ),
      );
    });
  }

  Widget _buildStatPill(String label, int count, Color color, IconData icon, bool isDark, {bool isHighlight = false}) {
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
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: isDark ? Colors.white70 : Colors.black87),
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
              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------
  // VIEW MODE 0: WORKFLOW PIPELINE (KANBAN BOARD)
  // -------------------------------------------------------------
  Widget _buildPipelineView(BuildContext context, bool isDark) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.all(16.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildKanbanColumn(
            title: '1. Scheduled & Queue',
            icon: LucideIcons.calendar,
            color: const Color(0xFF3B82F6),
            surgeries: _surgeryCtrl.scheduledSurgeries,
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
            onNextAction: (s) => _surgeryCtrl.transferToOT(s),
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
        color: isDark ? const Color(0xFF1E293B).withValues(alpha: 0.7) : const Color(0xFFF8FAFC),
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
              borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
              border: Border(bottom: BorderSide(color: color.withValues(alpha: 0.3))),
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
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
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

          // Cards list
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 620),
            child: surgeries.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(28.0),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(icon, size: 28, color: Colors.grey.withValues(alpha: 0.4)),
                          const SizedBox(height: 8),
                          Text(
                            'No patients in this stage',
                            style: TextStyle(fontSize: 11, color: isDark ? Colors.white38 : Colors.black38),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(12),
                    shrinkWrap: true,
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
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildKanbanCard(
    BuildContext context,
    SurgeryActionOrder surgery,
    Patient? patient,
    Color stageColor,
    bool isDark,
    String? nextActionLabel,
    IconData? nextActionIcon,
    void Function(SurgeryActionOrder)? onNextAction,
  ) {
    final patientName = patient?.name ?? 'Unknown Patient';
    final roomName = _getRoomDisplayName(surgery.operatingRoom);
    final timeStr = DateFormat('HH:mm').format(surgery.scheduledDateTime);

    return InkWell(
      onTap: () => _showSurgeryDetailsDialog(context, surgery, patient),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF0F172A) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Row: Patient & Priority
            Row(
              children: [
                Expanded(
                  child: Text(
                    patientName,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1),
                    ),
                  ),
                  child: Text(
                    '#${surgery.priority}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      color: isDark ? Colors.white70 : Colors.black87,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),

            // Procedure Name
            Text(
              surgery.operationName ?? 'Unspecified Surgery',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: stageColor,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 6),

            // Details info
            Row(
              children: [
                Icon(LucideIcons.doorClosed, size: 12, color: Colors.grey),
                const SizedBox(width: 4),
                Text(roomName, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                const Spacer(),
                Icon(LucideIcons.clock, size: 12, color: Colors.grey),
                const SizedBox(width: 4),
                Text(timeStr, style: const TextStyle(fontSize: 11, color: Colors.grey)),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(LucideIcons.user, size: 12, color: Colors.grey),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    surgery.surgeonName,
                    style: const TextStyle(fontSize: 11, color: Colors.grey),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),

            // One-Click Stage Progression Button
            if (nextActionLabel != null && onNextAction != null) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () => onNextAction(surgery),
                  icon: Icon(nextActionIcon ?? LucideIcons.arrowRight, size: 13),
                  label: Text(nextActionLabel, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: stageColor,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ),
            ],
          ],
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
              child: const Center(child: Text('No Operation Theaters configured.')),
            )
          else
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 480,
                mainAxisExtent: 260,
                crossAxisSpacing: 14,
                mainAxisSpacing: 14,
              ),
              itemCount: ots.length,
              itemBuilder: (context, index) {
                final ot = ots[index];
                final activeSurgery = _surgeryCtrl.getActiveSurgeryForOT(ot.id);
                final upcoming = _surgeryCtrl.getUpcomingForOT(ot.id);

                return _buildOTMatrixCard(context, ot, activeSurgery, upcoming, isDark);
              },
            ),

          const SizedBox(height: 24),

          // Section Title: Recovery Unit (Pre-Op & Post-Op PACU)
          Row(
            children: [
              const Icon(LucideIcons.heartPulse, size: 18, color: Color(0xFF8B5CF6)),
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
                  onAction: (s) => _surgeryCtrl.transferToOT(s),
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
    final statusColor = isOccupied ? const Color(0xFF0D9488) : const Color(0xFF64748B);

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
              borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
              border: Border(bottom: BorderSide(color: statusColor.withValues(alpha: 0.3))),
            ),
            child: Row(
              children: [
                Icon(LucideIcons.hotel, size: 16, color: statusColor),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${ot.name} (${ot.code})',
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: statusColor,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    isOccupied ? 'OCCUPIED • IN SURGERY' : 'AVAILABLE / READY',
                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.white),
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
                        Text(
                          activeSurgery.operationName ?? 'Active Surgery',
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: Color(0xFF0D9488)),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Surgeon: ${activeSurgery.surgeonName} • Anesthesia: ${activeSurgery.anesthesiaType ?? "General"}',
                          style: const TextStyle(fontSize: 11, color: Colors.grey),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            ElevatedButton.icon(
                              onPressed: () => _surgeryCtrl.transferToPACU(activeSurgery),
                              icon: const Icon(LucideIcons.heartPulse, size: 12),
                              label: const Text('Transfer to PACU', style: TextStyle(fontSize: 11)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF8B5CF6),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: () => _showSurgeryDetailsDialog(context, activeSurgery, null),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              ),
                              child: const Text('Details', style: TextStyle(fontSize: 11)),
                            ),
                          ],
                        ),
                        const Spacer(),
                        if (upcoming.isNotEmpty)
                          Text(
                            'Up Next: ${upcoming.first.operationName}',
                            style: const TextStyle(fontSize: 10, fontStyle: FontStyle.italic, color: Colors.grey),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(LucideIcons.checkCircle, size: 28, color: Colors.grey.withValues(alpha: 0.4)),
                        const SizedBox(height: 6),
                        const Text(
                          'Theater is currently available',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                        if (upcoming.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            'Next scheduled case: ${upcoming.first.operationName}',
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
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
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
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
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: color),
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
                  style: TextStyle(fontSize: 12, color: isDark ? Colors.white38 : Colors.black38),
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
                final p = _patientCtrl.patients.firstWhereOrNull((pat) => pat.id == s.patientId);

                return Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p?.name ?? 'Patient',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                            ),
                            Text(
                              s.operationName ?? 'Procedure',
                              style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                      ElevatedButton.icon(
                        onPressed: () => onAction(s),
                        icon: Icon(actionIcon, size: 11),
                        label: Text(actionLabel, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: color,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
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
    final list = _surgeryCtrl.filteredSurgeries;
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

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: list.length,
      separatorBuilder: (c, i) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final surgery = list[index];
        final patient = _patientCtrl.patients.firstWhereOrNull(
          (p) => p.id == surgery.patientId,
        );

        return _SurgeryQueueCard(
          surgery: surgery,
          onTap: () => _showSurgeryDetailsDialog(context, surgery, patient),
        );
      },
    );
  }

  void _showSurgeryDetailsDialog(
    BuildContext context,
    SurgeryActionOrder surgery,
    Patient? patient,
  ) {
    showDialog(
      context: context,
      builder: (context) {
        final theme = Theme.of(context);

        return Obx(() {
          // Re-fetch surgery object to stay reactive
          final currentSurgery =
              _surgeryCtrl.surgeries.firstWhereOrNull(
                (s) => s.id == surgery.id,
              ) ??
              surgery;
          final role = _authCtrl.user.value?.role;
          final isDoctorOrAdmin =
              role == UserRole.admin || role == UserRole.doctor;
          final timeStr = DateFormat(
            'MMM dd, yyyy HH:mm',
          ).format(currentSurgery.scheduledDateTime);
          final patientName = patient?.name ?? 'Unknown Patient';

          return AlertDialog(
            title: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    currentSurgery.operationName ?? 'Surgical Operation',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: _getStatusColor(
                      SurgeryStatus.fromString(currentSurgery.status),
                    ).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: _getStatusColor(
                        SurgeryStatus.fromString(currentSurgery.status),
                      ).withValues(alpha: 0.3),
                    ),
                  ),
                  child: Text(
                    SurgeryStatus.fromString(
                      currentSurgery.status,
                    ).displayName.toUpperCase(),
                    style: TextStyle(
                      color: _getStatusColor(
                        SurgeryStatus.fromString(currentSurgery.status),
                      ),
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _detailRow('Patient Name', patientName),
                    _detailRow(
                      'OT Priority',
                      'P${currentSurgery.priority} (Priority ${currentSurgery.priority})',
                    ),
                    _detailRow(
                      'Admission Diagnosis',
                      currentSurgery.preOpDiagnosis ?? 'N/A',
                    ),
                    _detailRow('Scheduled Date / Time', timeStr),
                    _detailRow(
                      'Operating Room',
                      _getRoomDisplayName(currentSurgery.operatingRoom),
                    ),
                    _detailRow('Lead Surgeon', currentSurgery.surgeonName),

                    const SizedBox(height: 12),
                    const Divider(height: 24),

                    // Section 1: Anesthesia
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF06B6D4).withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFF06B6D4).withValues(alpha: 0.2)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                children: [
                                  const Icon(LucideIcons.syringe, size: 16, color: Color(0xFF06B6D4)),
                                  const SizedBox(width: 6),
                                  const Text(
                                    'Anesthesia Record',
                                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF0891B2)),
                                  ),
                                ],
                              ),
                              TextButton.icon(
                                onPressed: () {
                                  Navigator.pop(context);
                                  _showAnesthesiaDialog(context, currentSurgery);
                                },
                                icon: const Icon(LucideIcons.edit, size: 13),
                                label: const Text('Edit / Log', style: TextStyle(fontSize: 12)),
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  visualDensity: VisualDensity.compact,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          _detailRow('Anesthesia Doctor', currentSurgery.effectiveAnesthesiaDoctor),
                          if (currentSurgery.anesthesiaTechnician != null && currentSurgery.anesthesiaTechnician!.isNotEmpty)
                            _detailRow('Technician', currentSurgery.anesthesiaTechnician!),
                          if (currentSurgery.anesthesiaType != null && currentSurgery.anesthesiaType!.isNotEmpty)
                            _detailRow('Anesthesia Type', currentSurgery.anesthesiaType!),
                          if (currentSurgery.anesthesiaRecord?.asaScore != null && currentSurgery.anesthesiaRecord!.asaScore!.isNotEmpty)
                            _detailRow('ASA Class', currentSurgery.anesthesiaRecord!.asaScore!),
                          if (currentSurgery.anesthesiaRecord?.preOpNotes != null && currentSurgery.anesthesiaRecord!.preOpNotes!.isNotEmpty)
                            _detailRow('Pre-Op Notes', currentSurgery.anesthesiaRecord!.preOpNotes!),
                        ],
                      ),
                    ),

                    const SizedBox(height: 12),

                    // Section 2: Nursing & Safety Checklist
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF8B5CF6).withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFF8B5CF6).withValues(alpha: 0.2)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                children: [
                                  const Icon(LucideIcons.clipboardCheck, size: 16, color: Color(0xFF8B5CF6)),
                                  const SizedBox(width: 6),
                                  const Text(
                                    'Nursing & OR Safety Checklist',
                                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF7C3AED)),
                                  ),
                                ],
                              ),
                              TextButton.icon(
                                onPressed: () {
                                  Navigator.pop(context);
                                  _showNursingDialog(context, currentSurgery);
                                },
                                icon: const Icon(LucideIcons.edit, size: 13),
                                label: const Text('Edit / Log', style: TextStyle(fontSize: 12)),
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  visualDensity: VisualDensity.compact,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          _detailRow('Scrub Nurse', currentSurgery.scrubNurse ?? 'Unassigned'),
                          _detailRow('Circulating Nurse', currentSurgery.circulatingNurse ?? 'Unassigned'),
                          _detailRow(
                            'WHO Safety Checklist',
                            (currentSurgery.nursingRecord?.whoChecklistDone ?? false) ? 'Completed (Signed)' : 'Pending',
                          ),
                          _detailRow(
                            'Counts Verified',
                            (currentSurgery.nursingRecord?.countsCorrect ?? false) ? 'Correct (100%)' : 'Pending Verification',
                          ),
                          if (currentSurgery.nursingRecord?.nursingNotes != null && currentSurgery.nursingRecord!.nursingNotes!.isNotEmpty)
                            _detailRow('Nursing Notes', currentSurgery.nursingRecord!.nursingNotes!),
                        ],
                      ),
                    ),

                    const SizedBox(height: 12),

                    // Section 3: Surgeon Operative Report
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.2)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                children: [
                                  const Icon(LucideIcons.scissors, size: 16, color: Color(0xFF10B981)),
                                  const SizedBox(width: 6),
                                  const Text(
                                    'Surgeon Operative Report',
                                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF059669)),
                                  ),
                                ],
                              ),
                              TextButton.icon(
                                onPressed: () {
                                  Navigator.pop(context);
                                  _showOpReportDialog(context, currentSurgery);
                                },
                                icon: const Icon(LucideIcons.edit, size: 13),
                                label: const Text('Edit / Log', style: TextStyle(fontSize: 12)),
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  visualDensity: VisualDensity.compact,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          _detailRow('Lead Surgeon', currentSurgery.surgeonName),
                          if (currentSurgery.assistantSurgeon != null && currentSurgery.assistantSurgeon!.isNotEmpty)
                            _detailRow('Assistant Surgeon', currentSurgery.assistantSurgeon!),
                          if (currentSurgery.patientPosition != null && currentSurgery.patientPosition!.isNotEmpty)
                            _detailRow('Patient Position', currentSurgery.patientPosition!),
                          if (currentSurgery.postOpDiagnosis != null && currentSurgery.postOpDiagnosis!.isNotEmpty)
                            _detailRow('Post-Op Diagnosis', currentSurgery.postOpDiagnosis!),
                          if (currentSurgery.findings != null && currentSurgery.findings!.isNotEmpty)
                            _detailRow('Findings', currentSurgery.findings!),
                          if (currentSurgery.procedureDescription != null && currentSurgery.procedureDescription!.isNotEmpty)
                            _detailRow('Procedure Notes', currentSurgery.procedureDescription!),
                          if (currentSurgery.operativeReport?.estimatedBloodLossMl != null)
                            _detailRow('Estimated Blood Loss', '${currentSurgery.operativeReport!.estimatedBloodLossMl} mL'),
                          if (currentSurgery.postOpPlan != null && currentSurgery.postOpPlan!.isNotEmpty)
                            _detailRow('Post-Op Plan', currentSurgery.postOpPlan!),
                        ],
                      ),
                    ),

                    // Postponement details
                    if (SurgeryStatus.fromString(currentSurgery.status) ==
                        SurgeryStatus.postponed) ...[
                      const Divider(height: 24),
                      Text(
                        'Postponement Information',
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: Colors.orange,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _detailRow(
                        'Reason for Postponement',
                        currentSurgery.postponementReason ?? 'N/A',
                      ),
                    ],

                    // Cancellation details
                    if (currentSurgery.status ==
                        SurgeryStatus.cancelled.name) ...[
                      const Divider(height: 24),
                      Text(
                        'Cancellation Details',
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: Colors.red,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _detailRow(
                        'Reason for Cancellation',
                        currentSurgery.cancelReason ?? 'N/A',
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              // Book Second Operation button
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  _bookSecondOperation(context, currentSurgery, patient);
                },
                icon: const Icon(LucideIcons.plusCircle, size: 16),
                label: const Text('Book Second Operation'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF7C3AED),
                  foregroundColor: Colors.white,
                ),
              ),

              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),

              // Workflow Actions (Admin and Doctor only)
              if (isDoctorOrAdmin &&
                  SurgeryStatus.fromString(currentSurgery.status) !=
                      SurgeryStatus.completed &&
                  SurgeryStatus.fromString(currentSurgery.status) !=
                      SurgeryStatus.cancelled &&
                  SurgeryStatus.fromString(currentSurgery.status) !=
                      SurgeryStatus.postponed) ...[
                if (SurgeryStatus.fromString(currentSurgery.status) ==
                        SurgeryStatus.pending ||
                    SurgeryStatus.fromString(currentSurgery.status) ==
                        SurgeryStatus.scheduled) ...[
                  ElevatedButton.icon(
                    onPressed: () {
                      _surgeryCtrl.callPatientToRecovery(currentSurgery);
                      Navigator.pop(context);
                    },
                    icon: const Icon(LucideIcons.bell, size: 16),
                    label: const Text('Call Patient to Recovery'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2563EB),
                    ),
                  ),
                ],
                if (SurgeryStatus.fromString(currentSurgery.status) ==
                    SurgeryStatus.called) ...[
                  ElevatedButton.icon(
                    onPressed: () {
                      _surgeryCtrl.checkInToPreOp(currentSurgery);
                      Navigator.pop(context);
                    },
                    icon: const Icon(LucideIcons.bed, size: 16),
                    label: const Text('Check-In to Pre-Op Holding'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0891B2),
                    ),
                  ),
                ],
                if (SurgeryStatus.fromString(currentSurgery.status) ==
                    SurgeryStatus.preOpCheckedIn) ...[
                  ElevatedButton.icon(
                    onPressed: () {
                      _surgeryCtrl.transferToOT(
                        currentSurgery,
                        operatingRoom: currentSurgery.operatingRoom,
                      );
                      Navigator.pop(context);
                    },
                    icon: const Icon(LucideIcons.play, size: 16),
                    label: const Text('Wheels In (Transfer to OT)'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0D9488),
                    ),
                  ),
                ],
                if (SurgeryStatus.fromString(currentSurgery.status) ==
                    SurgeryStatus.inProgress) ...[
                  ElevatedButton.icon(
                    onPressed: () {
                      _surgeryCtrl.transferToPACU(currentSurgery);
                      Navigator.pop(context);
                    },
                    icon: const Icon(LucideIcons.heartPulse, size: 16),
                    label: const Text('Transfer to Recovery (PACU)'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF8B5CF6),
                    ),
                  ),
                ],
                if (SurgeryStatus.fromString(currentSurgery.status) ==
                    SurgeryStatus.postOpRecovery) ...[
                  ElevatedButton.icon(
                    onPressed: () {
                      _surgeryCtrl.dischargeFromPACU(currentSurgery);
                      Navigator.pop(context);
                    },
                    icon: const Icon(LucideIcons.checkCircle2, size: 16),
                    label: const Text('Handover to Ward (Complete)'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                    ),
                  ),
                ],

                // Postpone Surgery Button
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    _showPostponeDialog(context, currentSurgery);
                  },
                  icon: const Icon(LucideIcons.calendarClock, size: 16),
                  label: const Text('Postpone'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.orange,
                  ),
                ),

                // Cancel Surgery Button
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    _showCancelDialog(context, currentSurgery);
                  },
                  icon: const Icon(LucideIcons.xCircle, size: 16),
                  label: const Text('Cancel'),
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                ),

                // Mark Completed
                ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    _showCompletionFormDialog(context, currentSurgery);
                  },
                  icon: const Icon(LucideIcons.checkCircle2, size: 16),
                  label: const Text('Mark Completed'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                  ),
                ),
              ],
            ],
          );
        });
      },
    );
  }

  void _bookSecondOperation(
    BuildContext context,
    SurgeryActionOrder surgery,
    Patient? patient,
  ) {
    if (patient == null) {
      Get.snackbar(
        'Error',
        'Patient record unavailable',
        snackPosition: SnackPosition.BOTTOM,
      );
      return;
    }

    final dummyEncounter = ClinicalService(
      id: surgery.encounterId,
      patientId: patient.id,
      type: ServiceType.admission,
      timestamp: DateTime.now(),
      createdBy: _authCtrl.user.value?.uid,
    );

    ClinicalPlanDialog.show(
      context,
      patientId: patient.id,
      encounterId: surgery.encounterId,
      patient: patient,
      encounter: dummyEncounter,
      initialCategory: ActionCategory.surgery,
    );
  }

  void _showPostponeDialog(BuildContext context, SurgeryActionOrder surgery) {
    final reasonCtrl = TextEditingController();
    DateTime newDate = surgery.scheduledDateTime.add(const Duration(days: 1));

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
                      hintText:
                          'e.g. Patient unstable, OT overrun, equipment maintenance',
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
                      Get.snackbar(
                        'Required',
                        'Please enter a postponement reason',
                        snackPosition: SnackPosition.BOTTOM,
                      );
                      return;
                    }
                    final provider = _authCtrl.user.value?.name ?? 'Clinician';
                    await _surgeryCtrl.postponeSurgery(
                      surgery,
                      newDate: newDate,
                      reason: reasonCtrl.text.trim(),
                      providerName: provider,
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
                  Get.snackbar(
                    'Required',
                    'Please enter a cancellation reason',
                    snackPosition: SnackPosition.BOTTOM,
                  );
                  return;
                }
                await _surgeryCtrl.cancelSurgery(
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

  /// Modal list-picker of registered staff (optionally filtered by [role])
  /// used to attach a real user id to a perioperative staff-assignment
  /// field instead of only ever capturing a free-typed name.
  Future<UserProfile?> _pickStaff(BuildContext context, {UserRole? role}) {
    final users = (role != null ? _authCtrl.usersByRole(role) : _authCtrl.userCache.values.toList())
      ..sort((a, b) => a.name.compareTo(b.name));
    return showDialog<UserProfile>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Select Staff Member'),
        children: users.isEmpty
            ? [const Padding(padding: EdgeInsets.all(16), child: Text('No registered staff found.'))]
            : users
                .map((u) => SimpleDialogOption(
                      onPressed: () => Navigator.pop(ctx, u),
                      child: Text('${u.name} — ${u.role.displayName}'),
                    ))
                .toList(),
      ),
    );
  }

  void _showAnesthesiaDialog(
    BuildContext context,
    SurgeryActionOrder surgery,
  ) {
    final formKey = GlobalKey<FormState>();
    final current = surgery.anesthesiaRecord ?? const AnesthesiaRecord();
    final docCtrl = TextEditingController(text: current.providerName ?? surgery.anesthesiaDoctor ?? '');
    final techCtrl = TextEditingController(text: current.technicianName ?? surgery.anesthesiaTechnician ?? '');
    String? docId = current.providerId;
    String? techId = current.technicianId;
    final typeCtrl = TextEditingController(text: current.anesthesiaType ?? surgery.anesthesiaType ?? 'General Anesthesia');
    final asaCtrl = TextEditingController(text: current.asaScore ?? 'ASA II');
    final airwayCtrl = TextEditingController(text: current.airwayAssessment ?? 'Mallampati I - Easy');
    final preOpNotesCtrl = TextEditingController(text: current.preOpNotes ?? '');
    final intraOpNotesCtrl = TextEditingController(text: current.intraOpNotes ?? '');

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return AlertDialog(
          title: const Row(
            children: [
              Icon(LucideIcons.syringe, size: 20, color: Color(0xFF06B6D4)),
              SizedBox(width: 8),
              Text('Anesthesia Record & Assessment'),
            ],
          ),
          content: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: docCtrl,
                            onChanged: (_) => docId = null,
                            decoration: InputDecoration(
                              labelText: 'Anesthesia Doctor / Anesthesiologist',
                              prefixIcon: const Icon(LucideIcons.userCheck, size: 16),
                              suffixIcon: IconButton(
                                icon: const Icon(LucideIcons.users, size: 16),
                                tooltip: 'Select from registered staff',
                                onPressed: () async {
                                  final picked = await _pickStaff(context, role: UserRole.doctor);
                                  if (picked != null) {
                                    docCtrl.text = picked.name;
                                    docId = picked.uid;
                                  }
                                },
                              ),
                            ),
                            validator: (val) => val == null || val.trim().isEmpty ? 'Required' : null,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: techCtrl,
                            onChanged: (_) => techId = null,
                            decoration: InputDecoration(
                              labelText: 'Anesthesia Technician',
                              prefixIcon: const Icon(LucideIcons.wrench, size: 16),
                              suffixIcon: IconButton(
                                icon: const Icon(LucideIcons.users, size: 16),
                                tooltip: 'Select from registered staff',
                                onPressed: () async {
                                  final picked = await _pickStaff(context);
                                  if (picked != null) {
                                    techCtrl.text = picked.name;
                                    techId = picked.uid;
                                  }
                                },
                              ),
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
                            controller: typeCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Anesthesia Type (GA, Spinal, Local...)',
                              prefixIcon: Icon(LucideIcons.activity, size: 16),
                            ),
                            validator: (val) => val == null || val.trim().isEmpty ? 'Required' : null,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: asaCtrl,
                            decoration: const InputDecoration(
                              labelText: 'ASA Classification',
                              prefixIcon: Icon(LucideIcons.shieldAlert, size: 16),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: airwayCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Airway Assessment',
                        prefixIcon: Icon(LucideIcons.wind, size: 16),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: preOpNotesCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Pre-Operative Assessment Notes & Allergies',
                      ),
                      maxLines: 2,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: intraOpNotesCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Intra-Op Anesthesia Monitoring / Notes',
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
            ElevatedButton.icon(
              onPressed: () async {
                if (formKey.currentState!.validate()) {
                  // A raw constructor (not copyWith) is used here because
                  // copyWith's `field ?? this.field` idiom can't tell "the
                  // id was cleared" apart from "the id wasn't passed" — it
                  // would silently keep a stale id if the typed name no
                  // longer matches who it was picked for. Re-verifying the
                  // name/id pairing at save time avoids that.
                  final resolvedDocId = (docId != null && _authCtrl.userById(docId)?.name == docCtrl.text.trim()) ? docId : null;
                  final resolvedTechId = (techId != null && _authCtrl.userById(techId)?.name == techCtrl.text.trim()) ? techId : null;
                  final record = AnesthesiaRecord(
                    providerName: docCtrl.text.trim(),
                    providerId: resolvedDocId,
                    technicianName: techCtrl.text.trim(),
                    technicianId: resolvedTechId,
                    anesthesiaType: typeCtrl.text.trim(),
                    asaScore: asaCtrl.text.trim(),
                    airwayAssessment: airwayCtrl.text.trim(),
                    preOpNotes: preOpNotesCtrl.text.trim(),
                    intraOpNotes: intraOpNotesCtrl.text.trim(),
                    completedAt: DateTime.now(),
                    completedBy: _authCtrl.user.value?.uid,
                  );
                  await _surgeryCtrl.updateAnesthesiaRecord(surgery, record);
                  if (context.mounted) Navigator.pop(context);
                }
              },
              icon: const Icon(LucideIcons.check, size: 16),
              label: const Text('Save Anesthesia Record'),
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF06B6D4), foregroundColor: Colors.white),
            ),
          ],
        );
      },
    );
  }

  void _showNursingDialog(
    BuildContext context,
    SurgeryActionOrder surgery,
  ) {
    final formKey = GlobalKey<FormState>();
    final current = surgery.nursingRecord ?? const NursingRecord();
    final scrubCtrl = TextEditingController(text: current.scrubNurse ?? surgery.scrubNurse ?? '');
    final circulateCtrl = TextEditingController(text: current.circulatingNurse ?? surgery.circulatingNurse ?? '');
    final notesCtrl = TextEditingController(text: current.nursingNotes ?? '');
    bool whoChecklist = current.whoChecklistDone;
    bool countsCorrect = current.countsCorrect;
    String? scrubId = current.scrubNurseId;
    String? circulateId = current.circulatingNurseId;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Row(
                children: [
                  Icon(LucideIcons.clipboardCheck, size: 20, color: Color(0xFF8B5CF6)),
                  SizedBox(width: 8),
                  Text('Nursing & Safety Checklist'),
                ],
              ),
              content: Form(
                key: formKey,
                child: SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 600),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: scrubCtrl,
                                onChanged: (_) => setDialogState(() => scrubId = null),
                                decoration: InputDecoration(
                                  labelText: 'Scrub Nurse',
                                  prefixIcon: const Icon(LucideIcons.users, size: 16),
                                  suffixIcon: IconButton(
                                    icon: const Icon(LucideIcons.users, size: 16),
                                    tooltip: 'Select from registered staff',
                                    onPressed: () async {
                                      final picked = await _pickStaff(context, role: UserRole.nurse);
                                      if (picked != null) {
                                        setDialogState(() {
                                          scrubCtrl.text = picked.name;
                                          scrubId = picked.uid;
                                        });
                                      }
                                    },
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: circulateCtrl,
                                onChanged: (_) => setDialogState(() => circulateId = null),
                                decoration: InputDecoration(
                                  labelText: 'Circulating Nurse',
                                  prefixIcon: const Icon(LucideIcons.userCheck, size: 16),
                                  suffixIcon: IconButton(
                                    icon: const Icon(LucideIcons.users, size: 16),
                                    tooltip: 'Select from registered staff',
                                    onPressed: () async {
                                      final picked = await _pickStaff(context, role: UserRole.nurse);
                                      if (picked != null) {
                                        setDialogState(() {
                                          circulateCtrl.text = picked.name;
                                          circulateId = picked.uid;
                                        });
                                      }
                                    },
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF8B5CF6).withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFF8B5CF6).withValues(alpha: 0.2)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Perioperative Safety Verifications',
                                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF7C3AED)),
                              ),
                              const SizedBox(height: 8),
                              CheckboxListTile(
                                contentPadding: EdgeInsets.zero,
                                dense: true,
                                title: const Text('WHO Surgical Safety Checklist Completed (Sign-in, Timeout, Sign-out)'),
                                value: whoChecklist,
                                onChanged: (val) => setDialogState(() => whoChecklist = val ?? false),
                              ),
                              CheckboxListTile(
                                contentPadding: EdgeInsets.zero,
                                dense: true,
                                title: const Text('Sponges, Sharps & Instruments Count Verified & Correct'),
                                value: countsCorrect,
                                onChanged: (val) => setDialogState(() => countsCorrect = val ?? true),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: notesCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Nursing & Intra-Op Logistics Notes',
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
                ElevatedButton.icon(
                  onPressed: () async {
                    if (formKey.currentState!.validate()) {
                      // See the AnesthesiaRecord save handler's comment: a
                      // raw constructor avoids copyWith silently keeping a
                      // stale id when the typed name no longer matches it.
                      final resolvedScrubId = (scrubId != null && _authCtrl.userById(scrubId)?.name == scrubCtrl.text.trim()) ? scrubId : null;
                      final resolvedCirculateId = (circulateId != null && _authCtrl.userById(circulateId)?.name == circulateCtrl.text.trim()) ? circulateId : null;
                      final record = NursingRecord(
                        scrubNurse: scrubCtrl.text.trim(),
                        scrubNurseId: resolvedScrubId,
                        circulatingNurse: circulateCtrl.text.trim(),
                        circulatingNurseId: resolvedCirculateId,
                        timeIn: current.timeIn,
                        incisionTime: current.incisionTime,
                        closureTime: current.closureTime,
                        timeOut: current.timeOut,
                        whoChecklistDone: whoChecklist,
                        countsCorrect: countsCorrect,
                        nursingNotes: notesCtrl.text.trim(),
                        completedAt: DateTime.now(),
                        completedBy: _authCtrl.user.value?.uid,
                      );
                      await _surgeryCtrl.updateNursingRecord(surgery, record);
                      if (context.mounted) Navigator.pop(context);
                    }
                  },
                  icon: const Icon(LucideIcons.check, size: 16),
                  label: const Text('Save Nursing Record'),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF8B5CF6), foregroundColor: Colors.white),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showOpReportDialog(
    BuildContext context,
    SurgeryActionOrder surgery, {
    bool markCompleted = false,
  }) {
    final formKey = GlobalKey<FormState>();
    final current = surgery.operativeReport ?? const OperativeReport();
    final surgeonCtrl = TextEditingController(text: current.primarySurgeon ?? surgery.surgeonName);
    final assistantCtrl = TextEditingController(text: current.assistantSurgeon ?? surgery.assistantSurgeon ?? '');
    final positionCtrl = TextEditingController(text: current.patientPosition ?? surgery.patientPosition ?? 'Supine');
    final preOpDiagCtrl = TextEditingController(text: current.preOpDiagnosis ?? surgery.preOpDiagnosis ?? '');
    final postOpDiagCtrl = TextEditingController(text: current.postOpDiagnosis ?? surgery.postOpDiagnosis ?? preOpDiagCtrl.text);
    final findingsCtrl = TextEditingController(text: current.findings ?? surgery.findings ?? '');
    final descCtrl = TextEditingController(text: current.procedureDescription ?? surgery.procedureDescription ?? '');
    final specimensCtrl = TextEditingController(text: current.specimens ?? '');
    final eblCtrl = TextEditingController(text: current.estimatedBloodLossMl?.toString() ?? '50');
    final planCtrl = TextEditingController(text: current.postOpPlan ?? surgery.postOpPlan ?? '');
    final notesCtrl = TextEditingController(text: current.surgicalNotes ?? surgery.surgicalNotes ?? '');
    bool isComplete = markCompleted;
    String? surgeonId = current.primarySurgeonId;
    String? assistantId = current.assistantSurgeonId;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Row(
                children: [
                  const Icon(LucideIcons.scissors, size: 20, color: Color(0xFF10B981)),
                  const SizedBox(width: 8),
                  Text(markCompleted ? 'Complete Surgery & Operative Report' : 'Surgeon Operative Report'),
                ],
              ),
              content: Form(
                key: formKey,
                child: SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 650),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: surgeonCtrl,
                                onChanged: (_) => setDialogState(() => surgeonId = null),
                                decoration: InputDecoration(
                                  labelText: 'Lead Operating Surgeon',
                                  prefixIcon: const Icon(LucideIcons.user, size: 16),
                                  suffixIcon: IconButton(
                                    icon: const Icon(LucideIcons.users, size: 16),
                                    tooltip: 'Select from registered staff',
                                    onPressed: () async {
                                      final picked = await _pickStaff(context, role: UserRole.doctor);
                                      if (picked != null) {
                                        setDialogState(() {
                                          surgeonCtrl.text = picked.name;
                                          surgeonId = picked.uid;
                                        });
                                      }
                                    },
                                  ),
                                ),
                                validator: (val) => val == null || val.trim().isEmpty ? 'Required' : null,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: assistantCtrl,
                                onChanged: (_) => setDialogState(() => assistantId = null),
                                decoration: InputDecoration(
                                  labelText: 'Assistant Surgeon (if any)',
                                  prefixIcon: const Icon(LucideIcons.userPlus, size: 16),
                                  suffixIcon: IconButton(
                                    icon: const Icon(LucideIcons.users, size: 16),
                                    tooltip: 'Select from registered staff',
                                    onPressed: () async {
                                      final picked = await _pickStaff(context, role: UserRole.doctor);
                                      if (picked != null) {
                                        setDialogState(() {
                                          assistantCtrl.text = picked.name;
                                          assistantId = picked.uid;
                                        });
                                      }
                                    },
                                  ),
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
                                controller: positionCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Patient Position',
                                  prefixIcon: Icon(LucideIcons.bed, size: 16),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: eblCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Estimated Blood Loss (mL)',
                                  prefixIcon: Icon(LucideIcons.droplets, size: 16),
                                ),
                                keyboardType: TextInputType.number,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: preOpDiagCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Pre-Operative Diagnosis',
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: postOpDiagCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Post-Operative Diagnosis',
                                ),
                                validator: (val) => val == null || val.trim().isEmpty ? 'Required' : null,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: descCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Procedure Description & Surgical Steps',
                          ),
                          maxLines: 3,
                          validator: (val) => val == null || val.trim().isEmpty ? 'Required' : null,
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
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: specimensCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Specimens Removed / Pathology',
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: planCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Post-Op Orders & Care Plan',
                          ),
                          maxLines: 2,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: notesCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Additional Surgical Notes / Complications',
                          ),
                          maxLines: 2,
                        ),
                        const SizedBox(height: 12),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          title: const Text(
                            'Mark Surgery as Completed & Ready for Recovery/PACU',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          value: isComplete,
                          onChanged: (val) => setDialogState(() => isComplete = val ?? false),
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
                ElevatedButton.icon(
                  onPressed: () async {
                    if (formKey.currentState!.validate()) {
                      final ebl = int.tryParse(eblCtrl.text.trim()) ?? 0;
                      // See the AnesthesiaRecord save handler's comment: a
                      // raw constructor avoids copyWith silently keeping a
                      // stale id when the typed name no longer matches it.
                      final resolvedSurgeonId = (surgeonId != null && _authCtrl.userById(surgeonId)?.name == surgeonCtrl.text.trim()) ? surgeonId : null;
                      final resolvedAssistantId = (assistantId != null && _authCtrl.userById(assistantId)?.name == assistantCtrl.text.trim()) ? assistantId : null;
                      final report = OperativeReport(
                        primarySurgeon: surgeonCtrl.text.trim(),
                        primarySurgeonId: resolvedSurgeonId,
                        assistantSurgeon: assistantCtrl.text.trim(),
                        assistantSurgeonId: resolvedAssistantId,
                        patientPosition: positionCtrl.text.trim(),
                        preOpDiagnosis: preOpDiagCtrl.text.trim(),
                        postOpDiagnosis: postOpDiagCtrl.text.trim(),
                        procedureDescription: descCtrl.text.trim(),
                        findings: findingsCtrl.text.trim(),
                        specimens: specimensCtrl.text.trim(),
                        estimatedBloodLossMl: ebl,
                        postOpPlan: planCtrl.text.trim(),
                        surgicalNotes: notesCtrl.text.trim(),
                        completedAt: DateTime.now(),
                        completedBy: _authCtrl.user.value?.uid,
                      );
                      await _surgeryCtrl.updateOperativeReport(
                        surgery,
                        report,
                        markCompleted: isComplete,
                      );
                      if (context.mounted) Navigator.pop(context);
                    }
                  },
                  icon: const Icon(LucideIcons.check, size: 16),
                  label: Text(isComplete ? 'Complete Surgery' : 'Save Operative Report'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showCompletionFormDialog(
    BuildContext context,
    SurgeryActionOrder surgery,
  ) {
    _showOpReportDialog(context, surgery, markCompleted: true);
  }

  Widget _detailRow(String label, String value, {bool isStatus = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: RichText(
        text: TextSpan(
          style: const TextStyle(fontSize: 14, color: Colors.grey),
          children: [
            TextSpan(
              text: '$label: ',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            TextSpan(
              text: value,
              style: TextStyle(
                fontWeight: isStatus ? FontWeight.bold : FontWeight.normal,
                color: isStatus ? const Color(0xFF14B8A6) : null,
              ),
            ),
          ],
        ),
      ),
    );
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
        ? Get.find<AuthController>().getUserName(surgery.requestedById ?? surgery.requestedBy)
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

                            // 2. Queue Order Priority Pill (#1, #2, #3...) - Neutral Style
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2.5,
                              ),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.08)
                                    : const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isDark
                                      ? const Color(0xFF475569)
                                      : const Color(0xFFCBD5E1),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '#${surgery.priority}',
                                    style: TextStyle(
                                      color: isDark
                                          ? const Color(0xFFE2E8F0)
                                          : const Color(0xFF334155),
                                      fontWeight: FontWeight.w900,
                                      fontSize: 13,
                                    ),
                                  ),
                                  const SizedBox(width: 3),
                                  Icon(
                                    LucideIcons.pencil,
                                    size: 9,
                                    color: isDark
                                        ? const Color(0xFF94A3B8)
                                        : const Color(0xFF64748B),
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
                                label: const Text('Call Patient to Recovery',
                                    style: TextStyle(fontSize: 11)),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF2563EB),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 6),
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
                                label: const Text('Check-In to Pre-Op Holding',
                                    style: TextStyle(fontSize: 11)),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF0891B2),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 6),
                                ),
                              ),
                            ),
                          ] else if (statusEnum == SurgeryStatus.preOpCheckedIn) ...[
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: ElevatedButton.icon(
                                onPressed: () => surgeryCtrl.transferToOT(
                                  surgery,
                                  operatingRoom: surgery.operatingRoom,
                                ),
                                icon: const Icon(LucideIcons.play, size: 12),
                                label: const Text('Wheels In (Transfer to OT)',
                                    style: TextStyle(fontSize: 11)),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF0D9488),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 6),
                                ),
                              ),
                            ),
                          ] else if (statusEnum == SurgeryStatus.inProgress) ...[
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: ElevatedButton.icon(
                                onPressed: () =>
                                    surgeryCtrl.transferToPACU(surgery),
                                icon: const Icon(LucideIcons.heartPulse, size: 12),
                                label: const Text('Transfer to PACU / Recovery',
                                    style: TextStyle(fontSize: 11)),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF8B5CF6),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 6),
                                ),
                              ),
                            ),
                          ] else if (statusEnum == SurgeryStatus.postOpRecovery) ...[
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: ElevatedButton.icon(
                                onPressed: () =>
                                    surgeryCtrl.dischargeFromPACU(surgery),
                                icon: const Icon(LucideIcons.checkCircle2, size: 12),
                                label: const Text('Handover to Ward (Complete)',
                                    style: TextStyle(fontSize: 11)),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF10B981),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 6),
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
  int selectedPriority = surgery.priority.level;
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
                    color: const Color(0xFF2563EB).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    LucideIcons.arrowUpDown,
                    color: Color(0xFF2563EB),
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
                        'Reassign OT Room & Priority',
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

                  // Section 2: Queue Order / Priority
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Queue Order (Priority)',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'Position #$selectedPriority',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF2563EB),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Priority defines the sequence order of surgeries in the selected OT (starting at #1).',
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark ? Colors.grey[400] : Colors.grey[600],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      IconButton(
                        onPressed: selectedPriority > 1
                            ? () => setDialogState(() => selectedPriority--)
                            : null,
                        icon: const Icon(LucideIcons.minusCircle),
                        color: const Color(0xFFEF4444),
                      ),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color: const Color(
                              0xFF2563EB,
                            ).withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: const Color(
                                0xFF2563EB,
                              ).withValues(alpha: 0.3),
                            ),
                          ),
                          child: Text(
                            'Order #$selectedPriority',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF2563EB),
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () =>
                            setDialogState(() => selectedPriority++),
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
                  backgroundColor: const Color(0xFF2563EB),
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
                          await surgeryCtrl.updateSurgeryRoomAndPriority(
                            surgery,
                            operatingRoom: selectedRoom,
                            priority: selectedPriority,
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
