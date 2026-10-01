import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:board_datetime_picker/board_datetime_picker.dart';

import '../controllers/dashboard_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/lab_models.dart';
import '../../../../data/models/lab_worklist.dart';
import '../../../../data/services/database_service.dart';
import '../../bloodbank/widgets/blood_group_dialog.dart';
import '../widgets/lab_batch_entry.dart';
import '../widgets/lab_catalog_panel.dart';
import '../widgets/lab_reject_specimen_dialog.dart';
import '../widgets/lab_critical_callback_dialog.dart';
import '../widgets/lab_quick_result_dialog.dart';
import '../widgets/lab_bench_sheet_dialog.dart';
import '../../../../app/routes/app_routes.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../../../app/routes/app_links.dart';
import '../../common/widgets/app_tab_bar.dart';

enum PortalViewScope { allPending, singleDay }

enum PortalStatusFilter { both, pending, completed }

enum LabPortalMode { requests, batchEntry, catalog }

class LabPortalTab extends StatefulWidget {
  const LabPortalTab({super.key});

  @override
  State<LabPortalTab> createState() => _LabPortalTabState();
}

class _LabPortalTabState extends State<LabPortalTab> {
  final DashboardController dashCtrl = Get.find<DashboardController>();
  final PatientController patientCtrl = Get.find<PatientController>();

  PortalViewScope viewScope = PortalViewScope.allPending;
  PortalStatusFilter statusFilter = PortalStatusFilter.both;
  LabWorklistFilter worklistFilter = LabWorklistFilter.all;
  LabBenchCategory selectedBench = LabBenchCategory.all;
  LabLocationFilter selectedLocation = LabLocationFilter.all;

