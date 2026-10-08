import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:go_router/go_router.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../controllers/dashboard_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../patient/widgets/encounter/consulting_teams.dart';
import '../../surgery/controllers/surgery_controller.dart';
import '../../../../data/models/ward.dart';
import '../../../../data/models/ward_board.dart';
import '../../../../data/services/database_service.dart';
import '../../../../data/models/standing_order_schedule.dart' show DueState;
import '../../../../data/models/clinical_value_interpretation.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../app/routes/app_routes.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../../../app/routes/app_links.dart';
import '../widgets/ward_stock_card.dart';
import '../widgets/move_bed_dialog.dart';
import '../../patient/widgets/discharge_encounter_dialog.dart';
import '../widgets/care_unit_config_panels.dart';
import '../../patient/widgets/maternity/maternity_views.dart';
import '../../../../data/models/app_permissions.dart';
import '../../roster/controllers/roster_controller.dart';
import '../../../widgets/allergy_banner_chip.dart';
import '../controllers/ward_order_signals_controller.dart';
import '../widgets/order_signals_chips.dart';
import '../widgets/ward_care_chips.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import '../../../../data/models/lab_draw_schedule.dart';
import '../widgets/ward_draws_due.dart';
import '../widgets/ward_pin_care_due.dart';
import '../../../../data/models/clinical_module.dart';
import '../../../../data/models/fracture.dart' show pinCareDue;
import '../../workspace/widgets/remembers_portal_view.dart';

class InpatientPortalTab extends StatefulWidget {
  const InpatientPortalTab({super.key});

  @override
  State<InpatientPortalTab> createState() => _InpatientPortalTabState();
}

enum WardStationTab {
  bedMatrix,
  tasksAndMar,
  wardStock,
  handover,
}

