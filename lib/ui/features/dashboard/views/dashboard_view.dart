import 'package:flutter/material.dart';
import '../widgets/dashboard_home_widgets.dart';
import '../../workspace/widget_surface/controllers/surface_layout_controller.dart';
import '../../workspace/widget_surface/widgets/surface_edit_bar.dart';
import '../../workspace/widget_surface/widgets/surface_gallery_dialog.dart';
import '../../workspace/widget_surface/widgets/surface_grid.dart';
import '../../workspace/widget_surface/widgets/surface_layout_notice.dart';
import 'package:intl/intl.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/routes/app_routes.dart';
import '../../auth/widgets/shared_device_settings_card.dart';
import '../widgets/checkpoint_form_catalog_panel.dart';
import '../widgets/clinic_quick_orders_dialog.dart';
import '../widgets/clinic_vaccine_schedule_dialog.dart';
import '../widgets/note_type_catalog_panel.dart';
import '../widgets/clinical_plan_templates_panel.dart';
import '../widgets/shared_dictionary_panel.dart';
import '../widgets/smart_phrases_panel.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../controllers/dashboard_controller.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/views/patient_list_view.dart';
import '../../patient/views/unidentified_patients_view.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../surgery/views/surgery_calendar_view.dart';
import '../../surgery/controllers/surgery_controller.dart';
import '../../../../data/models/ward.dart';
import '../../../../data/models/operation_theater.dart';
import '../../../../data/models/outpatient_clinic.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/app_permissions.dart';
import 'inpatient_portal_view.dart';
import 'opd_portal_view.dart';
import 'er_portal_view.dart';
import 'lab_portal_view.dart';
import 'radiology_portal_view.dart';
import '../../pharmacy/views/pharmacy_portal_view.dart';
import '../../admin/views/user_management_view.dart';
import '../widgets/master_data_audit_dialog.dart';
import '../widgets/care_unit_config_panels.dart';
import 'pathways_portal_view.dart';
import 'physio_portal_view.dart';
import 'mhpss_portal_view.dart';
import 'results_inbox_view.dart';
import '../../bloodbank/views/blood_bank_portal_view.dart';
import '../../mci/views/mci_portal_view.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import '../widgets/lab_round_times_panel.dart';
import '../widgets/history_review_intervals_panel.dart';
import '../widgets/settings_sections.dart';
import '../../../../app/routes/app_router.dart';

/// Names the body widget for each dashboard section.
///
/// The sidebar, header, and mobile drawer that used to live here now belong to
/// [WorkspaceShell], which a ShellRoute keeps alive across navigation so that
/// chrome (and, from Stage 2, the patient tab strip) survives route changes.
/// See `docs/patient-tabs-design.md`.
class DashboardView extends StatelessWidget {
  final Widget body;

  const DashboardView({super.key, required this.body});

  factory DashboardView.overview() =>
      const DashboardView(body: _MetricsDashboardTab());

  factory DashboardView.patients() =>
      const DashboardView(body: PatientListView());

  factory DashboardView.unidentifiedPatients() =>
      const DashboardView(body: UnidentifiedPatientsView());

  factory DashboardView.opdPortal() =>
      const DashboardView(body: OpdPortalTab());

  factory DashboardView.erPortal() =>
      const DashboardView(body: ErPortalTab());

  factory DashboardView.otPortal() =>
      const DashboardView(body: SurgeryCalendarView());

  factory DashboardView.inpatientPortal() =>
      const DashboardView(body: InpatientPortalTab());

  factory DashboardView.pathwaysPortal() =>
      const DashboardView(body: PathwaysPortalTab());

  factory DashboardView.physioPortal() =>
      const DashboardView(body: PhysioPortalTab());

  factory DashboardView.mhpssPortal() =>
      const DashboardView(body: MhpssPortalTab());

  factory DashboardView.resultsInbox() =>
      const DashboardView(body: ResultsInboxTab());

  factory DashboardView.settings({String? section}) =>
      DashboardView(body: _SettingsTab(section: SettingsSection.fromSlug(section)));

  factory DashboardView.labPortal() =>
      const DashboardView(body: LabPortalTab());

  factory DashboardView.radiologyPortal() =>
      const DashboardView(body: RadiologyPortalTab());

  factory DashboardView.bloodBank() =>
      const DashboardView(body: BloodBankPortalTab());

  factory DashboardView.pharmacyPortal({String? initialTab}) =>
      DashboardView(
        body: PharmacyPortalTab(initialTabSlug: initialTab),
      );