  /// View mode: requests worklist, batch entry, or test catalog.
  LabPortalMode currentMode = LabPortalMode.requests;
  DateTime selectedDate = DateTime.now();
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
        if (queryParams.containsKey('mode')) {
          final m = queryParams['mode'];
          if (m == 'catalog') {
            currentMode = LabPortalMode.catalog;
          } else if (m == 'batch' || m == 'batchEntry') {
            currentMode = LabPortalMode.batchEntry;
          } else {
            currentMode = LabPortalMode.requests;
          }
        }
        if (queryParams.containsKey('scope')) {
          if (queryParams['scope'] == 'singleDay') {
            viewScope = PortalViewScope.singleDay;
          } else {
            viewScope = PortalViewScope.allPending;
          }
        }
        if (queryParams.containsKey('status')) {
          final s = queryParams['status'];
          if (s == 'pending') {
            statusFilter = PortalStatusFilter.pending;
          } else if (s == 'completed') {
            statusFilter = PortalStatusFilter.completed;
          } else {
            statusFilter = PortalStatusFilter.both;
          }
        }
        if (queryParams.containsKey('date')) {
          final parsed = DateTime.tryParse(queryParams['date']!);
          if (parsed != null) selectedDate = parsed;
        }
        if (queryParams.containsKey('filter')) {
          worklistFilter = LabWorklistFilter.fromName(queryParams['filter']);
        }
        if (queryParams.containsKey('bench')) {
          selectedBench = LabBenchCategory.fromName(queryParams['bench']);
        }
        if (queryParams.containsKey('loc')) {
          selectedLocation = LabLocationFilter.fromName(queryParams['loc']);
        }
        if (queryParams.containsKey('q')) {
          _searchQuery = queryParams['q']!;
          _searchCtrl.text = _searchQuery;
        }
      } catch (_) {}
    }
  }

  void _updateUrl() {
    final params = <String, String>{};
    if (currentMode != LabPortalMode.requests) {
      params['mode'] = currentMode == LabPortalMode.catalog ? 'catalog' : 'batch';
    }
    params['scope'] = viewScope == PortalViewScope.allPending ? 'allPending' : 'singleDay';
    params['status'] = statusFilter == PortalStatusFilter.pending
        ? 'pending'
        : (statusFilter == PortalStatusFilter.completed ? 'completed' : 'both');
    params['date'] = DateFormat('yyyy-MM-dd').format(selectedDate);
    if (worklistFilter != LabWorklistFilter.all) {
      params['filter'] = worklistFilter.name;
    }
    if (selectedBench != LabBenchCategory.all) {
      params['bench'] = selectedBench.name;
    }
    if (selectedLocation != LabLocationFilter.all) {
      params['loc'] = selectedLocation.name;
    }
    if (_searchQuery.isNotEmpty) {
      params['q'] = _searchQuery;
    }

    final uri = Uri(path: Routes.LAB_PORTAL, queryParameters: params);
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
      initialDate: selectedDate,
    );
    if (picked != null && picked != selectedDate) {
      setState(() {
        selectedDate = picked;
        viewScope = PortalViewScope.singleDay;
      });
      _updateUrl();
    }
  }

  bool get _canEnterResults =>
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().can(AppPermissions.enterLabResults);

  void _showSubmitResultsDialog(
    BuildContext context,
    LabWorklistItem order,
    dynamic patient,
  ) {
    if (patient == null) return;
    context.push(
      '/lab-portal/${order.request.id}',
      extra: {
        'patient': patient,
        'encounter': order.encounter,
        'existingRequest': order.request,
        'isRequestingMode': false,
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Obx(() {
      // 1. Build the worklist. Outstanding first, then by priority, and
      // within a priority the longest wait leads: see LabWorklist.build.
      final patientsById = {for (final p in patientCtrl.patients) p.id: p};
      final worklist = LabWorklist.build(
        requests: dashCtrl.allLabRequests,
        patientNames: {for (final p in patientCtrl.patients) p.id: p.name},
        encounters: dashCtrl.allEncounters,
      );

      final allPendingOrders = [
        for (final item in worklist)
          if (!item.isCompleted) item,
      ];
      final dateOrders = [
        for (final item in worklist)
          if (item.request.timestamp.year == selectedDate.year &&
              item.request.timestamp.month == selectedDate.month &&
              item.request.timestamp.day == selectedDate.day)
            item,
      ];

      final int allPendingCount = allPendingOrders.length;
      final int dateTotalCount = dateOrders.length;
      final int datePendingCount = dateOrders
          .where((o) => !o.request.isCompleted)
          .length;
      final int dateCompletedCount = dateOrders
          .where((o) => o.request.isCompleted)
          .length;

      final List<LabWorklistItem> displayOrders;
      final String sectionTitle;
      final String emptySubtitle;

      if (viewScope == PortalViewScope.allPending) {
        displayOrders = allPendingOrders;
        sectionTitle = 'All Pending Laboratory Requests ($allPendingCount)';
        emptySubtitle =
            'There are no pending laboratory requests across all dates.';
      } else {
        switch (statusFilter) {
          case PortalStatusFilter.both:
            displayOrders = dateOrders;
            sectionTitle =
                'Lab Orders for ${DateFormat('MMMM dd, yyyy').format(selectedDate)} (All: $dateTotalCount)';
            emptySubtitle =
                'There are no laboratory requests logged for ${DateFormat('yyyy-MM-dd').format(selectedDate)}.';
            break;
          case PortalStatusFilter.pending:
            displayOrders = dateOrders
                .where((o) => !o.request.isCompleted)
                .toList();
            sectionTitle =
                'Pending Lab Orders for ${DateFormat('MMMM dd, yyyy').format(selectedDate)} ($datePendingCount)';
            emptySubtitle =
                'There are no pending laboratory requests for ${DateFormat('yyyy-MM-dd').format(selectedDate)}.';
            break;
          case PortalStatusFilter.completed:
            displayOrders = dateOrders
                .where((o) => o.request.isCompleted)
                .toList();
            sectionTitle =
                'Completed Lab Orders for ${DateFormat('MMMM dd, yyyy').format(selectedDate)} ($dateCompletedCount)';
            emptySubtitle =
                'There are no completed laboratory requests for ${DateFormat('yyyy-MM-dd').format(selectedDate)}.';
            break;
        }
      }

      // Chip counts are of what the scope and status filters left, so a
      // chip says how much of the list in front of the technician it keeps.
      final chipCounts = LabWorklist.counts(displayOrders);
      final finalOrders = LabWorklist.apply(
        displayOrders,
        filter: worklistFilter,
        bench: selectedBench,
        location: selectedLocation,
        query: _searchQuery,
      );

      // Median turnaround time for completed orders on the selected date
      final completedTodayWithDurations = dateOrders
          .where((o) => o.isCompleted && o.request.completedAt != null)
          .map((o) => o.request.completedAt!.difference(o.request.timestamp))
          .where((d) => !d.isNegative)
          .toList()
        ..sort();
      final String tatDisplay = completedTodayWithDurations.isEmpty
          ? '—'
          : LabWorklistItem.formatWaited(
              completedTodayWithDurations[completedTodayWithDurations.length ~/ 2],
            );

      return SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Title Header & Date Action
            LayoutBuilder(
              builder: (context, constraints) {
                final isMobile = constraints.maxWidth < 640;
                final titleCol = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Laboratory Portal',
                      style: theme.textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      currentMode == LabPortalMode.catalog
                          ? 'Manage diagnostic laboratory catalog, tests, reference ranges, and send-out routing.'
                          : 'Track all active and historical laboratory tests requested for patients.',
                      style: const TextStyle(color: Colors.grey),
                    ),
                  ],
                );

                final dateBtn = ElevatedButton.icon(
                  onPressed: () => _selectDate(context),
                  icon: const Icon(LucideIcons.calendar, size: 16),
                  label: Text(
                    DateFormat('yyyy-MM-dd').format(selectedDate),
                  ),
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                );

                final sheetBtn = OutlinedButton.icon(
                  key: const Key('lab-bench-sheet-btn'),
                  onPressed: () => showDialog(
                    context: context,
                    builder: (_) => LabBenchSheetDialog(
                      items: finalOrders,
                      date: selectedDate,
                      bench: selectedBench,
                    ),
                  ),
                  icon: const Icon(LucideIcons.sheet, size: 16),
                  label: const Text('Bench Sheet'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                );

                if (isMobile) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      titleCol,
                      if (currentMode != LabPortalMode.catalog) ...[
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(child: dateBtn),
                            const SizedBox(width: 8),
                            sheetBtn,
                          ],
                        ),
                      ],
                    ],
                  );
                }

                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: titleCol),
                    if (currentMode != LabPortalMode.catalog) ...[
                      const SizedBox(width: 16),
                      sheetBtn,
                      const SizedBox(width: 8),
                      dateBtn,
                    ],
                  ],
                );
              },
            ),
            const SizedBox(height: 16),

            AppTabBar<LabPortalMode>(
              tabKey: const Key('lab-mode'),
              selectedValue: currentMode,
              items: [
                const AppTabItem(
                  value: LabPortalMode.requests,
                  label: 'Requests',
                  icon: LucideIcons.clipboardList,
                ),
                // Entering a run of results is bench work; the server refuses
                // it without enter_lab_results, so the tab is not offered.
                if (_canEnterResults)
                  const AppTabItem(
                    value: LabPortalMode.batchEntry,
                    label: 'Batch entry',
                    icon: LucideIcons.listChecks,
                  ),
                const AppTabItem(
                  value: LabPortalMode.catalog,
                  label: 'Test Catalog',
                  icon: LucideIcons.flaskConical,
                ),
              ],
              onSelected: (mode) {
                setState(() => currentMode = mode);
                _updateUrl();
              },
            ),
            const SizedBox(height: 16),

            if (currentMode == LabPortalMode.catalog)
              const LabCatalogPanel()
            else ...[
              // Search Bar Input
              TextField(
                controller: _searchCtrl,
                onChanged: (val) {
                  setState(() {
                    _searchQuery = val.trim();
                  });
                  _updateUrl();
                },
                decoration: InputDecoration(
                  hintText: 'Search lab requests by patient name, ICRC ID, or test name...',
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
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  filled: true,
                  fillColor: isDark ? const Color(0xFF1E293B) : Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                  ),
                ),
              ),
              const SizedBox(height: 16),

              if (currentMode == LabPortalMode.batchEntry)
                LabBatchEntry(
                  items: displayOrders,
                  patientsById: patientsById,
                  onSaid: (message, {bool isError = false}) =>
                      _say(message, isError: isError),
                )
              else ...[

            // Filter chips. These narrow what the scope and status filters
            // have already chosen — a STAT crossmatch is found here, not by
            // scrolling a list sorted only by time.
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: LabWorklistFilter.values.map((f) {
                final count = chipCounts[f] ?? 0;
                final isSelected = worklistFilter == f;
                final color = switch (f) {
                  LabWorklistFilter.urgent => const Color(0xFFEF4444),
                  LabWorklistFilter.blood => const Color(0xFFB91C1C),
                  LabWorklistFilter.overdue => const Color(0xFFF59E0B),
                  LabWorklistFilter.critical => const Color(0xFFDC2626),
                  LabWorklistFilter.rejected => const Color(0xFF991B1B),
                  LabWorklistFilter.all => const Color(0xFF0D9488),
                };
                return FilterChip(
                  key: Key('lab-filter-${f.name}'),
                  selected: isSelected,
                  showCheckmark: false,
                  label: Text(
                    '${f.label} ($count)',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.w500,
                      color: isSelected ? color : Colors.grey,
                    ),
                  ),
                  backgroundColor: isDark
                      ? const Color(0xFF1E293B)
                      : Colors.white,
                  selectedColor: color.withValues(alpha: 0.12),
                  side: BorderSide(
                    color: isSelected
                        ? color
                        : (isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0)),
                  ),
                  onSelected: (_) {
                    setState(() {
                      worklistFilter = isSelected
                          ? LabWorklistFilter.all
                          : f;
                    });
                    _updateUrl();
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 12),

            // Secondary filters: Bench/Department and Origin Location
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(LucideIcons.beaker, size: 14, color: Colors.grey),
                    SizedBox(width: 4),
                    Text('Bench:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey)),
                  ],
                ),
                for (final b in LabBenchCategory.values)
                  ChoiceChip(
                    key: Key('lab-bench-${b.name}'),
                    selected: selectedBench == b,
                    label: Text(b.label, style: const TextStyle(fontSize: 11)),
                    onSelected: (sel) {
                      setState(() => selectedBench = sel ? b : LabBenchCategory.all);
                      _updateUrl();
                    },
                  ),
                const SizedBox(width: 8),
                const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(LucideIcons.mapPin, size: 14, color: Colors.grey),
                    SizedBox(width: 4),
                    Text('Location:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey)),
                  ],
                ),
                for (final loc in LabLocationFilter.values)
                  ChoiceChip(
                    key: Key('lab-loc-${loc.name}'),
                    selected: selectedLocation == loc,
                    label: Text(loc.label, style: const TextStyle(fontSize: 11)),
                    onSelected: (sel) {
                      setState(() => selectedLocation = sel ? loc : LabLocationFilter.all);
                      _updateUrl();
                    },
                  ),
              ],
            ),
            const Divider(height: 36),

            // Metrics Summary Row
            LayoutBuilder(
              builder: (context, constraints) {
                final isMobile = constraints.maxWidth < 720;
                final card1 = InkWell(
                  onTap: () {
                    setState(() {
                      viewScope = PortalViewScope.allPending;
                    });
                    _updateUrl();
                  },
                  borderRadius: BorderRadius.circular(16),
                  child: _buildMetricCard(
                    theme,
                    isDark,
                    title: 'All-Time Pending',
                    value: allPendingCount.toString(),
                    icon: LucideIcons.clock,
                    color: const Color(0xFFF59E0B),
                    isSelected: viewScope == PortalViewScope.allPending,
                  ),
                );

                final card2 = InkWell(
                  onTap: () {
                    setState(() {
                      viewScope = PortalViewScope.singleDay;
                      statusFilter = PortalStatusFilter.pending;
                    });
                    _updateUrl();
                  },
                  borderRadius: BorderRadius.circular(16),
                  child: _buildMetricCard(
                    theme,
                    isDark,
                    title: 'Day Pending',
                    value: datePendingCount.toString(),
                    icon: LucideIcons.activity,
                    color: const Color(0xFF0D9488),
                    isSelected:
                        viewScope == PortalViewScope.singleDay &&
                        statusFilter == PortalStatusFilter.pending,
                  ),
                );

                final card3 = InkWell(
                  onTap: () {
                    setState(() {
                      viewScope = PortalViewScope.singleDay;
                      statusFilter = PortalStatusFilter.completed;
                    });
                    _updateUrl();
                  },
                  borderRadius: BorderRadius.circular(16),
                  child: _buildMetricCard(
                    theme,
                    isDark,
                    title: 'Day Completed',
                    value: dateCompletedCount.toString(),
                    icon: LucideIcons.checkCircle2,
                    color: const Color(0xFF10B981),
                    isSelected:
                        viewScope == PortalViewScope.singleDay &&
                        statusFilter == PortalStatusFilter.completed,
                  ),
                );

                final card4 = _buildMetricCard(
                  theme,
                  isDark,
                  title: 'Day Median TAT',
                  value: tatDisplay,
                  icon: LucideIcons.gauge,
                  color: const Color(0xFF6366F1),
                );

                if (isMobile) {
                  return Column(
                    children: [
                      Row(
                        children: [
                          Expanded(child: card1),
                          const SizedBox(width: 12),
                          Expanded(child: card2),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(child: card3),
                          const SizedBox(width: 12),
                          Expanded(child: card4),
                        ],
                      ),
                    ],
                  );
                }

                return Row(
                  children: [
                    Expanded(child: card1),
                    const SizedBox(width: 16),
                    Expanded(child: card2),
                    const SizedBox(width: 16),
                    Expanded(child: card3),
                    const SizedBox(width: 16),
                    Expanded(child: card4),
                  ],
                );
              },
            ),
            const SizedBox(height: 32),

            // Orders List Title Header
            Text(
              sectionTitle,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),

            if (finalOrders.isEmpty)
              _buildEmptyState(theme, isDark, emptySubtitle)
            else
              Column(
                children: List.generate(finalOrders.length, (index) {
                  final order = finalOrders[index];
                  final patient = patientsById[order.encounter.patientId];

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _LabOrderCard(
                      order: order,
                      patient: patient,
                      viewScope: viewScope,
                      canEnterResults: _canEnterResults,
                      onTap: () => _showSubmitResultsDialog(context, order, patient),
                      onAdvance: () => _advance(order),
                      onRedraw: () => _redraw(order),
                      onStartRun: () => _startRun(order),
                      onQuickResult: () => showDialog<bool>(
                        context: context,
                        builder: (_) => LabQuickResultDialog(order: order),
                      ),
                      onReject: () => showDialog<bool>(
                        context: context,
                        builder: (_) => LabRejectSpecimenDialog(order: order),
                      ),
                      onBloodGroup: () => showDialog<bool>(
                        context: context,
                        builder: (_) => RecordBloodGroupDialog(
                          patientId: order.encounter.patientId,
                          patientName: order.patientName,
                        ),
                      ),
                      onOpenPatient: () {
                        if (patient != null) {
                          context.go(AppLinks.patient(patient.id));
                        }
                      },
                    ),
                  );
                }),
              ),
            ],
            ],
          ],
        ),
      );
    });
  }

  /// "2ND", "3RD", "4TH": how many times this order's specimen has been
  /// refused, for a banner that should worry more each time.
  static String _ordinal(int n) {
    final suffix = (n % 100 >= 11 && n % 100 <= 13)
        ? 'TH'
        : switch (n % 10) { 1 => 'ST', 2 => 'ND', 3 => 'RD', _ => 'TH' };
    return '$n$suffix';
  }

  /// What the next step is called to the person doing it.
  static String _advanceLabel(LabSpecimenStage next) => switch (next) {
        LabSpecimenStage.collected => 'Mark drawn',
        LabSpecimenStage.sent => 'Mark sent',
        LabSpecimenStage.received => 'Mark received',
        _ => 'Advance',
      };

  Future<void> _startRun(LabWorklistItem order) async {
    try {
      await Get.find<DatabaseService>().startLabRun(labRequestId: order.request.id);
      if (!mounted) return;
      _say('${order.patientName}: run started.');
    } catch (e) {
      if (!mounted) return;
      _say('$e'.replaceFirst('Bad state: ', ''), isError: true);
    }
  }

  Future<void> _redraw(LabWorklistItem order) async {
    try {
      await Get.find<DatabaseService>().advanceLabSpecimen(
        labRequestId: order.request.id,
        to: LabSpecimenStage.collected,
      );
      if (!mounted) return;
      _say('${order.patientName}: specimen redrawn.');
    } catch (e) {
      if (!mounted) return;
      _say('$e'.replaceFirst('Bad state: ', ''), isError: true);
    }
  }

  Future<void> _advance(LabWorklistItem order) async {
    final next = order.stage.next;
    if (next == null) return;
    try {
      await Get.find<DatabaseService>().advanceLabSpecimen(
        labRequestId: order.request.id,
        to: next,
      );
      if (!mounted) return;
      _say('${order.patientName}: specimen ${next.label.toLowerCase()}.');
    } catch (e) {
      if (!mounted) return;
      // The server's words: it knows whose job this was.
      _say('$e'.replaceFirst('Bad state: ', ''), isError: true);
    }
  }

  void _say(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: isError ? const Color(0xFFDC2626) : null,
    ));
  }

  Widget _buildMetricCard(
    ThemeData theme,
    bool isDark, {
    required String title,
    required String value,
    required IconData icon,
    required Color color,
    bool isSelected = false,
  }) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isSelected
              ? color
              : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
          width: isSelected ? 2 : 1,
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: color.withValues(alpha: isSelected ? 0.2 : 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 24),
          ),
          const SizedBox(width: 16),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                  color: isSelected ? color : Colors.grey,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                value,
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(ThemeData theme, bool isDark, String subtitle) {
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
          const Icon(LucideIcons.beaker, size: 48, color: Colors.grey),
          const SizedBox(height: 16),
          const Text(
            'No Lab Orders Found',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            style: const TextStyle(color: Colors.grey, fontSize: 13),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

/// The latest structured value of each parameter of one order, as pills
/// coloured by flag, critical ones first. The card's plain-text lines say
/// what was typed; this says which of it the bench should ring about.
class _LabResultFlags extends StatefulWidget {
  const _LabResultFlags({
    required this.order,
    required this.isDark,
  });

  final LabWorklistItem order;
  final bool isDark;

  @override
  State<_LabResultFlags> createState() => _LabResultFlagsState();
}

class _LabResultFlagsState extends State<_LabResultFlags> {
  late Stream<List<LabResult>> _resultsStream;

  @override
  void initState() {
    super.initState();
    _resultsStream = Get.find<DatabaseService>()
        .getLabResultsForActionStream(widget.order.request.id);
  }

  @override
  void didUpdateWidget(covariant _LabResultFlags oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.order.request.id != widget.order.request.id) {
      _resultsStream = Get.find<DatabaseService>()
          .getLabResultsForActionStream(widget.order.request.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final actionId = widget.order.request.id;
    return StreamBuilder<List<LabResult>>(
      stream: _resultsStream,
      builder: (context, snap) {
        final results = LabResult.latestFor(actionId, snap.data ?? const [])
          ..sort((a, b) {
            int rank(LabResultFlag f) => f.isCritical ? 0 : (f.isAbnormal ? 1 : 2);
            return rank(a.flag).compareTo(rank(b.flag));
          });
        if (results.isEmpty) return const SizedBox.shrink();
        final hasCritical = results.any((r) => r.isCritical);
        final callbackDone = widget.order.request.criticalCallbackAt != null;

        return Padding(
          key: Key('lab-flags-$actionId'),
          padding: const EdgeInsets.only(bottom: 8),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final r in results)
                Container(
                  key: Key('lab-flag-$actionId-${r.componentCode}'),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: r.flag.color.withValues(alpha: r.flag.isAbnormal ? 0.14 : 0.06),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: r.flag.color.withValues(alpha: r.flag.isAbnormal ? 0.6 : 0.2),
                      width: r.flag.isCritical ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (r.flag.isCritical) ...[
                        Icon(LucideIcons.triangleAlert, size: 11, color: r.flag.color),
                        const SizedBox(width: 4),
                      ],
                      Text(
                        '${r.componentName}: ${r.textValue}${r.unit == null || r.unit!.isEmpty || r.numericValue == null ? '' : ' ${r.unit}'}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: r.flag.isAbnormal ? FontWeight.bold : FontWeight.w500,
                          color: r.flag.isAbnormal
                              ? r.flag.color
                              : (widget.isDark ? Colors.white70 : Colors.black87),
                        ),
                      ),
                      if (r.flag.isAbnormal) ...[
                        const SizedBox(width: 4),
                        Text(
                          r.flag.label.toUpperCase(),
                          style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: r.flag.color),
                        ),
                      ],
                      if (r.isPreliminary) ...[
                        const SizedBox(width: 4),
                        const Text(
                          'PRELIM',
                          style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Color(0xFF7C3AED)),
                        ),
                      ],
                    ],
                  ),
                ),
              if (hasCritical)
                ActionChip(
                  key: Key('lab-critical-call-$actionId'),
                  avatar: Icon(
                    callbackDone ? LucideIcons.checkCheck : LucideIcons.phoneCall,
                    size: 12,
                    color: callbackDone ? const Color(0xFF10B981) : const Color(0xFFDC2626),
                  ),
                  label: Text(
                    callbackDone
                        ? 'Callback Logged: ${widget.order.request.criticalCallbackTo}'
                        : 'Log Critical Call-Back',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: callbackDone ? const Color(0xFF10B981) : const Color(0xFFDC2626),
                    ),
                  ),
                  backgroundColor: (callbackDone
                          ? const Color(0xFF10B981)
                          : const Color(0xFFDC2626))
                      .withValues(alpha: 0.1),
                  side: BorderSide(
                    color: (callbackDone
                            ? const Color(0xFF10B981)
                            : const Color(0xFFDC2626))
                        .withValues(alpha: 0.4),
                  ),
                  onPressed: () async {
                    final criticalSummary = results
                        .where((r) => r.isCritical)
                        .map((r) => '${r.componentName}: ${r.textValue} ${r.unit ?? ''}')
                        .join(' · ');
                    await showDialog<bool>(
                      context: context,
                      builder: (_) => LabCriticalCallbackDialog(
                        order: widget.order,
                        criticalSummary: criticalSummary,
                      ),
                    );
                  },
                ),
            ],
          ),
        );
      },
    );
  }
}