class _InpatientPortalTabState extends State<InpatientPortalTab>
    with RemembersPortalView {
  final PatientController patientCtrl = Get.find<PatientController>();
  final DashboardController dashCtrl = Get.find<DashboardController>();
  final AuthController authCtrl = Get.find<AuthController>();

  String? selectedWardId;
  bool isAllWardsMode = false;
  String? _lineFilter; // null = all, 'general' = wards of no service line
  bool isBedGridView = true;
  WardStationTab _currentWardTab = WardStationTab.bedMatrix;
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _shiftNotesCtrl = TextEditingController();
  String _searchQuery = '';
  bool _urlSynced = false;

  /// The board's clock: what is due moves on each minute.
  DateTime _now = DateTime.now();
  Timer? _tick;

  /// The hospital's UTC offset (hospital_settings.time_zone), for times
  /// shown on its clock; until read, the device's stands in.
  Duration? _offset;

  Future<void> _loadClock() async {
    try {
      final zone = await Get.find<DatabaseService>().getFacilityTimeZone();
      if (mounted) setState(() => _offset = facilityOffsetForZone(zone));
    } catch (_) {
      // The device's clock stands in; it keeps the hospital's.
    }
  }

  @override
  void initState() {
    super.initState();
    _loadClock();
    // New results, new orders and overdue obs on each card.
    WardOrderSignalsController.retain();
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  /// Whoever execute_encounter_discharge accepts: a plan writer, a nurse
  /// carrying out care plans, or whoever closes encounters.
  bool get _mayDischarge =>
      authCtrl.can(AppPermissions.createClinicalPlan) ||
      authCtrl.can(AppPermissions.nursingCarePlans) ||
      authCtrl.can(AppPermissions.closeEncounter);

  /// When [adm]'s vitals are owed, by its vital-signs orders
  /// (WardBoard.vitalsDue); nothing ordered when the feed is not open.
  VitalsDue _vitalsDueOf(ClinicalService adm, Map<String, VitalEntry> latest) {
    if (!Get.isRegistered<WardOrderSignalsController>()) return const VitalsDue();
    final ctrl = Get.find<WardOrderSignalsController>();
    return WardBoard.vitalsDue(
      actions: ctrl.actionsFor(adm.id),
      checks: ctrl.checksFor(adm.id),
      latest: latest[adm.id],
      now: _now,
    );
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
        if (queryParams['view'] == 'all') {
          isAllWardsMode = true;
        } else if (queryParams.containsKey('wardId')) {
          selectedWardId = queryParams['wardId'];
          isAllWardsMode = false;
        }
        if (queryParams.containsKey('tab')) {
          final tabStr = queryParams['tab'];
          if (tabStr == 'tasks') {
            _currentWardTab = WardStationTab.tasksAndMar;
          } else if (tabStr == 'stock') {
            _currentWardTab = WardStationTab.wardStock;
          } else if (tabStr == 'handover') {
            _currentWardTab = WardStationTab.handover;
          } else if (tabStr == 'beds') {
            _currentWardTab = WardStationTab.bedMatrix;
          }
        }
        _lineFilter = queryParams['line'];
      } catch (_) {}
    }
  }

  void _updateUrl() {
    final params = <String, String>{};
    if (isAllWardsMode) {
      params['view'] = 'all';
    } else if (selectedWardId != null && selectedWardId!.isNotEmpty) {
      params['wardId'] = selectedWardId!;
    }
    if (_currentWardTab != WardStationTab.bedMatrix) {
      params['tab'] = switch (_currentWardTab) {
        WardStationTab.tasksAndMar => 'tasks',
        WardStationTab.wardStock => 'stock',
        WardStationTab.handover => 'handover',
        WardStationTab.bedMatrix => 'beds',
      };
    }
    if (_lineFilter != null) params['line'] = _lineFilter!;

    final uri = Uri(path: Routes.INPATIENT_PORTAL, queryParameters: params);
    context.replace(uri.toString());
  }

  @override
  void dispose() {
    WardOrderSignalsController.release();
    _tick?.cancel();
    _searchCtrl.dispose();
    _shiftNotesCtrl.dispose();
    super.dispose();
  }

  List<Ward> _getAccessibleWards(List<Ward> allWards, bool canViewAll) {
    if (canViewAll) {
      return allWards;
    }
    final user = authCtrl.user.value;
    final assignedIds = <String>{...?user?.assignedWardIds};

    // Option C: Check active roster assignments for the current user
    if (Get.isRegistered<RosterController>() && user?.uid != null) {
      final rosterCtrl = Get.find<RosterController>();
      final myAssignments = rosterCtrl.myAssignments;
      for (final a in myAssignments) {
        final shiftDept = rosterCtrl.selectedShiftDepartments.firstWhereOrNull(
          (sd) => sd.id == a.shiftDepartmentId,
        );
        final deptId = shiftDept?.departmentId;
        final dept = rosterCtrl.departments.firstWhereOrNull(
          (d) => d.id == deptId,
        );
        if (dept != null &&
            dept.unitType?.toLowerCase() == 'ward' &&
            dept.unitId != null &&
            dept.unitId!.isNotEmpty) {
          assignedIds.add(dept.unitId!);
        }
      }
    }

    return allWards.where((w) => assignedIds.contains(w.id)).toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Obx(() {
      final user = authCtrl.user.value;
      final canViewAll =
          authCtrl.can(AppPermissions.viewAllWards) || (user?.isAdmin ?? false);
      final allWards = patientCtrl.wards;
      // Active wards only, of the service line when the board is narrowed
      // to one (WardBoard.wardsOnBoard).
      final accessibleWards = WardBoard.wardsOnBoard(
        _getAccessibleWards(allWards, canViewAll),
        lineId: _lineFilter,
      );

      // Resolve effective ward selection purely without mutating state inside Obx
      final effectiveAllWardsMode = canViewAll && isAllWardsMode;
      final effectiveWardId = (!effectiveAllWardsMode &&
              (selectedWardId == null ||
                  !accessibleWards.any((w) => w.id == selectedWardId)))
          ? (accessibleWards.isNotEmpty ? accessibleWards.first.id : null)
          : selectedWardId;

      // The patients in a bed (WardBoard.inBed): not an admission closed,
      // opened in error, missed or booked for later. The search narrows
      // what is listed below, never what is counted.
      final encounters = dashCtrl.allEncounters.toList();
      final patientsById = patientCtrl.patientsById;
      final allActiveAdmissions = encounters.where(WardBoard.inBed).toList();
      bool listed(ClinicalService e) =>
          WardBoard.matches(e, patientsById[e.patientId], _searchQuery);

      final selectedWard = accessibleWards.firstWhereOrNull(
        (w) => w.id == effectiveWardId,
      );

      final wardAdmissions = selectedWard != null
          ? WardBoard.inWard(encounters, selectedWard)
          : <ClinicalService>[];

      return SingleChildScrollView(
        controller: rememberedScroll('page'),
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Top Header: Title, Description, Role Access Badge & Search Bar
            _buildTopHeader(theme, isDark, canViewAll, accessibleWards.length),
            const SizedBox(height: 24),

            // Ward Scope Bar (Team Leader All-Wards switch vs Assigned Ward Tabs)
            _buildWardScopeBar(
              theme,
              isDark,
              canViewAll,
              accessibleWards,
              effectiveAllWardsMode,
              effectiveWardId,
            ),
            _buildOutlierStrip(isDark, accessibleWards),
            if (patientCtrl.serviceLineById(_lineFilter) case final line?)
              LineConsults(line: line),
            // A maternity line's view leads with who is in labour.
            if (patientCtrl.serviceLineById(_lineFilter)?.usesMaternityRecords == true) ...[
              const SizedBox(height: 12),
              const LabourBoard(),
            ],
            const SizedBox(height: 24),

            if (allWards.isEmpty) ...[
              _buildEmptyState(
                theme,
                isDark,
                icon: LucideIcons.hotel,
                title: 'No Wards Configured',
                subtitle:
                    'Admins can configure inpatient wards and bed capacities in Settings.',
              ),
            ] else if (!canViewAll && accessibleWards.isEmpty) ...[
              _buildEmptyState(
                theme,
                isDark,
                icon: LucideIcons.shieldAlert,
                title: 'No Ward Assigned',
                subtitle:
                    'You are not currently assigned to an active inpatient ward. Please contact your Nursing Supervisor or Field Hospital Admin to assign your ward station.',
              ),
            ] else if (effectiveAllWardsMode) ...[
              // Team Leader / Supervisor Hospital Census View
              _buildHospitalCensusView(
                theme,
                isDark,
                accessibleWards,
                WardBoard.census(allActiveAdmissions, accessibleWards),
              ),
            ] else if (selectedWard != null) ...[
              // Isolated Ward Station (Bed Grid Board + Patient List + Stock)
              _buildWardStation(
                theme,
                isDark,
                selectedWard,
                wardAdmissions,
                listed: wardAdmissions.where(listed).toList(),
                expected: WardBoard.expectedOn(encounters, selectedWard),
              ),
            ],
          ],
        ),
      );
    });
  }

  Widget _buildTopHeader(
    ThemeData theme,
    bool isDark,
    bool canViewAll,
    int accessibleCount,
  ) {
    final colors = context.colors;
    // The design system's header and search, which wrap at any text size;
    // the hand-built row ran off a narrow screen.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppPageHeader(
          title: 'Inpatient Portal',
          subtitle: canViewAll
              ? 'Hospital-wide census, capacity tracking, and ward station oversight.'
              : 'Clinical bedside station for assigned inpatient ward(s).',
          icon: LucideIcons.hotel,
          titleTrailing: AppBadge(
            icon: canViewAll ? LucideIcons.shieldCheck : LucideIcons.lock,
            label: canViewAll ? 'Supervisor Access' : 'Assigned Ward ($accessibleCount)',
            color: canViewAll ? colors.accent : colors.info,
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        AppSearchField(
          controller: _searchCtrl,
          hintText: 'Search patient, ICRC ID or bed',
          onChanged: (val) {
            portalMemory.search = val;
            setState(() => _searchQuery = val.trim());
          },
        ),
      ],
    );
  }

  /// Service-line chips leading the scope bar; none until lines exist.
  List<Widget> _buildLineScopeChips(bool isDark) {
    final lines = patientCtrl.serviceLines.where((l) => l.isActive).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    if (lines.isEmpty) return const [];

    Widget chip(String label, String? value, Color? color) {
      final selected = _lineFilter == value;
      final accent = color ?? const Color(0xFF0D9488);
      return ChoiceChip(
        avatar: color == null
            ? null
            : Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: selected ? Colors.white : color,
                  shape: BoxShape.circle,
                ),
              ),
        label: Text(label),
        selected: selected,
        color: AppChip.fill(context, selected: accent),
        labelStyle: TextStyle(
          color: selected ? Colors.white : (isDark ? Colors.white70 : Colors.black87),
          fontWeight: selected ? FontWeight.bold : FontWeight.normal,
        ),
        onSelected: (_) {
          setState(() => _lineFilter = value);
          _updateUrl();
        },
      );
    }

    return [
      chip('All Lines', null, null),
      chip('General', 'general', null),
      for (final l in lines) chip(l.name, l.id, l.displayColor),
      const SizedBox(height: 24, child: VerticalDivider(thickness: 1, width: 16)),
    ];
  }

  /// A service line's patients lying on wards outside it, so the team keeps
  /// sight of them while the line's wards are full.
  Widget _buildOutlierStrip(bool isDark, List<Ward> lineWards) {
    final lineId = _lineFilter;
    if (lineId == null || lineId == 'general') return const SizedBox.shrink();
    final line = patientCtrl.serviceLineById(lineId);
    if (line == null) return const SizedBox.shrink();
    final outliers = dashCtrl.allEncounters
        .where((e) =>
            e.type == ServiceType.admission &&
            e.isOpen &&
            e.serviceLineId == lineId &&
            !lineWards.any(e.isOnWard))
        .toList();
    if (outliers.isEmpty) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.amber.withValues(alpha: isDark ? 0.12 : 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.amber.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.arrowRightLeft, size: 16, color: Colors.amber.shade800),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${outliers.length} ${line.name} patient${outliers.length == 1 ? '' : 's'} '
                  'on other wards',
                  style: TextStyle(fontWeight: FontWeight.bold, color: Colors.amber.shade900),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final e in outliers)
                Builder(builder: (context) {
                  final patient = patientCtrl.patients.firstWhereOrNull((p) => p.id == e.patientId);
                  final ward = patientCtrl.wards.firstWhereOrNull(e.isOnWard);
                  return Chip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(LucideIcons.bedDouble, size: 14),
                    label: Text(
                      '${patient?.name ?? 'Unknown patient'} — ${ward?.name ?? e.wardNumber ?? 'ward unknown'}'
                      '${e.bedNumber != null && e.bedNumber!.isNotEmpty ? ', bed ${e.bedNumber}' : ''}',
                      style: const TextStyle(fontSize: 12),
                    ),
                  );
                }),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildWardScopeBar(
    ThemeData theme,
    bool isDark,
    bool canViewAll,
    List<Ward> accessibleWards,
    bool inAllWardsMode,
    String? currentWardId,
  ) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ..._buildLineScopeChips(isDark),
          if (canViewAll) ...[
            ChoiceChip(
              avatar: Icon(
                LucideIcons.layoutGrid,
                size: 15,
                color: inAllWardsMode
                    ? Colors.white
                    : (isDark ? Colors.white70 : Colors.black87),
              ),
              label: const Text('All Wards (Hospital Census)'),
              selected: inAllWardsMode,
              color: AppChip.fill(context, selected: const Color(0xFF0D9488)),
              labelStyle: TextStyle(
                color: inAllWardsMode
                    ? Colors.white
                    : (isDark ? Colors.white70 : Colors.black87),
                fontWeight:
                    inAllWardsMode ? FontWeight.bold : FontWeight.normal,
              ),
              onSelected: (selected) {
                if (selected) {
                  setState(() {
                    isAllWardsMode = true;
                  });
                  _updateUrl();
                }
              },
            ),
            const SizedBox(
              height: 24,
              child: VerticalDivider(thickness: 1, width: 16),
            ),
          ],
          ...accessibleWards.map((w) {
            final isSelected = !inAllWardsMode && w.id == currentWardId;
            return ChoiceChip(
              avatar: Icon(
                LucideIcons.hotel,
                size: 15,
                color: isSelected
                    ? Colors.white
                    : (isDark ? Colors.white70 : Colors.black87),
              ),
              label: Text('${w.name} (${w.code})'),
              selected: isSelected,
              color: AppChip.fill(context, selected: const Color(0xFF0D9488)),
              labelStyle: TextStyle(
                color: isSelected
                    ? Colors.white
                    : (isDark ? Colors.white70 : Colors.black87),
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
              ),
              onSelected: (selected) {
                if (selected) {
                  setState(() {
                    isAllWardsMode = false;
                    selectedWardId = w.id;
                  });
                  _updateUrl();
                }
              },
            );
          }),
        ],
      ),
    );
  }

  Widget _buildHospitalCensusView(
    ThemeData theme,
    bool isDark,
    List<Ward> wards,
    WardCensus census,
  ) {
    final totalCapacity = census.capacity;
    final totalAdmitted = census.occupied + census.unplaced;
    final overallOccupancyRate = census.occupancy.clamp(0.0, 1.0);
    final highOccupancyCount = census.highLoadWards;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 4 KPI Summary Cards
        LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth > 900;
            return GridView.count(
              crossAxisCount: isWide ? 4 : 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 16,
              mainAxisSpacing: 16,
              // A ratio fixes the height from the width; the text grows.
              childAspectRatio:
                  (isWide ? 2.0 : 1.6) / AppDimensions.textFactor(context),
              children: [
                _buildKpiCard(
                  title: 'Total Inpatients',
                  value: '$totalAdmitted',
                  subtitle: census.unplaced > 0
                      ? '${census.unplaced} on no ward listed here'
                      : 'Currently admitted patients',
                  icon: LucideIcons.users,
                  accentColor: const Color(0xFF0D9488),
                  isDark: isDark,
                ),
                _buildKpiCard(
                  title: 'Hospital Capacity',
                  value: '$totalCapacity Beds',
                  subtitle: '${wards.length} Active wards configured',
                  icon: LucideIcons.bedDouble,
                  accentColor: const Color(0xFF3B82F6),
                  isDark: isDark,
                ),
                _buildKpiCard(
                  title: 'Overall Occupancy',
                  value: '${(overallOccupancyRate * 100).toStringAsFixed(0)}%',
                  subtitle: census.overCapacity > 0
                      ? '${census.available} beds free · ${census.overCapacity} over capacity'
                      : '${census.available} beds free hospital-wide',
                  icon: LucideIcons.pieChart,
                  accentColor: overallOccupancyRate >= 0.85
                      ? Colors.orange
                      : const Color(0xFF10B981),
                  isDark: isDark,
                ),
                _buildKpiCard(
                  title: 'High Load Wards',
                  value: '$highOccupancyCount',
                  subtitle: 'Wards at ≥ 85% bed capacity',
                  icon: LucideIcons.alertTriangle,
                  accentColor: highOccupancyCount > 0
                      ? Colors.red
                      : const Color(0xFF64748B),
                  isDark: isDark,
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 32),

        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Ward Capacity & Occupancy Matrix',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              '${wards.length} Wards Listed',
              style: const TextStyle(color: Colors.grey, fontSize: 13),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Grid of Ward Overview Cards
        LayoutBuilder(
          builder: (context, constraints) {
            final isDesktop = constraints.maxWidth > 1000;
            final isTablet = constraints.maxWidth > 650;
            final columns = isDesktop ? 3 : (isTablet ? 2 : 1);

            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: 16,
                mainAxisSpacing: 16,
                mainAxisExtent: AppDimensions.scaled(context, 250),
              ),
              itemCount: wards.length,
              itemBuilder: (context, index) {
                final ward = wards[index];
                final count = census.wards[index];
                final occupied = count.occupied;
                final occRate = count.occupancy.clamp(0.0, 1.0);
                final isOverloaded = count.isHighLoad;

                Color barColor = const Color(0xFF0D9488);
                if (isOverloaded) barColor = Colors.orange;
                if (occRate >= 1.0) barColor = Colors.red;

                return Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E293B) : Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFE2E8F0),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  ward.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Code: ${ward.code} • Capacity: ${ward.capacity}',
                                  style: const TextStyle(
                                    color: Colors.grey,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: barColor.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '${(occRate * 100).toStringAsFixed(0)}%',
                              style: TextStyle(
                                color: barColor,
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '$occupied Occupied / ${ward.capacity} Beds',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                count.overCapacity > 0
                                    ? '${count.overCapacity} over'
                                    : '${count.available} Avail',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: isDark
                                      ? Colors.white60
                                      : Colors.grey[600],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: occRate,
                              minHeight: 8,
                              backgroundColor: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFF1F5F9),
                              valueColor: AlwaysStoppedAnimation<Color>(barColor),
                            ),
                          ),
                        ],
                      ),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: () {
                            setState(() {
                              isAllWardsMode = false;
                              selectedWardId = ward.id;
                            });
                            _updateUrl();
                          },
                          icon: const Icon(LucideIcons.arrowRight, size: 14),
                          label: const Text('Open Ward Station'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF0D9488),
                            side: const BorderSide(color: Color(0xFF0D9488)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ],
    );
  }

  Widget _buildKpiCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color accentColor,
    required bool isDark,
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 18, color: accentColor),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: const TextStyle(
              fontSize: 11,
              color: Colors.grey,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildWardStation(
    ThemeData theme,
    bool isDark,
    Ward ward,
    List<ClinicalService> admissions, {
    required List<ClinicalService> listed,
    required List<ClinicalService> expected,
  }) {
    final count = WardCount(ward: ward, occupied: admissions.length);
    // Vitals overdue by each patient's own vital-signs order.
    final latestVitals = WardBoard.latestVitals(patientCtrl.allVitals);
    final overdueVitalsCount =
        admissions.where((a) => _vitalsDueOf(a, latestVitals).isOverdue).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Ward Station Header Card
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
            ),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth > 700;
              final occRate = count.occupancy.clamp(0.0, 1.0);
              final isHighOccupancy = count.isHighLoad;

              return Flex(
                direction: isWide ? Axis.horizontal : Axis.vertical,
                crossAxisAlignment: isWide
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            ward.name,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0D9488)
                                  .withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              ward.code,
                              style: const TextStyle(
                                color: Color(0xFF0D9488),
                                fontWeight: FontWeight.bold,
                                fontSize: 11,
                              ),
                            ),
                          ),
                          if (isHighOccupancy) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.red.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text(
                                'High Occupancy',
                                style: TextStyle(
                                  color: Colors.red,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${admissions.length} Occupied of ${ward.capacity} Beds (${(occRate * 100).toStringAsFixed(0)}% Occupancy) • '
                        '${count.overCapacity > 0 ? '${count.overCapacity} over capacity' : '${count.available} Available'}'
                        '${expected.isEmpty ? '' : ' • ${expected.length} expected'}',
                        style:
                            const TextStyle(color: Colors.grey, fontSize: 13),
                      ),
                    ],
                  ),
                  if (!isWide) const SizedBox(height: 16),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              LucideIcons.activity,
                              size: 14,
                              color: Color(0xFF0D9488),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              overdueVitalsCount > 0
                                  ? '$overdueVitalsCount Vitals Overdue'
                                  : 'All Vitals Current',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: overdueVitalsCount > 0
                                    ? Colors.orange
                                    : const Color(0xFF10B981),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),

        const SizedBox(height: 20),

        // 2. The 4 Dedicated Ward Tabs Navigation Bar
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
            ),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _buildWardTabButton(
                    tab: WardStationTab.bedMatrix,
                    label: '1. Bed Matrix',
                    icon: LucideIcons.layoutGrid,
                    badgeText: '${admissions.length}/${ward.capacity}',
                    isSelected: _currentWardTab == WardStationTab.bedMatrix,
                    isDark: isDark,
                  ),
                  _buildWardTabButton(
                    tab: WardStationTab.tasksAndMar,
                    label: '2. Nursing Tasks & MAR',
                    icon: LucideIcons.checkSquare,
                    badgeText: overdueVitalsCount > 0
                        ? '$overdueVitalsCount Due'
                        : null,
                    badgeColor: Colors.orange,
                    isSelected: _currentWardTab == WardStationTab.tasksAndMar,
                    isDark: isDark,
                  ),
                  _buildWardTabButton(
                    tab: WardStationTab.wardStock,
                    label: '3. Ward Stock',
                    icon: LucideIcons.package,
                    isSelected: _currentWardTab == WardStationTab.wardStock,
                    isDark: isDark,
                  ),
                  _buildWardTabButton(
                    tab: WardStationTab.handover,
                    label: '4. Shift Handover',
                    icon: LucideIcons.clipboardList,
                    isSelected: _currentWardTab == WardStationTab.handover,
                    isDark: isDark,
                  ),
                ],
              );
            },
          ),
        ),

        const SizedBox(height: 24),

        if (expected.isNotEmpty) ...[
          _ExpectedAdmissions(expected: expected, patientsById: patientCtrl.patientsById),
          const SizedBox(height: 16),
        ],

        // 3. Render Active Tab View. Every bed is drawn whatever the search;
        // the lists show the patients it finds.
        switch (_currentWardTab) {
          WardStationTab.bedMatrix =>
            _buildBedMatrixTab(theme, isDark, ward, admissions, listed),
          WardStationTab.tasksAndMar =>
            _buildWardTasksAndMarTab(theme, isDark, ward, listed),
          WardStationTab.wardStock => _buildWardStockTab(theme, isDark, ward),
          WardStationTab.handover =>
            _buildShiftHandoverTab(theme, isDark, ward, listed),
        },
      ],
    );
  }

  Widget _buildWardTabButton({
    required WardStationTab tab,
    required String label,
    required IconData icon,
    String? badgeText,
    Color? badgeColor,
    required bool isSelected,
    required bool isDark,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () {
        setState(() {
          _currentWardTab = tab;
        });
        _updateUrl();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected
              ? const Color(0xFF0D9488)
              : (isDark ? Colors.transparent : Colors.grey.withValues(alpha: 0.05)),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 16,
              color: isSelected
                  ? Colors.white
                  : (isDark ? Colors.white70 : Colors.black87),
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                color: isSelected
                    ? Colors.white
                    : (isDark ? Colors.white70 : Colors.black87),
              ),
            ),
            if (badgeText != null) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: isSelected
                      ? Colors.white.withValues(alpha: 0.25)
                      : (badgeColor ?? const Color(0xFF0D9488))
                          .withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  badgeText,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: isSelected
                        ? Colors.white
                        : (badgeColor ?? const Color(0xFF0D9488)),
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
  // TAB 1: BED MATRIX (Visual Grid with Acuity & Diagnosis)
  // -------------------------------------------------------------
  Widget _buildBedMatrixTab(
    ThemeData theme,
    bool isDark,
    Ward ward,
    List<ClinicalService> admissions,
    List<ClinicalService> listed,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Sub-bar: View toggle (Bed Grid vs Patient List) + Legend
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                _buildLegendItem('Critical vitals or result', context.colors.danger),
                const SizedBox(width: 12),
                _buildLegendItem('No alert', context.colors.textMuted),
                const SizedBox(width: 12),
                _buildLegendItem('Available', context.colors.success),
              ],
            ),
            AppTabBar<bool>(
              selectedValue: isBedGridView,
              items: const [
                AppTabItem<bool>(
                  value: true,
                  label: 'Bed Grid',
                  icon: LucideIcons.layoutGrid,
                ),
                AppTabItem<bool>(
                  value: false,
                  label: 'Patient List',
                  icon: LucideIcons.list,
                ),
              ],
              onSelected: (val) {
                setState(() {
                  isBedGridView = val;
                });
              },
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (isBedGridView)
          _buildBedGrid(theme, isDark, ward, admissions, listed.toSet())
        else
          _buildPatientListView(theme, isDark, listed),
      ],
    );
  }

  Widget _buildBedGrid(
    ThemeData theme,
    bool isDark,
    Ward ward,
    List<ClinicalService> admissions,
    Set<ClinicalService> listed,
  ) {
    // A ward with no beds set up shows its patients as unplaced; it used to
    // invent a bed for each, and free ones beside them.
    final capacity = ward.capacity;

    // Map admissions to numeric bed slots (1..capacity)
    final slotToAdmission = <int, ClinicalService>{};
    final unassigned = <ClinicalService>[];

    for (final adm in admissions) {
      // The bed as the database keeps it: "A3" is no bed 3.
      final slotNum = WardBoard.bedOf(adm);
      if (slotNum != null &&
          slotNum >= 1 &&
          slotNum <= capacity &&
          !slotToAdmission.containsKey(slotNum)) {
        slotToAdmission[slotNum] = adm;
      } else {
        unassigned.add(adm);
      }
    }

    // An admission whose bed is not a number in 1..capacity, or is a
    // duplicate, is shown as unplaced, not slotted into the next free bed:
    // the board would then show a bed number nobody recorded.

    final totalSlots = capacity + unassigned.length;
    // Once for the ward, not per bed.
    final latest = WardBoard.latestVitals(patientCtrl.allVitals);
    final labs = dashCtrl.allLabRequests.toList();

    // Tiles in a wrap, as tall as their content: a fixed tile height cut
    // the diagnosis and the alerts short.
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 14.0;
        final perRow = (constraints.maxWidth / (300 + gap)).floor().clamp(1, 6);
        final width = (constraints.maxWidth - gap * (perRow - 1)) / perRow;
        Widget tile(int index) {
            final bedNumber = index + 1;
            final isOverflow = bedNumber > capacity;
            final admission = bedNumber <= capacity
                ? slotToAdmission[bedNumber]
                : unassigned[bedNumber - capacity - 1];

            if (admission != null) {
              // A bed the search does not find is drawn faint, never free.
              return Opacity(
                opacity: listed.contains(admission) ? 1 : 0.35,
                child: _buildOccupiedBedCard(
                  theme,
                  isDark,
                  bedNumber,
                  admission,
                  isOverflow,
                  WardBoard.alertsFor(admission, latestVitals: latest[admission.id], labs: labs),
                ),
              );
            } else {
              return _buildAvailableBedCard(theme, isDark, bedNumber);
            }
        }

        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (var i = 0; i < totalSlots; i++) SizedBox(width: width, child: tile(i)),
          ],
        );
      },
    );
  }

  /// The visit's primary diagnosis, from the ward's diagnoses feed, or
  /// that none is recorded.
  String _diagnosisOf(ClinicalService admission) {
    if (!Get.isRegistered<WardOrderSignalsController>()) return 'No diagnosis recorded';
    final dx = WardBoard.primaryDiagnosis(
      Get.find<WardOrderSignalsController>().diagnosesFor(admission.id),
    );
    return dx?.diagnosisName ?? 'No diagnosis recorded';
  }

  Widget _buildLegendItem(String label, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: Colors.grey),
        ),
      ],
    );
  }

  Widget _buildOccupiedBedCard(
    ThemeData theme,
    bool isDark,
    int bedNumber,
    ClinicalService admission,
    bool isOverflow,
    List<WardAlert> alerts,
  ) {
    // By the admission's patient id only: matching the ICRC ID against
    // national IDs could put another patient's name on this bed.
    final patient = patientCtrl.patientsById[admission.patientId];
    final isDaycare = admission.isDaycare == true;
    final now = DateTime.now();
    final admissionTime = admission.admissionDateTime ?? admission.timestamp;
    final diff = now.difference(admissionTime);
    String stayDuration = diff.inDays > 0
        ? '${diff.inDays}d'
        : (diff.inHours > 0 ? '${diff.inHours}h' : '<1h');

    // 1. What needs eyes now (WardBoard.alertsFor): critical vitals or an
    // unsigned critical result. Nothing is called "stable" without them.
    final acuityColor = alerts.isNotEmpty ? context.colors.danger : context.colors.textMuted;
    final acuityLabel = alerts.isNotEmpty
        ? alerts.map((a) => a.label.toUpperCase()).join(' · ')
        : (isDaycare ? 'DAYCARE' : 'NO ALERT');

    // 2. The visit's primary diagnosis (WardBoard.primaryDiagnosis).
    final displayDiagnosis = _diagnosisOf(admission);

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 4,
            child: Container(color: acuityColor),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Header: Bed #, alert, stay duration - wrapping, as an
                // alert's words may not fit beside the bed.
                Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            runSpacing: 4,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 5,
                runSpacing: 4,
                children: [
                  Icon(
                    LucideIcons.bedDouble,
                    size: 15,
                    color: acuityColor,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    isOverflow
                        ? switch (WardBoard.normaliseBed(admission.bedNumber)) {
                            null => 'No bed yet',
                            WardBoard.overflow => 'Overflow',
                            final bed => 'Bed $bed · not a bed here',
                          }
                        : 'Bed $bedNumber',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: acuityColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      acuityLabel,
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                        color: acuityColor,
                      ),
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (patient != null) ...[
                    AllergyBannerChip(patient: patient, compact: true),
                    const SizedBox(width: 4),
                  ],
                  Text(
                    stayDuration,
                    style: const TextStyle(
                      fontSize: 10,
                      color: Colors.grey,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ],
          ),

          // Patient Name & Demographics
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                patient?.name ?? 'Unknown Patient',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text(
                'ICRC: ${patient?.nationalId ?? admission.icrcId ?? "N/A"} • ${patient?.age ?? "-"}y ${patient?.gender != null ? patient!.gender.name.capitalizeFirst : ""}',
                style: const TextStyle(color: Colors.grey, fontSize: 11),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (admission.serviceLineId != null) ...[
                const SizedBox(height: 3),
                CareTeamChip(encounter: admission),
              ],
              MaternityStatusChip(patientId: admission.patientId, padding: const EdgeInsets.only(top: 3)),
              // Code status and isolation: what whoever walks up to the bed
              // must know first.
              WardCareChips(encounterId: admission.id),
              const SizedBox(height: 3),
              // Primary Diagnosis
              Row(
                children: [
                  const Icon(
                    LucideIcons.stethoscope,
                    size: 12,
                    color: Color(0xFF0D9488),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      'Dx: $displayDiagnosis',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF0D9488),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),

          // Actions: Chart, Encounter, and Quick Vitals link
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 32,
                  child: ElevatedButton.icon(
                    onPressed: patient != null
                        ? () => context.go(AppLinks.patient(patient.id))
                        : null,
                    icon: const Icon(LucideIcons.fileSpreadsheet, size: 12),
                    label: const Text(
                      'Chart',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0D9488),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: EdgeInsets.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              OrderSignalsChips(encounterId: admission.id, compact: true),
              const SizedBox(width: 6),
              // A bed or ward changes only by a move, which is kept
              // (move_bed); an unplaced patient is given a bed from here.
              if (authCtrl.can(AppPermissions.recordVitals))
                IconButton(
                  key: Key('ward-tile-vitals-${admission.id}'),
                  tooltip: 'Record vitals',
                  icon: const Icon(LucideIcons.activity, size: AppDimensions.iconSm),
                  onPressed: () => context.go(
                    AppLinks.encounterVitals(admission.id),
                    extra: {'patient': patient, 'encounter': admission},
                  ),
                ),
              if (_mayDischarge)
                IconButton(
                  key: Key('ward-tile-discharge-${admission.id}'),
                  tooltip: 'Discharge',
                  icon: const Icon(LucideIcons.doorOpen, size: AppDimensions.iconSm),
                  onPressed: () => DischargeEncounterDialog.begin(context, encounter: admission, patient: patient),
                ),
              if (authCtrl.can(AppPermissions.editEncounter))
                IconButton(
                  key: Key('ward-move-bed-${admission.id}'),
                  tooltip: isOverflow ? 'Give a bed' : 'Move bed',
                  icon: Icon(
                    isOverflow ? LucideIcons.bedSingle : LucideIcons.arrowLeftRight,
                    size: AppDimensions.iconSm,
                  ),
                  onPressed: () => showMoveBedDialog(context, admission),
                ),
              SizedBox(
                height: 32,
                width: 36,
                child: IconButton(
                  padding: EdgeInsets.zero,
                  icon: const Icon(LucideIcons.arrowRight, size: 15),
                  tooltip: 'Encounter Details',
                  style: IconButton.styleFrom(
                    backgroundColor: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFF1F5F9),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onPressed: () {
                    context.go(
                      AppLinks.encounter(admission.id),
                      extra: {
                        'patient': patient,
                        'encounter': admission,
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  ],
),
);
  }

  Widget _buildAvailableBedCard(ThemeData theme, bool isDark, int bedNumber) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF1E293B).withValues(alpha: 0.5)
            : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    LucideIcons.bed,
                    size: 16,
                    color: isDark ? Colors.white38 : Colors.black38,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Bed $bedNumber',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                      color: isDark ? Colors.white70 : Colors.black87,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  'AVAILABLE',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF10B981),
                  ),
                ),
              ),
            ],
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  LucideIcons.checkCircle2,
                  size: 24,
                  color: const Color(0xFF10B981).withValues(alpha: 0.5),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Ready for Admission',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  // -------------------------------------------------------------
  // TAB 2: NURSING TASKS & MAR (Vitals Due, Running IVs, Meds)
  // -------------------------------------------------------------
  Widget _buildWardTasksAndMarTab(
    ThemeData theme,
    bool isDark,
    Ward ward,
    List<ClinicalService> admissions,
  ) {
    // 1. When each patient's vitals are owed, by their own vital-signs
    // order - overdue first, then due, then the rest by when they are next
    // due; a patient with no obs ordered last.
    final latestVitals = WardBoard.latestVitals(patientCtrl.allVitals);
    final rows = [
      for (final adm in admissions)
        (adm: adm, due: _vitalsDueOf(adm, latestVitals), latest: latestVitals[adm.id]),
    ]..sort((a, b) {
        final rank = (b.due.state?.index ?? -1).compareTo(a.due.state?.index ?? -1);
        if (rank != 0) return rank;
        return (a.due.dueAt ?? DateTime(9999)).compareTo(b.due.dueAt ?? DateTime(9999));
      });
    final overdueList = rows.where((r) => r.due.isOverdue).toList();
    final dueList = rows.where((r) => r.due.isDue).toList();
    final unordered = rows.where((r) => !r.due.isOrdered).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // KPI summary
        Row(
          children: [
            Expanded(
              child: _buildTaskSummaryMiniCard(
                title: 'Vitals Overdue',
                value: '${overdueList.length}',
                subtitle: 'Past their ordered time',
                icon: LucideIcons.alertCircle,
                color: overdueList.isNotEmpty ? Colors.red : const Color(0xFF10B981),
                isDark: isDark,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _buildTaskSummaryMiniCard(
                title: 'Vitals Due Now',
                value: '${dueList.length}',
                subtitle: unordered > 0 ? '$unordered with no obs ordered' : 'Within their ordered time',
                icon: LucideIcons.clock,
                color: dueList.isNotEmpty ? context.colors.warning : context.colors.success,
                isDark: isDark,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _buildTaskSummaryMiniCard(
                title: 'Ward Inpatients',
                value: '${admissions.length}',
                subtitle: 'Active admitted patients',
                icon: LucideIcons.users,
                color: const Color(0xFF3B82F6),
                isDark: isDark,
              ),
            ),
          ],
        ),

        const SizedBox(height: 24),

        // The round's timed lab draws, every patient on the ward together.
        if (Get.isRegistered<WardOrderSignalsController>())
          Obx(() {
            final ids = {for (final a in admissions) a.id};
            final byId = {for (final a in admissions) a.id: a};
            final rounds = drawRounds(
              Get.find<WardOrderSignalsController>()
                  .wardActions
                  .where((a) => ids.contains(a.encounterId)),
              now: DateTime.now(),
            );
            return WardDrawsDueCard(
              rounds: rounds,
              offset: _offset,
              patientOf: (d) =>
                  patientCtrl.patients.firstWhereOrNull((p) => p.id == d.patientId)?.name ??
                  'Unknown patient',
              bedOf: (d) => byId[d.encounterId]?.bedNumber,
              onOpen: (d) => context.go(
                AppLinks.encounter(d.encounterId),
                extra: {
                  'patient': patientCtrl.patients.firstWhereOrNull((p) => p.id == d.patientId),
                  'encounter': byId[d.encounterId],
                },
              ),
            );
          }),
        if (Get.isRegistered<WardOrderSignalsController>()) const SizedBox(height: 24),

        // Pin-site care by device, every pinned limb on the ward together.
        // Only on a ward that has one: most wards never will.
        Obx(() {
          final byPatient = {for (final a in admissions) a.patientId: a};
          final onWard = [
            for (final x in patientCtrl.pinnedFixations)
              if (byPatient.containsKey(x.patientId)) x,
          ];
          if (onWard.isEmpty) return const SizedBox.shrink();
          final items = pinCareDue(
            onWard,
            patientCtrl.openFractures,
            now: DateTime.now(),
          );
          String nameOf(String patientId) =>
              patientCtrl.patients
                  .firstWhereOrNull((p) => p.id == patientId)
                  ?.name ??
              'Unknown patient';
          return Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xl),
            child: WardPinCareDueCard(
              items: items,
              offset: _offset,
              patientOf: (i) => nameOf(i.fixation.patientId),
              bedOf: (i) => byPatient[i.fixation.patientId]?.bedNumber,
              encounterOf: (i) => byPatient[i.fixation.patientId]?.id,
              onOpen: (i) {
                final adm = byPatient[i.fixation.patientId];
                if (adm == null) return;
                context.go(
                  AppLinks.encounterModule(adm.id, ClinicalModule.orthopaedics),
                  extra: {
                    'patient': patientCtrl.patients
                        .firstWhereOrNull((p) => p.id == adm.patientId),
                    'encounter': adm,
                  },
                );
              },
            ),
          );
        }),

        // The ward's doses due now or overdue, as each chart works them out;
        // given from the patient's medication chart, with all its checks.
        if (Get.isRegistered<WardOrderSignalsController>())
          Obx(() {
            final ctrl = Get.find<WardOrderSignalsController>();
            final due = [
              for (final r in rows)
                for (final slot in ctrl.dueDoses(r.adm.id)) (adm: r.adm, slot: slot),
            ]..sort((a, b) => a.slot.scheduledTime.compareTo(b.slot.scheduledTime));
            return _WardDosesDue(
              due: due,
              patientsById: patientCtrl.patientsById,
              offset: _offset,
            );
          }),
        const SizedBox(height: AppSpacing.lg),

        // Section A: Vitals Due / Overdue
        Text(
          'Vitals Monitoring Schedule',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 12),

        if (rows.isEmpty) ...[
          _buildEmptyState(
            theme,
            isDark,
            icon: LucideIcons.checkCircle2,
            title: 'No Patients Admitted',
            subtitle: 'There are no active patients requiring nursing tasks.',
          ),
        ] else ...[
          if (overdueList.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(12),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: Colors.red.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.red.withValues(alpha: 0.25)),
              ),
              child: Row(
                children: [
                  const Icon(LucideIcons.alertTriangle,
                      color: Colors.red, size: 18),
                  const SizedBox(width: 8),
                  Text(
                    '${overdueList.length} inpatient(s) past their ordered vitals.',
                    style: const TextStyle(
                      color: Colors.red,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ],
          for (final r in rows)
            _buildVitalTaskRow(theme, isDark, r.adm, patientCtrl.patientsById[r.adm.patientId], r.latest, r.due),
        ],
      ],
    );
  }

  Widget _buildTaskSummaryMiniCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color color,
    required bool isDark,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(fontSize: 10, color: Colors.grey),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVitalTaskRow(
    ThemeData theme,
    bool isDark,
    ClinicalService adm,
    Patient? patient,
    VitalEntry? latestVital,
    VitalsDue due,
  ) {
    final colors = context.colors;
    final time = DateFormat('HH:mm');
    // When the vitals are owed, by the order: not hours since the last set
    // called "overdue".
    final (label, color) = switch (due.state) {
      null => ('No obs ordered', colors.textMuted),
      DueState.overdue => ('Overdue · due ${time.format(due.dueAt!)}', colors.danger),
      DueState.due => ('Due now', colors.warning),
      DueState.upcoming => ('Next due ${time.format(due.dueAt!)}', colors.success),
    };
    final critical = latestVital != null && VitalCriticality.isCritical(latestVital);

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: AppCard(
      key: Key('ward-vitals-row-${adm.id}'),
      borderColor: due.isOverdue ? AppColors.tintBorder(colors.danger) : null,
      child: Wrap(
        spacing: AppSpacing.md,
        runSpacing: AppSpacing.sm,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              AppBadge(
                icon: LucideIcons.bed,
                label: switch (WardBoard.normaliseBed(adm.bedNumber)) {
                  null => 'No bed',
                  WardBoard.overflow => 'Overflow',
                  final bed => 'Bed $bed',
                },
                color: color,
              ),
              Text(patient?.name ?? 'Unknown patient', style: context.text.cardTitle),
              AppBadge(label: label, color: color, outlined: true),
              Text(
                latestVital == null
                    ? 'No vitals taken yet'
                    : 'Last ${time.format(latestVital.timestamp)}: '
                        'BP ${latestVital.bloodPressure ?? '-'} · HR ${latestVital.heartRate ?? '-'} · '
                        'RR ${latestVital.respiratoryRate ?? '-'} · SpO2 ${latestVital.spo2 ?? '-'}% · '
                        'T ${latestVital.temperature ?? '-'}°C',
                style: context.text.bodySmall.copyWith(color: critical ? colors.danger : null),
              ),
            ],
          ),
          FilledButton.icon(
            key: Key('ward-record-vitals-${adm.id}'),
            // Straight to the chart's vitals, not its overview.
            onPressed: () => context.go(
              AppLinks.encounterVitals(adm.id),
              extra: {'patient': patient, 'encounter': adm},
            ),
            icon: const Icon(LucideIcons.activity, size: AppDimensions.iconXs),
            label: Text(due.isOverdue || due.isDue ? 'Record Vitals' : 'View Vitals'),
          ),
        ],
      ),
      ),
    );
  }

  // -------------------------------------------------------------
  // TAB 3: WARD STOCK (Dedicated Requisition & Inventory Card)
  // -------------------------------------------------------------
  Widget _buildWardStockTab(ThemeData theme, bool isDark, Ward ward) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          margin: const EdgeInsets.only(bottom: 20),
          decoration: BoxDecoration(
            color: const Color(0xFF0D9488).withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: const Color(0xFF0D9488).withValues(alpha: 0.25),
            ),
          ),
          child: Row(
            children: [
              const Icon(LucideIcons.package,
                  color: Color(0xFF0D9488), size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Dedicated Ward Stock: ${ward.name}',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: Color(0xFF0D9488),
                      ),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'Manage emergency cupboard par levels, review available medications, and submit pharmacy stock replenishment requisitions.',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        WardStockCard(ward: ward),
      ],
    );
  }

  // -------------------------------------------------------------
  // TAB 4: SHIFT HANDOVER (SBAR Table & Shift Notes)
  // -------------------------------------------------------------
  Widget _buildShiftHandoverTab(
    ThemeData theme,
    bool isDark,
    Ward ward,
    List<ClinicalService> admissions,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Shift Handover Header & Actions
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Ward Shift Handover (SBAR Protocol)',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Standardized Situation, Background, Assessment & Recommendation handover.',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
            ),
            OutlinedButton.icon(
              onPressed: () {
                Get.snackbar(
                  'Print Handover',
                  'Generating SBAR census sheet for ${ward.name}...',
                  snackPosition: SnackPosition.BOTTOM,
                  backgroundColor: const Color(0xFF0D9488),
                  colorText: Colors.white,
                );
              },
              icon: const Icon(LucideIcons.printer, size: 15),
              label: const Text('Print Handover Sheet'),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF0D9488),
                side: const BorderSide(color: Color(0xFF0D9488)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ],
        ),

        const SizedBox(height: 20),

        // Ward Shift Log / Charge Nurse Observations
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(LucideIcons.clipboardEdit,
                      size: 16, color: Color(0xFF0D9488)),
                  const SizedBox(width: 8),
                  Text(
                    'Shift Supervisor Observations & General Notes',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _shiftNotesCtrl,
                maxLines: 3,
                decoration: InputDecoration(
                  hintText:
                      'Enter general ward handover notes (e.g. 14 patients admitted, Bed 04 spiked fever at 02:00, Bed 08 scheduled for OR at 08:00, 2 blood units requested)...',
                  hintStyle: const TextStyle(fontSize: 12, color: Colors.grey),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 24),

        // Patient SBAR Handover Cards
        Text(
          'Inpatient Handover Census (${admissions.length} Patients)',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 12),

        if (admissions.isEmpty) ...[
          _buildEmptyState(
            theme,
            isDark,
            icon: LucideIcons.userMinus,
            title: 'No Admitted Patients',
            subtitle: 'No patients to hand over in this ward.',
          ),
        ] else ...[
          ...admissions.map((adm) {
            final patient = patientCtrl.patients
                .firstWhereOrNull((p) => p.id == adm.patientId);
            final latestVital = patientCtrl.allVitals
                .where((v) => v.encounterId == adm.id)
                .toList()
              ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
            final vital = latestVital.firstOrNull;

            // Nursing plan handover note
            final handoverNote = (adm.referringFacility ?? '').isNotEmpty
                ? 'Admitted from: ${adm.referringFacility}. Monitoring plan active.'
                : 'Routine nursing care and vital signs monitoring.';

            final displayDx = _diagnosisOf(adm);

            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // S (Situation)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0D9488)
                                  .withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              adm.bedNumber != null &&
                                      adm.bedNumber!.isNotEmpty
                                  ? 'Bed ${adm.bedNumber}'
                                  : 'Bed Unassigned',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 11,
                                color: Color(0xFF0D9488),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            patient?.name ?? 'Unknown',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '(${patient?.age ?? "-"}y ${patient?.gender != null ? patient!.gender.name.capitalizeFirst : ""})',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.grey,
                            ),
                          ),
                        ],
                      ),
                      Text(
                        'ICRC: ${patient?.nationalId ?? adm.icrcId ?? "N/A"}',
                        style:
                            const TextStyle(fontSize: 11, color: Colors.grey),
                      ),
                    ],
                  ),
                  const Divider(height: 18),
                  // B (Background)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'B (Background): ',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                          color: Color(0xFF3B82F6),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          'Dx: $displayDx',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  // A (Assessment)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'A (Assessment): ',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                          color: Color(0xFFF59E0B),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          vital != null
                              ? 'BP: ${vital.bloodPressure ?? "-"} • HR: ${vital.heartRate ?? "-"} • Temp: ${vital.temperature ?? "-"}°C • SpO2: ${vital.spo2 != null ? "${vital.spo2}%" : "-"}'
                              : 'No vital signs charted yet.',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  // R (Recommendation)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'R (Shift Plan): ',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                          color: Color(0xFF10B981),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          handoverNote,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),
        ],
      ],
    );
  }

  Widget _buildPatientListView(
    ThemeData theme,
    bool isDark,
    List<ClinicalService> admissions,
  ) {
    if (admissions.isEmpty) {
      return _buildEmptyState(
        theme,
        isDark,
        icon: LucideIcons.userMinus,
        title: 'No Admitted Patients',
        subtitle: 'There are no active patient admissions logged in this ward.',
      );
    }

    return Column(
      children: List.generate(admissions.length, (index) {
        final admission = admissions[index];
        final patient = patientCtrl.patients.firstWhereOrNull(
          (p) => p.id == admission.patientId,
        );

        if (patient == null) return const SizedBox.shrink();

        return _buildAdmittedPatientCard(
          context,
          theme,
          isDark,
          patient,
          admission,
        );
      }),
    );
  }

  Widget _buildAdmittedPatientCard(
    BuildContext context,
    ThemeData theme,
    bool isDark,
    Patient patient,
    ClinicalService admission,
  ) {
    final now = DateTime.now();
    final admissionTime = admission.admissionDateTime ?? admission.timestamp;
    final diff = now.difference(admissionTime);

    String stayDuration = 'Admitted today';
    if (diff.inDays > 0) {
      stayDuration =
          '${diff.inDays} ${diff.inDays == 1 ? "day" : "days"} admitted';
    } else if (diff.inHours > 0) {
      stayDuration =
          '${diff.inHours} ${diff.inHours == 1 ? "hr" : "hrs"} admitted';
    } else {
      stayDuration = 'Admitted < 1 hr ago';
    }

    final isDaycare = admission.isDaycare == true;
    final accentColor = isDaycare
        ? const Color(0xFF8B5CF6)
        : const Color(0xFF3B82F6);
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderColor = isDark
        ? const Color(0xFF334155)
        : const Color(0xFFE2E8F0);
    final subtextColor = isDark
        ? const Color(0xFF94A3B8)
        : const Color(0xFF64748B);

    // Fetch Ward information if available
    final ward = patientCtrl.wards.firstWhereOrNull(
      (w) => admission.isOnWard(w),
    );
    final wardCode =
        ward?.code ??
        (admission.wardNumber != null && admission.wardNumber!.isNotEmpty
            ? admission.wardNumber!
            : 'Ward');
    final bedName =
        admission.bedNumber != null && admission.bedNumber!.isNotEmpty
        ? admission.bedNumber!
        : 'Unassigned';

    // Linked surgery check
    SurgeryActionOrder? surgicalRecord;
    if (Get.isRegistered<SurgeryController>()) {
      final surgeryCtrl = Get.find<SurgeryController>();
      surgicalRecord = surgeryCtrl.surgeries.firstWhereOrNull(
        (s) => s.encounterId == admission.id,
      );
    }

    // Pending lab / radiology counts
    final pendingLabs = patientCtrl.allLabRequests
        .where((r) =>
            r.encounterId == admission.id &&
            !r.isCompleted &&
            !r.isWithdrawn &&
            !isScheduledDraw(r, DateTime.now()))
        .length;
    final pendingRad = patientCtrl.allRadiologyRequests
        .where((r) => r.encounterId == admission.id && !r.isCompleted && !r.isWithdrawn)
        .length;

    // The latest vitals by when they were taken, not by where the list
    // happens to hold them.
    final latestVital = WardBoard.latestVitals(
      patientCtrl.allVitals.where((v) => v.encounterId == admission.id),
    )[admission.id];

    final procedureName =
        surgicalRecord?.operationName ??
        surgicalRecord?.preOpDiagnosis ??
        'Surgery';

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 12,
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
              // 1. Left Color Accent Bar
              Container(
                width: 6,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: isDaycare
                        ? [const Color(0xFFA855F7), const Color(0xFF7C3AED)]
                        : [const Color(0xFF3B82F6), const Color(0xFF1D4ED8)],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
              ),

              // 2. Main Card Content
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Top Row: Bed/Ward Badge + Stay Timer + Quick Action
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          // Bed & Ward Badge
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: accentColor.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: accentColor.withValues(alpha: 0.25),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  LucideIcons.bed,
                                  size: 15,
                                  color: accentColor,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '$wardCode • Bed $bedName',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: accentColor,
                                    letterSpacing: 0.2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (admission.serviceLineId != null) ...[
                            CareTeamChip(encounter: admission),
                            const SizedBox(width: 8),
                          ],
                          MaternityStatusChip(
                            patientId: admission.patientId,
                            padding: const EdgeInsets.only(right: 8),
                          ),

                          // Admission Type Badge (Inpatient vs Daycare)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              isDaycare ? 'DAYCARE' : 'INPATIENT',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.5,
                                color: isDark
                                    ? Colors.white70
                                    : const Color(0xFF475569),
                              ),
                            ),
                          ),

                          const Spacer(),

                          // Stay Duration Tag
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(
                                0xFF0D9488,
                              ).withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: const Color(
                                  0xFF0D9488,
                                ).withValues(alpha: 0.2),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  LucideIcons.clock,
                                  size: 13,
                                  color: Color(0xFF0D9488),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  stayDuration,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF0D9488),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 14),

                      // Patient Demographics Row
                      Row(
                        children: [
                          // Avatar Circle with Gender Styling
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                colors: patient.gender == Gender.female
                                    ? [
                                        const Color(0xFFEC4899),
                                        const Color(0xFFBE185D),
                                      ]
                                    : (patient.gender == Gender.male
                                          ? [
                                              const Color(0xFF3B82F6),
                                              const Color(0xFF1D4ED8),
                                            ]
                                          : [
                                              const Color(0xFF8B5CF6),
                                              const Color(0xFF6D28D9),
                                            ]),
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color:
                                      (patient.gender == Gender.female
                                              ? const Color(0xFFEC4899)
                                              : const Color(0xFF3B82F6))
                                          .withValues(alpha: 0.3),
                                  blurRadius: 8,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            child: Center(
                              child: Text(
                                patient.name.isNotEmpty
                                    ? patient.name[0].toUpperCase()
                                    : 'P',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 18,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),

                          // Patient Identity Details
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        patient.name,
                                        style: theme.textTheme.titleMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 16,
                                            ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: accentColor.withValues(
                                          alpha: 0.1,
                                        ),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        patient.gender.name.toUpperCase(),
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: accentColor,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  children: [
                                    Text(
                                      'Age: ${patient.ageString}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: subtextColor,
                                      ),
                                    ),
                                    Text(
                                      '•',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: subtextColor,
                                      ),
                                    ),
                                    Text(
                                      'ID: ${patient.nationalId}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: subtextColor,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    if (admission.icrcId != null &&
                                        admission.icrcId!.isNotEmpty) ...[
                                      Text(
                                        '•',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: subtextColor,
                                        ),
                                      ),
                                      Text(
                                        'ICRC: ${admission.icrcId}',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: Color(0xFF0D9488),
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),

                          // Action Button: View Patient Chart
                          const SizedBox(width: 12),
                          ElevatedButton.icon(
                            onPressed: () {
                              context.go(AppLinks.patient(patient.id));
                            },
                            icon: const Icon(
                              LucideIcons.fileSpreadsheet,
                              size: 15,
                            ),
                            label: const Text(
                              'Chart',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0D9488),
                              foregroundColor: Colors.white,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            icon: const Icon(LucideIcons.arrowRight, size: 18),
                            tooltip: 'Encounter Details',
                            style: IconButton.styleFrom(
                              backgroundColor: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFF1F5F9),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            onPressed: () {
                              context.go(
                                AppLinks.encounter(admission.id),
                                extra: {
                                  'patient': patient,
                                  'encounter': admission,
                                },
                              );
                            },
                          ),
                        ],
                      ),

                      const SizedBox(height: 10),
                      _WardPatientActions(admission: admission, patient: patient),

                      // Bottom Metadata Bar: Vitals, Doctor, Linked Surgery & Pending Labs
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          // Allergies, before the first dose.
                          AllergyBannerChip(patient: patient),

                          // The attending: the clinician the visit is
                          // under, not whoever opened it.
                          AppBadge(
                            key: Key('ward-attending-${admission.id}'),
                            icon: LucideIcons.userCheck,
                            label: 'Attending: ${(admission.attendingId ?? '').isEmpty ? 'not recorded' : authCtrl.getUserName(admission.attendingId, fallback: 'Unknown clinician')}',
                            color: context.colors.textMuted,
                            outlined: true,
                          ),

                          _WardConsults(encounterId: admission.id),

                          // The latest vitals, when they were taken, and
                          // red when they are past a critical limit.
                          if (latestVital == null)
                            AppBadge(
                              icon: LucideIcons.activity,
                              label: 'No vitals yet',
                              color: context.colors.warning,
                              outlined: true,
                            )
                          else
                            AppBadge(
                              key: Key('ward-vitals-${admission.id}'),
                              icon: LucideIcons.activity,
                              label: [
                                DateFormat('HH:mm').format(latestVital.timestamp),
                                if ((latestVital.bloodPressure ?? '').isNotEmpty) 'BP ${latestVital.bloodPressure}',
                                if (latestVital.heartRate != null) 'HR ${latestVital.heartRate}',
                                if (latestVital.respiratoryRate != null) 'RR ${latestVital.respiratoryRate}',
                                if (latestVital.spo2 != null) 'SpO2 ${latestVital.spo2}%',
                                if (latestVital.temperature != null) '${latestVital.temperature}°C',
                              ].join(' · '),
                              color: VitalCriticality.isCritical(latestVital)
                                  ? context.colors.danger
                                  : context.colors.success,
                            ),

                          // Linked Surgical Status
                          if (surgicalRecord != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(
                                  0xFFF59E0B,
                                ).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    LucideIcons.scissors,
                                    size: 12,
                                    color: Color(0xFFD97706),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    'Surgery: $procedureName',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFFD97706),
                                    ),
                                  ),
                                ],
                              ),
                            ),

                          OrderSignalsChips(encounterId: admission.id),
                          WardCareChips(encounterId: admission.id),

                          // Pending Lab Requests badge
                          if (pendingLabs > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(
                                  0xFF3B82F6,
                                ).withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    LucideIcons.flaskConical,
                                    size: 12,
                                    color: Color(0xFF3B82F6),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    '$pendingLabs Labs Pending',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF3B82F6),
                                    ),
                                  ),
                                ],
                              ),
                            ),

                          // Pending Radiology badge
                          if (pendingRad > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(
                                  0xFF8B5CF6,
                                ).withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    LucideIcons.scan,
                                    size: 12,
                                    color: Color(0xFF8B5CF6),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    '$pendingRad Imaging Pending',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF8B5CF6),
                                    ),
                                  ),
                                ],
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
    );
  }

  Widget _buildEmptyState(
    ThemeData theme,
    bool isDark, {
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        children: [
          Icon(icon, size: 48, color: isDark ? Colors.white38 : Colors.black26),
          const SizedBox(height: 16),
          Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.grey, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

/// The admissions booked for a ward and not yet arrived, soonest first: they
/// hold no bed until the patient comes.
class _ExpectedAdmissions extends StatelessWidget {
  final List<ClinicalService> expected;
  final Map<String, Patient> patientsById;

  const _ExpectedAdmissions({required this.expected, required this.patientsById});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: const Key('ward-expected'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Expected admissions · ${expected.length}', style: context.text.cardTitle),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final e in expected)
                ActionChip(
                  key: Key('ward-expected-${e.id}'),
                  avatar: const Icon(LucideIcons.calendarClock, size: AppDimensions.iconXs),
                  label: Text(
                    '${patientsById[e.patientId]?.name ?? 'Unknown patient'} · '
                    '${DateFormat('d MMM, HH:mm').format(WardBoard.plannedFor(e))}',
                  ),
                  // Whoever edits encounters checks the patient in, into a
                  // bed; anybody else opens the chart.
                  onPressed: Get.find<AuthController>().can(AppPermissions.editEncounter)
                      ? () => showCheckInAdmissionDialog(context, e)
                      : () => context.go(
                            AppLinks.encounter(e.id),
                            extra: {'patient': patientsById[e.patientId], 'encounter': e},
                          ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The open consults on a ward patient, from the ward's orders feed: which
/// teams have been asked to see them, and how far each has got.
class _WardConsults extends StatelessWidget {
  final String encounterId;

  const _WardConsults({required this.encounterId});

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<WardOrderSignalsController>()) return const SizedBox.shrink();
    final ctrl = Get.find<WardOrderSignalsController>();
    return Obx(() {
      final open = [
        for (final a in ctrl.actionsFor(encounterId))
          if (a is ConsultationActionOrder && isOpenConsult(a)) a,
      ];
      if (open.isEmpty) return const SizedBox.shrink();
      return Wrap(
        key: Key('ward-consults-$encounterId'),
        spacing: AppSpacing.xsPlus,
        runSpacing: AppSpacing.xs,
        children: [
          for (final c in open)
            AppBadge(
              icon: LucideIcons.messagesSquare,
              label: 'Consult: ${ConsultSpecialty.labelFor(c.specialty)}',
              color: context.colors.info,
              outlined: true,
            ),
        ],
      );
    });
  }
}

/// What may be done for a ward patient from the list, each for whoever the
/// database lets do it: record vitals (record_vitals), move the bed
/// (edit_encounter, move_bed), and discharge - the one way there is,
/// carrying out the disposition order or ordering it first.
class _WardPatientActions extends StatelessWidget {
  final ClinicalService admission;
  final Patient patient;

  const _WardPatientActions({required this.admission, required this.patient});

  @override
  Widget build(BuildContext context) {
    final auth = Get.find<AuthController>();
    final mayDischarge = auth.can(AppPermissions.createClinicalPlan) ||
        auth.can(AppPermissions.nursingCarePlans) ||
        auth.can(AppPermissions.closeEncounter);
    return Wrap(
      key: Key('ward-actions-${admission.id}'),
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xs,
      children: [
        if (auth.can(AppPermissions.recordVitals))
          TextButton.icon(
            key: Key('ward-action-vitals-${admission.id}'),
            icon: const Icon(LucideIcons.activity, size: AppDimensions.iconXs),
            label: const Text('Record vitals'),
            onPressed: () => context.go(
              AppLinks.encounterVitals(admission.id),
              extra: {'patient': patient, 'encounter': admission},
            ),
          ),
        if (auth.can(AppPermissions.editEncounter))
          TextButton.icon(
            key: Key('ward-action-move-${admission.id}'),
            icon: const Icon(LucideIcons.arrowLeftRight, size: AppDimensions.iconXs),
            label: const Text('Move bed'),
            onPressed: () => showMoveBedDialog(context, admission),
          ),
        if (mayDischarge)
          TextButton.icon(
            key: Key('ward-action-discharge-${admission.id}'),
            icon: const Icon(LucideIcons.doorOpen, size: AppDimensions.iconXs),
            label: const Text('Discharge'),
            onPressed: () => DischargeEncounterDialog.begin(context, encounter: admission, patient: patient),
          ),
      ],
    );
  }
}

/// The ward's doses due now or overdue and not yet charted, soonest first.
/// A dose is given from the patient's medication chart, which asks every
/// question a dose needs - the hold, the allergy record, the PRN limits.
class _WardDosesDue extends StatelessWidget {
  final List<({ClinicalService adm, MedicationChartSlot slot})> due;
  final Map<String, Patient> patientsById;
  final Duration? offset;

  const _WardDosesDue({required this.due, required this.patientsById, required this.offset});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final mayGive = Get.find<AuthController>().can(AppPermissions.administerMedication);
    final overdue = due.where((d) => d.slot.isOverdue).length;
    return AppCard(
      key: const Key('ward-doses-due'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(LucideIcons.pill, size: AppDimensions.iconSm, color: colors.accent),
              Text('Doses due', style: context.text.cardTitle),
              AppBadge(
                label: due.isEmpty ? 'None due now' : '${due.length} due${overdue > 0 ? ', $overdue overdue' : ''}',
                color: overdue > 0 ? colors.danger : (due.isEmpty ? colors.success : colors.warning),
              ),
            ],
          ),
          for (final d in due) ...[
            const SizedBox(height: AppSpacing.sm),
            AppInset(
              key: Key('ward-dose-${d.slot.occurrence.id}'),
              child: Wrap(
                spacing: AppSpacing.md,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        DateFormat('HH:mm').format(onHospitalClock(d.slot.scheduledTime, offset)),
                        style: context.text.cardTitle,
                      ),
                      AppBadge(
                        label: d.slot.isOverdue ? 'Overdue' : 'Due',
                        color: d.slot.isOverdue ? colors.danger : colors.warning,
                      ),
                      Text(
                        '${d.slot.order.medicationName} ${d.slot.occurrence.dose} ${d.slot.occurrence.doseUnit} '
                        '${d.slot.occurrence.route}',
                        style: context.text.body.copyWith(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        '${patientsById[d.adm.patientId]?.name ?? 'Unknown patient'}'
                        '${switch (WardBoard.normaliseBed(d.adm.bedNumber)) {
                          null => '',
                          WardBoard.overflow => ' · Overflow',
                          final bed => ' · Bed $bed',
                        }}',
                        style: context.text.caption,
                      ),
                    ],
                  ),
                  if (mayGive)
                    TextButton.icon(
                      key: Key('ward-give-${d.slot.occurrence.id}'),
                      icon: const Icon(LucideIcons.pill, size: AppDimensions.iconXs),
                      label: const Text('Give'),
                      onPressed: () => context.go(
                        AppLinks.encounter(d.adm.id, tab: EncounterTab.medications),
                        extra: {'patient': patientsById[d.adm.patientId], 'encounter': d.adm},
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
