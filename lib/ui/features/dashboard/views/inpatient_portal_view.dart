import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:go_router/go_router.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../controllers/dashboard_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../patient/widgets/encounter/consulting_teams.dart';
import '../../patient/widgets/checkpoint_forms/care_prompts_due_chip.dart';
import '../../surgery/controllers/surgery_controller.dart';
import '../../../../data/models/ward.dart';
import '../../../../data/models/ward_board.dart';
import '../../../../data/services/database_service.dart';
import '../../../../data/models/standing_order_schedule.dart' show DueState;
import '../../../../data/models/clinical_value_interpretation.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/checkpoint_form.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../app/routes/app_routes.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../../../app/routes/app_links.dart';
import '../widgets/ward_stock_card.dart';
import '../widgets/move_bed_dialog.dart';
import '../../../../data/models/order_signals.dart';
import '../widgets/ward_handover_print.dart';
import '../../patient/widgets/discharge_encounter_dialog.dart';
import '../widgets/care_unit_config_panels.dart';
import '../../patient/widgets/maternity/maternity_views.dart';
import '../../../../data/models/app_permissions.dart';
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
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';

part 'inpatient_portal/bed_matrix.dart';
part 'inpatient_portal/census.dart';
part 'inpatient_portal/handover.dart';
part 'inpatient_portal/header.dart';
part 'inpatient_portal/patient_list.dart';
part 'inpatient_portal/station.dart';
part 'inpatient_portal/tasks.dart';

class InpatientPortalTab extends StatefulWidget {
  const InpatientPortalTab({super.key});

  @override
  State<InpatientPortalTab> createState() => _InpatientPortalTabState();
}

enum WardStationTab { bedMatrix, tasksAndMar, wardStock, handover }

class _InpatientPortalTabState extends State<InpatientPortalTab> with RemembersPortalView {
  final PatientController patientCtrl = Get.find<PatientController>();
  final DashboardController dashCtrl = Get.find<DashboardController>();
  final AuthController authCtrl = Get.find<AuthController>();

  String? selectedWardId;
  bool isAllWardsMode = false;
  String? _lineFilter; // null = all, 'general' = wards of no service line
  bool isBedGridView = true;
  WardStationTab _currentWardTab = WardStationTab.bedMatrix;
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  bool _urlSynced = false;

  /// The board's clock: what is due moves on each minute.
  DateTime _now = DateTime.now();
  Timer? _tick;

  /// The hospital's UTC offset (hospital_settings.time_zone), for times
  /// shown on its clock; until read, the device's stands in.
  Duration? _offset;