/// Modern, clinical card displaying a laboratory request with two-tier workflow:
/// 1. Physical Specimen Logistics (Requested -> Collected -> Sent -> In Lab -> Resulted)
/// 2. Analytical Bench Progress (In Queue -> Processing -> Preliminary -> Resulted -> Reviewed)
class _LabOrderCard extends StatelessWidget {
  final LabWorklistItem order;
  final Patient? patient;
  final PortalViewScope viewScope;
  final bool canEnterResults;
  final VoidCallback onTap;
  final VoidCallback onAdvance;
  final VoidCallback onRedraw;
  final VoidCallback onStartRun;
  final VoidCallback onQuickResult;
  final VoidCallback onReject;
  final VoidCallback onBloodGroup;
  final VoidCallback onOpenPatient;

  const _LabOrderCard({
    required this.order,
    this.patient,
    required this.viewScope,
    required this.canEnterResults,
    required this.onTap,
    required this.onAdvance,
    required this.onRedraw,
    required this.onStartRun,
    required this.onQuickResult,
    required this.onReject,
    required this.onBloodGroup,
    required this.onOpenPatient,
  });

  Color _accentColor() {
    if (order.isRejected) return const Color(0xFFDC2626);
    if (order.isCritical) return const Color(0xFF9333EA);
    if (order.isOverdue) return const Color(0xFFEA580C);
    if (order.isUrgent) return order.request.priority.color;
    if (order.request.hasPreliminaryResults || order.request.isPartiallyResulted) {
      return const Color(0xFFF59E0B);
    }
    if (order.request.isRunning) return const Color(0xFF2563EB);
    if (order.isCompleted) return const Color(0xFF10B981);
    return const Color(0xFF0D9488);
  }

