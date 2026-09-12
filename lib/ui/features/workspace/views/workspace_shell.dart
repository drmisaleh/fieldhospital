import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/routes/app_routes.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/services/service_provider.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../auth/widgets/switch_user_panel.dart';
import '../../common/command_palette/command_palette.dart';
import '../../dashboard/controllers/dashboard_controller.dart';
import '../../dashboard/widgets/schedule_visit_dialog.dart';
import '../../notifications/widgets/critical_alert_host.dart';
import '../controllers/tabs_controller.dart';
import '../widgets/patient_scope.dart';
import '../widgets/tab_strip.dart';
import '../../../widgets/attachment_section.dart';

/// Persistent application chrome: the sidebar, the workspace header, and — from
/// Stage 2 of the multi-patient tabs work — the patient tab strip.
///
/// This chrome used to be rebuilt from scratch by `DashboardView` on every
/// navigation. Hosting it in a `ShellRoute` instead keeps a single instance
/// alive across route changes, which is what lets tab state outlive navigation.
/// See `docs/patient-tabs-design.md`.
class WorkspaceShell extends StatelessWidget {
  /// The current router location, used to derive sidebar selection. Replaces
  /// the `routeIndex` that each `DashboardView` factory used to pass down.
  final String location;

  final Widget child;

  const WorkspaceShell({super.key, required this.location, required this.child});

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
  };

  /// Whether this location shows the workspace header — the greeting, command
  /// palette trigger and Schedule Visit button.
  ///
  /// Only dashboard sections do. Detail and form screens carry their own
  /// `AppBar`, so adding the header there would stack two titles. The sidebar
  /// and tab strip, by contrast, now render on *every* authenticated route:
  /// a tab strip is only useful if it stays visible while a chart is open.
  static bool hasHeader(String location) {
    final uri = Uri.parse(location);
    if (!_sectionIndexByLocation.containsKey(uri.path)) return false;
    // `/er-portal?encounterId=...` renders EncounterDetailView rather than the
    // portal itself; mirrors the pageBuilder condition in AppRouter.
    if (uri.path == Routes.ER_PORTAL &&
        (uri.queryParameters['encounterId'] ?? '').isNotEmpty) {
      return false;
    }
    return true;
  }

  /// Sidebar index for a location, or null when the location is not a
  /// dashboard section. Replaces the `routeIndex` DashboardView used to pass.
  static int? sectionIndexForLocation(String location) =>
      _sectionIndexByLocation[Uri.parse(location).path];

  int? get _sectionIndex => sectionIndexForLocation(location);

  @override
  Widget build(BuildContext context) {
    final dashCtrl = Get.isRegistered<DashboardController>()
        ? Get.find<DashboardController>()
        : Get.put(DashboardController(), permanent: true);
    final tabsCtrl = Get.find<TabsController>();
    final authCtrl = Get.find<AuthController>();
    final sp = Get.find<ServiceProvider>();

    // Tabs are derived from the location the router settled on. Deferred to a
    // post-frame callback because reconciling them mutates observable state,
    // which must not happen during build.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => tabsCtrl.syncLocation(location),
    );

    final showHeader = hasHeader(location);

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
        if (showHeader) _buildHeader(context, authCtrl, sp),
        const TabStrip(),
        Expanded(child: _scoped(tabsCtrl, child)),
      ],
    );

    return Scaffold(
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

  /// Wrap the routed screen in the chart it belongs to, so widgets inside can
  /// reach that patient's session with `PatientScope.of(context)` instead of
  /// the shims, which resolve to whichever chart is focused.
  ///
  /// Wrapped in Obx because a chart opened on an encounter learns its patient
  /// only once the encounter list loads.
  Widget _scoped(TabsController tabsCtrl, Widget content) {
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

    return Container(
      width: isCollapsed ? 80 : (isDrawer ? 280 : 260),
      height: double.infinity,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFF1E293B),
        border: Border(
          right: BorderSide(
            color: isDark ? const Color(0xFF1E293B) : Colors.transparent,
          ),
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Sidebar Header
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: isCollapsed ? 12.0 : 20.0,
                vertical: 20.0,
              ),
              child: Row(
                mainAxisAlignment: isCollapsed
                    ? MainAxisAlignment.center
                    : MainAxisAlignment.spaceBetween,
                children: [
                  if (!isCollapsed)
                    const Row(
                      children: [
                        Icon(
                          LucideIcons.heartPulse,
                          color: Color(0xFF14B8A6),
                          size: 28,
                        ),
                        SizedBox(width: 12),
                        Text(
                          'ICRC Hospital',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  if (!isDrawer)
                    IconButton(
                      constraints: const BoxConstraints(),
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        isCollapsed
                            ? LucideIcons.chevronRight
                            : LucideIcons.chevronLeft,
                        color: Colors.white70,
                        size: 20,
                      ),
                      onPressed: dashCtrl.toggleSidebar,
                    )
                  else
                    IconButton(
                      constraints: const BoxConstraints(),
                      padding: EdgeInsets.zero,
                      icon: const Icon(
                        LucideIcons.chevronLeft,
                        color: Colors.white70,
                        size: 20,
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                ],
              ),
            ),
            const Divider(color: Colors.white12, height: 1),

            // Sidebar Items
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(bottom: 16, top: 0),
                children: [
                  _sidebarItem(
                    context,
                    0,
                    LucideIcons.layoutDashboard,
                    'Metrics & Overview',
                    isCollapsed,
                    isDrawer: isDrawer,
                  ),
                  _sidebarItem(
                    context,
                    1,
                    LucideIcons.users,
                    'Patient Directory',
                    isCollapsed,
                    isDrawer: isDrawer,
                  ),
                  _sidebarItem(
                    context,
                    2,
                    LucideIcons.clipboardList,
                    'OPD Portal',
                    isCollapsed,
                    isDrawer: isDrawer,
                  ),
                  if (authCtrl.can(AppPermissions.accessErPortal))
                    _sidebarItem(
                      context,
                      3,
                      LucideIcons.shieldAlert,
                      'ER Portal',
                      isCollapsed,
                      isDrawer: isDrawer,
                    ),
                  if (authCtrl.can(AppPermissions.accessOtPortal))
                    _sidebarItem(
                      context,
                      4,
                      LucideIcons.scissors,
                      'OT Portal',
                      isCollapsed,
                      isDrawer: isDrawer,
                    ),
                  if (authCtrl.can(AppPermissions.accessInpatientPortal))
                    _sidebarItem(
                      context,
                      5,
                      LucideIcons.hotel,
                      'Inpatient Portal',
                      isCollapsed,
                      isDrawer: isDrawer,
                    ),
                  if (authCtrl.can(AppPermissions.accessLabPortal))
                    _sidebarItem(
                      context,
                      7,
                      LucideIcons.beaker,
                      'Laboratory Portal',
                      isCollapsed,
                      isDrawer: isDrawer,
                    ),
                  if (authCtrl.can(AppPermissions.accessRadiologyPortal))
                    _sidebarItem(
                      context,
                      8,
                      LucideIcons.eye,
                      'Radiology Portal',
                      isCollapsed,
                      isDrawer: isDrawer,
                    ),
                  if (authCtrl.can(AppPermissions.accessPharmacyPortal))
                    _sidebarItem(
                      context,
                      12,
                      LucideIcons.pill,
                      'Pharmacy Portal',
                      isCollapsed,
                      isDrawer: isDrawer,
                    ),
                  // No permission gate: every signed-in user needs to see who
                  // is on duty, and their own assignments.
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
                      'Settings & Engine',
                      isCollapsed,
                      isDrawer: isDrawer,
                    ),
                ],
              ),
            ),

            // User Profile summary at bottom of sidebar
            const Divider(color: Colors.white12, height: 1),
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: _buildSidebarProfile(context, authCtrl, isCollapsed),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sidebarItem(
    BuildContext context,
    int index,
    IconData icon,
    String label,
    bool isCollapsed, {
    bool isDrawer = false,
  }) {
    final dashCtrl = Get.find<DashboardController>();
    final isSelected = _sectionIndex == index;
    final activeColor = const Color(0xFF14B8A6);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: InkWell(
        onTap: () {
          dashCtrl.changeTab(index, context);
          if (isDrawer) {
            Navigator.of(context).pop();
          }
        },
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: isSelected
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            mainAxisAlignment: isCollapsed
                ? MainAxisAlignment.center
                : MainAxisAlignment.start,
            children: [
              Icon(
                icon,
                color: isSelected ? activeColor : Colors.white60,
                size: 22,
              ),
              if (!isCollapsed) ...[
                const SizedBox(width: 16),
                Text(
                  label,
                  style: TextStyle(
                    color: isSelected ? Colors.white : Colors.white70,
                    fontWeight: isSelected
                        ? FontWeight.bold
                        : FontWeight.normal,
                    fontSize: 15,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSidebarProfile(
    BuildContext context,
    AuthController authCtrl,
    bool isCollapsed,
  ) {
    return Obx(() {
      final user = authCtrl.user.value;
      if (user == null) return const SizedBox.shrink();

      return Tooltip(
        message: 'Click to view & edit profile',
        child: InkWell(
          onTap: () => context.push('/profile'),
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
            child: isCollapsed
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                  Center(
                    child: CircleAvatar(
                      backgroundColor: const Color(
                        0xFF14B8A6,
                      ).withValues(alpha: 0.2),
                      radius: 18,
                      child:
                          (user.photoUrl != null && user.photoUrl!.isNotEmpty)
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
                  ),
                  IconButton(
                    icon: const Icon(
                      LucideIcons.repeat2,
                      color: Colors.white70,
                      size: 18,
                    ),
                    tooltip: 'Switch user (scan a badge)',
                    onPressed: () => showSwitchUserSheet(context),
                  ),
                    ],
                  )
                : Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: const Color(
                          0xFF14B8A6,
                        ).withValues(alpha: 0.2),
                        radius: 20,
                        child:
                            (user.photoUrl != null && user.photoUrl!.isNotEmpty)
                            ? ClipOval(
                                child: AppAttachmentImage(
                                  url: user.photoUrl!,
                                  width: 40,
                                  height: 40,
                                  fit: BoxFit.cover,
                                ),
                              )
                            : const Icon(
                                LucideIcons.user,
                                color: Color(0xFF14B8A6),
                                size: 20,
                              ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user.name,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              authCtrl.getRoleDisplayName(user.role),
                              style: const TextStyle(
                                color: Colors.white54,
                                fontSize: 11,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(
                          LucideIcons.repeat2,
                          color: Colors.white70,
                          size: 18,
                        ),
                        tooltip: 'Switch user (scan a badge)',
                        onPressed: () => showSwitchUserSheet(context),
                      ),
                      IconButton(
                        icon: const Icon(
                          LucideIcons.logOut,
                          color: Colors.white54,
                          size: 18,
                        ),
                        tooltip: 'Logout',
                        onPressed: authCtrl.logout,
                      ),
                    ],
                  ),
          ),
        ),
      );
    });
  }

  Widget _buildHeader(
    BuildContext context,
    AuthController authCtrl,
    ServiceProvider sp,
  ) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      color: theme.scaffoldBackgroundColor,
      child: SafeArea(
        bottom: false,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: isDark
                    ? const Color(0xFF1E293B)
                    : const Color(0xFFE2E8F0),
              ),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (MediaQuery.of(context).size.width <= 768) ...[
                Builder(
                  builder: (scaffoldContext) => IconButton(
                    icon: const Icon(LucideIcons.menu),
                    onPressed: () {
                      Scaffold.of(scaffoldContext).openDrawer();
                    },
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Obx(() {
                  final user = authCtrl.user.value;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Hello, ${user?.name ?? 'Staff'}',
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontSize: 22,
                        ),
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                      ),
                      Text(
                        'Clinician Workspace: ${user == null ? '' : authCtrl.getRoleDisplayName(user.role)}',
                        style: theme.textTheme.bodyMedium,
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                      ),
                    ],
                  );
                }),
              ),
              const SizedBox(width: 16),
              const CommandPaletteTriggerButton(),
              const SizedBox(width: 12),
              ElevatedButton.icon(
                onPressed: () => showScheduleVisitDialog(context),
                icon: const Icon(LucideIcons.plusCircle, size: 16),
                label: const Text('Schedule Visit'),
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
