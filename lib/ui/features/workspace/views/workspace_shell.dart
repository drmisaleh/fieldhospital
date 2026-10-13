import 'package:flutter/material.dart';
import '../../../../app/theme/app_theme.dart';
import 'package:go_router/go_router.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/routes/app_routes.dart';
import '../../../../data/services/facility_identity.dart';
import '../../../../data/models/app_permissions.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../auth/widgets/degraded_access_banner.dart';
import '../../common/widgets/live_data_banner.dart';
import '../../auth/widgets/sign_out.dart';
import '../../auth/widgets/switch_user_panel.dart';
import '../../common/command_palette/command_palette.dart';
import '../../dashboard/controllers/dashboard_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../notifications/widgets/critical_alert_host.dart';
import '../controllers/tabs_controller.dart';
import '../widgets/patient_scope.dart';
import '../widgets/tab_strip.dart';
import '../models/workspace_portal.dart';
import '../models/workspace_tab.dart';
import '../../../widgets/authorized.dart';
import '../../../widgets/attachment_section.dart';
import '../../mci/widgets/mci_banner.dart';
import '../../mci/controllers/mci_controller.dart';

/// Persistent application chrome: the sidebar and the patient tab strip.
///
/// There was a third piece, a workspace header carrying the greeting, the
/// command palette trigger and Schedule Visit, shown only on dashboard
/// sections. It is gone: the palette and the mobile menu button live in the
/// tab strip, which renders everywhere, and Schedule Visit belongs to the ER
/// and OPD portals that use it. One chrome row on every route, rather than
/// two that had to be chosen between.
///
/// This chrome used to be rebuilt from scratch by `DashboardView` on every
/// navigation. Hosting it in a `ShellRoute` instead keeps a single instance
/// alive across route changes, which is what lets tab state outlive navigation.
/// See `docs/patient-tabs-design.md`.
/// Service lines whose portals the sidebar is showing, besides the one in
/// view. Kept while the app runs, so a line opened stays open.
final RxSet<String> _openServiceLines = <String>{}.obs;

class WorkspaceShell extends StatelessWidget {
  /// The current router location, used to derive sidebar selection. Replaces
  /// the `routeIndex` that each `DashboardView` factory used to pass down.
  final String location;

  /// What the router carried with [location] (`GoRouterState.extra`). The
  /// tab keeps it, so coming back rebuilds a form that depends on it.
  final Object? extra;

  final Widget child;

  const WorkspaceShell({super.key, required this.location, this.extra, required this.child});

  /// Locations that render a dashboard section, and so carry sidebar + header.
  static const Map<String, int> _sectionIndexByLocation = {
    Routes.DASHBOARD: 0,
    Routes.PATIENTS: 1,
    Routes.OPD_PORTAL: 2,
    Routes.ER_PORTAL: 3,
    Routes.OT_PORTAL: 4,
    Routes.INPATIENT_PORTAL: 5,
    Routes.SETTINGS: 6,
    Routes.LAB_PORTAL: 7,
    Routes.RADIOLOGY_PORTAL: 8,
    Routes.USER_MANAGEMENT: 9,
    Routes.ROSTER: 10,
    Routes.ROSTER_CONFIG: 11,
    Routes.PHARMACY_PORTAL: 12,
    Routes.PATHWAYS_PORTAL: 13,
    Routes.BLOOD_BANK: 14,
    Routes.MCI_PORTAL: 15,
    Routes.PHYSIO_PORTAL: 16,
    Routes.MHPSS_PORTAL: 17,
    Routes.RESULTS_INBOX: 18,
    Routes.UNIDENTIFIED: 19,
  };

  /// Sidebar index for a location, or null when the location is not a
  /// dashboard section. Replaces the `routeIndex` DashboardView used to pass.
  static int? sectionIndexForLocation(String location) =>
      _sectionIndexByLocation[Uri.parse(location).path];

  int? get _sectionIndex => sectionIndexForLocation(location);

  /// The service line the location is scoped to by `?line=`, when that names
  /// a configured line; null for a general view.
  String? get _lineId {
    final line = Uri.parse(location).queryParameters['line'];
    if (line == null || !Get.isRegistered<PatientController>()) return null;
    return Get.find<PatientController>().serviceLineById(line)?.id;
  }