  Color _statusBadgeColor() {
    if (order.isRejected) return const Color(0xFFDC2626);
    if (order.isCompleted) return const Color(0xFF10B981);
    if (order.request.hasPreliminaryResults || order.request.isPartiallyResulted) {
      return const Color(0xFFF59E0B);
    }
    if (order.request.isRunning) return const Color(0xFF2563EB);
    return const Color(0xFFF59E0B);
  }

  Widget _buildPill(String text, Color color, {IconData? icon}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            text,
            style: TextStyle(
              color: color,
              fontSize: 10,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMeta(IconData icon, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: Colors.grey),
        const SizedBox(width: 5),
        Text(text, style: const TextStyle(fontSize: 12, color: Colors.grey)),
      ],
    );
  }

  Widget _buildSpecimenStepper(BuildContext context, bool isDark) {
    final stages = [
      (LabSpecimenStage.requested, 'Ordered', LucideIcons.clipboardList),
      (LabSpecimenStage.collected, 'Drawn', LucideIcons.testTube2),
      (LabSpecimenStage.sent, 'In Transit', LucideIcons.truck),
      (LabSpecimenStage.received, 'In Lab', LucideIcons.flaskConical),
      (LabSpecimenStage.resulted, 'Resulted', LucideIcons.checkCheck),
    ];

    final currentStage = order.stage;
    final currentIndex = order.isRejected
        ? 3
        : (order.isCompleted ? 4 : stages.indexWhere((s) => s.$1 == currentStage));

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A).withValues(alpha: 0.5) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark ? const Color(0xFF334155).withValues(alpha: 0.6) : const Color(0xFFE2E8F0),
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (int i = 0; i < stages.length; i++) ...[
              if (i > 0)
                Container(
                  width: 32,
                  height: 2,
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  color: i <= currentIndex
                      ? (order.isRejected && i == currentIndex
                          ? const Color(0xFFDC2626)
                          : const Color(0xFF0D9488))
                      : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
                ),
              _buildStepNode(
                stepIndex: i,
                currentIndex: currentIndex,
                isRejected: order.isRejected && i == currentIndex,
                icon: stages[i].$3,
                label: stages[i].$2,
                isDark: isDark,
                isCompact: false,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStepNode({
    required int stepIndex,
    required int currentIndex,
    required bool isRejected,
    required IconData icon,
    required String label,
    required bool isDark,
    required bool isCompact,
  }) {
    final isDone = stepIndex < currentIndex;
    final isCurrent = stepIndex == currentIndex;

    final Color nodeColor;
    if (isRejected) {
      nodeColor = const Color(0xFFDC2626);
    } else if (isDone || isCurrent) {
      nodeColor = const Color(0xFF0D9488);
    } else {
      nodeColor = isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8);
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 20,
          height: 20,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isCurrent
                ? nodeColor
                : (isDone ? nodeColor.withValues(alpha: 0.15) : Colors.transparent),
            border: Border.all(
              color: nodeColor,
              width: isCurrent ? 2 : 1.5,
            ),
          ),
          child: Center(
            child: Icon(
              isRejected
                  ? LucideIcons.ban
                  : (isDone ? LucideIcons.check : icon),
              size: 10,
              color: isCurrent ? Colors.white : nodeColor,
            ),
          ),
        ),
        if (!isCompact) ...[
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: isCurrent ? FontWeight.bold : FontWeight.w500,
              color: isCurrent
                  ? (isDark ? Colors.white : const Color(0xFF0F172A))
                  : (isDone
                      ? (isDark ? Colors.white70 : const Color(0xFF334155))
                      : (isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8))),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildBenchStageBanner(BuildContext context, bool isDark) {
    if (order.stage == LabSpecimenStage.received) {
      if (order.request.hasPreliminaryResults || order.request.isPartiallyResulted) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: const Color(0xFFF59E0B).withValues(alpha: isDark ? 0.15 : 0.1),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              const Icon(LucideIcons.zap, size: 14, color: Color(0xFFD97706)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'On The Bench: Preliminary Results Available (${order.request.resultedTests.length} of ${order.request.tests.length} tests resulted) — Interim review ready',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFB45309),
                  ),
                ),
              ),
            ],
          ),
        );
      } else if (order.request.isRunning) {
        final ran = DateTime.now().difference(order.request.currentRunStartedAt!);
        final ranStr = LabWorklistItem.formatWaited(ran.isNegative ? Duration.zero : ran);
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: const Color(0xFF2563EB).withValues(alpha: isDark ? 0.15 : 0.08),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFF2563EB).withValues(alpha: 0.3)),
          ),
          child: Row(
            children: [
              const Icon(LucideIcons.flaskConical, size: 14, color: Color(0xFF2563EB)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'On The Bench: In Analysis (Running $ranStr) — Started ${DateFormat('HH:mm').format(order.request.currentRunStartedAt!)}${order.request.processingStartedBy == null ? '' : ' by ${order.request.processingStartedBy}'}',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF1D4ED8),
                  ),
                ),
              ),
            ],
          ),
        );
      } else {
        final queueWaitStr = order.request.queueWait != null
            ? LabWorklistItem.formatWaited(order.request.queueWait!)
            : order.waitedLabel;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: const Color(0xFF64748B).withValues(alpha: isDark ? 0.15 : 0.08),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFF64748B).withValues(alpha: 0.25)),
          ),
          child: Row(
            children: [
              const Icon(LucideIcons.hourglass, size: 14, color: Color(0xFF64748B)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'On The Bench: In Queue (Awaiting bench pickup, wait $queueWaitStr) — Specimen in lab',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569),
                  ),
                ),
              ),
            ],
          ),
        );
      }
    }

    if (order.isCompleted) {
      final review = order.request.resultReview;
      final isReviewed = review != null && !review.backfilled;
      final reviewBy = review?.reviewedBy ??
          (Get.isRegistered<AuthController>() && review?.reviewedById != null
              ? Get.find<AuthController>().getUserName(review!.reviewedById, fallback: 'Clinician')
              : 'Clinician');

      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: (isReviewed ? const Color(0xFF0D9488) : const Color(0xFF10B981))
              .withValues(alpha: isDark ? 0.15 : 0.08),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: (isReviewed ? const Color(0xFF0D9488) : const Color(0xFF10B981))
                .withValues(alpha: 0.3),
          ),
        ),
        child: Row(
          children: [
            Icon(
              isReviewed ? LucideIcons.badgeCheck : LucideIcons.circleCheck,
              size: 14,
              color: isReviewed ? const Color(0xFF0D9488) : const Color(0xFF10B981),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                isReviewed
                    ? 'Final Resulted & Signed Off by $reviewBy (${DateFormat('HH:mm').format(review.reviewedAt)})'
                    : 'Final Resulted — Awaiting Clinician Review & Cosign',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: isReviewed ? const Color(0xFF0F766E) : const Color(0xFF047857),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return const SizedBox.shrink();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isCompleted = order.isCompleted;
    final statusColor = _statusBadgeColor();
    final accent = _accentColor();

    final requestedByName = Get.isRegistered<AuthController>()
        ? Get.find<AuthController>().getUserName(
            order.request.requestedBy,
            fallback: order.request.requestedBy,
          )
        : order.request.requestedBy;

    final patientCtrl = Get.find<PatientController>();

    return RepaintBoundary(
      key: ValueKey(order.request.id),
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: 5,
              child: Container(color: accent),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 5),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header Row: Patient Name, Urgency & Badges, Turnaround/Wait, Profile Link
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  order.patientName,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                  ),
                                ),
                                if (order.priorityLabel != null)
                                  _buildPill(
                                    order.priorityLabel!,
                                    order.request.priority.color,
                                    icon: LucideIcons.triangleAlert,
                                  ),
                                if (order.isBloodBank)
                                  _buildPill(
                                    'Blood bank',
                                    const Color(0xFFB91C1C),
                                    icon: LucideIcons.droplet,
                                  ),
                                if (order.encounter.icrcId != null &&
                                    order.encounter.icrcId!.isNotEmpty)
                                  _buildPill(
                                    'ICRC: ${order.encounter.icrcId}',
                                    const Color(0xFF0D9488),
                                  ),
                                _buildPill(
                                  order.encounter.type.displayName,
                                  const Color(0xFF64748B),
                                  icon: LucideIcons.mapPin,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),

                          // Wait / Turnaround Pill
                          if (!isCompleted)
                            _buildPill(
                              'Waiting ${order.waitingLabel}',
                              order.isOverdue
                                  ? const Color(0xFFEF4444)
                                  : const Color(0xFF64748B),
                              icon: order.isOverdue
                                  ? LucideIcons.timerOff
                                  : LucideIcons.timer,
                            )
                          else if (order.request.runTime != null)
                            _buildMeta(
                              LucideIcons.timer,
                              'Turnaround: queue ${LabWorklistItem.formatWaited(order.request.queueWait ?? Duration.zero)}'
                              ' · run ${LabWorklistItem.formatWaited(order.request.runTime!)}',
                            ),

                          // Patient profile button
                          IconButton(
                            icon: const Icon(
                              LucideIcons.arrowRight,
                              size: 18,
                              color: Colors.grey,
                            ),
                            tooltip: 'View Patient Profile',
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                            onPressed: onOpenPatient,
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),

                      // Order Metadata Row
                      Wrap(
                        spacing: 16,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _buildMeta(
                            LucideIcons.clock,
                            'Requested: ${DateFormat(viewScope == PortalViewScope.allPending ? 'MMM dd, yyyy HH:mm' : 'HH:mm').format(order.request.timestamp)}',
                          ),
                          _buildMeta(
                            LucideIcons.user,
                            'Requested by: $requestedByName',
                          ),
                          if (order.request.isRunning)
                            _buildPill(
                              'Run started ${DateFormat('HH:mm').format(order.request.currentRunStartedAt!)}'
                              '${order.request.processingStartedBy == null ? '' : ' by ${order.request.processingStartedBy}'}',
                              const Color(0xFF2563EB),
                              icon: LucideIcons.activity,
                            ),
                          if ((order.request.specimenSource ?? '').isNotEmpty)
                            _buildMeta(LucideIcons.testTube, order.request.specimenSource!),
                          if ((order.request.clinicalNotes ?? '').isNotEmpty)
                            _buildMeta(
                              LucideIcons.messageSquare,
                              'Clinician: ${order.request.clinicalNotes}',
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Tier 1: Specimen Logistics Progress Stepper
                      _buildSpecimenStepper(context, isDark),
                      const SizedBox(height: 8),

                      // Tier 2: Analytical Bench Status Banner
                      _buildBenchStageBanner(context, isDark),
                      const SizedBox(height: 10),

                      // Requested Tests and Findings Container
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isDark ? Colors.black26 : Colors.grey.shade50,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: isDark ? Colors.white10 : Colors.grey.shade200,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Tests header + Progress label badge
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    const Icon(
                                      LucideIcons.flaskConical,
                                      size: 14,
                                      color: Color(0xFF0D9488),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      'Requested Tests (${order.request.tests.length}):',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFF0D9488),
                                      ),
                                    ),
                                  ],
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: statusColor.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: statusColor.withValues(alpha: 0.25),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        order.isRejected
                                            ? LucideIcons.ban
                                            : (isCompleted
                                                ? LucideIcons.check
                                                : LucideIcons.clock),
                                        size: 12,
                                        color: statusColor,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        order.isRejected
                                            ? 'Rejected (Redraw)'
                                            : order.progressLabel,
                                        key: Key('lab-progress-${order.request.id}'),
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: statusColor,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),

                            // Phlebotomy Collection Tubes & Tests Chips
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: order.request.tests.map((test) {
                                final catalogTest = LabTest.forOrderedTest(
                                  test,
                                  patientCtrl.labCatalog,
                                );
                                final tube = LabTubeHelper.forTest(
                                  test,
                                  specimenSource: order.request.specimenSource,
                                );
                                final isPrelim = order.request.preliminaryTests.contains(test) ||
                                    (order.request.isPartiallyResulted &&
                                        (order.request.testResults[test] ?? '').isNotEmpty);

                                return Tooltip(
                                  message: '${tube.label} (${tube.colorName})',
                                  child: Chip(
                                    avatar: catalogTest != null && catalogTest.isSendOut
                                        ? const Icon(LucideIcons.truck, size: 12, color: Color(0xFFD97706))
                                        : Container(
                                            width: 10,
                                            height: 10,
                                            decoration: BoxDecoration(
                                              color: Color(tube.colorHex),
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                color: Colors.black26,
                                                width: 0.5,
                                              ),
                                            ),
                                          ),
                                    label: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          catalogTest?.name ?? test,
                                          style: const TextStyle(fontSize: 11),
                                        ),
                                        if (isPrelim) ...[
                                          const SizedBox(width: 4),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFF59E0B).withValues(alpha: 0.2),
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: const Text(
                                              'PRELIM',
                                              style: TextStyle(
                                                fontSize: 9,
                                                fontWeight: FontWeight.bold,
                                                color: Color(0xFFD97706),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    padding: EdgeInsets.zero,
                                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                    backgroundColor: isDark
                                        ? const Color(0xFF334155)
                                        : Colors.white,
                                    side: BorderSide(
                                      color: isDark
                                          ? Colors.transparent
                                          : Colors.grey.shade300,
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),

                            // Specimen Rejection Alert Banner
                            if (order.isRejected) ...[
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF2F2),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: const Color(0xFFFCA5A5)),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Icon(LucideIcons.triangleAlert, size: 16, color: Color(0xFFDC2626)),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'SPECIMEN REJECTED — REDRAW REQUIRED (${LabRejectionReason.labelOf(order.request.rejectionReason).toUpperCase()})'
                                            '${order.request.previousRejections > 0 ? ' · ${_LabPortalTabState._ordinal(order.request.previousRejections + 1)} REJECTION' : ''}',
                                            style: const TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFF991B1B),
                                            ),
                                          ),
                                          if (order.request.rejectionNotes != null &&
                                              order.request.rejectionNotes!.isNotEmpty) ...[
                                            const SizedBox(height: 2),
                                            Text(
                                              order.request.rejectionNotes!,
                                              style: const TextStyle(fontSize: 11, color: Color(0xFF7F1D1D)),
                                            ),
                                          ],
                                          if (order.request.rejectedBy != null || order.request.rejectedAt != null) ...[
                                            const SizedBox(height: 2),
                                            Text(
                                              'Logged by ${order.request.rejectedBy ?? "Lab Staff"} • ${order.request.rejectedAt != null ? DateFormat("HH:mm").format(order.request.rejectedAt!) : ""}',
                                              style: const TextStyle(fontSize: 10, color: Color(0xFF991B1B)),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],

                            // Critical Callback Alert Banner
                            if (order.request.criticalCallbackAt != null) ...[
                              const SizedBox(height: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFECFDF5),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: const Color(0xFF6EE7B7)),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(LucideIcons.phoneCall, size: 14, color: Color(0xFF059669)),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Critical callback documented to ${order.request.criticalCallbackTo ?? "clinician"}${order.request.criticalCallbackReadBack == true ? " (read-back verified)" : ""}${order.request.criticalCallbackAt != null ? " at ${DateFormat('HH:mm').format(order.request.criticalCallbackAt!)}" : ""}',
                                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF065F46)),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],

                            // Submitted Findings & Abnormal Results
                            if (isCompleted || order.request.isPartiallyResulted) ...[
                              if (order.request.testResults.isNotEmpty ||
                                  order.request.result != null) ...[
                                const SizedBox(height: 12),
                                const Divider(),
                                const SizedBox(height: 6),
                                Text(
                                  order.request.hasPreliminaryResults || order.request.isPartiallyResulted
                                      ? 'Interim / Preliminary Findings:'
                                      : 'Submitted Findings / Results:',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.grey,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                _LabResultFlags(
                                  order: order,
                                  isDark: isDark,
                                ),
                                ...order.request.testResults.entries.map((res) {
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 2),
                                    child: Text(
                                      '• ${res.key}: ${res.value}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: isDark ? Colors.white70 : Colors.black87,
                                      ),
                                    ),
                                  );
                                }),
                                if (order.request.result != null &&
                                    order.request.result!.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    'General Findings: ${order.request.result}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: isDark ? Colors.white70 : Colors.black87,
                                    ),
                                  ),
                                ],
                              ],
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Action Toolbar
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          // Left hint / quick notice
                          Text(
                            canEnterResults && !isCompleted
                                ? 'Tap anywhere or button to record bench findings'
                                : (isCompleted ? 'Completed order' : 'Awaiting phlebotomy / transport'),
                            style: TextStyle(
                              fontSize: 11,
                              color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                              fontStyle: FontStyle.italic,
                            ),
                          ),

                          // Right action buttons
                          Wrap(
                            spacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              // Workflow Advancement / Redraw / Start Run
                              if (order.isRejected)
                                TextButton.icon(
                                  key: Key('lab-redraw-${order.request.id}'),
                                  icon: const Icon(LucideIcons.rotateCcw, size: 14),
                                  label: const Text('Mark redrawn'),
                                  onPressed: onRedraw,
                                )
                              else if (order.stage.next != null)
                                FilledButton.tonalIcon(
                                  key: Key('lab-advance-${order.request.id}'),
                                  icon: const Icon(LucideIcons.arrowRight, size: 14),
                                  label: Text(_LabPortalTabState._advanceLabel(order.stage.next!)),
                                  onPressed: onAdvance,
                                )
                              else if (canEnterResults &&
                                  order.stage == LabSpecimenStage.received &&
                                  !order.request.isRunning &&
                                  !order.request.isPartiallyResulted)
                                FilledButton.tonalIcon(
                                  key: Key('lab-start-run-${order.request.id}'),
                                  icon: const Icon(LucideIcons.flaskConical, size: 14),
                                  label: const Text('Start run'),
                                  onPressed: onStartRun,
                                ),

                              // Enter Results Button
                              if (canEnterResults && !isCompleted && !order.isRejected)
                                FilledButton.icon(
                                  icon: const Icon(LucideIcons.clipboardEdit, size: 14),
                                  label: Text(
                                    order.request.isPartiallyResulted
                                        ? 'Enter More Results'
                                        : 'Enter Results',
                                  ),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFF0D9488),
                                  ),
                                  onPressed: onTap,
                                ),

                              // Quick POC Result Button
                              if (!isCompleted && !order.isRejected) ...[
                                IconButton(
                                  key: Key('lab-quick-result-${order.request.id}'),
                                  icon: const Icon(
                                    LucideIcons.zap,
                                    size: 18,
                                    color: Color(0xFF0284C7),
                                  ),
                                  tooltip: 'Quick Result Entry (Rapid Test / POC)',
                                  onPressed: onQuickResult,
                                ),
                                IconButton(
                                  key: Key('lab-reject-${order.request.id}'),
                                  icon: const Icon(
                                    LucideIcons.ban,
                                    size: 18,
                                    color: Color(0xFFDC2626),
                                  ),
                                  tooltip: 'Reject Specimen / Request Redraw',
                                  onPressed: onReject,
                                ),
                              ],

                              // Blood Bank button
                              if (order.isBloodBank)
                                IconButton(
                                  key: Key('lab-group-${order.request.id}'),
                                  icon: const Icon(
                                    LucideIcons.droplet,
                                    size: 18,
                                    color: Color(0xFFB91C1C),
                                  ),
                                  tooltip: 'Record blood group',
                                  onPressed: onBloodGroup,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
  }
}