  factory DashboardView.userManagement() =>
      const DashboardView(body: UserManagementView());

  factory DashboardView.mciPortal({String? initialTab}) =>
      DashboardView(body: MciPortalTab(initialTab: initialTab));

  @override
  Widget build(BuildContext context) => body;
}

// -------------------------------------------------------------
// METRICS WORKSPACE TAB
// -------------------------------------------------------------

class _MetricsDashboardTab extends StatefulWidget {
  const _MetricsDashboardTab();

  @override
  State<_MetricsDashboardTab> createState() => _MetricsDashboardTabState();
}

class _MetricsDashboardTabState extends State<_MetricsDashboardTab> {
  late final SurfaceLayoutController _layoutCtrl;

  @override
  void initState() {
    super.initState();
    // Same shape as the encounter chart's overview: tagged by surface, kept, and
    // resolved here rather than in build because creating it reconciles and can
    // write. See docs/customisable-widget-surfaces-design.md.
    final registry = DashboardHomeWidgets.instance;
    _layoutCtrl = Get.isRegistered<SurfaceLayoutController>(
            tag: registry.surfaceKey)
        ? Get.find<SurfaceLayoutController>(tag: registry.surfaceKey)
        : Get.put<SurfaceLayoutController>(
            SurfaceLayoutController(registry),
            tag: registry.surfaceKey,
            permanent: true,
          );
  }

  @override
  Widget build(BuildContext context) {
    final dashCtrl = Get.find<DashboardController>();
    final authCtrl = Get.find<AuthController>();
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final registry = DashboardHomeWidgets.instance;
    final surfaceArgs = DashboardHomeArgs(dashCtrl: dashCtrl);

    return Stack(
      children: [
        SingleChildScrollView(
      padding: const EdgeInsets.all(24.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Hero Welcome Card (Greeting + Date + Role + Operational Day)
          Obx(() {
            final user = authCtrl.user.value;
            final now = DateTime.now();
            final hour = now.hour;
            final timeGreeting = hour < 12
                ? 'Good morning'
                : (hour < 17 ? 'Good afternoon' : 'Good evening');
            final formattedDate = DateFormat('EEEE, d MMMM yyyy').format(now);
            final roleName =
                user == null ? '' : authCtrl.getRoleDisplayName(user.role);

            return LayoutBuilder(
              builder: (context, constraints) {
                final isNarrow = constraints.maxWidth < 600;

                final greetingSection = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '$timeGreeting, ${user?.name ?? 'Staff'}',
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        letterSpacing: -0.3,
                      ),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (roleName.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: const Color(0xFF0D9488).withValues(alpha: 0.25),
                                width: 0.8,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  LucideIcons.shieldCheck,
                                  size: 13,
                                  color: Color(0xFF0D9488),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  roleName,
                                  style: const TextStyle(
                                    color: Color(0xFF0D9488),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        Text(
                          'Clinician Workspace',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: isDark ? Colors.white60 : const Color(0xFF64748B),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ],
                );

                final dateAndStatusSection = Column(
                  crossAxisAlignment:
                      isNarrow ? CrossAxisAlignment.start : CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          LucideIcons.calendar,
                          size: 14,
                          color: isDark ? Colors.white60 : const Color(0xFF64748B),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          formattedDate,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: isDark ? Colors.white70 : const Color(0xFF334155),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: const Color(0xFF10B981).withValues(alpha: 0.25),
                          width: 0.8,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: const BoxDecoration(
                              color: Color(0xFF10B981),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Hospital Day: 8 AM – 8 AM',
                            style: TextStyle(
                              color: isDark
                                  ? const Color(0xFF34D399)
                                  : const Color(0xFF047857),
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );

                return Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: isDark
                          ? [
                              const Color(0xFF1E293B),
                              const Color(0xFF0F172A),
                            ]
                          : [
                              const Color(0xFFF8FAFC),
                              Colors.white,
                            ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFE2E8F0),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color:
                            Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: isNarrow
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            greetingSection,
                            const SizedBox(height: 14),
                            const Divider(height: 1),
                            const SizedBox(height: 12),
                            dateAndStatusSection,
                          ],
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(child: greetingSection),
                            const SizedBox(width: 16),
                            dateAndStatusSection,
                          ],
                        ),
                );
              },
            );
          }),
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
          // 3. The customisable part of the dashboard.
          //
          // Two hardcoded GridView.count blocks under two fixed headings used to
          // live here — four daily tiles across, then three monthly totals. The
          // arrangement is now the clinician's; the default reproduces exactly
          // that layout. See docs/customisable-widget-surfaces-design.md.
          SurfaceLayoutNotice(controller: _layoutCtrl),
          SurfaceNewWidgetNotice(controller: _layoutCtrl),
          SurfaceCustomiseButton(controller: _layoutCtrl),
          SurfaceEditBar(
            controller: _layoutCtrl,
            onAddWidget: () => showSurfaceGallery<DashboardHomeArgs>(
              context: context,
              registry: registry,
              controller: _layoutCtrl,
              args: surfaceArgs,
              currentRoleId: authCtrl.user.value?.role,
            ),
          ),
          // Tracks the arrangement only; the grid subscribes to edit mode
          // itself, under its own Obx.
          Obx(
            () => SurfaceGrid<DashboardHomeArgs>(
              registry: registry,
              args: surfaceArgs,
              controller: _layoutCtrl,
              placements: _layoutCtrl.layout.value.placements,
            ),
          ),
        ],
      ),
        ),
        SurfaceEditDonePill(controller: _layoutCtrl),
      ],
    );
  }

}

