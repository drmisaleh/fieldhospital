import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/surface_layout.dart';
import '../../workspace/widget_surface/models/surface_widget.dart';
import '../controllers/dashboard_controller.dart';
import 'dashboard_metric_cards.dart';

/// What the dashboard home hands its widgets.
///
/// Only the controller: unlike the encounter chart, this surface has no patient,
/// no encounter and nothing per-record — which is part of why it is worth having
/// as the second surface. A framework that only fits one payload shape is not a
/// framework.
class DashboardHomeArgs {
  final DashboardController dashCtrl;

  const DashboardHomeArgs({required this.dashCtrl});
}

/// The dashboard home's widget set.
///
/// This surface exists to check the claim made in §3.3: that adding one is a
/// registry file and one line in [SurfaceRegistries], with **no change under
/// `widget_surface/`**. If anything in the core had to move to accommodate this,
/// the core was wrong.
class DashboardHomeWidgets extends SurfaceRegistry<DashboardHomeArgs> {
  static final DashboardHomeWidgets instance = DashboardHomeWidgets._();

  DashboardHomeWidgets._();

  @override
  String get surfaceKey => 'dashboard_home';

  @override
  String get displayName => 'Dashboard';

  @override
  late final List<SurfaceWidget<DashboardHomeArgs>> widgets = [
    _daily(
      id: 'opd_visits_today',
      title: 'OPD Visits',
      icon: LucideIcons.stethoscope,
      colour: const Color(0xFF0D9488),
      permission: AppPermissions.accessOpdPortal,
      suitsRoles: const {'doctor', 'nurse'},
      value: (a) => a.dashCtrl.opdVisitsTodayCount.toString(),
      subtitle: (a) => 'Logged since 8 AM',
    ),
    _daily(
      id: 'er_visits_today',
      title: 'ER Visits',
      icon: LucideIcons.activity,
      colour: const Color(0xFFEF4444),
      permission: AppPermissions.accessErPortal,
      suitsRoles: const {'doctor', 'nurse'},
      value: (a) => a.dashCtrl.erVisitsTodayCount.toString(),
      subtitle: (a) => 'Logged since 8 AM',
    ),
    _daily(
      id: 'daycare_today',
      title: 'Daycare Admissions',
      icon: LucideIcons.scissors,
      colour: const Color(0xFF8B5CF6),
      permission: AppPermissions.accessOtPortal,
      suitsRoles: const {'surgeon', 'anesthetist'},
      value: (a) => '${a.dashCtrl.daycareAdmissionsTodayCount} Admitted',
      subtitle: (a) =>
          '${a.dashCtrl.scheduledDaycareTodayCount} Scheduled today',
    ),
    SurfaceWidget<DashboardHomeArgs>(
      id: 'inpatient_movements',
      title: 'Inpatient Movements',
      subtitle: 'Admissions and discharges, today against yesterday',
      icon: LucideIcons.hotel,
      permission: AppPermissions.accessInpatientPortal,
      suitsRoles: const {'nurse', 'doctor'},
      defaultColSpan: 3,
      minColSpan: 3,
      defaultRowSpan: 4,
      // Written for GridView.count's fixed aspect ratio: it uses Expanded, and
      // needs a height rather than a minimum.
      clampToRowSpan: true,
      build: (context, a) => buildDashboardInpatientMovementsCard(
        context,
        newAdmissionsToday: a.dashCtrl.newAdmissionsTodayCount,
        newAdmissionsYesterday: a.dashCtrl.newAdmissionsYesterdayCount,
        dischargesToday: a.dashCtrl.dischargesTodayCount,
        dischargesYesterday: a.dashCtrl.dischargesYesterdayCount,
      ),
    ),
    _monthly(
      id: 'opd_visits_month',
      title: 'Monthly OPD Visits',
      icon: LucideIcons.stethoscope,
      colour: const Color(0xFF0D9488),
      permission: AppPermissions.accessOpdPortal,
      value: (a) => a.dashCtrl.opdVisitsMonthCount.toString(),
    ),
    _monthly(
      id: 'er_visits_month',
      title: 'Monthly ER Visits',
      icon: LucideIcons.activity,
      colour: const Color(0xFFEF4444),
      permission: AppPermissions.accessErPortal,
      value: (a) => a.dashCtrl.erVisitsMonthCount.toString(),
    ),
    _monthly(
      id: 'admissions_month',
      title: 'Monthly Admissions',
      icon: LucideIcons.hotel,
      colour: const Color(0xFF3B82F6),
      permission: AppPermissions.accessInpatientPortal,
      value: (a) => a.dashCtrl.admissionsMonthCount.toString(),
    ),
  ];

