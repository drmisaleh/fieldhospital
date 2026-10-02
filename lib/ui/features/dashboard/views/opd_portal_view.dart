import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:board_datetime_picker/board_datetime_picker.dart';

import '../controllers/dashboard_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/outpatient_clinic.dart';
import '../../../../app/routes/app_routes.dart';
import '../widgets/schedule_visit_dialog.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../../../app/routes/app_links.dart';
import '../../../../app/theme/app_theme.dart';

enum OpdGroupingMode {
  groupByClinic,
  groupByDate,
}

class OpdPortalTab extends StatefulWidget {
  const OpdPortalTab({super.key});

  @override
  State<OpdPortalTab> createState() => _OpdPortalTabState();
}

class _OpdPortalTabState extends State<OpdPortalTab> {
  final DashboardController dashCtrl = Get.find<DashboardController>();
  final PatientController patientCtrl = Get.find<PatientController>();

  OpdGroupingMode _groupingMode = OpdGroupingMode.groupByClinic;
  DateTime _selectedDate = DateTime.now();
  String? _selectedClinicId; // null = All Clinics
  String? _lineFilter; // null = all, 'general' = on no service line
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  bool _urlSynced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_urlSynced) {
      _urlSynced = true;
      try {
        final queryParams = GoRouterState.of(context).uri.queryParameters;
        if (queryParams.containsKey('clinicId')) {
          _selectedClinicId = queryParams['clinicId'];
        }
        _lineFilter = queryParams['line'];
        if (queryParams.containsKey('date')) {
          final parsed = DateTime.tryParse(queryParams['date']!);
          if (parsed != null) _selectedDate = parsed;
        }
        if (queryParams.containsKey('q')) {
          _searchQuery = queryParams['q']!;
          _searchCtrl.text = _searchQuery;
        }
        if (queryParams.containsKey('grouping')) {
          if (queryParams['grouping'] == 'date') {
            _groupingMode = OpdGroupingMode.groupByDate;
          } else if (queryParams['grouping'] == 'clinic') {
            _groupingMode = OpdGroupingMode.groupByClinic;
          }
        }
      } catch (_) {}
    }
  }

  /// Whether [clinic] belongs to the service line being filtered on.
  bool _clinicInLineFilter(OutpatientClinic clinic) {
    if (_lineFilter == null) return true;
    return (clinic.serviceLineId ?? 'general') == _lineFilter;
  }

  void _updateUrl() {
    final params = <String, String>{};
    if (_selectedClinicId != null && _selectedClinicId!.isNotEmpty) {
      params['clinicId'] = _selectedClinicId!;
    }
    if (_lineFilter != null) params['line'] = _lineFilter!;
    params['date'] = DateFormat('yyyy-MM-dd').format(_selectedDate);
    if (_searchQuery.isNotEmpty) {
      params['q'] = _searchQuery;
    }
    params['grouping'] = _groupingMode == OpdGroupingMode.groupByClinic ? 'clinic' : 'date';

    final uri = Uri(path: Routes.OPD_PORTAL, queryParameters: params);
    context.replace(uri.toString());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _selectDate(BuildContext context) async {
    final DateTime? picked = await showBoardDateTimePicker(
      context: context,
      pickerType: DateTimePickerType.date,
      initialDate: _selectedDate,
    );
    if (picked != null) {
      setState(() {
        _selectedDate = picked;
      });
      _updateUrl();
    }
  }

  bool _isSameDay(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  String _formatDateHeader(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(date.year, date.month, date.day);
    final diff = target.difference(today).inDays;

    if (diff == 0) {
      return 'Today — ${DateFormat('EEEE, MMM dd, yyyy').format(date)}';
    } else if (diff == 1) {
      return 'Tomorrow — ${DateFormat('EEEE, MMM dd, yyyy').format(date)}';
    } else if (diff == -1) {
      return 'Yesterday — ${DateFormat('EEEE, MMM dd, yyyy').format(date)}';
    }
    return DateFormat('EEEE, MMMM dd, yyyy').format(date);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Obx(() {
      final allEncounters = dashCtrl.allEncounters;
      final configuredClinics = patientCtrl.outpatientClinics;

      // 1. Filter encounters by ServiceType.opd & text search
      final opdEncounters = allEncounters.where((e) {
        if (e.type != ServiceType.opd) return false;
        if (_lineFilter != null && (e.serviceLineId ?? 'general') != _lineFilter) {
          return false;
        }

        // Text search filter
        if (_searchQuery.isNotEmpty) {
          final query = _searchQuery.toLowerCase();
          final patient = patientCtrl.patients.firstWhereOrNull((p) => p.id == e.patientId);
          final patientName = patient?.name.toLowerCase() ?? '';
          final icrcId = e.icrcId?.toLowerCase() ?? '';
          final encClinicName = e.clinicName?.toLowerCase() ?? '';
          final matches = patientName.contains(query) ||
              icrcId.contains(query) ||
              encClinicName.contains(query);

          if (!matches) return false;
        }

        return true;
      }).toList();

      // Filtered set for metrics
      List<ClinicalService> displayedVisits = [];
      if (_groupingMode == OpdGroupingMode.groupByClinic) {
        // In Date mode: filter by _selectedDate
        displayedVisits = opdEncounters.where((e) => _isSameDay(e.timestamp, _selectedDate)).toList();
        if (_selectedClinicId != null) {
          displayedVisits = displayedVisits.where((e) => e.clinicId == _selectedClinicId).toList();
        }
      } else {
        // In Clinic mode: filter by _selectedClinicId if set
        if (_selectedClinicId != null) {
          displayedVisits = opdEncounters.where((e) => e.clinicId == _selectedClinicId).toList();
        } else {
          displayedVisits = List.from(opdEncounters);
        }
      }

      final totalVisits = displayedVisits.length;
      final activeVisits = displayedVisits.where((e) => e.dischargeDateTime == null).length;
      final completedVisits = displayedVisits.where((e) => e.dischargeDateTime != null).length;

      return SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── TOP HEADER & ACTIONS ──────────────────────────────────────────
            _buildTopHeader(context, theme, isDark),
            const SizedBox(height: 24),

            // ── CONTROLS & FILTER BAR ─────────────────────────────────────────
            _buildFilterToolbar(context, theme, isDark, configuredClinics),
            const SizedBox(height: 24),

            // ── METRICS SUMMARY ROW ───────────────────────────────────────────
            _buildMetricsRow(theme, isDark, totalVisits, activeVisits, completedVisits),
            const SizedBox(height: 32),

            // ── GROUPED PATIENT VISITS CONTENT ────────────────────────────────
            if (_groupingMode == OpdGroupingMode.groupByClinic)
              _buildGroupedByClinicView(context, theme, isDark, displayedVisits, configuredClinics)
            else
              _buildGroupedByDateView(context, theme, isDark, displayedVisits, configuredClinics),
          ],
        ),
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
                color: Colors.teal.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(LucideIcons.stethoscope, color: Colors.teal, size: 24),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Outpatient (OPD) Portal',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Manage daily clinic queues, scheduled appointments, and OPD consultations.',
                    style: TextStyle(
                      color: isDark ? Colors.grey[400] : Colors.grey[600],
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );

        final actionBtn = ElevatedButton.icon(
          onPressed: () => showScheduleOpdVisitDialog(context),
          icon: const Icon(LucideIcons.plus, size: 18),
          label: const Text('Schedule OPD Visit'),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.teal,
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
    List<OutpatientClinic> configuredClinics,
  ) {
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
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isMobile = constraints.maxWidth < 768;

          final groupingWidget = Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisSize: isMobile ? MainAxisSize.max : MainAxisSize.min,
              children: [
                Expanded(
                  flex: isMobile ? 1 : 0,
                  child: _buildModeChip(
                    label: 'Group by Clinic',
                    icon: LucideIcons.building,
                    isSelected: _groupingMode == OpdGroupingMode.groupByClinic,
                    onTap: () {
                      setState(() {
                        _groupingMode = OpdGroupingMode.groupByClinic;
                      });
                      _updateUrl();
                    },
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  flex: isMobile ? 1 : 0,
                  child: _buildModeChip(
                    label: 'Group by Date',
                    icon: LucideIcons.calendarDays,
                    isSelected: _groupingMode == OpdGroupingMode.groupByDate,
                    onTap: () {
                      setState(() {
                        _groupingMode = OpdGroupingMode.groupByDate;
                      });
                      _updateUrl();
                    },
                  ),
                ),
              ],
            ),
          );

          final dateBtn = ElevatedButton.icon(
            onPressed: () => _selectDate(context),
            icon: const Icon(LucideIcons.calendar, size: 16),
            label: Text(
              DateFormat('EEE, MMM dd, yyyy').format(_selectedDate),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: _groupingMode == OpdGroupingMode.groupByClinic
                  ? Colors.teal.withValues(alpha: 0.12)
                  : (isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9)),
              foregroundColor: _groupingMode == OpdGroupingMode.groupByClinic
                  ? Colors.teal
                  : (isDark ? Colors.white : Colors.black87),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              elevation: 0,
              side: BorderSide(
                color: _groupingMode == OpdGroupingMode.groupByClinic
                    ? Colors.teal.withValues(alpha: 0.4)
                    : (isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1)),
              ),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          );

          // Dense dropdowns in a 42px minimum: 42px at 100%, taller as the
          // text grows.
          final clinicOnlyDropdown = Container(
            constraints: const BoxConstraints(minHeight: 42),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
              ),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String?>(
                isDense: true,
                value: _selectedClinicId,
                isExpanded: true,
                hint: const Row(
                  children: [
                    Icon(LucideIcons.filter, size: 16, color: Colors.grey),
                    SizedBox(width: 8),
                    Text('All OPD Clinics', style: TextStyle(fontSize: 13)),
                  ],
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Row(
                      children: [
                        Icon(LucideIcons.layoutGrid, size: 15, color: Colors.teal),
                        SizedBox(width: 8),
                        Text('All Outpatient Clinics', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                  ...configuredClinics.where(_clinicInLineFilter).map((c) => DropdownMenuItem<String?>(
                        value: c.id,
                        child: Row(
                          children: [
                            const Icon(LucideIcons.stethoscope, size: 15, color: Colors.teal),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${c.name} (${c.code})',
                                style: const TextStyle(fontSize: 13),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      )),
                ],
                onChanged: (val) {
                  setState(() {
                    _selectedClinicId = val;
                  });
                  _updateUrl();
                },
              ),
            ),
          );

          // Service-line filter beside the clinic filter, once lines exist.
          final activeLines = patientCtrl.serviceLines.where((l) => l.isActive).toList()
            ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
          final clinicDropdown = activeLines.isEmpty
              ? clinicOnlyDropdown
              : Row(
                  children: [
                    Expanded(
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 42),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                          ),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String?>(
                            isDense: true,
                            value: _lineFilter == null ||
                                    _lineFilter == 'general' ||
                                    activeLines.any((l) => l.id == _lineFilter)
                                ? _lineFilter
                                : null,
                            isExpanded: true,
                            items: [
                              const DropdownMenuItem<String?>(
                                value: null,
                                child: Text('All Service Lines', style: TextStyle(fontSize: 13)),
                              ),
                              const DropdownMenuItem<String?>(
                                value: 'general',
                                child: Text('General', style: TextStyle(fontSize: 13)),
                              ),
                              ...activeLines.map((l) => DropdownMenuItem<String?>(
                                    value: l.id,
                                    child: Text(l.name, style: const TextStyle(fontSize: 13)),
                                  )),
                            ],
                            onChanged: (val) {
                              setState(() {
                                _lineFilter = val;
                                // Keep the clinic filter only if the line still offers it.
                                final clinic = configuredClinics
                                    .firstWhereOrNull((c) => c.id == _selectedClinicId);
                                if (clinic != null && !_clinicInLineFilter(clinic)) {
                                  _selectedClinicId = null;
                                }
                              });
                              _updateUrl();
                            },
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: clinicOnlyDropdown),
                  ],
                );

          final searchInput = TextField(
            controller: _searchCtrl,
            onChanged: (val) {
              setState(() {
                _searchQuery = val.trim();
              });
              _updateUrl();
            },
            decoration: InputDecoration(
              hintText: 'Search patient name, ICRC ID, diagnosis, doctor, or clinic...',
              prefixIcon: const Icon(LucideIcons.search, size: 18, color: Colors.grey),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(LucideIcons.x, size: 16, color: Colors.grey),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() {
                          _searchQuery = '';
                        });
                        _updateUrl();
                      },
                    )
                  : null,
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              filled: true,
              fillColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
              ),
            ),
          );

          if (isMobile) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                groupingWidget,
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(child: dateBtn),
                    const SizedBox(width: 8),
                    Expanded(child: clinicDropdown),
                  ],
                ),
                const SizedBox(height: 12),
                searchInput,
              ],
            );
          }

          return Column(
            children: [
              Row(
                children: [
                  groupingWidget,
                  const SizedBox(width: 16),
                  dateBtn,
                  const SizedBox(width: 12),
                  Expanded(child: clinicDropdown),
                ],
              ),
              const SizedBox(height: 12),
              searchInput,
            ],
          );
        },
      ),
    );
  }

  Widget _buildModeChip({
    required String label,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? Colors.teal : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 15, color: isSelected ? Colors.white : Colors.grey),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                color: isSelected ? Colors.white : Colors.grey,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── 3. METRICS ROW ────────────────────────────────────────────────────────
  Widget _buildMetricsRow(
    ThemeData theme,
    bool isDark,
    int totalVisits,
    int activeVisits,
    int completedVisits,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 640;
        final tile1 = _buildMetricTile(
          theme,
          isDark,
          title: _groupingMode == OpdGroupingMode.groupByClinic
              ? 'OPD Visits (${DateFormat('MMM dd').format(_selectedDate)})'
              : 'Total OPD Visits',
          value: totalVisits.toString(),
          icon: LucideIcons.users,
          color: const Color(0xFF3B82F6),
        );

        final tile2 = _buildMetricTile(
          theme,
          isDark,
          title: 'Active Consults',
          value: activeVisits.toString(),
          icon: LucideIcons.activity,
          color: const Color(0xFFF59E0B),
        );

        final tile3 = _buildMetricTile(
          theme,
          isDark,
          title: 'Completed Consults',
          value: completedVisits.toString(),
          icon: LucideIcons.checkCircle2,
          color: const Color(0xFF10B981),
        );

        if (isMobile) {
          return Column(
            children: [
              tile1,
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: tile2),
                  const SizedBox(width: 12),
                  Expanded(child: tile3),
                ],
              ),
            ],
          );
        }

        return Row(
          children: [
            Expanded(child: tile1),
            const SizedBox(width: 16),
            Expanded(child: tile2),
            const SizedBox(width: 16),
            Expanded(child: tile3),
          ],
        );
      },
    );
  }

  Widget _buildMetricTile(
    ThemeData theme,
    bool isDark, {
    required String title,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.15 : 0.02),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: isDark ? Colors.grey[400] : Colors.grey[600],
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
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

  // ── 4. GROUPED BY CLINIC VIEW (Selected Date -> Grouped by Clinic Name) ───
  Widget _buildGroupedByClinicView(
    BuildContext context,
    ThemeData theme,
    bool isDark,
    List<ClinicalService> visits,
    List<OutpatientClinic> configuredClinics,
  ) {
    if (visits.isEmpty) {
      return _buildEmptyState(
        theme,
        isDark,
        title: 'No OPD Visits Found',
        message: 'No outpatient visits registered for ${DateFormat('MMMM dd, yyyy').format(_selectedDate)}${_searchQuery.isNotEmpty ? " matching search criteria." : "."}',
      );
    }

    // Group visits by clinicId
    final Map<String, List<ClinicalService>> grouped = {};
    for (final v in visits) {
      final key = v.clinicId ?? 'unassigned';
      grouped.putIfAbsent(key, () => []).add(v);
    }

    // Prepare list of clinic sections
    final List<Map<String, dynamic>> sections = [];

    // Add configured clinics
    for (final clinic in configuredClinics) {
      if (grouped.containsKey(clinic.id) || _selectedClinicId == clinic.id || _selectedClinicId == null) {
        final clinicVisits = grouped[clinic.id] ?? [];
        if (clinicVisits.isNotEmpty || _selectedClinicId == clinic.id) {
          sections.add({
            'clinic': clinic,
            'title': clinic.name,
            'code': clinic.code,
            'doctor': clinic.attendingDoctor ?? 'General Duty Doctor',
            'location': clinic.location ?? 'Main Outpatient Dept',
            'hours': clinic.formattedHours,
            'days': clinic.formattedDays,
            'visits': clinicVisits,
          });
        }
      }
    }

    // Add unassigned clinic section if exists
    if (grouped.containsKey('unassigned') && grouped['unassigned']!.isNotEmpty) {
      sections.add({
        'clinic': null,
        'title': 'General / Unassigned OPD Visits',
        'code': 'OPD-GEN',
        'doctor': 'General Duty Medical Officer',
        'location': 'Main Outpatient Department',
        'hours': '08:00 - 16:00',
        'days': 'Daily',
        'visits': grouped['unassigned']!,
      });
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: sections.map((sec) {
        final OutpatientClinic? clinic = sec['clinic'] as OutpatientClinic?;
        final String title = (sec['title'] as String?) ?? 'OPD Clinic';
        final String code = (sec['code'] as String?) ?? 'OPD';
        final String doctor = (sec['doctor'] as String?) ?? 'General Duty Doctor';
        final String location = (sec['location'] as String?) ?? 'Main Outpatient Dept';
        final String hours = (sec['hours'] as String?) ?? '08:00 - 16:00';
        final String days = (sec['days'] as String?) ?? 'Daily';
        final List<ClinicalService> clinicVisits = (sec['visits'] as List<ClinicalService>?) ?? [];
        final bool operatesToday = clinic?.operatesOn(_selectedDate) ?? true;

        return Container(
          margin: const EdgeInsets.only(bottom: 24),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.15 : 0.02),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Clinic Section Header Card
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.teal.withValues(alpha: isDark ? 0.12 : 0.05),
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                  border: Border(
                    bottom: BorderSide(
                      color: Colors.teal.withValues(alpha: 0.2),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.teal.withValues(alpha: 0.15),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(LucideIcons.stethoscope, color: Colors.teal, size: 20),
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
                                  title,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: isDark ? Colors.white : const Color(0xFF0F766E),
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.teal.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  code,
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.teal,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: operatesToday
                                      ? Colors.green.withValues(alpha: 0.12)
                                      : Colors.amber.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  operatesToday ? 'Open Today' : 'Scheduled: $days',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: operatesToday ? Colors.green : Colors.amber.shade900,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              const Icon(LucideIcons.user, size: 12, color: Colors.grey),
                              const SizedBox(width: 4),
                              Text(doctor, style: const TextStyle(fontSize: 12, color: Colors.grey)),
                              const SizedBox(width: 14),
                              const Icon(LucideIcons.mapPin, size: 12, color: Colors.grey),
                              const SizedBox(width: 4),
                              Text(location, style: const TextStyle(fontSize: 12, color: Colors.grey)),
                              const SizedBox(width: 14),
                              const Icon(LucideIcons.clock, size: 12, color: Colors.grey),
                              const SizedBox(width: 4),
                              Text(hours, style: const TextStyle(fontSize: 12, color: Colors.grey)),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        '${clinicVisits.length} Patient${clinicVisits.length == 1 ? "" : "s"}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Visits List under Clinic
              if (clinicVisits.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24.0),
                  child: Center(
                    child: Text(
                      'No patient registrations logged for this clinic on selected date.',
                      style: TextStyle(fontStyle: FontStyle.italic, color: Colors.grey, fontSize: 13),
                    ),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Column(
                    children: List.generate(clinicVisits.length, (index) {
                      final visit = clinicVisits[index];
                      return Padding(
                        padding: EdgeInsets.only(bottom: index == clinicVisits.length - 1 ? 0 : 10),
                        child: RepaintBoundary(
                          key: ValueKey(visit.id),
                          child: _buildPatientVisitCard(context, theme, isDark, visit),
                        ),
                      );
                    }),
                  ),
                ),
            ],
          ),
        );
      }).toList(),
    );
  }

  // ── 5. GROUPED BY DATE VIEW (Selected Clinic -> Grouped by Visit Date) ────
  Widget _buildGroupedByDateView(
    BuildContext context,
    ThemeData theme,
    bool isDark,
    List<ClinicalService> visits,
    List<OutpatientClinic> configuredClinics,
  ) {
    if (visits.isEmpty) {
      return _buildEmptyState(
        theme,
        isDark,
        title: 'No OPD Visits Found',
        message: 'No outpatient visits registered${_selectedClinicId != null ? " for the selected clinic." : "."}',
      );
    }

    // Group visits by date string (yyyy-MM-dd)
    final Map<String, List<ClinicalService>> groupedByDate = {};
    for (final v in visits) {
      final dateKey = DateFormat('yyyy-MM-dd').format(v.timestamp);
      groupedByDate.putIfAbsent(dateKey, () => []).add(v);
    }

    final sortedDates = groupedByDate.keys.toList()..sort((a, b) => b.compareTo(a));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: sortedDates.map((dateKey) {
        final dateVisits = groupedByDate[dateKey]!;
        final dateObj = DateTime.parse(dateKey);
        final dateTitle = _formatDateHeader(dateObj);

        return Container(
          margin: const EdgeInsets.only(bottom: 24),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.15 : 0.02),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Date Group Section Header
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppTheme.actionBright.withValues(alpha: isDark ? 0.12 : 0.05),
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                  border: Border(
                    bottom: BorderSide(
                      color: AppTheme.actionBright.withValues(alpha: 0.2),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppTheme.actionBright.withValues(alpha: 0.15),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(LucideIcons.calendarDays, color: AppTheme.actionBright, size: 20),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        dateTitle,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: isDark ? Colors.white : const Color(0xFF1E40AF),
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppTheme.actionBright.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        '${dateVisits.length} Visit${dateVisits.length == 1 ? "" : "s"}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.actionBright,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Visits List under Date
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                  children: List.generate(dateVisits.length, (index) {
                    final visit = dateVisits[index];
                    return Padding(
                      padding: EdgeInsets.only(bottom: index == dateVisits.length - 1 ? 0 : 10),
                      child: RepaintBoundary(
                        key: ValueKey(visit.id),
                        child: _buildPatientVisitCard(context, theme, isDark, visit, showClinicBadge: true),
                      ),
                    );
                  }),
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  // ── 6. REUSABLE PATIENT VISIT CARD ────────────────────────────────────────
  Widget _buildPatientVisitCard(
    BuildContext context,
    ThemeData theme,
    bool isDark,
    ClinicalService visit, {
    bool showClinicBadge = false,
  }) {
    final patient = patientCtrl.patients.firstWhereOrNull((p) => p.id == visit.patientId);
    final isVisitActive = visit.dischargeDateTime == null;

    final initials = patient?.name.trim().isNotEmpty == true
        ? patient!.name.trim().split(' ').map((e) => e[0]).take(2).join().toUpperCase()
        : 'P';

    return InkWell(
      onTap: () {
        if (patient != null) {
          context.go(AppLinks.patient(patient.id));
        }
      },
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
        ),
        child: Row(
          children: [
            // Patient Avatar Circle
            CircleAvatar(
              backgroundColor: theme.colorScheme.primary.withValues(alpha: 0.12),
              radius: 20,
              child: Text(
                initials,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.primary,
                  fontSize: 13,
                ),
              ),
            ),
            const SizedBox(width: 14),

            // Patient Info & Clinical Details
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        patient?.name ?? 'Unknown Patient',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(width: 8),

                      if (showClinicBadge && visit.clinicName != null && visit.clinicName!.isNotEmpty) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.teal.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: Colors.teal.withValues(alpha: 0.3)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(LucideIcons.stethoscope, size: 10, color: Colors.teal),
                              const SizedBox(width: 4),
                              Text(
                                visit.clinicName!,
                                style: const TextStyle(
                                  color: Colors.teal,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],

                      if (visit.icrcId != null)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: theme.primaryColor.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'ICRC: ${visit.icrcId}',
                            style: TextStyle(
                              color: theme.primaryColor,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),

                  Row(
                    children: [
                      const Icon(LucideIcons.clock, size: 13, color: Colors.grey),
                      const SizedBox(width: 4),
                      Text(
                        'Check-In: ${DateFormat('HH:mm').format(visit.timestamp)}',
                        style: const TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                      const SizedBox(width: 14),
                      const Icon(LucideIcons.userCheck, size: 13, color: Colors.grey),
                      const SizedBox(width: 4),
                      Text(
                        'Created By: ${Get.isRegistered<AuthController>() ? Get.find<AuthController>().getUserName(visit.createdBy) : (visit.createdBy ?? "N/A")}',
                        style: const TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                    ],
                  ),


                ],
              ),
            ),

            // Status Badge & Navigation Button
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: (isVisitActive ? const Color(0xFF3B82F6) : const Color(0xFF10B981)).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: (isVisitActive ? const Color(0xFF3B82F6) : const Color(0xFF10B981)).withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        isVisitActive ? LucideIcons.activity : LucideIcons.check,
                        size: 12,
                        color: isVisitActive ? const Color(0xFF3B82F6) : const Color(0xFF10B981),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        isVisitActive ? 'Active' : 'Completed',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: isVisitActive ? const Color(0xFF3B82F6) : const Color(0xFF10B981),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                IconButton(
                  icon: const Icon(LucideIcons.arrowRight, size: 18, color: Colors.grey),
                  onPressed: () {
                    if (patient != null) {
                      context.go(AppLinks.patient(patient.id));
                    }
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ── 7. EMPTY STATE WIDGET ─────────────────────────────────────────────────
  Widget _buildEmptyState(
    ThemeData theme,
    bool isDark, {
    required String title,
    required String message,
  }) {
    return Container(
      padding: const EdgeInsets.all(48),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        children: [
          const Icon(LucideIcons.clipboardList, size: 48, color: Colors.grey),
          const SizedBox(height: 16),
          Text(
            title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            style: const TextStyle(color: Colors.grey, fontSize: 13),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