  @override
  Widget build(BuildContext context) {
    final dashCtrl = Get.isRegistered<DashboardController>()
        ? Get.find<DashboardController>()
        : Get.put(DashboardController(), permanent: true);
    final tabsCtrl = Get.find<TabsController>();
    final authCtrl = Get.find<AuthController>();

    // Tabs are derived from the location the router settled on. Deferred to a
    // post-frame callback because reconciling them mutates observable state,
    // which must not happen during build.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => tabsCtrl.syncLocation(location, extra: extra),
    );

    // Deliberately MediaQuery rather than a LayoutBuilder. The strip mutates
    // the tab list while it is being dragged, and doing that inside a
    // LayoutBuilder subtree re-dirties it during its own layout pass —
    // "A RenderLayoutBuilder was mutated in RenderLayoutBuilder.performLayout".
    // It also makes this agree with the drawer breakpoint below, which always
    // read the window: layout constraints and window size can disagree once a
    // drawer or safe area is in play.
    final isTablet = MediaQuery.sizeOf(context).width > 768;

    final workspace = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const MciBanner(),
        // Below the MCI banner on purpose: a session short of permissions or
        // names is a degraded chart, not an emergency, and must never push a
        // declared incident off the top of the screen.
        const DegradedAccessBanner(),
        // A live feed that failed and is reconnecting: what is on screen may
        // be out of date (LiveFeeds).
        const LiveDataBanner(),
        TabStrip(
          showMenuButton: !isTablet,
          showCommandPalette: true,
        ),
        Expanded(child: _scoped(tabsCtrl, child)),
      ],
    );

    return Scaffold(
      resizeToAvoidBottomInset: false,
      drawer: isTablet
          ? null
          : Drawer(child: _buildSidebar(context, authCtrl, false, isDrawer: true)),
      body: CriticalAlertHost(
        child: CommandPaletteShortcutScope(
          child: isTablet
              // Desktop/Tablet: persistent sidebar beside the workspace.
              ? Obx(() {
                  final isCollapsed = dashCtrl.isSidebarCollapsed.value;
                  return Row(
                    children: [
                      _buildSidebar(context, authCtrl, isCollapsed),
                      Expanded(child: workspace),
                    ],
                  );
                })
              // Mobile: the sidebar lives in the drawer.
              : workspace,
        ),
      ),
      extendBodyBehindAppBar: true,
      extendBody: true,
    );
  }

  /// The permission a location needs because it opens a patient's record, or
  /// null when it names no patient or encounter.
  ///
  /// Asked here, once, rather than route by route: the route table spells a
  /// chart a dozen ways (`/patients/:id`, `/encounters/:id/:tab`, the MCI
  /// chart, the vitals and plan forms under an encounter), and a gate on each
  /// would be one forgotten route away from a hole. Every one of them is
  /// already parsed into a [LocationSubject] for the tab strip. Record kinds
  /// (a lab request, a dossier) are not charts and keep their own gates.
  static String? chartPermissionFor(String location) {
    final subject = LocationSubject.parse(location);
    return subject.kind.isChart && !subject.isEmpty
        ? AppPermissions.viewPatientChart
        : null;
  }

  Widget _scoped(TabsController tabsCtrl, Widget content) {
    final required = chartPermissionFor(location);
    final scoped = _patientScoped(tabsCtrl, content);
    // Outside the patient scope, so a refused chart never builds it.
    return required == null
        ? scoped
        : Authorized.page(permission: required, child: scoped);
  }

  /// Wrap the routed screen in the chart it belongs to, so widgets inside can
  /// reach that patient's session with `PatientScope.of(context)` instead of
  /// the shims, which resolve to whichever chart is focused.
  ///
  /// Wrapped in Obx because a chart opened on an encounter learns its patient
  /// only once the encounter list loads.
  Widget _patientScoped(TabsController tabsCtrl, Widget content) {
    return Obx(() {
      // Reads only the published scope, which TabsController writes outside
      // build. Nothing about tab order or count reaches the page, so dragging
      // a tab cannot rebuild it mid-layout.
      final patientId = tabsCtrl.scopeFor(location);
      if (patientId == null) return content;
      return PatientScope(patientId: patientId, child: content);
    });
  }

  Widget _buildSidebar(
    BuildContext context,
    AuthController authCtrl,
    bool isCollapsed, {
    bool isDrawer = false,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final dashCtrl = Get.find<DashboardController>();

    // Wider with larger text, so the section labels stay readable rather
    // than ellipsised: +100 at 200%. The collapsed rail shows icons only.
    final textGrowth = (AppDimensions.textFactor(context) - 1) * 100;
    return Container(
      width: isCollapsed
          ? AppDimensions.sidebarCollapsedWidth
          : (isDrawer ? AppDimensions.drawerWidth : AppDimensions.sidebarWidth) + textGrowth,
      height: double.infinity,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFF1E293B),
        border: Border(
          right: BorderSide(
            color: isDark ? const Color(0xFF1E293B) : Colors.white10,
          ),
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Sidebar Brand Header
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: isCollapsed ? 12.0 : 16.0,
                vertical: 16.0,
              ),
              child: Row(
                mainAxisAlignment: isCollapsed
                    ? MainAxisAlignment.center
                    : MainAxisAlignment.spaceBetween,
                children: [
                  if (!isCollapsed)
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(7),
                            decoration: BoxDecoration(
                              color: const Color(0xFF14B8A6).withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0xFF14B8A6).withValues(alpha: 0.3),
                                width: 1,
                              ),
                            ),
                            child: const Icon(
                              LucideIcons.heartPulse,
                              color: Color(0xFF14B8A6),
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Obx(() => Text(
                                      FacilityIdentity.instance.name.value,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 15,
                                        fontWeight: FontWeight.bold,
                                        letterSpacing: 0.2,
                                      ),
                                    )),
                                Row(
                                  children: [
                                    Container(
                                      width: 6,
                                      height: 6,
                                      decoration: const BoxDecoration(
                                        color: Color(0xFF10B981),
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    const Flexible(
                                      child: Text(
                                        'FIELD UNIT • ACTIVE',
                                        style: TextStyle(
                                          color: Colors.white38,
                                          fontSize: 9,
                                          fontWeight: FontWeight.w600,
                                          letterSpacing: 0.8,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (!isDrawer)
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: IconButton(
                        constraints: const BoxConstraints(),
                        padding: const EdgeInsets.all(6),
                        tooltip: isCollapsed ? 'Expand sidebar' : 'Collapse sidebar',
                        icon: Icon(
                          isCollapsed
                              ? LucideIcons.chevronRight
                              : LucideIcons.chevronLeft,
                          color: Colors.white70,
                          size: 16,
                        ),
                        onPressed: dashCtrl.toggleSidebar,
                      ),
                    )
                  else
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: IconButton(
                        constraints: const BoxConstraints(),
                        padding: const EdgeInsets.all(6),
                        tooltip: 'Close menu',
                        icon: const Icon(
                          LucideIcons.x,
                          color: Colors.white70,
                          size: 16,
                        ),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                ],
              ),
            ),
            const Divider(color: Colors.white10, height: 1),

            // Sidebar Categorized Items
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [
                  // --- SECTION 1: CLINICAL CARE ---
                  _buildCategoryHeader('Clinical Care', isCollapsed),
                  _sidebarItem(
                    context,
                    0,
                    LucideIcons.layoutDashboard,
                    'Metrics & Overview',
                    isCollapsed,
                    isDrawer: isDrawer,
                  ),
                  if (authCtrl.can(AppPermissions.accessPatientDirectory))
                    _sidebarItem(
                      context,
                      1,
                      LucideIcons.users,
                      'Patient Directory',
                      isCollapsed,
                      isDrawer: isDrawer,
                    ),
                  if (authCtrl.can(AppPermissions.accessPatientDirectory))
                    _sidebarItem(
                      context,
                      19,
                      LucideIcons.userX,
                      'Unidentified Patients',
                      isCollapsed,
                      isDrawer: isDrawer,
                    ),
                  if (authCtrl.can(AppPermissions.accessOpdPortal))
                    _sidebarItem(
                      context,
                      2,
                      WorkspacePortal.opd.icon,
                      WorkspacePortal.opd.label,
                      isCollapsed,
                      isDrawer: isDrawer,
                    ),
                  if (authCtrl.can(AppPermissions.accessErPortal)) ...[
                    _sidebarItem(
                      context,
                      3,
                      WorkspacePortal.er.icon,
                      WorkspacePortal.er.label,
                      isCollapsed,
                      isDrawer: isDrawer,
                    ),
                    Obx(() {
                      final mciCtrl = Get.isRegistered<MciController>()
                          ? Get.find<MciController>()
                          : null;
                      final isMciActive = mciCtrl?.isMciActive ?? false;
                      final canDeclare = authCtrl.can(AppPermissions.declareMci);
                      if (!isMciActive && !canDeclare) {
                        return const SizedBox.shrink();
                      }
                      return _sidebarItem(
                        context,
                        15,
                        isMciActive ? LucideIcons.triangleAlert : LucideIcons.shieldAlert,
                        isMciActive ? 'MCI ACTIVE' : 'Mass Casualty (MCI)',
                        isCollapsed,
                        isDrawer: isDrawer,
                        accent: isMciActive ? const Color(0xFFDC2626) : null,
                      );
                    }),
                  ],
                  if (authCtrl.can(AppPermissions.accessOtPortal))
                    _sidebarItem(
                      context,
                      4,
                      WorkspacePortal.ot.icon,
                      WorkspacePortal.ot.label,
                      isCollapsed,
                      isDrawer: isDrawer,
                    ),
                  if (authCtrl.can(AppPermissions.accessInpatientPortal))
                    _sidebarItem(
                      context,
                      5,
                      WorkspacePortal.inpatient.icon,
                      WorkspacePortal.inpatient.label,
                      isCollapsed,
                      isDrawer: isDrawer,
                    ),
                  if (authCtrl.can(AppPermissions.createClinicalPlan))
                    _sidebarItem(
                      context,
                      18,
                      LucideIcons.inbox,
                      'Inbox',
                      isCollapsed,
                      isDrawer: isDrawer,
                    ),
                  if (authCtrl.can(AppPermissions.accessInpatientPortal))
                    _sidebarItem(
                      context,
                      13,
                      WorkspacePortal.pathways.icon,
                      WorkspacePortal.pathways.label,
                      isCollapsed,
                      isDrawer: isDrawer,
                    ),
                  if (authCtrl.can(AppPermissions.accessPhysioPortal))
                    _sidebarItem(
                      context,
                      16,
                      WorkspacePortal.physio.icon,
                      WorkspacePortal.physio.label,
                      isCollapsed,
                      isDrawer: isDrawer,
                    ),
                  if (authCtrl.can(AppPermissions.accessMhpssPortal))
                    _sidebarItem(
                      context,
                      17,
                      WorkspacePortal.mhpss.icon,
                      WorkspacePortal.mhpss.label,
                      isCollapsed,
                      isDrawer: isDrawer,
                    ),

                  // --- SERVICE LINES (e.g. Maternity), from configuration ---
                  // Obx: a line opened or closed redraws its entries.
                  Obx(() {
                    // Read here, so the Obx has something to watch even
                    // before any service line has loaded.
                    _openServiceLines.length;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: _buildServiceLineSections(
                        context,
                        authCtrl,
                        isCollapsed,
                        isDrawer,
                      ),
                    );
                  }),

                  // --- SECTION 2: DIAGNOSTICS & PHARMACY ---
                  if (authCtrl.can(AppPermissions.accessLabPortal) ||
                      WorkspacePortal.radiology.openableBy(authCtrl.can) ||
                      authCtrl.can(AppPermissions.accessPharmacyPortal) ||
                      authCtrl.can(AppPermissions.accessBloodBank)) ...[
                    _buildCategoryHeader('Diagnostics & Meds', isCollapsed),
                    if (authCtrl.can(AppPermissions.accessLabPortal))
                      _sidebarItem(
                        context,
                        7,
                        WorkspacePortal.lab.icon,
                        WorkspacePortal.lab.label,
                        isCollapsed,
                        isDrawer: isDrawer,
                      ),
                    if (WorkspacePortal.radiology.openableBy(authCtrl.can))
                      _sidebarItem(
                        context,
                        8,
                        WorkspacePortal.radiology.icon,
                        WorkspacePortal.radiology.label,
                        isCollapsed,
                        isDrawer: isDrawer,
                      ),
                    if (authCtrl.can(AppPermissions.accessPharmacyPortal))
                      _sidebarItem(
                        context,
                        12,
                        WorkspacePortal.pharmacy.icon,
                        WorkspacePortal.pharmacy.label,
                        isCollapsed,
                        isDrawer: isDrawer,
                      ),
                    if (authCtrl.can(AppPermissions.accessBloodBank))
                      _sidebarItem(
                        context,
                        14,
                        WorkspacePortal.bloodBank.icon,
                        WorkspacePortal.bloodBank.label,
                        isCollapsed,
                        isDrawer: isDrawer,
                      ),
                  ],

                  // --- SECTION 3: OPERATIONS & ADMIN ---
                  _buildCategoryHeader('Operations & Admin', isCollapsed),
                  _sidebarItem(
                    context,
                    10,
                    LucideIcons.calendarClock,
                    'Duty Roster',
                    isCollapsed,
                    isDrawer: isDrawer,
                  ),
                  if (authCtrl.can(AppPermissions.configureRoster))
                    _sidebarItem(
                      context,
                      11,
                      LucideIcons.settings2,
                      'Roster Setup',
                      isCollapsed,
                      isDrawer: isDrawer,
                    ),
                  if (authCtrl.can(AppPermissions.manageUsers))
                    _sidebarItem(
                      context,
                      9,
                      LucideIcons.users,
                      'User Management',
                      isCollapsed,
                      isDrawer: isDrawer,
                    ),
                  if (authCtrl.can(AppPermissions.configureFacility))
                    _sidebarItem(
                      context,
                      6,
                      LucideIcons.settings,
                      'Settings',
                      isCollapsed,
                      isDrawer: isDrawer,
                    ),
                ],
              ),
            ),

            // User Profile summary at bottom of sidebar
            const Divider(color: Colors.white10, height: 1),
            Padding(
              padding: const EdgeInsets.all(12.0),
              child: _buildSidebarProfile(context, authCtrl, isCollapsed),
            ),
          ],
        ),
      ),
    );
  }

  /// A section per active service line, linking to the OPD, ER and inpatient
  /// portals scoped to it. A line lists only the portals it has active units
  /// in and the user may open; a line with none shows no section.
  List<Widget> _buildServiceLineSections(
    BuildContext context,
    AuthController authCtrl,
    bool isCollapsed,
    bool isDrawer,
  ) {
    if (!Get.isRegistered<PatientController>()) return const [];
    final ctrl = Get.find<PatientController>();
    final lines = ctrl.serviceLines.where((l) => l.isActive).toList()
      ..sort((a, b) => a.sortOrder != b.sortOrder
          ? a.sortOrder.compareTo(b.sortOrder)
          : a.name.compareTo(b.name));
    final path = Uri.parse(location).path;
    final selectedLine = _lineId;

    final widgets = <Widget>[];
    for (final line in lines) {
      final entries = <(WorkspacePortal, int)>[
        if (authCtrl.can(WorkspacePortal.opd.permission) &&
            ctrl.outpatientClinics.any((c) => c.isActive && c.serviceLineId == line.id))
          (WorkspacePortal.opd, 2),
        if (authCtrl.can(WorkspacePortal.er.permission) &&
            ctrl.erRooms.any((r) => r.isActive && r.serviceLineId == line.id))
          (WorkspacePortal.er, 3),
        if (authCtrl.can(WorkspacePortal.inpatient.permission) &&
            ctrl.wards.any((w) => w.isActive && w.serviceLineId == line.id))
          (WorkspacePortal.inpatient, 5),
      ];
      if (entries.isEmpty) continue;
      // Each line is one row that opens to its portals, rather than a
      // heading and two or three entries per line always shown: with five
      // lines that was fifteen rows, most of them nobody on shift uses. The
      // line in view stays open. The collapsed rail keeps every icon.
      final onLine = selectedLine == line.id;
      final open = isCollapsed || onLine || _openServiceLines.contains(line.id);
      if (!isCollapsed) {
        widgets.add(_serviceLineToggle(line.name, line.displayColor, open, onLine, () {
          if (!_openServiceLines.remove(line.id)) _openServiceLines.add(line.id);
        }));
      } else {
        widgets.add(_buildCategoryHeader(line.name, isCollapsed));
      }
      if (!open) continue;
      for (final (portal, index) in entries) {
        final route = portal.path;
        final icon = portal.icon;
        // Matches the tab this entry opens; see TabsController._portalLabel.
        final label = '${line.name} ${portal.lineLabel}';
        widgets.add(_sidebarItem(
          context,
          index,
          icon,
          label,
          isCollapsed,
          isDrawer: isDrawer,
          accent: line.displayColor,
          selected: path == route && selectedLine == line.id,
          onTap: () {
            Get.find<DashboardController>().currentTabIndex.value = index;
            context.go(Uri(path: route, queryParameters: {'line': line.id}).toString());
          },
        ));
      }
    }
    return widgets;
  }

  /// A service line's row: its name, and whether its portals are showing.
  Widget _serviceLineToggle(
    String name,
    Color? hue,
    bool open,
    bool onLine,
    VoidCallback onTap,
  ) {
    return Semantics(
      button: true,
      expanded: open,
      child: InkWell(
        // The line in view cannot be folded away from under the page.
        onTap: onLine ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.only(left: 22, right: 16, top: 12, bottom: 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  name.toUpperCase(),
                  style: onLine && hue != null ? _categoryStyle.copyWith(color: hue) : _categoryStyle,
                ),
              ),
              if (!onLine)
                Icon(
                  open ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                  size: 14,
                  color: _categoryStyle.color,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryHeader(String title, bool isCollapsed) {
    if (isCollapsed) {
      return const Padding(
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Divider(color: Colors.white10, height: 1),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(left: 22, right: 16, top: 16, bottom: 6),
      child: Text(title.toUpperCase(), style: _categoryStyle),
    );
  }

  /// A sidebar section's heading, and a service line's row.
  static const _categoryStyle = TextStyle(
    color: Colors.white38,
    fontSize: 10,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.2,
  );

  Widget _sidebarItem(
    BuildContext context,
    int index,
    IconData icon,
    String label,
    bool isCollapsed, {
    bool isDrawer = false,
    // A service line's entry: its own selection, navigation and colour.
    bool? selected,
    VoidCallback? onTap,
    Color? accent,
  }) {
    final dashCtrl = Get.find<DashboardController>();
    // A general entry is not selected while the page is scoped to a line;
    // that line's own entry is.
    final isSelected = selected ?? (_sectionIndex == index && _lineId == null);
    final activeColor = accent ?? const Color(0xFF14B8A6);

    final itemWidget = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            if (onTap != null) {
              onTap();
            } else {
              dashCtrl.changeTab(index, context);
            }
            if (isDrawer) {
              Navigator.of(context).pop();
            }
          },
          borderRadius: BorderRadius.circular(10),
          hoverColor: Colors.white.withValues(alpha: 0.05),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: EdgeInsets.symmetric(
              horizontal: isCollapsed ? 0 : 10,
              vertical: 9,
            ),
            decoration: BoxDecoration(
              gradient: isSelected
                  ? LinearGradient(
                      colors: [
                        activeColor.withValues(alpha: 0.20),
                        activeColor.withValues(alpha: 0.04),
                      ],
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                    )
                  : null,
              borderRadius: BorderRadius.circular(10),
              border: isSelected
                  ? Border.all(
                      color: activeColor.withValues(alpha: 0.35),
                      width: 1,
                    )
                  : null,
            ),
            child: Row(
              mainAxisAlignment: isCollapsed
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              children: [
                if (isSelected && !isCollapsed) ...[
                  Container(
                    width: 3.5,
                    height: 18,
                    decoration: BoxDecoration(
                      color: activeColor,
                      borderRadius: BorderRadius.circular(2),
                      boxShadow: [
                        BoxShadow(
                          color: activeColor.withValues(alpha: 0.6),
                          blurRadius: 6,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                ] else if (!isCollapsed) ...[
                  const SizedBox(width: 11.5),
                ],
                Icon(
                  icon,
                  color: isSelected
                      ? activeColor
                      : (accent?.withValues(alpha: 0.85) ?? Colors.white60),
                  size: 20,
                ),
                if (!isCollapsed) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      label,
                      style: TextStyle(
                        color: isSelected ? Colors.white : Colors.white70,
                        fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
                        fontSize: 14,
                        letterSpacing: 0.1,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );

    if (isCollapsed) {
      return Tooltip(
        message: label,
        waitDuration: const Duration(milliseconds: 150),
        preferBelow: false,
        verticalOffset: 0,
        margin: const EdgeInsets.only(left: 70),
        child: itemWidget,
      );
    }

    return itemWidget;
  }

  Widget _buildSidebarProfile(
    BuildContext context,
    AuthController authCtrl,
    bool isCollapsed,
  ) {
    return Obx(() {
      final user = authCtrl.user.value;
      if (user == null) return const SizedBox.shrink();

      final roleName = authCtrl.getRoleDisplayName(user.role);

      return Container(
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.08),
            width: 1,
          ),
        ),
        padding: EdgeInsets.all(isCollapsed ? 8 : 10),
        child: isCollapsed
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Tooltip(
                    message: '${user.name} ($roleName)\nClick to view profile',
                    child: InkWell(
                      onTap: () => context.push('/profile'),
                      borderRadius: BorderRadius.circular(18),
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          CircleAvatar(
                            backgroundColor: const Color(0xFF14B8A6).withValues(alpha: 0.2),
                            radius: 18,
                            child: (user.photoUrl != null && user.photoUrl!.isNotEmpty)
                                ? ClipOval(
                                    child: AppAttachmentImage(
                                      url: user.photoUrl!,
                                      width: 36,
                                      height: 36,
                                      fit: BoxFit.cover,
                                    ),
                                  )
                                : const Icon(
                                    LucideIcons.user,
                                    color: Color(0xFF14B8A6),
                                    size: 18,
                                  ),
                          ),
                          Positioned(
                            bottom: 0,
                            right: 0,
                            child: Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: const Color(0xFF10B981),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: const Color(0xFF0F172A),
                                  width: 1.5,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  IconButton(
                    icon: const Icon(
                      LucideIcons.repeat2,
                      color: Colors.white70,
                      size: 16,
                    ),
                    tooltip: 'Switch user (scan badge)',
                    onPressed: () => showSwitchUserSheet(context),
                  ),
                ],
              )
            : Row(
                children: [
                  InkWell(
                    onTap: () => context.push('/profile'),
                    borderRadius: BorderRadius.circular(18),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        CircleAvatar(
                          backgroundColor: const Color(0xFF14B8A6).withValues(alpha: 0.2),
                          radius: 18,
                          child: (user.photoUrl != null && user.photoUrl!.isNotEmpty)
                              ? ClipOval(
                                  child: AppAttachmentImage(
                                    url: user.photoUrl!,
                                    width: 36,
                                    height: 36,
                                    fit: BoxFit.cover,
                                  ),
                                )
                              : const Icon(
                                  LucideIcons.user,
                                  color: Color(0xFF14B8A6),
                                  size: 18,
                                ),
                        ),
                        Positioned(
                          bottom: 0,
                          right: 0,
                          child: Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: const Color(0xFF10B981),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: const Color(0xFF0F172A),
                                width: 1.5,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: InkWell(
                      onTap: () => context.push('/profile'),
                      borderRadius: BorderRadius.circular(6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            user.name,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: const Color(0xFF14B8A6).withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              roleName.toUpperCase(),
                              style: const TextStyle(
                                color: Color(0xFF2DD4BF),
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 0.5,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(
                      LucideIcons.repeat2,
                      color: Colors.white70,
                      size: 16,
                    ),
                    padding: const EdgeInsets.all(4),
                    constraints: const BoxConstraints(),
                    tooltip: 'Switch user (scan badge)',
                    onPressed: () => showSwitchUserSheet(context),
                  ),
                  IconButton(
                    icon: const Icon(
                      LucideIcons.logOut,
                      color: Colors.white54,
                      size: 16,
                    ),
                    tooltip: 'Logout',
                    onPressed: () => signOutWithCheck(context),
                  ),
                ],
              ),
      );
    });
  }
}
