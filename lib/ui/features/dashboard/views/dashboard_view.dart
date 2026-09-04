import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../controllers/dashboard_controller.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/views/patient_list_view.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../surgery/views/surgery_calendar_view.dart';
import '../../surgery/controllers/surgery_controller.dart';
import '../../../../data/services/service_provider.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/ward.dart';
import '../../../../data/models/operation_theater.dart';
import '../../../../data/models/outpatient_clinic.dart';
import 'inpatient_portal_view.dart';
import 'opd_portal_view.dart';
import 'er_portal_view.dart';
import 'lab_portal_view.dart';
import 'radiology_portal_view.dart';
import '../../common/command_palette/command_palette.dart';
import '../../admin/views/user_management_view.dart';
import '../../../widgets/attachment_section.dart';
import '../widgets/schedule_visit_dialog.dart';
import '../widgets/master_data_audit_dialog.dart';

class DashboardView extends StatelessWidget {
  final Widget body;
  final int routeIndex;

  const DashboardView({
    super.key,
    required this.body,
    required this.routeIndex,
  });

  factory DashboardView.overview() =>
      const DashboardView(body: _MetricsDashboardTab(), routeIndex: 0);

  factory DashboardView.patients() =>
      const DashboardView(body: PatientListView(), routeIndex: 1);

  factory DashboardView.opdPortal() =>
      const DashboardView(body: OpdPortalTab(), routeIndex: 2);

  factory DashboardView.erPortal() =>
      const DashboardView(body: ErPortalTab(), routeIndex: 3);

  factory DashboardView.otPortal() =>
      const DashboardView(body: SurgeryCalendarView(), routeIndex: 4);

  factory DashboardView.inpatientPortal() =>
      const DashboardView(body: InpatientPortalTab(), routeIndex: 5);

  factory DashboardView.settings() =>
      const DashboardView(body: _SettingsTab(), routeIndex: 6);

  factory DashboardView.labPortal() =>
      const DashboardView(body: LabPortalTab(), routeIndex: 7);

  factory DashboardView.radiologyPortal() =>
      const DashboardView(body: RadiologyPortalTab(), routeIndex: 8);

  factory DashboardView.userManagement() =>
      const DashboardView(body: UserManagementView(), routeIndex: 9);

