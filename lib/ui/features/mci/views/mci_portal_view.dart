import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/routes/app_links.dart';
import '../../../../data/models/casualty_board.dart';
import '../../../../data/models/clinical_service.dart';
import '../../dashboard/controllers/dashboard_controller.dart';
import '../../dashboard/widgets/casualty_row.dart';
import '../../patient/controllers/patient_controller.dart';
import '../controllers/mci_controller.dart';
import '../widgets/mci_command_dashboard.dart';
import '../widgets/mci_intake_panel.dart';
import '../widgets/mci_theme.dart';
import '../widgets/add_mci_event_dialog.dart';
import '../widgets/declare_mci_dialog.dart';
import '../widgets/link_er_patient_dialog.dart';
import '../widgets/previous_mci_card.dart';
import 'package:fieldhospital/ui/design_system/design_system.dart';

enum MciTab {
  board('Casualty Operations', LucideIcons.layoutGrid),
  intake('Rapid Intake', LucideIcons.userPlus),
  command('Tactical Command', LucideIcons.shieldAlert);

  final String label;
  final IconData icon;
  const MciTab(this.label, this.icon);

  static MciTab fromString(String? val) {
    if (val == null) return MciTab.board;
    switch (val.toLowerCase()) {
      case 'command':
        return MciTab.command;
      case 'intake':
        return MciTab.intake;
      case 'board':
      default:
        return MciTab.board;
    }
  }
}

class MciPortalTab extends StatefulWidget {
  final String? initialTab;

  const MciPortalTab({super.key, this.initialTab});

  @override
  State<MciPortalTab> createState() => _MciPortalTabState();
}

class _MciPortalTabState extends State<MciPortalTab> {
  final DashboardController dashCtrl = Get.find<DashboardController>();
  final PatientController patientCtrl = Get.find<PatientController>();

  late MciTab _currentTab;
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _pastIncidentSearchCtrl = TextEditingController();
  String _searchQuery = '';
  String _pastIncidentFilter = '';
  ErTriageLevel? _selectedTriageFilter;
  final DateTime _selectedDate = DateTime.now();
  bool _filterByIncidentOnly = true;

  @override
  void initState() {
    super.initState();
    _currentTab = MciTab.fromString(widget.initialTab);
  }

  @override
  void didUpdateWidget(covariant MciPortalTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTab != null && widget.initialTab != oldWidget.initialTab) {
      setState(() {
        _currentTab = MciTab.fromString(widget.initialTab);
      });
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _pastIncidentSearchCtrl.dispose();
    super.dispose();
  }

