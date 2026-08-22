import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:board_datetime_picker/board_datetime_picker.dart';

import '../controllers/dashboard_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../app/routes/app_routes.dart';
import '../widgets/schedule_visit_dialog.dart';
import '../widgets/er_visit_card.dart';

class ErPortalTab extends StatefulWidget {
  const ErPortalTab({super.key});

  @override
  State<ErPortalTab> createState() => _ErPortalTabState();
}

class _ErPortalTabState extends State<ErPortalTab> {
  final DashboardController dashCtrl = Get.find<DashboardController>();
  final PatientController patientCtrl = Get.find<PatientController>();

  late DateTime selectedDate;
  ErTriageLevel? selectedTriageFilter;
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  bool _urlSynced = false;
  late final ScrollController _scrollController;

  @override
  void initState() {
    super.initState();
    selectedDate = dashCtrl.erSelectedDate;
    selectedTriageFilter = dashCtrl.erSelectedTriageFilter;
    _searchQuery = dashCtrl.erSearchQuery;
    _searchCtrl.text = _searchQuery;

    _scrollController = ScrollController(
      initialScrollOffset: dashCtrl.erScrollOffset,
    );
    _scrollController.addListener(_onScroll);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients && dashCtrl.erScrollOffset > 0) {
        final maxScroll = _scrollController.position.maxScrollExtent;
        final target = dashCtrl.erScrollOffset.clamp(0.0, maxScroll);
        if ((_scrollController.offset - target).abs() > 1.0) {
          _scrollController.jumpTo(target);
        }
      }
    });
  }

  void _onScroll() {
    if (_scrollController.hasClients) {
      dashCtrl.erScrollOffset = _scrollController.offset;
    }
  }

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
            selectedDate = parsed;
            dashCtrl.erSelectedDate = parsed;
          }
        }
        if (queryParams.containsKey('triage')) {
          final triageName = queryParams['triage'];
          final match = ErTriageLevel.values.firstWhereOrNull((t) => t.name == triageName);
          if (match != null) {
            selectedTriageFilter = match;
            dashCtrl.erSelectedTriageFilter = match;
          }
        }
        if (queryParams.containsKey('q')) {
          _searchQuery = queryParams['q']!;
          _searchCtrl.text = _searchQuery;
          dashCtrl.erSearchQuery = _searchQuery;
        }
      } catch (_) {}
    }
  }

  void _updateUrl() {
    final params = <String, String>{};
    params['date'] = DateFormat('yyyy-MM-dd').format(selectedDate);
    if (_searchQuery.isNotEmpty) {
      params['q'] = _searchQuery;
    }
    if (selectedTriageFilter != null) {
      params['triage'] = selectedTriageFilter!.name;
    }

    final uri = Uri(path: Routes.ER_PORTAL, queryParameters: params);
    context.replace(uri.toString());
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _selectDate(BuildContext context) async {
    final DateTime? picked = await showBoardDateTimePicker(
      context: context,
      pickerType: DateTimePickerType.date,
      initialDate: selectedDate,
    );
    if (picked != null && picked != selectedDate) {
      setState(() {
        selectedDate = picked;
        dashCtrl.erSelectedDate = picked;
      });
      _updateUrl();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Obx(() {
      final erVisits = dashCtrl.allEncounters.where((e) {
        if (e.type != ServiceType.er) return false;
        final visitDate = e.timestamp;
        final isDateMatch =
            visitDate.year == selectedDate.year &&
            visitDate.month == selectedDate.month &&
            visitDate.day == selectedDate.day;

        if (!isDateMatch) return false;

        if (selectedTriageFilter != null &&
            e.triageLevel != selectedTriageFilter) {
          return false;
        }

        if (_searchQuery.isNotEmpty) {
          final q = _searchQuery.toLowerCase();
          final patient = patientCtrl.patients.firstWhereOrNull(
            (p) => p.id == e.patientId,
          );
          final name = patient?.name.toLowerCase() ?? '';
          final icrc = e.icrcId?.toLowerCase() ?? '';
          return name.contains(q) || icrc.contains(q);
        }

        return true;
      }).toList();

      final totalVisits = erVisits.length;
      final activeVisits = erVisits
          .where((e) => e.dischargeDateTime == null)
          .length;
      final dischargedVisits = erVisits
          .where((e) => e.dischargeDateTime != null)
          .length;

      return LayoutBuilder(
        builder: (context, constraints) {
          final isMobile = constraints.maxWidth < 640;
          final isMobileMetrics = constraints.maxWidth < 850;
          final card1 = _buildMetricCard(
            theme,
            isDark,
            title: 'Total ER Admissions',
            value: totalVisits.toString(),
            icon: LucideIcons.shieldAlert,
            color: const Color(0xFFEF4444),
          );
          final card2 = _buildMetricCard(
            theme,
            isDark,
            title: 'Active ER Cases',
            value: activeVisits.toString(),
            icon: LucideIcons.activity,
            color: const Color(0xFFF59E0B),
          );
          final card3 = _buildMetricCard(
            theme,
            isDark,
            title: 'Discharged / Referred',
            value: dischargedVisits.toString(),
            icon: LucideIcons.doorOpen,
            color: const Color(0xFF10B981),
          );

          Widget metricsWidget;
          if (isMobileMetrics) {
            metricsWidget = Column(
              children: [
                card1,
                const SizedBox(height: 10),
                card2,
                const SizedBox(height: 10),
                card3,
              ],
            );
          } else {
            metricsWidget = Row(
              children: [
                Expanded(child: card1),
                const SizedBox(width: 16),
                Expanded(child: card2),
                const SizedBox(width: 16),
                Expanded(child: card3),
              ],
            );
          }

          return SingleChildScrollView(
            controller: _scrollController,
            padding: EdgeInsets.all(isMobile ? 16 : 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ── 1. TOP HEADER & NEW ADMISSION ACTION ─────────────────────
                _buildTopHeader(context, theme, isDark),
                const SizedBox(height: 20),

                // ── 2. SEARCH & TRIAGE FILTER TOOLBAR ───────────────────────
                _buildFilterToolbar(context, theme, isDark),
                const SizedBox(height: 20),

                // ── 3. METRICS CARDS ─────────────────────────────────────────
                metricsWidget,
                SizedBox(height: isMobile ? 20 : 28),

                // ── 4. SECTION TITLE WITH DATE SELECTION ─────────────────────
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'ER Consultations for ${DateFormat('MMMM dd, yyyy').format(selectedDate)}',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () => _selectDate(context),
                      icon: const Icon(LucideIcons.calendar, size: 16),
                      label: Text(
                        DateFormat('MMM dd, yyyy').format(selectedDate),
                        style: const TextStyle(fontSize: 12),
                      ),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 16),
                if (erVisits.isEmpty)
                  _buildEmptyState(theme, isDark)
                else
                  Column(
                    children: List.generate(erVisits.length, (index) {
                      final visit = erVisits[index];
                      final patient = patientCtrl.patients.firstWhereOrNull(
                        (p) => p.id == visit.patientId,
                      );
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: ErVisitCard(
                          visit: visit,
                          patient: patient,
                          isMobile: isMobile,
                        ),
                      );
                    }),
                  ),
              ],
            ),
          );
        },
      );
    });
  }

  // ── 1. TOP HEADER ─────────────────────────────────────────────────────────
  Widget _buildTopHeader(BuildContext context, ThemeData theme, bool isDark) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 640;
        final titleWidget = Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFEF4444).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                LucideIcons.shieldAlert,
                color: Color(0xFFEF4444),
                size: 24,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Emergency Room (ER) Portal',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      fontSize: isMobile ? 20 : 24,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Manage ER admissions, triage prioritization, and active emergency consultations.',
                    style: TextStyle(color: Colors.grey, fontSize: 13),
                  ),
                ],
              ),
            ),
          ],
        );

        final actionBtn = ElevatedButton.icon(
          onPressed: () => showScheduleVisitDialog(
            context,
            initialServiceType: ServiceType.er,
          ),
          icon: const Icon(LucideIcons.plus, size: 18),
          label: const Text('New ER Admission'),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFFEF4444),
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            elevation: 2,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );

        if (isMobile) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              titleWidget,
              const SizedBox(height: 16),
              SizedBox(width: double.infinity, child: actionBtn),
            ],
          );
        }

        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: titleWidget),
            const SizedBox(width: 16),
            actionBtn,
          ],
        );
      },
    );
  }

  // ── 2. FILTER & TOOLBAR ───────────────────────────────────────────────────
  Widget _buildFilterToolbar(
    BuildContext context,
    ThemeData theme,
    bool isDark,
  ) {
    final hasActiveFilter =
        selectedTriageFilter != null || _searchQuery.isNotEmpty;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (val) {
                    final query = val.trim();
                    setState(() {
                      _searchQuery = query;
                      dashCtrl.erSearchQuery = query;
                    });
                    _updateUrl();
                  },
                  decoration: InputDecoration(
                    hintText:
                        'Search by patient name, ICRC ID, complaint, or diagnosis...',
                    hintStyle: TextStyle(fontSize: 13, color: Colors.grey[400]),
                    prefixIcon: const Icon(LucideIcons.search, size: 18),
                    suffixIcon: _searchCtrl.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(LucideIcons.x, size: 16),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() {
                                _searchQuery = '';
                                dashCtrl.erSearchQuery = '';
                              });
                              _updateUrl();
                            },
                          )
                        : null,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    filled: true,
                    fillColor: isDark
                        ? const Color(0xFF0F172A)
                        : const Color(0xFFF8FAFC),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(
                        color: isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(
                        color: isDark
                            ? const Color(0xFF334155)
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                  ),
                ),
              ),
              if (hasActiveFilter) ...[
                const SizedBox(width: 10),
                TextButton.icon(
                  onPressed: () {
                    _searchCtrl.clear();
                    setState(() {
                      _searchQuery = '';
                      selectedTriageFilter = null;
                      dashCtrl.erSearchQuery = '';
                      dashCtrl.erSelectedTriageFilter = null;
                    });
                    _updateUrl();
                  },
                  icon: const Icon(LucideIcons.rotateCcw, size: 14),
                  label: const Text('Reset', style: TextStyle(fontSize: 12)),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildTriageFilterChip(
                  label: 'All Triage',
                  isSelected: selectedTriageFilter == null,
                  onTap: () {
                    setState(() {
                      selectedTriageFilter = null;
                      dashCtrl.erSelectedTriageFilter = null;
                    });
                    _updateUrl();
                  },
                  isDark: isDark,
                ),
                const SizedBox(width: 8),
                ...ErTriageLevel.values.map((triage) {
                  final isSelected = selectedTriageFilter == triage;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _buildTriageFilterChip(
                      label: '${triage.shortName} (${triage.displayName})',
                      isSelected: isSelected,
                      color: triage.color,
                      onTap: () {
                        setState(() {
                          selectedTriageFilter = isSelected ? null : triage;
                          dashCtrl.erSelectedTriageFilter = selectedTriageFilter;
                        });
                        _updateUrl();
                      },
                      isDark: isDark,
                    ),
                  );
                }),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTriageFilterChip({
    required String label,
    required bool isSelected,
    Color? color,
    required VoidCallback onTap,
    required bool isDark,
  }) {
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
                ? Colors.white
                : (isDark ? Colors.grey[300] : Colors.grey[800]),
          ),
        ),
      ),
    );
  }

  Widget _buildMetricCard(
    ThemeData theme,
    bool isDark, {
    required String title,
    required String value,
    required IconData icon,
    required Color color,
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
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 24),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: Colors.grey,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(ThemeData theme, bool isDark) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 40.0),
        child: Column(
          children: [
            Icon(LucideIcons.stethoscope, size: 48, color: Colors.grey[400]),
            const SizedBox(height: 16),
            Text(
              'No ER Consultations',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'There are no emergency room consultations for the selected date/filter.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }
}