  /// Overridden, unannotated, so the portal's parts - extensions on this
  /// State - may call it, as the plan form's do.
  @override
  void setState(VoidCallback fn) => super.setState(fn);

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
    _loadShiftWards();
    // New results, new orders and overdue obs on each card.
    WardOrderSignalsController.retain();
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
      // A shift changes every few hours; its wards are read again on the
      // quarter hour.
      if (_now.minute % 15 == 0) _loadShiftWards();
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
    super.dispose();
  }

  /// The wards of the user's shifts covering now (my_current_ward_ids):
  /// read from the database, not from whichever shift the roster screen
  /// last showed, nor from past and future shifts alike.
  Set<String> _shiftWardIds = const {};

  Future<void> _loadShiftWards() async {
    try {
      final ids = await Get.find<DatabaseService>().getMyCurrentWardIds();
      if (mounted) setState(() => _shiftWardIds = ids.toSet());
    } catch (_) {
      // The wards on the user's profile stand.
    }
  }

  List<Ward> _getAccessibleWards(List<Ward> allWards, bool canViewAll) {
    if (canViewAll) {
      return allWards;
    }
    final user = authCtrl.user.value;
    final assignedIds = <String>{...?user?.assignedWardIds, ..._shiftWardIds};
    return allWards.where((w) => assignedIds.contains(w.id)).toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Obx(() {
      final user = authCtrl.user.value;
      final canViewAll = authCtrl.can(AppPermissions.viewAllWards) || (user?.isAdmin ?? false);
      final allWards = patientCtrl.wards;
      // Active wards only, of the service line when the board is narrowed
      // to one (WardBoard.wardsOnBoard).
      final accessibleWards = WardBoard.wardsOnBoard(_getAccessibleWards(allWards, canViewAll), lineId: _lineFilter);

      // Resolve effective ward selection purely without mutating state inside Obx
      final effectiveAllWardsMode = canViewAll && isAllWardsMode;
      final effectiveWardId =
          (!effectiveAllWardsMode && (selectedWardId == null || !accessibleWards.any((w) => w.id == selectedWardId)))
          ? (accessibleWards.isNotEmpty ? accessibleWards.first.id : null)
          : selectedWardId;

      // The patients in a bed (WardBoard.inBed): not an admission closed,
      // opened in error, missed or booked for later. The search narrows
      // what is listed below, never what is counted.
      final encounters = dashCtrl.allEncounters.toList();
      final patientsById = patientCtrl.patientsById;
      final allActiveAdmissions = encounters.where(WardBoard.inBed).toList();
      bool listed(ClinicalService e) => WardBoard.matches(e, patientsById[e.patientId], _searchQuery);

      final selectedWard = accessibleWards.firstWhereOrNull((w) => w.id == effectiveWardId);

      final wardAdmissions = selectedWard != null ? WardBoard.inWard(encounters, selectedWard) : <ClinicalService>[];

      // The patient list is a lazy sliver under the station; everything
      // above it scrolls with it.
      final listSliver =
          !effectiveAllWardsMode &&
          selectedWard != null &&
          _currentWardTab == WardStationTab.bedMatrix &&
          !isBedGridView;

      return LayoutBuilder(
        builder: (context, constraints) {
          final pad = AppInsets.pageFor(constraints.maxWidth);
          return CustomScrollView(
            controller: rememberedScroll('page'),
            slivers: [
              SliverPadding(
                padding: pad.copyWith(bottom: listSliver ? 0 : null),
                sliver: SliverList.list(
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
                    // Every ward of the line, not only those this user is assigned
                    // to: a patient on the line's other ward is not an outlier.
                    _buildOutlierStrip(isDark, WardBoard.wardsOnBoard(allWards, lineId: _lineFilter)),
                    if (patientCtrl.serviceLineById(_lineFilter) case final line?) LineConsults(line: line),
                    // A maternity line's view leads with who is in labour.
                    if (patientCtrl.serviceLineById(_lineFilter)?.usesMaternityRecords == true) ...[
                      const SizedBox(height: 12),
                      const LabourBoard(),
                    ],
                    const SizedBox(height: 24),

                    if (allWards.isEmpty) ...[
                      AppEmptyState.card(
                        icon: LucideIcons.hotel,
                        title: 'No Wards Configured',
                        message: 'Admins can configure inpatient wards and bed capacities in Settings.',
                      ),
                    ] else if (!canViewAll && accessibleWards.isEmpty) ...[
                      AppEmptyState.card(
                        icon: LucideIcons.shieldAlert,
                        title: 'No Ward Assigned',
                        message:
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
              ),
              if (listSliver)
                SliverPadding(
                  padding: pad.copyWith(top: 0),
                  sliver: _patientListSliver(wardAdmissions.where(listed).toList()),
                ),
            ],
          );
        },
      );
    });
  }

  // -------------------------------------------------------------
  // TAB 3: WARD STOCK (Dedicated Requisition & Inventory Card)
  // -------------------------------------------------------------
  // The card says what the shelf is for; the banner over it used to promise
  // par levels, which the ward's stock does not have.
  Widget _buildWardStockTab(ThemeData theme, bool isDark, Ward ward) => WardStockCard(ward: ward);
}

/// A row of stat cards, one height, on a wide screen; stacked on a phone or
/// at a large text size, where three across would cut their figures.
class _StatTiles extends StatelessWidget {
  final List<Widget> tiles;

  const _StatTiles({required this.tiles});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth / AppDimensions.textFactor(context) < 180.0 * tiles.length) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < tiles.length; i++) ...[if (i > 0) const SizedBox(height: AppSpacing.sm), tiles[i]],
          ],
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
    },
  );
}