  @override
  Widget build(BuildContext context) {
    final dashCtrl = Get.isRegistered<DashboardController>()
        ? Get.find<DashboardController>()
        : Get.put(DashboardController(), permanent: true);

    // Safely sync active tab index with the current route's index outside the build phase
    if (dashCtrl.currentTabIndex.value != routeIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (dashCtrl.currentTabIndex.value != routeIndex) {
          dashCtrl.currentTabIndex.value = routeIndex;
        }
      });
    }

    final authCtrl = Get.find<AuthController>();
    final sp = Get.find<ServiceProvider>();

    return Scaffold(
      drawer: MediaQuery.of(context).size.width <= 768
          ? Drawer(
              child: _buildSidebar(context, authCtrl, false, isDrawer: true),
            )
          : null,
      body: CommandPaletteShortcutScope(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isTablet = constraints.maxWidth > 768;

            if (isTablet) {
              // Desktop/Tablet Grid: Sidebar + Main workspace
              return Obx(() {
                final isCollapsed = dashCtrl.isSidebarCollapsed.value;
                return Row(
                  children: [
                    // Sidebar navigation
                    _buildSidebar(context, authCtrl, isCollapsed),

                    // Main Workspace
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Header panel
                          _buildHeader(context, authCtrl, sp),

                          // Screen body based on active route
                          Expanded(child: body),
                        ],
                      ),
                    ),
                  ],
                );
              });
            } else {
              // Mobile: Drawer + Main workspace
              return Column(
                children: [
                  _buildHeader(context, authCtrl, sp),
                  Expanded(child: body),
                ],
              );
            }
          },
        ),
      ),
      extendBodyBehindAppBar: true,
      extendBody: true,
    );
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
    final isSelected = routeIndex == index;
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
                ? Center(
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

// -------------------------------------------------------------
// METRICS WORKSPACE TAB
// -------------------------------------------------------------

class _MetricsDashboardTab extends StatelessWidget {
  const _MetricsDashboardTab();

  @override
  Widget build(BuildContext context) {
    final dashCtrl = Get.find<DashboardController>();
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Hospital day definition banner
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xFF14B8A6).withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: const Color(0xFF14B8A6).withValues(alpha: 0.2),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  LucideIcons.info,
                  color: Color(0xFF14B8A6),
                  size: 18,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Hospital Operational Day: 8:00 AM to 8:00 AM Next Day. Active stats update in real-time.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: isDark ? Colors.white70 : Colors.teal.shade900,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // 2. Main KPI Metrics Row: Active Inpatient Census (Admissions)
          Obx(() {
            final activeCensus = dashCtrl.activeAdmissionsCount;
            return Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: isDark
                      ? [const Color(0xFF1E3A8A), const Color(0xFF1E293B)]
                      : [const Color(0xFFEFF6FF), Colors.white],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF3B82F6).withValues(alpha: 0.3)
                      : const Color(0xFFBFDBFE),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.05),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFF3B82F6).withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      LucideIcons.hotel,
                      color: Color(0xFF3B82F6),
                      size: 36,
                    ),
                  ),
                  const SizedBox(width: 24),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Active Inpatient Census',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: isDark
                                ? Colors.white70
                                : Colors.blueGrey.shade800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Admitted patients currently occupying hospital beds.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: Colors.grey,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    activeCensus.toString(),
                    style: theme.textTheme.headlineLarge?.copyWith(
                      fontSize: 48,
                      fontWeight: FontWeight.w900,
                      color: const Color(0xFF3B82F6),
                    ),
                  ),
                ],
              ),
            );
          }),

          const SizedBox(height: 24),

          // 3. Section Title: Daily Clinical Stats
          Text(
            'Daily Stats (Today\'s Hospital Day)',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 16),

          Obx(() {
            return GridView.count(
              crossAxisCount: MediaQuery.of(context).size.width > 900
                  ? 4
                  : (MediaQuery.of(context).size.width > 600 ? 2 : 1),
              crossAxisSpacing: 16,
              mainAxisSpacing: 16,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              childAspectRatio: 1.2,
              padding: EdgeInsets.only(top: 0),
              children: [
                _buildClinicalDailyCard(
                  context,
                  title: 'OPD Visits',
                  value: dashCtrl.opdVisitsTodayCount.toString(),
                  icon: LucideIcons.stethoscope,
                  color: const Color(0xFF0D9488),
                  subtitle: 'Logged since 8 AM',
                ),
                _buildClinicalDailyCard(
                  context,
                  title: 'ER Visits',
                  value: dashCtrl.erVisitsTodayCount.toString(),
                  icon: LucideIcons.activity,
                  color: const Color(0xFFEF4444),
                  subtitle: 'Logged since 8 AM',
                ),
                _buildClinicalDailyCard(
                  context,
                  title: 'Daycare Admissions',
                  value: '${dashCtrl.daycareAdmissionsTodayCount} Admitted',
                  icon: LucideIcons.scissors,
                  color: const Color(0xFF8B5CF6),
                  subtitle:
                      '${dashCtrl.scheduledDaycareTodayCount} Scheduled today',
                ),
                _buildInpatientMovementsCard(
                  context,
                  newAdmissionsToday: dashCtrl.newAdmissionsTodayCount,
                  newAdmissionsYesterday: dashCtrl.newAdmissionsYesterdayCount,
                  dischargesToday: dashCtrl.dischargesTodayCount,
                  dischargesYesterday: dashCtrl.dischargesYesterdayCount,
                ),
              ],
            );
          }),

          const SizedBox(height: 32),

          // 4. Section Title: Monthly Clinical Volume
          Text(
            'Monthly Cumulative Volume',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 16),

          Obx(() {
            return GridView.count(
              crossAxisCount: MediaQuery.of(context).size.width > 768 ? 3 : 1,
              crossAxisSpacing: 16,
              mainAxisSpacing: 16,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              childAspectRatio: 2.2,
              padding: EdgeInsets.only(top: 0),
              children: [
                _buildMonthlyCard(
                  context,
                  title: 'Monthly OPD Visits',
                  value: dashCtrl.opdVisitsMonthCount.toString(),
                  icon: LucideIcons.stethoscope,
                  color: const Color(0xFF0D9488),
                ),
                _buildMonthlyCard(
                  context,
                  title: 'Monthly ER Visits',
                  value: dashCtrl.erVisitsMonthCount.toString(),
                  icon: LucideIcons.activity,
                  color: const Color(0xFFEF4444),
                ),
                _buildMonthlyCard(
                  context,
                  title: 'Monthly Admissions',
                  value: dashCtrl.admissionsMonthCount.toString(),
                  icon: LucideIcons.hotel,
                  color: const Color(0xFF3B82F6),
                ),
              ],
            );
          }),
        ],
      ),
    );
  }

  Widget _buildClinicalDailyCard(
    BuildContext context, {
    required String title,
    required String value,
    required IconData icon,
    required Color color,
    required String subtitle,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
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
              Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  color: Colors.grey,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: color, size: 20),
              ),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : Colors.black87,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: const TextStyle(fontSize: 11, color: Colors.grey),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildInpatientMovementsCard(
    BuildContext context, {
    required int newAdmissionsToday,
    required int newAdmissionsYesterday,
    required int dischargesToday,
    required int dischargesYesterday,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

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
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Inpatient Movements',
                style: TextStyle(
                  fontSize: 13,
                  color: Colors.grey,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: const Color(0xFF3B82F6).withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  LucideIcons.arrowLeftRight,
                  color: Color(0xFF3B82F6),
                  size: 16,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Admissions:',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      'Today: $newAdmissionsToday | Yest: $newAdmissionsYesterday',
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark ? Colors.white70 : Colors.black87,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const Divider(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Discharges:',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      'Today: $dischargesToday | Yest: $dischargesYesterday',
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark ? Colors.white70 : Colors.black87,
                        fontWeight: FontWeight.bold,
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

  Widget _buildMonthlyCard(
    BuildContext context, {
    required String title,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 12,
                  color: Colors.grey,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                value,
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : Colors.black87,
                ),
              ),
            ],
          ),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 24),
          ),
        ],
      ),
    );
  }
}