  List<ClinicalService> _getCasualtyEncounters(MciController? mciCtrl) {
    final patientsById = patientCtrl.patientsById;
    final q = _searchQuery.toLowerCase().trim();
    final liveIncident = mciCtrl?.liveIncident.value;

    List<ClinicalService> source;
    if (_filterByIncidentOnly) {
      final Map<String, ClinicalService> mciMap = {};
      if (mciCtrl != null) {
        for (final e in mciCtrl.incidentEncounters) {
          if (liveIncident == null || e.mciIncidentId == liveIncident.id) {
            mciMap[e.id] = e;
          }
        }
      }
      for (final e in dashCtrl.allEncounters) {
        final matchesLive = liveIncident != null && e.mciIncidentId == liveIncident.id;
        final hasMciTag = e.casualtyTag != null && e.casualtyTag!.trim().isNotEmpty;
        final matchesMci = e.mciIncidentId != null &&
            (liveIncident == null || e.mciIncidentId == liveIncident.id);

        if (matchesLive || matchesMci || (liveIncident == null && hasMciTag)) {
          mciMap[e.id] = e;
        }
      }
      source = mciMap.values.toList();
    } else {
      final Map<String, ClinicalService> combined = {};
      if (mciCtrl != null) {
        for (final e in mciCtrl.incidentEncounters) {
          combined[e.id] = e;
        }
      }
      for (final e in dashCtrl.allEncounters) {
        if (e.type != ServiceType.er &&
            e.mciIncidentId == null &&
            (e.casualtyTag == null || e.casualtyTag!.trim().isEmpty)) {
          continue;
        }
        if (liveIncident != null && e.mciIncidentId == liveIncident.id) {
          combined[e.id] = e;
          continue;
        }
        // Everyone still in the ER, whatever day they came, as the ER board
        // shows them: a casualty who arrived before midnight did not leave
        // the board at midnight.
        if (e.type == ServiceType.er && e.isOpen) {
          combined[e.id] = e;
          continue;
        }
        final visitDate = e.timestamp;
        if (visitDate.year == _selectedDate.year &&
            visitDate.month == _selectedDate.month &&
            visitDate.day == _selectedDate.day) {
          combined[e.id] = e;
        }
      }
      source = combined.values.toList();
    }

    return source.where((e) {
      if (_selectedTriageFilter != null && e.triageLevel != _selectedTriageFilter) {
        return false;
      }

      if (q.isNotEmpty) {
        final patient = patientsById[e.patientId];
        final name = patient?.name.toLowerCase() ?? '';
        final visitId = e.visitId?.toLowerCase() ?? '';
        final casualty = e.casualtyTag?.toLowerCase() ?? '';
        final complaint = e.chiefComplaint?.toLowerCase() ?? '';
        return name.contains(q) ||
            visitId.contains(q) ||
            casualty.contains(q) ||
            complaint.contains(q);
      }

      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final mciCtrl = Get.isRegistered<MciController>() ? Get.find<MciController>() : null;

    return Obx(() {
      final isActive = mciCtrl?.isMciActive ?? false;

      // ── DEDICATED FULL-SCREEN INTAKE MODE ──────────────────────────────
      if (_currentTab == MciTab.intake) {
        return _buildDedicatedFullScreenIntakeView(context, theme, isDark, mciCtrl);
      }

      if (!isActive) {
        return LayoutBuilder(
          builder: (context, constraints) {
            final isMobile = constraints.maxWidth < 768;
            return SingleChildScrollView(
              padding: EdgeInsets.all(isMobile ? 16 : 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeader(context, theme, isDark, mciCtrl, isMobile),
                  const SizedBox(height: 16),
                  _buildStandbyState(context, theme, isDark, mciCtrl, isMobile),
                ],
              ),
            );
          },
        );
      }

      return LayoutBuilder(
        builder: (context, constraints) {
          final isMobile = constraints.maxWidth < 768;

          return SingleChildScrollView(
            padding: EdgeInsets.all(isMobile ? 16 : 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ── 1. HEADER & INCIDENT BANNER ─────────────────────────────────
                _buildHeader(context, theme, isDark, mciCtrl, isMobile),
                const SizedBox(height: 16),

                // ── 2. SUB-TABS (Casualty Operations, Rapid Intake, Tactical Command)
                AppTabBar<MciTab>(
                  selectedValue: _currentTab,
                  onSelected: (tab) => setState(() {
                    _currentTab = tab;
                  }),
                  items: MciTab.values
                      .map(
                        (t) => AppTabItem<MciTab>(
                          value: t,
                          label: t.label,
                          icon: t.icon,
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 20),

                // Active Sub-View
                if (_currentTab == MciTab.command)
                  MciCommandDashboard(
                    onSwitchToIntake: () => setState(() {
                      _currentTab = MciTab.intake;
                    }),
                  )
                else
                  _buildCasualtyBoard(context, theme, isDark, mciCtrl, isMobile),
              ],
            ),
          );
        },
      );
    });
  }

  Widget _buildStandbyState(
    BuildContext context,
    ThemeData theme,
    bool isDark,
    MciController? mciCtrl,
    bool isMobile,
  ) {
    final canDeclare = mciCtrl?.canDeclareMci ?? false;
    final pastIncidents = mciCtrl?.pastIncidents ?? [];
    final allEncounters = dashCtrl.allEncounters;
    final patientsById = patientCtrl.patientsById;

    // Filter past incidents
    final filter = _pastIncidentFilter.toLowerCase().trim();
    final filteredPastIncidents = pastIncidents.where((inc) {
      if (filter.isEmpty) return true;
      final name = inc.name.toLowerCase();
      final type = inc.incidentType.displayName.toLowerCase();
      final prefix = inc.tagPrefix.toLowerCase();
      return name.contains(filter) || type.contains(filter) || prefix.contains(filter);
    }).toList();

    // Compute aggregate past stats
    int totalPastPatients = 0;
    int totalPastUnresolved = 0;
    final incidentStatsMap = <String, MciIncidentStats>{};
    for (final inc in pastIncidents) {
      final stats = mciCtrl?.getIncidentStats(inc, allEncounters, patientsById) ??
          MciIncidentStats(
            incident: inc,
            totalPatients: 0,
            unresolvedPatients: 0,
            activeEncountersCount: 0,
            unidentifiedPatientsCount: 0,
            triageCounts: {},
          );
      incidentStatsMap[inc.id] = stats;
      totalPastPatients += stats.totalPatients;
      totalPastUnresolved += stats.unresolvedPatients;
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 960),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── 1. STANDBY STATUS & DECLARE HERO CARD ──────────────────────
            _buildStandbyHeroCard(context, theme, isDark, canDeclare, isMobile),

            const SizedBox(height: 28),

            // ── 2. PREVIOUS MCI SECTION ────────────────────────────────────
            _buildPreviousIncidentsHeader(context, theme, isDark, pastIncidents.length, isMobile),
            const SizedBox(height: 16),

            // Aggregate Stats Summary Row if there are past incidents
            if (pastIncidents.isNotEmpty) ...[
              _buildPastIncidentsStatsOverview(
                theme,
                isDark,
                pastIncidents.length,
                totalPastPatients,
                totalPastUnresolved,
                isMobile,
              ),
              const SizedBox(height: 16),

              // Search / Filter bar
              _buildPastIncidentSearchBar(theme, isDark),
              const SizedBox(height: 16),
            ],

            // List of previous incidents or empty state
            if (pastIncidents.isEmpty) ...[
              _buildNoPastIncidentsCard(theme, isDark, isMobile),
            ] else if (filteredPastIncidents.isEmpty) ...[
              _buildNoFilterMatchesCard(theme, isDark),
            ] else ...[
              ...filteredPastIncidents.map((inc) {
                final stats = incidentStatsMap[inc.id] ??
                    MciIncidentStats(
                      incident: inc,
                      totalPatients: 0,
                      unresolvedPatients: 0,
                      activeEncountersCount: 0,
                      unidentifiedPatientsCount: 0,
                      triageCounts: {},
                    );
                final incEncs = allEncounters.where((e) => e.mciIncidentId == inc.id).toList();
                return PreviousMciCard(
                  key: ValueKey(inc.id),
                  incident: inc,
                  stats: stats,
                  encounters: incEncs,
                  patientsById: patientsById,
                );
              }),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStandbyHeroCard(
    BuildContext context,
    ThemeData theme,
    bool isDark,
    bool canDeclare,
    bool isMobile,
  ) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      child: Padding(
        padding: EdgeInsets.all(isMobile ? 20 : 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: theme.primaryColor.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(
                LucideIcons.shieldCheck,
                color: theme.primaryColor,
                size: 48,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Mass Casualty Incident Mode is Standby',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
                fontSize: isMobile ? 18 : 22,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'MCI triage workflows (Rapid Intake, Casualty Tracking Board, and Tactical Command) are inactive during normal operations.\n\n'
              'When declared, the active incident unlocks rapid casualty tagging, real-time acuity distribution gauges, and disaster communication channels.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: isDark ? Colors.grey[400] : Colors.grey[600],
                fontSize: 14,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 22),
            if (canDeclare) ...[
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFDC2626),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(LucideIcons.triangleAlert, size: 20),
                label: const Text(
                  'Declare Mass Casualty Incident',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                ),
                onPressed: () => showDeclareMciDialog(context),
              ),
            ] else ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      LucideIcons.info,
                      size: 16,
                      color: isDark ? Colors.grey[400] : Colors.grey[600],
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Declaration requires authorization (declare_mci permission).',
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? Colors.grey[400] : Colors.grey[600],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPreviousIncidentsHeader(
    BuildContext context,
    ThemeData theme,
    bool isDark,
    int count,
    bool isMobile,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            LucideIcons.archive,
            size: 18,
            color: isDark ? Colors.grey[300] : Colors.grey[700],
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'Previous Mass Casualty Incidents',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: theme.primaryColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$count',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: theme.primaryColor,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                'Historical record of closed incidents, casualty volumes, and patient disposition resolution.',
                style: TextStyle(
                  fontSize: 12,
                  color: isDark ? Colors.grey[400] : Colors.grey[600],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPastIncidentsStatsOverview(
    ThemeData theme,
    bool isDark,
    int totalIncidents,
    int totalPatients,
    int totalUnresolved,
    bool isMobile,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cardWidth = isMobile
            ? constraints.maxWidth
            : (constraints.maxWidth - 24) / 3;

        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            SizedBox(
              width: cardWidth,
              child: _buildSummaryKpiCard(
                theme: theme,
                isDark: isDark,
                title: 'Past Incidents',
                value: '$totalIncidents',
                subtitle: 'Stood down incidents',
                icon: LucideIcons.calendarCheck,
                color: isDark ? Colors.grey[300]! : Colors.grey[800]!,
              ),
            ),
            SizedBox(
              width: cardWidth,
              child: _buildSummaryKpiCard(
                theme: theme,
                isDark: isDark,
                title: 'Total Casualties',
                value: '$totalPatients',
                subtitle: 'Patients managed during MCI',
                icon: LucideIcons.users,
                color: theme.primaryColor,
              ),
            ),
            SizedBox(
              width: cardWidth,
              child: _buildSummaryKpiCard(
                theme: theme,
                isDark: isDark,
                title: 'Unresolved Patients',
                value: '$totalUnresolved',
                subtitle: totalUnresolved > 0
                    ? 'Require disposition or ID merge'
                    : 'All patients resolved',
                icon: totalUnresolved > 0
                    ? LucideIcons.triangleAlert
                    : LucideIcons.circleCheck,
                color: totalUnresolved > 0
                    ? const Color(0xFFD97706)
                    : const Color(0xFF059669),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSummaryKpiCard({
    required ThemeData theme,
    required bool isDark,
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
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
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: isDark ? Colors.grey[400] : Colors.grey[600],
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 11,
                    color: isDark ? Colors.grey[500] : Colors.grey[500],
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPastIncidentSearchBar(ThemeData theme, bool isDark) {
    return TextField(
      controller: _pastIncidentSearchCtrl,
      onChanged: (val) => setState(() => _pastIncidentFilter = val),
      decoration: InputDecoration(
        hintText: 'Filter previous incidents by name, type, or tag prefix...',
        hintStyle: TextStyle(
          fontSize: 13,
          color: isDark ? Colors.grey[500] : Colors.grey[400],
        ),
        prefixIcon: const Icon(LucideIcons.search, size: 18),
        suffixIcon: _pastIncidentFilter.isNotEmpty
            ? IconButton(
                icon: const Icon(LucideIcons.x, size: 16),
                onPressed: () {
                  _pastIncidentSearchCtrl.clear();
                  setState(() => _pastIncidentFilter = '');
                },
              )
            : null,
        filled: true,
        fillColor: isDark ? const Color(0xFF1E293B) : Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: theme.primaryColor, width: 1.5),
        ),
      ),
    );
  }

  Widget _buildNoPastIncidentsCard(ThemeData theme, bool isDark, bool isMobile) {
    return Container(
      padding: EdgeInsets.all(isMobile ? 24 : 36),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B).withValues(alpha: 0.6) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          style: BorderStyle.solid,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            LucideIcons.archive,
            size: 40,
            color: isDark ? Colors.grey[500] : Colors.grey[400],
          ),
          const SizedBox(height: 14),
          Text(
            'No Previous Incidents Recorded',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'When a mass casualty incident is stood down, its historical record, casualty counts, and resolution tracking will be archived here.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: isDark ? Colors.grey[400] : Colors.grey[600],
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNoFilterMatchesCard(ThemeData theme, bool isDark) {
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(LucideIcons.filterX, size: 32, color: isDark ? Colors.grey[500] : Colors.grey[400]),
          const SizedBox(height: 10),
          Text(
            'No matching previous incidents',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 14,
              color: isDark ? Colors.grey[300] : Colors.grey[700],
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Try clearing your search query to view all previous incidents.',
            style: TextStyle(
              fontSize: 12,
              color: isDark ? Colors.grey[400] : Colors.grey[500],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    ThemeData theme,
    bool isDark,
    MciController? mciCtrl,
    bool isMobile,
  ) {
    return Obx(() {
      final incident = mciCtrl?.liveIncident.value;
      final isActive = incident != null;
      final canDeclare = mciCtrl?.canDeclareMci ?? false;

      final titleBlock = Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: isActive
                  ? const Color(0xFFDC2626).withValues(alpha: 0.15)
                  : theme.primaryColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              isActive ? LucideIcons.triangleAlert : LucideIcons.shieldAlert,
              color: isActive ? const Color(0xFFDC2626) : theme.primaryColor,
              size: 26,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        'Mass Casualty Incident (MCI)',
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          fontSize: isMobile ? 20 : 24,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: isActive
                            ? const Color(0xFFDC2626)
                            : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        isActive ? 'LIVE MCI ACTIVE' : 'STANDBY',
                        style: TextStyle(
                          color: isActive
                              ? Colors.white
                              : (isDark ? Colors.grey[300] : Colors.grey[800]),
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  isActive
                      ? 'Operation: "${incident.name}" • Prefix: ${incident.tagPrefix}${mciCtrl?.mciEvents.isNotEmpty == true ? " • ${mciCtrl!.mciEvents.length} Incidents" : ""} • Started ${DateFormat('HH:mm').format(incident.declaredAt)}'
                      : 'Casualty triage board, rapid intake registration, and tactical command dashboard.',
                  style: TextStyle(
                    color: isActive ? const Color(0xFFDC2626) : Colors.grey,
                    fontSize: 13,
                    fontWeight: isActive ? FontWeight.w600 : FontWeight.normal,
                  ),
                ),
              ],
            ),
          ),
        ],
      );

      final List<Widget> actionButtons = [];

      if (isActive) {
        actionButtons.add(
          ElevatedButton.icon(
            key: const Key('mci_rapid_intake_header_button'),
            onPressed: () => setState(() {
              _currentTab = _currentTab == MciTab.intake ? MciTab.board : MciTab.intake;
            }),
            icon: Icon(_currentTab == MciTab.intake ? LucideIcons.layoutGrid : LucideIcons.userPlus, size: 18),
            label: Text(_currentTab == MciTab.intake ? 'Casualty Board' : 'Rapid Intake'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        );
        if (canDeclare) {
          actionButtons.add(const SizedBox(width: 8));
          actionButtons.add(
            ElevatedButton.icon(
              onPressed: () => showAddMciEventDialog(context, ctrl: mciCtrl),
              icon: const Icon(LucideIcons.triangleAlert, size: 18),
              label: const Text('Add Incident'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF7C2D12),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          );
          actionButtons.add(const SizedBox(width: 8));
          actionButtons.add(
            OutlinedButton.icon(
              onPressed: () => confirmStandDownMci(context, mciCtrl!, incident),
              icon: const Icon(Icons.stop_circle_outlined, size: 18),
              label: const Text('Stand Down'),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFDC2626),
                side: const BorderSide(color: Color(0xFFDC2626)),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          );
        }
      } else if (canDeclare) {
        actionButtons.add(
          ElevatedButton.icon(
            onPressed: () => showDeclareMciDialog(context),
            icon: const Icon(LucideIcons.triangleAlert, size: 18),
            label: const Text('Declare Incident'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        );
      }

      if (isMobile) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            titleBlock,
            if (actionButtons.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: actionButtons,
              ),
            ],
          ],
        );
      }

      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: titleBlock),
          if (actionButtons.isNotEmpty) ...[
            const SizedBox(width: 16),
            Row(mainAxisSize: MainAxisSize.min, children: actionButtons),
          ],
        ],
      );
    });
  }

  Widget _buildCasualtyBoard(
    BuildContext context,
    ThemeData theme,
    bool isDark,
    MciController? mciCtrl,
    bool isMobile,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── FILTERS TOOLBAR ──────────────────────────────────────────────────
        _buildFilterToolbar(context, theme, isDark, mciCtrl),
        const SizedBox(height: 16),

        // ── CASUALTY LIST ────────────────────────────────────────────────────
        Obx(() {
          final patientsById = patientCtrl.patientsById;
          final visits = _getCasualtyEncounters(mciCtrl);

          final rows = CasualtyBoard.order(
            visits,
            patientsById: patientsById,
            now: mciCtrl?.boardNow.value ?? DateTime.now(),
            includeCleared: false,
            includeDeceased: _selectedTriageFilter == ErTriageLevel.deceased,
          );

          if (rows.isEmpty) {
            return _buildEmptyBoardState(theme, isDark);
          }

          return Container(
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isDark ? const Color(0xFF334155) : Colors.grey.shade300,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Column(
                children: rows
                    .map((row) => CasualtyRowWidget(casualty: row))
                    .toList(),
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildDedicatedFullScreenIntakeView(
    BuildContext context,
    ThemeData theme,
    bool isDark,
    MciController? mciCtrl,
  ) {
    final liveIncident = mciCtrl?.liveIncident.value;
    final totalCasualties = _getCasualtyEncounters(mciCtrl).length;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 768;

        return Container(
          color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ── DEDICATED EMERGENCY TOP BAR ─────────────────────────────
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: isMobile ? 12 : 24,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E293B) : Colors.white,
                  border: Border(
                    bottom: BorderSide(
                      color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                      width: 1.5,
                    ),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.05),
                      blurRadius: 4,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => setState(() => _currentTab = MciTab.board),
                      icon: const Icon(LucideIcons.arrowLeft, size: 16),
                      label: const Text('Back to Casualty Operations'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFDC2626),
                        side: const BorderSide(color: Color(0xFFDC2626)),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: const Color(0xFFDC2626),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Icon(LucideIcons.userPlus, color: Colors.white, size: 18),
                          ),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      'FULL-SCREEN RAPID INTAKE',
                                      style: theme.textTheme.titleMedium?.copyWith(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 16,
                                        letterSpacing: 0.5,
                                        color: isDark ? Colors.white : const Color(0xFF991B1B),
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFDC2626),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: const Text(
                                        'LIVE MCI',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 10,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                if (liveIncident != null)
                                  Text(
                                    'Incident: "${liveIncident.name}" • Prefix: ${liveIncident.tagPrefix} • $totalCasualties Active Casualties',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: isDark ? Colors.grey[400] : const Color(0xFFB91C1C),
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(LucideIcons.x, size: 20),
                      tooltip: 'Close Intake',
                      onPressed: () => setState(() => _currentTab = MciTab.board),
                    ),
                  ],
                ),
              ),

              // ── FULL-SCREEN INTAKE PANEL ─────────────────────────────────
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1100),
                    child: MciIntakePanel(
                      onRegistered: (result, {required bool openChart}) {
                        if (openChart) {
                          setState(() => _currentTab = MciTab.board);
                          try {
                            context.go(AppLinks.mciEncounter(result.encounterId));
                          } catch (_) {}
                        }
                      },
                      onClose: () => setState(() => _currentTab = MciTab.board),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildFilterToolbar(
    BuildContext context,
    ThemeData theme,
    bool isDark,
    MciController? mciCtrl,
  ) {
    final liveIncident = mciCtrl?.liveIncident.value;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Row 1: Search & Date picker
          Row(
            children: [
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (val) => setState(() => _searchQuery = val),
                  decoration: InputDecoration(
                    hintText: 'Search casualty tag, name, or Visit ID...',
                    prefixIcon: const Icon(LucideIcons.search, size: 18),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, size: 16),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(
                        color: isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              if (liveIncident != null) ...[
                FilterChip(
                  label: const Text('Live Incident Only'),
                  selected: _filterByIncidentOnly,
                  color: AppChip.fill(context, selected: const Color(0xFFDC2626).withValues(alpha: 0.2)),
                  checkmarkColor: const Color(0xFFDC2626),
                  onSelected: (val) => setState(() => _filterByIncidentOnly = val),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: () => showLinkErPatientDialog(context),
                  icon: const Icon(LucideIcons.link2, size: 16),
                  label: const Text('Link ER Patient'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFDC2626),
                    side: const BorderSide(color: Color(0xFFDC2626)),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),

          // Row 2: Triage category filter chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _triageChip('All Acuity', _selectedTriageFilter == null, null,
                    () => setState(() => _selectedTriageFilter = null), isDark),
                const SizedBox(width: 8),
                _triageChip('RED (Immediate)', _selectedTriageFilter == ErTriageLevel.immediate,
                    MciTheme.triageRed,
                    () => setState(() => _selectedTriageFilter = _selectedTriageFilter == ErTriageLevel.immediate ? null : ErTriageLevel.immediate),
                    isDark),
                const SizedBox(width: 8),
                _triageChip('YELLOW (Urgent)', _selectedTriageFilter == ErTriageLevel.urgent,
                    MciTheme.triageYellow,
                    () => setState(() => _selectedTriageFilter = _selectedTriageFilter == ErTriageLevel.urgent ? null : ErTriageLevel.urgent),
                    isDark),
                const SizedBox(width: 8),
                _triageChip('GREEN (Non-Urgent)', _selectedTriageFilter == ErTriageLevel.nonUrgent,
                    MciTheme.triageGreen,
                    () => setState(() => _selectedTriageFilter = _selectedTriageFilter == ErTriageLevel.nonUrgent ? null : ErTriageLevel.nonUrgent),
                    isDark),
                const SizedBox(width: 8),
                _triageChip('BLUE (Expectant)', _selectedTriageFilter == ErTriageLevel.expectant,
                    MciTheme.triageBlue,
                    () => setState(() => _selectedTriageFilter = _selectedTriageFilter == ErTriageLevel.expectant ? null : ErTriageLevel.expectant),
                    isDark),
                const SizedBox(width: 8),
                _triageChip('BLACK (Deceased)', _selectedTriageFilter == ErTriageLevel.deceased,
                    MciTheme.triageBlack,
                    () => setState(() => _selectedTriageFilter = _selectedTriageFilter == ErTriageLevel.deceased ? null : ErTriageLevel.deceased),
                    isDark),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _triageChip(
    String label,
    bool isSelected,
    Color? color,
    VoidCallback onTap,
    bool isDark,
  ) {
    final chipColor = color ?? const Color(0xFF64748B);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected
              ? chipColor
              : (isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9)),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected
                ? chipColor
                : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
            color: isSelected
                ? (color == MciTheme.triageYellow || color == MciTheme.triageGreen
                    ? Colors.black
                    : Colors.white)
                : (isDark ? Colors.grey[300] : Colors.grey[800]),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyBoardState(ThemeData theme, bool isDark) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 48.0),
        child: Column(
          children: [
            Icon(LucideIcons.shieldCheck, size: 48, color: Colors.grey[400]),
            const SizedBox(height: 16),
            Text(
              'No Casualties on Board',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'No casualties found matching current filters or active incident.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: Colors.grey),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () => setState(() {
                _currentTab = MciTab.intake;
              }),
              icon: const Icon(LucideIcons.userPlus, size: 16),
              label: const Text('Register Casualty via Rapid Intake'),
            ),
          ],
        ),
      ),
    );
  }
}