  /// A daily stat tile. Three columns of twelve, so four fit across a desktop —
  /// the same four-up row the hardcoded `GridView.count` produced.
  static SurfaceWidget<DashboardHomeArgs> _daily({
    required String id,
    required String title,
    required IconData icon,
    required Color colour,
    required String permission,
    required Set<String> suitsRoles,
    required String Function(DashboardHomeArgs) value,
    required String Function(DashboardHomeArgs) subtitle,
  }) =>
      SurfaceWidget<DashboardHomeArgs>(
        id: id,
        title: title,
        subtitle: 'Count for the current hospital day',
        icon: icon,
        permission: permission,
        suitsRoles: suitsRoles,
        defaultColSpan: 3,
        minColSpan: 2,
        defaultRowSpan: 4,
        // spaceBetween pushes the value to the bottom of the tile, which needs a
        // height to push against.
        clampToRowSpan: true,
        build: (context, a) => buildDashboardDailyStatCard(
          context,
          title: title,
          value: value(a),
          icon: icon,
          color: colour,
          subtitle: subtitle(a),
        ),
      );

  /// A monthly total. Four columns, so three fit across — again matching the
  /// three-up row it replaces.
  static SurfaceWidget<DashboardHomeArgs> _monthly({
    required String id,
    required String title,
    required IconData icon,
    required Color colour,
    required String permission,
    required String Function(DashboardHomeArgs) value,
  }) =>
      SurfaceWidget<DashboardHomeArgs>(
        id: id,
        title: title,
        subtitle: 'Cumulative total for the month',
        icon: icon,
        permission: permission,
        defaultColSpan: 4,
        minColSpan: 3,
        defaultRowSpan: 2,
        clampToRowSpan: true,
        build: (context, a) => buildDashboardMonthlyCard(
          context,
          title: title,
          value: value(a),
          icon: icon,
          color: colour,
        ),
      );

  late final Map<String, SurfaceWidget<DashboardHomeArgs>> _byId = {
    for (final w in widgets) w.id: w,
  };

  @override
  SurfaceWidget<DashboardHomeArgs>? byId(String id) => _byId[id];

  /// The order and sizes the dashboard had before it was customisable: four
  /// daily tiles across, then three monthly totals across.
  ///
  /// Nothing here is pinned or non-removable. That is the difference from the
  /// encounter chart worth noticing — a clinician hiding a monthly OPD total
  /// loses a number they can go and look up, not an allergy.
  @override
  late final List<SurfacePlacement> universalDefault = const [
    SurfacePlacement(widgetId: 'opd_visits_today', colSpan: 3, rowSpan: 4),
    SurfacePlacement(widgetId: 'er_visits_today', colSpan: 3, rowSpan: 4),
    SurfacePlacement(widgetId: 'daycare_today', colSpan: 3, rowSpan: 4),
    SurfacePlacement(widgetId: 'inpatient_movements', colSpan: 3, rowSpan: 4),
    SurfacePlacement(widgetId: 'opd_visits_month', colSpan: 4, rowSpan: 2),
    SurfacePlacement(widgetId: 'er_visits_month', colSpan: 4, rowSpan: 2),
    SurfacePlacement(widgetId: 'admissions_month', colSpan: 4, rowSpan: 2),
  ];

  @override
  late final Map<String, List<SurfacePlacement>> roleDefaults = const {
    // A ward nurse is looking at movements and at who has arrived, not at the
    // month's cumulative totals.
    'nurse': [
      SurfacePlacement(widgetId: 'inpatient_movements', colSpan: 6, rowSpan: 4),
      SurfacePlacement(widgetId: 'er_visits_today', colSpan: 3, rowSpan: 4),
      SurfacePlacement(widgetId: 'opd_visits_today', colSpan: 3, rowSpan: 4),
      SurfacePlacement(widgetId: 'daycare_today', colSpan: 4, rowSpan: 4),
      SurfacePlacement(widgetId: 'admissions_month', colSpan: 4, rowSpan: 2),
      SurfacePlacement(widgetId: 'opd_visits_month', colSpan: 4, rowSpan: 2),
      SurfacePlacement(widgetId: 'er_visits_month', colSpan: 4, rowSpan: 2),
    ],
    // Theatre work first.
    'surgeon': [
      SurfacePlacement(widgetId: 'daycare_today', colSpan: 6, rowSpan: 4),
      SurfacePlacement(widgetId: 'inpatient_movements', colSpan: 6, rowSpan: 4),
      SurfacePlacement(widgetId: 'er_visits_today', colSpan: 3, rowSpan: 4),
      SurfacePlacement(widgetId: 'opd_visits_today', colSpan: 3, rowSpan: 4),
      SurfacePlacement(widgetId: 'admissions_month', colSpan: 4, rowSpan: 2),
      SurfacePlacement(widgetId: 'opd_visits_month', colSpan: 4, rowSpan: 2),
      SurfacePlacement(widgetId: 'er_visits_month', colSpan: 4, rowSpan: 2),
    ],
  };
}
