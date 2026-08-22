import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:board_datetime_picker/board_datetime_picker.dart';

import '../controllers/dashboard_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../app/routes/app_routes.dart';
import '../../auth/controllers/auth_controller.dart';

enum PortalViewScope { allPending, singleDay }

enum PortalStatusFilter { both, pending, completed }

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
        if (queryParams.containsKey('q')) {
          _searchQuery = queryParams['q']!;
          _searchCtrl.text = _searchQuery;
        }
      } catch (_) {}
    }
  }

  void _updateUrl() {
    final params = <String, String>{};
    params['scope'] = viewScope == PortalViewScope.allPending ? 'allPending' : 'singleDay';
    params['status'] = statusFilter == PortalStatusFilter.pending
        ? 'pending'
        : (statusFilter == PortalStatusFilter.completed ? 'completed' : 'both');
    params['date'] = DateFormat('yyyy-MM-dd').format(selectedDate);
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

  void _showSubmitResultsDialog(
    BuildContext context,
    _LabOrderModel order,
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
      // 1. Gather all lab orders
      final List<_LabOrderModel> allPendingOrders = [];
      final List<_LabOrderModel> dateOrders = [];

      for (final req in dashCtrl.allLabRequests) {
        final enc = dashCtrl.allEncounters.firstWhereOrNull((e) => e.id == req.encounterId) ??
            ClinicalService(
              id: req.encounterId,
              patientId: req.patientId,
              type: ServiceType.opd,
              timestamp: req.timestamp,
            );
        final order = _LabOrderModel(encounter: enc, request: req);
        if (!req.isCompleted) {
          allPendingOrders.add(order);
        }

        final reqDate = req.timestamp;
        if (reqDate.year == selectedDate.year &&
            reqDate.month == selectedDate.month &&
            reqDate.day == selectedDate.day) {
          dateOrders.add(order);
        }
      }

      // Sort by request time descending (recent on top)
      allPendingOrders.sort(
        (a, b) => b.request.timestamp.compareTo(a.request.timestamp),
      );
      dateOrders.sort(
        (a, b) => b.request.timestamp.compareTo(a.request.timestamp),
      );

      final int allPendingCount = allPendingOrders.length;
      final int dateTotalCount = dateOrders.length;
      final int datePendingCount = dateOrders
          .where((o) => !o.request.isCompleted)
          .length;
      final int dateCompletedCount = dateOrders
          .where((o) => o.request.isCompleted)
          .length;

      final List<_LabOrderModel> displayOrders;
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

      List<_LabOrderModel> finalOrders = displayOrders;
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        finalOrders = displayOrders.where((o) {
          final patient = patientCtrl.patients.firstWhereOrNull((p) => p.id == o.encounter.patientId);
          final pName = patient?.name.toLowerCase() ?? '';
          final icrc = o.encounter.icrcId?.toLowerCase() ?? '';
          final tests = o.request.tests.join(' ').toLowerCase();

          return pName.contains(q) || icrc.contains(q) || tests.contains(q);
        }).toList();
      }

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
                    const Text(
                      'Track all active and historical laboratory tests requested for patients.',
                      style: TextStyle(color: Colors.grey),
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

                if (isMobile) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      titleCol,
                      const SizedBox(height: 16),
                      SizedBox(width: double.infinity, child: dateBtn),
                    ],
                  );
                }

                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: titleCol),
                    const SizedBox(width: 16),
                    dateBtn,
                  ],
                );
              },
            ),
            const SizedBox(height: 16),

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
            const Divider(height: 36),

            // Metrics Summary Row
            LayoutBuilder(
              builder: (context, constraints) {
                final isMobile = constraints.maxWidth < 640;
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

                if (isMobile) {
                  return Column(
                    children: [
                      card1,
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(child: card2),
                          const SizedBox(width: 12),
                          Expanded(child: card3),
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
                  final patient = patientCtrl.patients.firstWhereOrNull(
                    (p) => p.id == order.encounter.patientId,
                  );
                  final isCompleted = order.request.isCompleted;

                  return RepaintBoundary(
                    key: ValueKey(order.request.id),
                    child: InkWell(
                    onTap: () =>
                        _showSubmitResultsDialog(context, order, patient),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1E293B) : Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      patient?.name ?? 'Unknown Patient',
                                      style: theme.textTheme.titleMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.bold,
                                          ),
                                    ),
                                    const SizedBox(width: 8),
                                    if (order.encounter.icrcId != null &&
                                        order.encounter.icrcId!.isNotEmpty)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(
                                            0xFF0D9488,
                                          ).withValues(alpha: 0.1),
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                        ),
                                        child: Text(
                                          'ICRC: ${order.encounter.icrcId}',
                                          style: const TextStyle(
                                            color: Color(0xFF0D9488),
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
                                    const Icon(
                                      LucideIcons.clock,
                                      size: 14,
                                      color: Colors.grey,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      'Requested: ${DateFormat(viewScope == PortalViewScope.allPending ? 'MMM dd, yyyy HH:mm' : 'HH:mm').format(order.request.timestamp)}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: Colors.grey,
                                      ),
                                    ),
                                    const SizedBox(width: 16),
                                    const Icon(
                                      LucideIcons.user,
                                      size: 14,
                                      color: Colors.grey,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      'Created By: ${Get.isRegistered<AuthController>() ? Get.find<AuthController>().getUserName(order.encounter.createdBy) : (order.encounter.createdBy ?? "N/A")} (${order.encounter.type.displayName})',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: Colors.grey,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? Colors.black26
                                        : Colors.grey.shade50,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: isDark
                                          ? Colors.white10
                                          : Colors.grey.shade200,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          const Row(
                                            children: [
                                              Icon(
                                                LucideIcons.flaskConical,
                                                size: 14,
                                                color: Color(0xFF0D9488),
                                              ),
                                              SizedBox(width: 6),
                                              Text(
                                                'Requested Tests:',
                                                style: TextStyle(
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
                                              color:
                                                  (isCompleted
                                                          ? const Color(
                                                              0xFF10B981,
                                                            )
                                                          : const Color(
                                                              0xFFF59E0B,
                                                            ))
                                                      .withValues(alpha: 0.1),
                                              borderRadius:
                                                  BorderRadius.circular(20),
                                              border: Border.all(
                                                color:
                                                    (isCompleted
                                                            ? const Color(
                                                                0xFF10B981,
                                                              )
                                                            : const Color(
                                                                0xFFF59E0B,
                                                              ))
                                                        .withValues(alpha: 0.2),
                                              ),
                                            ),
                                            child: Row(
                                              children: [
                                                Icon(
                                                  isCompleted
                                                      ? LucideIcons.check
                                                      : LucideIcons.clock,
                                                  size: 12,
                                                  color: isCompleted
                                                      ? const Color(0xFF10B981)
                                                      : const Color(0xFFF59E0B),
                                                ),
                                                const SizedBox(width: 4),
                                                Text(
                                                  isCompleted
                                                      ? 'Completed'
                                                      : 'Pending',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.bold,
                                                    color: isCompleted
                                                        ? const Color(
                                                            0xFF10B981,
                                                          )
                                                        : const Color(
                                                            0xFFF59E0B,
                                                          ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 8,
                                        children: order.request.tests.map((
                                          test,
                                        ) {
                                          return Chip(
                                            label: Text(
                                              test,
                                              style: const TextStyle(
                                                fontSize: 11,
                                              ),
                                            ),
                                            padding: EdgeInsets.zero,
                                            materialTapTargetSize:
                                                MaterialTapTargetSize
                                                    .shrinkWrap,
                                            backgroundColor: isDark
                                                ? const Color(0xFF334155)
                                                : Colors.white,
                                            side: BorderSide(
                                              color: isDark
                                                  ? Colors.transparent
                                                  : Colors.grey.shade300,
                                            ),
                                          );
                                        }).toList(),
                                      ),
                                      if (isCompleted) ...[
                                        if (order
                                                .request
                                                .testResults
                                                .isNotEmpty ||
                                            order.request.result != null) ...[
                                          const SizedBox(height: 12),
                                          const Divider(),
                                          const SizedBox(height: 8),
                                          const Text(
                                            'Submitted Findings / Results:',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.grey,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          ...order.request.testResults.entries
                                              .map((res) {
                                                return Padding(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        vertical: 2,
                                                      ),
                                                  child: Text(
                                                    '• ${res.key}: ${res.value}',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      color: isDark
                                                          ? Colors.white70
                                                          : Colors.black87,
                                                    ),
                                                  ),
                                                );
                                              }),
                                          if (order.request.result != null &&
                                              order
                                                  .request
                                                  .result!
                                                  .isNotEmpty) ...[
                                            const SizedBox(height: 4),
                                            Text(
                                              'General Findings: ${order.request.result}',
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: isDark
                                                    ? Colors.white70
                                                    : Colors.black87,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 16),
                          IconButton(
                            icon: const Icon(
                              LucideIcons.arrowRight,
                              size: 18,
                              color: Colors.grey,
                            ),
                            tooltip: 'View Patient Profile',
                            onPressed: () {
                              if (patient != null) {
                                patientCtrl.selectedPatient.value = patient;
                                context.go('/patients/${patient.id}');
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ),
          ],
        ),
      );
    });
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

class _LabOrderModel {
  final ClinicalService encounter;
  final LabActionOrder request;

  _LabOrderModel({required this.encounter, required this.request});
}