// -------------------------------------------------------------
// SETTINGS / CONFIG WORKSPACE TAB
// -------------------------------------------------------------

class _SettingsTab extends StatelessWidget {
  const _SettingsTab();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'System Engine & Configuration',
            style: theme.textTheme.headlineMedium,
          ),
          const SizedBox(height: 8),
          const Text(
            'View medical records source configuration and database status.',
            style: TextStyle(color: Colors.grey),
          ),
          const Divider(height: 48),

          _buildThemeSettingsCard(context, theme, isDark),
          const SizedBox(height: 24),

          // Firebase Status Card
          Container(
            padding: const EdgeInsets.all(24),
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
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0D9488).withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        LucideIcons.cloud,
                        color: Color(0xFF14B8A6),
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Database Engine Mode',
                            style: theme.textTheme.titleLarge,
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'Connected to Supabase Production Services.',
                            style: TextStyle(fontSize: 13, color: Colors.grey),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const Divider(height: 32),
                const Row(
                  children: [
                    Icon(LucideIcons.info, size: 16, color: Colors.grey),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Supabase is active. Firebase and the local mock engine have been decommissioned.',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          _buildOutpatientClinicConfigPanel(context, theme, isDark),
          const SizedBox(height: 24),
          _buildWardConfigPanel(context, theme, isDark),
          const SizedBox(height: 24),
          _buildOTConfigPanel(context, theme, isDark),
        ],
      ),
    );
  }

  Widget _buildThemeSettingsCard(
    BuildContext context,
    ThemeData theme,
    bool isDark,
  ) {
    final authCtrl = Get.find<AuthController>();

    return Obx(() {
      final userProfile = authCtrl.user.value;
      final currentPreference = userProfile?.themeMode ?? 'system';

      return Container(
        padding: const EdgeInsets.all(24),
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
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF8B5CF6).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    LucideIcons.palette,
                    color: Color(0xFF8B5CF6),
                    size: 24,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Theme Preferences',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Customize your visual layout theme and switch dark/light mode.',
                        style: TextStyle(fontSize: 13, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Divider(height: 32),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Active Theme Mode',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                DropdownButton<String>(
                  value: currentPreference,
                  underline: const SizedBox(),
                  items: const [
                    DropdownMenuItem(
                      value: 'system',
                      child: Text('System Default'),
                    ),
                    DropdownMenuItem(value: 'light', child: Text('Light Mode')),
                    DropdownMenuItem(value: 'dark', child: Text('Dark Mode')),
                  ],
                  onChanged: (val) {
                    if (val != null) {
                      authCtrl.updateThemePreference(val);
                    }
                  },
                ),
              ],
            ),
          ],
        ),
      );
    });
  }

  Widget _buildWardConfigPanel(
    BuildContext context,
    ThemeData theme,
    bool isDark,
  ) {
    final authCtrl = Get.find<AuthController>();
    final patientCtrl = Get.find<PatientController>();
    final isAdmin = authCtrl.user.value?.isAdmin == true;

    return Container(
      padding: const EdgeInsets.all(24),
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
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Ward Configuration & Capacity',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Configure inpatient wards and layout capacity parameters.',
                      style: TextStyle(fontSize: 13, color: Colors.grey),
                    ),
                  ],
                ),
              ),
              if (isAdmin)
                ElevatedButton.icon(
                  icon: const Icon(LucideIcons.plus, size: 16),
                  label: const Text('Add Ward', style: TextStyle(fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                  ),
                  onPressed: () => _showWardDialog(context, patientCtrl),
                ),
            ],
          ),
          const Divider(height: 32),

          if (!isAdmin) ...[
            const Row(
              children: [
                Icon(LucideIcons.lock, size: 16, color: Colors.grey),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Ward configuration is locked. Contact a system administrator to manage hospital wards.',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ),
              ],
            ),
          ] else ...[
            Obx(() {
              final wards = patientCtrl.wards;
              if (wards.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'No wards configured. Click "Add Ward" to create one.',
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.grey,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                );
              }

              return Column(
                children: List.generate(wards.length, (index) {
                  final ward = wards[index];
                  return Column(
                    children: [
                      RepaintBoundary(
                        key: ValueKey(ward.id),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        ward.name,
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15,
                                          color: ward.isActive
                                              ? null
                                              : Colors.grey,
                                          decoration: ward.isActive
                                              ? null
                                              : TextDecoration.lineThrough,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: ward.isActive
                                              ? Colors.green.withOpacity(0.12)
                                              : Colors.grey.withOpacity(0.2),
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                          border: Border.all(
                                            color: ward.isActive
                                                ? Colors.green
                                                : Colors.grey,
                                            width: 0.8,
                                          ),
                                        ),
                                        child: Text(
                                          ward.isActive ? 'Active' : 'Archived',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: ward.isActive
                                                ? Colors.green.shade800
                                                : Colors.grey.shade800,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Code: ${ward.code} • Bed Capacity: ${ward.capacity}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Colors.grey,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (isAdmin)
                              Row(
                                children: [
                                  IconButton(
                                    tooltip: 'Audit History',
                                    icon: const Icon(
                                      LucideIcons.history,
                                      size: 16,
                                      color: Colors.indigo,
                                    ),
                                    onPressed: () => MasterDataAuditDialog.show(
                                      context,
                                      title: ward.name,
                                      code: ward.code,
                                      isActive: ward.isActive,
                                      history: ward.history,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Edit Ward',
                                    icon: const Icon(
                                      LucideIcons.edit2,
                                      size: 16,
                                      color: Colors.blue,
                                    ),
                                    onPressed: () => _showWardDialog(
                                      context,
                                      patientCtrl,
                                      existingWard: ward,
                                    ),
                                  ),
                                  if (ward.isActive)
                                    IconButton(
                                      tooltip: 'Archive Ward',
                                      icon: const Icon(
                                        LucideIcons.archive,
                                        size: 16,
                                        color: Colors.orange,
                                      ),
                                      onPressed: () => _showDeleteConfirm(
                                        context,
                                        patientCtrl,
                                        ward,
                                      ),
                                    )
                                  else
                                    IconButton(
                                      tooltip: 'Reactivate Ward',
                                      icon: const Icon(
                                        LucideIcons.archiveRestore,
                                        size: 16,
                                        color: Colors.teal,
                                      ),
                                      onPressed: () =>
                                          patientCtrl.reactivateWard(ward),
                                    ),
                                ],
                              ),
                          ],
                        ),
                      ),
                      if (index < wards.length - 1) const Divider(height: 24),
                    ],
                  );
                }),
              );
            }),
          ],
        ],
      ),
    );
  }

  void _showWardDialog(
    BuildContext context,
    PatientController patientCtrl, {
    Ward? existingWard,
  }) {
    final nameCtrl = TextEditingController(text: existingWard?.name ?? '');
    final codeCtrl = TextEditingController(text: existingWard?.code ?? '');
    final capCtrl = TextEditingController(
      text: existingWard?.capacity.toString() ?? '',
    );

    final formKey = GlobalKey<FormState>();

    bool isSaving = false;

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: Text(
                existingWard == null
                    ? 'Add Hospital Ward'
                    : 'Edit Hospital Ward',
              ),
              content: Form(
                key: formKey,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextFormField(
                        controller: nameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Ward Name (e.g. Male Medical Ward)',
                        ),
                        validator: (val) =>
                            val == null || val.isEmpty ? 'Required' : null,
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: codeCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Ward Code (e.g. MMW)',
                        ),
                        validator: (val) =>
                            val == null || val.isEmpty ? 'Required' : null,
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: capCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Bed Capacity (e.g. 20)',
                        ),
                        keyboardType: TextInputType.number,
                        validator: (val) {
                          if (val == null || val.isEmpty) return 'Required';
                          final num = int.tryParse(val);
                          if (num == null || num <= 0) {
                            return 'Must be a positive number';
                          }
                          return null;
                        },
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSaving ? null : () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: isSaving
                      ? null
                      : () async {
                          if (formKey.currentState!.validate()) {
                            setState(() => isSaving = true);
                            try {
                              final name = nameCtrl.text.trim();
                              final code = codeCtrl.text.trim().toUpperCase();
                              final capacity = int.parse(capCtrl.text.trim());

                              if (existingWard == null) {
                                final newWard = Ward(
                                  id: '',
                                  name: name,
                                  code: code,
                                  capacity: capacity,
                                  createdAt: DateTime.now(),
                                );
                                await patientCtrl.addWard(newWard);
                              } else {
                                final updatedWard = existingWard.copyWith(
                                  name: name,
                                  code: code,
                                  capacity: capacity,
                                );
                                await patientCtrl.updateWard(updatedWard);
                              }
                              if (context.mounted) {
                                Navigator.pop(context);
                              }
                            } finally {
                              if (context.mounted) {
                                setState(() => isSaving = false);
                              }
                            }
                          }
                        },
                  child: isSaving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(existingWard == null ? 'Create' : 'Save'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showDeleteConfirm(
    BuildContext context,
    PatientController patientCtrl,
    Ward ward,
  ) {
    final reasonCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Archive Hospital Ward'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Are you sure you want to archive "${ward.name}"? Past patient records and encounters will preserve this ward in their history, but it will no longer appear for new admissions.',
              ),
              const SizedBox(height: 16),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'Reason for Archiving (Optional)',
                  hintText: 'e.g. Ward closed for renovation, Reassigned',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange.shade800,
              ),
              onPressed: () async {
                final reason = reasonCtrl.text.trim().isNotEmpty
                    ? reasonCtrl.text.trim()
                    : 'Archived via administrative action';
                await patientCtrl.archiveWard(ward, reason: reason);
                if (context.mounted) {
                  Navigator.pop(context);
                }
              },
              child: const Text(
                'Archive Ward',
                style: TextStyle(color: Colors.white),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildOTConfigPanel(
    BuildContext context,
    ThemeData theme,
    bool isDark,
  ) {
    final authCtrl = Get.find<AuthController>();
    final surgeryCtrl = Get.find<SurgeryController>();
    final isAdmin = authCtrl.user.value?.isAdmin == true;

    return Container(
      padding: const EdgeInsets.all(24),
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
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Operation Theater (OT) Configuration',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Configure operation theaters and active surgical facilities.',
                      style: TextStyle(fontSize: 13, color: Colors.grey),
                    ),
                  ],
                ),
              ),
              if (isAdmin)
                ElevatedButton.icon(
                  icon: const Icon(LucideIcons.plus, size: 16),
                  label: const Text('Add OT', style: TextStyle(fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                  ),
                  onPressed: () => _showOTDialog(context, surgeryCtrl),
                ),
            ],
          ),
          const Divider(height: 32),

          if (!isAdmin) ...[
            const Row(
              children: [
                Icon(LucideIcons.lock, size: 16, color: Colors.grey),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Operation Theater configuration is locked. Contact a system administrator to manage hospital OTs.',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ),
              ],
            ),
          ] else ...[
            Obx(() {
              final ots = surgeryCtrl.operationTheaters;
              if (ots.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'No operation theaters configured. Click "Add OT" to create one.',
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.grey,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                );
              }

              return Column(
                children: List.generate(ots.length, (index) {
                  final ot = ots[index];
                  return Column(
                    children: [
                      RepaintBoundary(
                        key: ValueKey(ot.id),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        ot.name,
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15,
                                          color: ot.isActive
                                              ? null
                                              : Colors.grey,
                                          decoration: ot.isActive
                                              ? null
                                              : TextDecoration.lineThrough,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: ot.isActive
                                              ? Colors.green.withOpacity(0.12)
                                              : Colors.grey.withOpacity(0.2),
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                          border: Border.all(
                                            color: ot.isActive
                                                ? Colors.green
                                                : Colors.grey,
                                            width: 0.8,
                                          ),
                                        ),
                                        child: Text(
                                          ot.isActive ? 'Active' : 'Archived',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: ot.isActive
                                                ? Colors.green.shade800
                                                : Colors.grey.shade800,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Code: ${ot.code}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Colors.grey,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (isAdmin)
                              Row(
                                children: [
                                  IconButton(
                                    tooltip: 'Audit History',
                                    icon: const Icon(
                                      LucideIcons.history,
                                      size: 16,
                                      color: Colors.indigo,
                                    ),
                                    onPressed: () => MasterDataAuditDialog.show(
                                      context,
                                      title: ot.name,
                                      code: ot.code,
                                      isActive: ot.isActive,
                                      history: ot.history,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Edit OT',
                                    icon: const Icon(
                                      LucideIcons.edit2,
                                      size: 16,
                                      color: Colors.blue,
                                    ),
                                    onPressed: () => _showOTDialog(
                                      context,
                                      surgeryCtrl,
                                      existingOT: ot,
                                    ),
                                  ),
                                  if (ot.isActive)
                                    IconButton(
                                      tooltip: 'Archive OT',
                                      icon: const Icon(
                                        LucideIcons.archive,
                                        size: 16,
                                        color: Colors.orange,
                                      ),
                                      onPressed: () => _showDeleteOTConfirm(
                                        context,
                                        surgeryCtrl,
                                        ot,
                                      ),
                                    )
                                  else
                                    IconButton(
                                      tooltip: 'Reactivate OT',
                                      icon: const Icon(
                                        LucideIcons.archiveRestore,
                                        size: 16,
                                        color: Colors.teal,
                                      ),
                                      onPressed: () =>
                                          surgeryCtrl.reactivateOT(ot),
                                    ),
                                ],
                              ),
                          ],
                        ),
                      ),
                      if (index < ots.length - 1) const Divider(height: 24),
                    ],
                  );
                }),
              );
            }),
          ],
        ],
      ),
    );
  }

  void _showOTDialog(
    BuildContext context,
    SurgeryController surgeryCtrl, {
    OperationTheater? existingOT,
  }) {
    final nameCtrl = TextEditingController(text: existingOT?.name ?? '');
    final codeCtrl = TextEditingController(text: existingOT?.code ?? '');

    final formKey = GlobalKey<FormState>();

    bool isSaving = false;

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: Text(
                existingOT == null
                    ? 'Add Operation Theater'
                    : 'Edit Operation Theater',
              ),
              content: Form(
                key: formKey,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextFormField(
                        controller: nameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'OT Name (e.g. Operating Room 1)',
                        ),
                        validator: (val) =>
                            val == null || val.isEmpty ? 'Required' : null,
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: codeCtrl,
                        decoration: const InputDecoration(
                          labelText: 'OT Code (e.g. OT-1)',
                        ),
                        validator: (val) =>
                            val == null || val.isEmpty ? 'Required' : null,
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSaving ? null : () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: isSaving
                      ? null
                      : () async {
                          if (formKey.currentState!.validate()) {
                            setState(() => isSaving = true);
                            try {
                              final name = nameCtrl.text.trim();
                              final code = codeCtrl.text.trim().toUpperCase();

                              if (existingOT == null) {
                                final newOT = OperationTheater(
                                  id: '',
                                  name: name,
                                  code: code,
                                  createdAt: DateTime.now(),
                                );
                                await surgeryCtrl.addOT(newOT);
                              } else {
                                final updatedOT = existingOT.copyWith(
                                  name: name,
                                  code: code,
                                );
                                await surgeryCtrl.updateOT(updatedOT);
                              }
                              if (context.mounted) {
                                Navigator.pop(context);
                              }
                            } finally {
                              if (context.mounted) {
                                setState(() => isSaving = false);
                              }
                            }
                          }
                        },
                  child: isSaving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(existingOT == null ? 'Create' : 'Save'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showDeleteOTConfirm(
    BuildContext context,
    SurgeryController surgeryCtrl,
    OperationTheater ot,
  ) {
    final reasonCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Archive Operation Theater'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Are you sure you want to archive "${ot.name}"? Past surgery records will preserve this theater in their audit history, but it will no longer appear for new bookings.',
              ),
              const SizedBox(height: 16),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'Reason for Archiving (Optional)',
                  hintText:
                      'e.g. Maintenance, Sterilization overhaul, Decommissioned',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange.shade800,
              ),
              onPressed: () async {
                final reason = reasonCtrl.text.trim().isNotEmpty
                    ? reasonCtrl.text.trim()
                    : 'Archived via administrative action';
                await surgeryCtrl.archiveOT(ot, reason: reason);
                if (context.mounted) {
                  Navigator.pop(context);
                }
              },
              child: const Text(
                'Archive OT',
                style: TextStyle(color: Colors.white),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildOutpatientClinicConfigPanel(
    BuildContext context,
    ThemeData theme,
    bool isDark,
  ) {
    final authCtrl = Get.find<AuthController>();
    final patientCtrl = Get.find<PatientController>();
    final isAdmin = authCtrl.user.value?.isAdmin == true;

    return Container(
      padding: const EdgeInsets.all(24),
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
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          LucideIcons.stethoscope,
                          size: 22,
                          color: Color(0xFF0D9488),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Outpatient Clinics & Schedules',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Configure outpatient clinics, operating days, and working hours for patient scheduling.',
                      style: TextStyle(fontSize: 13, color: Colors.grey),
                    ),
                  ],
                ),
              ),
              if (isAdmin)
                ElevatedButton.icon(
                  icon: const Icon(LucideIcons.plus, size: 16),
                  label: const Text(
                    'Add Clinic',
                    style: TextStyle(fontSize: 12),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0D9488),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                  ),
                  onPressed: () => _showClinicDialog(context, patientCtrl),
                ),
            ],
          ),
          const Divider(height: 32),

          if (!isAdmin) ...[
            const Row(
              children: [
                Icon(LucideIcons.lock, size: 16, color: Colors.grey),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Outpatient clinic configuration is locked. Contact a system administrator to manage clinics.',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ),
              ],
            ),
          ] else ...[
            Obx(() {
              final clinics = patientCtrl.outpatientClinics;
              if (clinics.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'No outpatient clinics configured. Click "Add Clinic" to create one.',
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.grey,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                );
              }

              return Column(
                children: List.generate(clinics.length, (index) {
                  final clinic = clinics[index];
                  return Column(
                    children: [
                      RepaintBoundary(
                        key: ValueKey(clinic.id),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        clinic.name,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.teal.withValues(
                                            alpha: 0.1,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                          border: Border.all(
                                            color: Colors.teal.withValues(
                                              alpha: 0.3,
                                            ),
                                          ),
                                        ),
                                        child: Text(
                                          clinic.code,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.teal,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 12,
                                    runSpacing: 4,
                                    children: [
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            LucideIcons.calendarDays,
                                            size: 14,
                                            color: Colors.grey,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            clinic.formattedDays,
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: Colors.grey,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ],
                                      ),
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            LucideIcons.clock,
                                            size: 14,
                                            color: Colors.grey,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            clinic.formattedHours,
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: Colors.grey,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (clinic.attendingDoctor != null &&
                                          clinic.attendingDoctor!.isNotEmpty)
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(
                                              LucideIcons.userCheck,
                                              size: 14,
                                              color: Colors.grey,
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              clinic.attendingDoctor!,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                color: Colors.grey,
                                              ),
                                            ),
                                          ],
                                        ),
                                      if (clinic.location != null &&
                                          clinic.location!.isNotEmpty)
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(
                                              LucideIcons.mapPin,
                                              size: 14,
                                              color: Colors.grey,
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              clinic.location!,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                color: Colors.grey,
                                              ),
                                            ),
                                          ],
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            Row(
                              children: [
                                IconButton(
                                  tooltip: 'Audit History',
                                  icon: const Icon(
                                    LucideIcons.history,
                                    size: 16,
                                    color: Colors.indigo,
                                  ),
                                  onPressed: () => MasterDataAuditDialog.show(
                                    context,
                                    title: clinic.name,
                                    code: clinic.code,
                                    isActive: clinic.isActive,
                                    history: clinic.history,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Edit Clinic',
                                  icon: const Icon(
                                    LucideIcons.edit2,
                                    size: 16,
                                    color: Colors.blue,
                                  ),
                                  onPressed: () => _showClinicDialog(
                                    context,
                                    patientCtrl,
                                    existingClinic: clinic,
                                  ),
                                ),
                                if (clinic.isActive)
                                  IconButton(
                                    tooltip: 'Archive Clinic',
                                    icon: const Icon(
                                      LucideIcons.archive,
                                      size: 16,
                                      color: Colors.orange,
                                    ),
                                    onPressed: () => _showDeleteClinicConfirm(
                                      context,
                                      patientCtrl,
                                      clinic,
                                    ),
                                  )
                                else
                                  IconButton(
                                    tooltip: 'Reactivate Clinic',
                                    icon: const Icon(
                                      LucideIcons.archiveRestore,
                                      size: 16,
                                      color: Colors.teal,
                                    ),
                                    onPressed: () => patientCtrl
                                        .reactivateOutpatientClinic(clinic),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (index < clinics.length - 1) const Divider(height: 24),
                    ],
                  );
                }),
              );
            }),
          ],
        ],
      ),
    );
  }

  void _showClinicDialog(
    BuildContext context,
    PatientController patientCtrl, {
    OutpatientClinic? existingClinic,
  }) {
    final nameCtrl = TextEditingController(text: existingClinic?.name ?? '');
    final codeCtrl = TextEditingController(text: existingClinic?.code ?? '');
    final startCtrl = TextEditingController(
      text: existingClinic?.startTime ?? '08:00',
    );
    final endCtrl = TextEditingController(
      text: existingClinic?.endTime ?? '14:00',
    );
    final doctorCtrl = TextEditingController(
      text: existingClinic?.attendingDoctor ?? '',
    );
    final locationCtrl = TextEditingController(
      text: existingClinic?.location ?? '',
    );

    final selectedDays = List<int>.from(
      existingClinic?.availableDays ?? [1, 2, 3, 4, 5],
    );

    final formKey = GlobalKey<FormState>();

    bool isSaving = false;

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setStateModal) {
            return AlertDialog(
              title: Text(
                existingClinic == null
                    ? 'Add Outpatient Clinic'
                    : 'Edit Outpatient Clinic',
              ),
              content: Form(
                key: formKey,
                child: SizedBox(
                  width: 520,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: TextFormField(
                                controller: nameCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Clinic Name *',
                                  hintText: 'e.g. Cardiology Specialty Clinic',
                                ),
                                validator: (val) =>
                                    val == null || val.trim().isEmpty
                                    ? 'Required'
                                    : null,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 1,
                              child: TextFormField(
                                controller: codeCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Clinic Code *',
                                  hintText: 'e.g. OPD-CARD',
                                ),
                                validator: (val) =>
                                    val == null || val.trim().isEmpty
                                    ? 'Required'
                                    : null,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Operating Weekdays *',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          children: List.generate(7, (idx) {
                            final dayNum = idx + 1; // 1 = Mon .. 7 = Sun
                            final isSelected = selectedDays.contains(dayNum);
                            final dayLabel =
                                OutpatientClinic.shortDayNames[idx];
                            return FilterChip(
                              label: Text(dayLabel),
                              selected: isSelected,
                              selectedColor: const Color(
                                0xFF0D9488,
                              ).withValues(alpha: 0.2),
                              checkmarkColor: const Color(0xFF0D9488),
                              onSelected: (bool selected) {
                                setStateModal(() {
                                  if (selected) {
                                    if (!selectedDays.contains(dayNum)) {
                                      selectedDays.add(dayNum);
                                    }
                                  } else {
                                    selectedDays.remove(dayNum);
                                  }
                                });
                              },
                            );
                          }),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: startCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Start Working Hour',
                                  hintText: '08:00',
                                  prefixIcon: Icon(LucideIcons.clock, size: 16),
                                ),
                                validator: (val) =>
                                    val == null || val.trim().isEmpty
                                    ? 'Required'
                                    : null,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: endCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'End Working Hour',
                                  hintText: '14:00',
                                  prefixIcon: Icon(LucideIcons.clock, size: 16),
                                ),
                                validator: (val) =>
                                    val == null || val.trim().isEmpty
                                    ? 'Required'
                                    : null,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: doctorCtrl,
                                decoration: const InputDecoration(
                                  labelText:
                                      'Default Attending Doctor (Optional)',
                                  hintText: 'e.g. Dr. Sarah Jenkins',
                                  prefixIcon: Icon(
                                    LucideIcons.userCheck,
                                    size: 16,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: locationCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Location / Room (Optional)',
                                  hintText: 'e.g. Room 101, Main Wing',
                                  prefixIcon: Icon(
                                    LucideIcons.mapPin,
                                    size: 16,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSaving ? null : () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0D9488),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: isSaving
                      ? null
                      : () async {
                          if (formKey.currentState!.validate()) {
                            if (selectedDays.isEmpty) {
                              Get.snackbar(
                                'Select Day',
                                'Please select at least one operating day for the clinic.',
                                snackPosition: SnackPosition.BOTTOM,
                              );
                              return;
                            }

                            setStateModal(() => isSaving = true);
                            try {
                              final name = nameCtrl.text.trim();
                              final code = codeCtrl.text.trim().toUpperCase();
                              final start = startCtrl.text.trim();
                              final end = endCtrl.text.trim();
                              final doctor = doctorCtrl.text.trim().isNotEmpty
                                  ? doctorCtrl.text.trim()
                                  : null;
                              final location =
                                  locationCtrl.text.trim().isNotEmpty
                                  ? locationCtrl.text.trim()
                                  : null;

                              if (existingClinic == null) {
                                final newClinic = OutpatientClinic(
                                  id: '',
                                  name: name,
                                  code: code,
                                  availableDays: selectedDays,
                                  startTime: start,
                                  endTime: end,
                                  attendingDoctor: doctor,
                                  location: location,
                                  createdAt: DateTime.now(),
                                );
                                await patientCtrl.addOutpatientClinic(
                                  newClinic,
                                );
                              } else {
                                final updatedClinic = existingClinic.copyWith(
                                  name: name,
                                  code: code,
                                  availableDays: selectedDays,
                                  startTime: start,
                                  endTime: end,
                                  attendingDoctor: doctor,
                                  location: location,
                                );
                                await patientCtrl.updateOutpatientClinic(
                                  updatedClinic,
                                );
                              }
                              if (context.mounted) {
                                Navigator.pop(context);
                              }
                            } finally {
                              if (context.mounted) {
                                setStateModal(() => isSaving = false);
                              }
                            }
                          }
                        },
                  child: isSaving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          existingClinic == null
                              ? 'Create Clinic'
                              : 'Save Changes',
                        ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showDeleteClinicConfirm(
    BuildContext context,
    PatientController patientCtrl,
    OutpatientClinic clinic,
  ) {
    final reasonCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Archive Outpatient Clinic'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Are you sure you want to archive "${clinic.name}"? Past patient records and appointments will preserve this clinic in their history, but it will no longer appear for new bookings.',
              ),
              const SizedBox(height: 16),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'Reason for Archiving (Optional)',
                  hintText: 'e.g. Schedule discontinued, Specialist reassigned',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange.shade800,
              ),
              onPressed: () async {
                final reason = reasonCtrl.text.trim().isNotEmpty
                    ? reasonCtrl.text.trim()
                    : 'Archived via administrative action';
                await patientCtrl.archiveOutpatientClinic(
                  clinic,
                  reason: reason,
                );
                if (context.mounted) {
                  Navigator.pop(context);
                }
              },
              child: const Text(
                'Archive Clinic',
                style: TextStyle(color: Colors.white),
              ),
            ),
          ],
        );
      },
    );
  }
}
