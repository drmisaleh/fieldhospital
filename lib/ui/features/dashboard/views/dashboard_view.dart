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
import '../widgets/presenting_complaint_catalog_panel.dart';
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
import '../../surgery/views/surgery_calendar_view.dart';
import 'inpatient_portal_view.dart';
import 'opd_portal_view.dart';
import 'er_portal_view.dart';
import 'lab_portal_view.dart';
import 'radiology_portal_view.dart';
import '../../pharmacy/views/pharmacy_portal_view.dart';
import '../../admin/views/user_management_view.dart';
import '../widgets/care_unit_config_panels.dart';
import '../widgets/facility_places_panels.dart';
import 'pathways_portal_view.dart';
import 'physio_portal_view.dart';
import 'mhpss_portal_view.dart';
import 'results_inbox_view.dart';
import '../../bloodbank/views/blood_bank_portal_view.dart';
import '../../mci/views/mci_portal_view.dart';
import 'package:fieldhospital/ui/design_system/design_system.dart';
import '../widgets/facility_name_panel.dart';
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
    return switch (section) {
      SettingsSection.facility => const FacilityNamePanel(),
      SettingsSection.clinics => const OutpatientClinicConfigPanel(),
      SettingsSection.erRooms => const ErRoomConfigPanel(),
      SettingsSection.wards => const WardConfigPanel(),
      SettingsSection.theatres => const TheatreConfigPanel(),
      SettingsSection.serviceLines => const ServiceLineConfigPanel(),
      SettingsSection.modules => const ClinicalModulesConfigPanel(),
      SettingsSection.complaints => const PresentingComplaintCatalogPanel(),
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
}