// -------------------------------------------------------------
// SETTINGS / CONFIG WORKSPACE TAB
// -------------------------------------------------------------

/// The facility's settings: a list of sections, one open at a time.
///
/// The open section is the route's `?section=`. A wide screen shows the list
/// beside it and opens the first section when none is named; a narrow one
/// shows the list on its own page and each section on another.
class _SettingsTab extends StatefulWidget {
  final SettingsSection? section;

  const _SettingsTab({this.section});

  @override
  State<_SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<_SettingsTab> {
  void _open(SettingsSection section) => context.go(section.location);

  /// The catalogues kept in their portals, for those who may open them.
  List<SettingsLink> _catalogueLinks() {
    final authCtrl = Get.find<AuthController>();
    bool may(String route) => AppRouter.mayOpenSection(route, authCtrl.can);
    return [
      if (may(Routes.PHARMACY_PORTAL))
        SettingsLink(
          label: 'Pharmacy formulary',
          icon: LucideIcons.pill,
          onTap: () => context.go('${Routes.PHARMACY_PORTAL}/formulary'),
        ),
      if (may(Routes.LAB_PORTAL))
        SettingsLink(
          label: 'Laboratory tests',
          icon: LucideIcons.flaskConical,
          onTap: () => context.go('${Routes.LAB_PORTAL}?mode=catalog'),
        ),
      if (may(Routes.RADIOLOGY_PORTAL))
        SettingsLink(
          label: 'Imaging studies',
          icon: LucideIcons.scan,
          onTap: () => context.go('${Routes.RADIOLOGY_PORTAL}?view=catalog'),
        ),
    ];
  }

  Widget _sectionBody(BuildContext context, SettingsSection section) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return switch (section) {
      SettingsSection.clinics => _buildOutpatientClinicConfigPanel(context, theme, isDark),
      SettingsSection.erRooms => const ErRoomConfigPanel(),
      SettingsSection.wards => _buildWardConfigPanel(context, theme, isDark),
      SettingsSection.theatres => _buildOTConfigPanel(context, theme, isDark),
      SettingsSection.serviceLines => const ServiceLineConfigPanel(),
      SettingsSection.modules => const ClinicalModulesConfigPanel(),
      SettingsSection.noteTypes => const NoteTypeCatalogPanel(),
      SettingsSection.carePrompts => const CheckpointFormCatalogPanel(),
      SettingsSection.planTemplates => const ClinicalPlanTemplatesPanel(),
      SettingsSection.smartPhrases => const SmartPhrasesPanel(),
      SettingsSection.dictionary => const SharedDictionaryPanel(),
      SettingsSection.roundTimes => const LabRoundTimesPanel(),
      SettingsSection.reviewIntervals => const HistoryReviewIntervalsPanel(),
      SettingsSection.device => const SharedDeviceSettingsCard(),
    };
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final padding = AppInsets.pageFor(constraints.maxWidth);
        final wide = constraints.maxWidth / AppDimensions.textFactor(context) >= AppBreakpoints.twoColumn;
        final title = Text('Settings', style: context.text.pageTitleCompact);

        if (!wide) {
          final section = widget.section;
          if (section == null) {
            return SingleChildScrollView(
              key: const PageStorageKey('settings-list'),
              padding: padding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  title,
                  const SizedBox(height: AppSpacing.md),
                  SettingsSectionNav(
                    selected: null,
                    chevrons: true,
                    links: _catalogueLinks(),
                    onSelected: _open,
                  ),
                ],
              ),
            );
          }
          return SingleChildScrollView(
            key: PageStorageKey('settings-${section.slug}'),
            padding: padding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    key: const Key('settings-back'),
                    icon: const Icon(LucideIcons.chevronLeft, size: AppDimensions.iconSm),
                    label: const Text('All settings'),
                    onPressed: () => context.go(Routes.SETTINGS),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                _sectionBody(context, section),
              ],
            ),
          );
        }

        final section = widget.section ?? SettingsSection.values.first;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              // As wide as the app's own sidebar, grown with the text.
              width: AppDimensions.scaled(context, AppDimensions.sidebarWidth),
              child: SingleChildScrollView(
                padding: padding.copyWith(right: 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                      child: title,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    SettingsSectionNav(
                      selected: section,
                      links: _catalogueLinks(),
                      onSelected: _open,
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                key: PageStorageKey('settings-${section.slug}'),
                padding: padding,
                child: Align(
                  alignment: AlignmentDirectional.topStart,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: AppDimensions.readingMaxWidth),
                    child: _sectionBody(context, section),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildWardConfigPanel(
    BuildContext context,
    ThemeData theme,
    bool isDark,
  ) {
    final authCtrl = Get.find<AuthController>();
    final patientCtrl = Get.find<PatientController>();

    return Obx(() {
      final canConfigure = authCtrl.can(AppPermissions.configureFacility);
      final wards = patientCtrl.wards;
      final _ = patientCtrl.serviceLines.length;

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
                if (canConfigure)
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

            if (!canConfigure) ...[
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
              if (wards.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'No wards configured. Click "Add Ward" to create one.',
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.grey,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                )
              else
                Column(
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
                                  WardCareUnitSummary(ward: ward),
                                ],
                              ),
                            ),
                            if (canConfigure)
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
              ),
            ],
          ],
        ),
      );
    });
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
    String? serviceLineId = existingWard?.serviceLineId;
    Gender? genderRestriction = existingWard?.genderRestriction;
    final overflowIds = <String>[...?existingWard?.overflowWardIds];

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
                child: SizedBox(
                  width: 480,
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
                      const SizedBox(height: 16),
                      ServiceLineDropdown(
                        lines: patientCtrl.serviceLines,
                        value: serviceLineId,
                        onChanged: (id) => setState(() => serviceLineId = id),
                      ),
                      const SizedBox(height: 16),
                      DropdownButtonFormField<Gender?>(
                        initialValue: genderRestriction,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Admits',
                          prefixIcon: Icon(LucideIcons.user, size: 16),
                          helperText: 'Enforced at admission.',
                        ),
                        items: const [
                          DropdownMenuItem<Gender?>(
                            value: null,
                            child: Text('All patients (mixed ward)'),
                          ),
                          DropdownMenuItem<Gender?>(
                            value: Gender.female,
                            child: Text('Female patients only'),
                          ),
                          DropdownMenuItem<Gender?>(
                            value: Gender.male,
                            child: Text('Male patients only'),
                          ),
                        ],
                        onChanged: (g) => setState(() => genderRestriction = g),
                      ),
                      const SizedBox(height: 16),
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Overflow wards',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'When this ward is full, its patients are offered these wards, in the order picked.',
                          style: TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final w in patientCtrl.wards.where(
                              (w) =>
                                  w.id != existingWard?.id &&
                                  (w.isActive || overflowIds.contains(w.id)),
                            ))
                              FilterChip(
                                label: Text(
                                  overflowIds.contains(w.id)
                                      ? '${overflowIds.indexOf(w.id) + 1}. ${w.name}'
                                      : w.name,
                                ),
                                selected: overflowIds.contains(w.id),
                                onSelected: (on) => setState(
                                  () => on
                                      ? overflowIds.add(w.id)
                                      : overflowIds.remove(w.id),
                                ),
                              ),
                          ],
                        ),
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
                                  serviceLineId: serviceLineId,
                                  genderRestriction: genderRestriction,
                                  overflowWardIds: overflowIds,
                                );
                                await patientCtrl.addWard(newWard);
                              } else {
                                final updatedWard = existingWard.copyWith(
                                  name: name,
                                  code: code,
                                  capacity: capacity,
                                  serviceLineId: serviceLineId,
                                  genderRestriction: genderRestriction,
                                  overflowWardIds: overflowIds,
                                  clearServiceLineId: serviceLineId == null,
                                  clearGenderRestriction:
                                      genderRestriction == null,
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

    return Obx(() {
      final canConfigure = authCtrl.can(AppPermissions.configureFacility);
      final ots = surgeryCtrl.operationTheaters;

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
                if (canConfigure)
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

            if (!canConfigure) ...[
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
              if (ots.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'No operation theaters configured. Click "Add OT" to create one.',
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.grey,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                )
              else
                Column(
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
                            if (canConfigure)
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
              ),
            ],
          ],
        ),
      );
    });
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

    return Obx(() {
      final canConfigure = authCtrl.can(AppPermissions.configureFacility);
      final clinics = patientCtrl.outpatientClinics;
      final _ = patientCtrl.serviceLines.length;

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
                if (canConfigure)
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

            if (!canConfigure) ...[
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
              if (clinics.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'No outpatient clinics configured. Click "Add Clinic" to create one.',
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.grey,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                )
              else
                Column(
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
                                      if (clinic.dailyCapacity != null)
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              LucideIcons.users,
                                              size: AppDimensions.iconXs,
                                              color: context.colors.textMuted,
                                            ),
                                            const SizedBox(width: AppSpacing.xs),
                                            Text(
                                              'Up to ${clinic.dailyCapacity} a day',
                                              style: context.text.caption,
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
                                      if (clinic.serviceLineId != null)
                                        ServiceLineChipById(
                                          id: clinic.serviceLineId!,
                                        ),
                                    ],
                                  ),
                                  // The one-tap orders its consultation
                                  // screen offers.
                                  if (canConfigure)
                                    Padding(
                                      padding: const EdgeInsets.only(
                                        top: AppSpacing.xs,
                                      ),
                                      child: TextButton.icon(
                                        key: Key(
                                          'clinic-quick-orders-${clinic.id}',
                                        ),
                                        icon: const Icon(
                                          LucideIcons.zap,
                                          size: AppDimensions.iconSm,
                                        ),
                                        label: Text(
                                          'Quick orders (${clinic.quickOrders.length})',
                                        ),
                                        onPressed: () =>
                                            ClinicQuickOrdersDialog.show(
                                          context,
                                          clinic,
                                        ),
                                      ),
                                    ),
                                  // The childhood doses its care gaps check.
                                  if (canConfigure)
                                    TextButton.icon(
                                      key: Key(
                                        'clinic-vaccine-schedule-${clinic.id}',
                                      ),
                                      icon: const Icon(
                                        LucideIcons.syringe,
                                        size: AppDimensions.iconSm,
                                      ),
                                      label: Text(
                                        clinic.vaccineSchedule == null
                                            ? 'Vaccine schedule (WHO EPI)'
                                            : 'Vaccine schedule (own, ${clinic.vaccineSchedule!.length} doses)',
                                      ),
                                      onPressed: () =>
                                          ClinicVaccineScheduleDialog.show(
                                        context,
                                        clinic,
                                      ),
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
              ),
            ],
          ],
        ),
      );
    });
  }

  /// When the board turns this clinic's waits amber and red, in minutes;
  /// blank keeps the standard (OpdWaitLimits.standard).
  Widget _waitLimitFields(
    BuildContext context,
    TextEditingController waitLong,
    TextEditingController waitTooLong,
    TextEditingController readyLong,
    TextEditingController readyTooLong,
  ) {
    const standard = OpdWaitLimits.standard;
    String? whole(String? v) {
      final t = v?.trim() ?? '';
      if (t.isEmpty) return null;
      final n = int.tryParse(t);
      return n == null || n < 1 ? 'Whole minutes, or blank' : null;
    }

    String? after(String? v, TextEditingController amber, Duration fallback) {
      final own = whole(v);
      if (own != null) return own;
      final red = int.tryParse(v?.trim() ?? '');
      if (red == null) return null;
      final from = int.tryParse(amber.text.trim()) ?? fallback.inMinutes;
      return red <= from ? 'After amber ($from min)' : null;
    }

    Widget field(String key, TextEditingController c, String label, Duration fallback,
            {String? Function(String?)? validator}) =>
        TextFormField(
          key: Key('clinic-$key'),
          controller: c,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: label, hintText: '${fallback.inMinutes}'),
          validator: validator ?? whole,
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Wait colours on the board (minutes; blank for the standard)', style: context.text.label),
        const SizedBox(height: AppSpacing.sm),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: field('wait-long', waitLong, 'Waiting: amber after', standard.waitLong)),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: field('wait-too-long', waitTooLong, 'red after', standard.waitTooLong,
                  validator: (v) => after(v, waitLong, standard.waitLong)),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: field('ready-long', readyLong, 'Ready: amber after', standard.readyLong)),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: field('ready-too-long', readyTooLong, 'red after', standard.readyTooLong,
                  validator: (v) => after(v, readyLong, standard.readyLong)),
            ),
          ],
        ),
      ],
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
    final capacityCtrl = TextEditingController(
      text: existingClinic?.dailyCapacity?.toString() ?? '',
    );
    // Its rooms, comma separated, in the order the board offers them.
    final roomsCtrl = TextEditingController(
      text: existingClinic?.rooms.join(', ') ?? '',
    );
    List<String> roomsOf(String text) => [
          for (final r in text.split(','))
            if (r.trim().isNotEmpty) r.trim(),
        ];
    // Its wait limits in minutes; blank keeps the standard ones.
    TextEditingController minutes(int? v) => TextEditingController(text: v?.toString() ?? '');
    final waitLongCtrl = minutes(existingClinic?.waitLongMinutes);
    final waitTooLongCtrl = minutes(existingClinic?.waitTooLongMinutes);
    final readyLongCtrl = minutes(existingClinic?.readyLongMinutes);
    final readyTooLongCtrl = minutes(existingClinic?.readyTooLongMinutes);

    final selectedDays = List<int>.from(
      existingClinic?.availableDays ?? [1, 2, 3, 4, 5],
    );
    String? serviceLineId = existingClinic?.serviceLineId;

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
                              color: AppChip.fill(context, selected: const Color(
                                0xFF0D9488,
                              ).withValues(alpha: 0.2)),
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
                        const SizedBox(height: 16),
                        TextFormField(
                          key: const Key('clinic-daily-capacity'),
                          controller: capacityCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Patients a day (optional)',
                            hintText: 'e.g. 30. Booking past it is warned about, not refused.',
                            prefixIcon: Icon(LucideIcons.users, size: 16),
                          ),
                          validator: (v) {
                            final t = v?.trim() ?? '';
                            if (t.isEmpty) return null;
                            final n = int.tryParse(t);
                            return n == null || n < 1 ? 'A whole number, 1 or more, or blank' : null;
                          },
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        TextFormField(
                          key: const Key('clinic-rooms'),
                          controller: roomsCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Rooms (optional)',
                            hintText: 'e.g. Room 1, Room 2, Dressing room',
                            helperText: 'Offered when a patient is roomed, and shown free or taken on the board.',
                            prefixIcon: Icon(LucideIcons.doorOpen, size: AppDimensions.iconSm),
                          ),
                        ),
                        const SizedBox(height: 16),
                        _waitLimitFields(
                          context,
                          waitLongCtrl,
                          waitTooLongCtrl,
                          readyLongCtrl,
                          readyTooLongCtrl,
                        ),
                        const SizedBox(height: 16),
                        ServiceLineDropdown(
                          lines: patientCtrl.serviceLines,
                          value: serviceLineId,
                          onChanged: (id) =>
                              setStateModal(() => serviceLineId = id),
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
                              AppToast.snackbar(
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
                              final capacity = int.tryParse(capacityCtrl.text.trim());
                              int? m(TextEditingController c) => int.tryParse(c.text.trim());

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
                                  serviceLineId: serviceLineId,
                                  dailyCapacity: capacity,
                                  rooms: roomsOf(roomsCtrl.text),
                                  waitLongMinutes: m(waitLongCtrl),
                                  waitTooLongMinutes: m(waitTooLongCtrl),
                                  readyLongMinutes: m(readyLongCtrl),
                                  readyTooLongMinutes: m(readyTooLongCtrl),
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
                                  serviceLineId: serviceLineId,
                                  clearServiceLineId: serviceLineId == null,
                                  dailyCapacity: capacity,
                                  clearDailyCapacity: capacity == null,
                                  rooms: roomsOf(roomsCtrl.text),
                                  clearWaitLimits: true,
                                  waitLongMinutes: m(waitLongCtrl),
                                  waitTooLongMinutes: m(waitTooLongCtrl),
                                  readyLongMinutes: m(readyLongCtrl),
                                  readyTooLongMinutes: m(readyTooLongCtrl),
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
