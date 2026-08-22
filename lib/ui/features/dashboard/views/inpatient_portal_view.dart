import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../controllers/dashboard_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../surgery/controllers/surgery_controller.dart';
import '../../../../data/models/ward.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../app/routes/app_routes.dart';
import '../../auth/controllers/auth_controller.dart';

class InpatientPortalTab extends StatefulWidget {
  const InpatientPortalTab({super.key});

  @override
  State<InpatientPortalTab> createState() => _InpatientPortalTabState();
}

class _InpatientPortalTabState extends State<InpatientPortalTab> {
  final PatientController patientCtrl = Get.find<PatientController>();
  final DashboardController dashCtrl = Get.find<DashboardController>();

  String? selectedWardId;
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
        if (queryParams.containsKey('wardId')) {
          selectedWardId = queryParams['wardId'];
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
    if (selectedWardId != null && selectedWardId!.isNotEmpty) {
      params['wardId'] = selectedWardId!;
    }
    if (_searchQuery.isNotEmpty) {
      params['q'] = _searchQuery;
    }

    final uri = Uri(path: Routes.INPATIENT_PORTAL, queryParameters: params);
    context.replace(uri.toString());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    if (patientCtrl.wards.isNotEmpty) {
      selectedWardId = patientCtrl.wards.first.id;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Obx(() {
      final wards = patientCtrl.wards;

      // Handle fallback default selection if wards list loads later
      if (selectedWardId == null && wards.isNotEmpty) {
        selectedWardId = wards.first.id;
      }

      // 1. Get currently active admissions
      final activeAdmissions = dashCtrl.allEncounters.where((e) {
        if (e.type.name != 'admission' || e.dischargeDateTime != null)
          return false;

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

      final selectedWard = wards.firstWhereOrNull(
        (w) => w.id == selectedWardId,
      );

      // 2. Filter active admissions by the selected ward
      final wardAdmissions = activeAdmissions
          .where((adm) => adm.wardNumber == selectedWardId)
          .toList();

      return SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Title Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Inpatient Portal',
                      style: theme.textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Track ward occupancy, bed configurations, and admitted inpatient status.',
                      style: TextStyle(color: Colors.grey),
                    ),
                  ],
                ),
              ],
            ),
            const Divider(height: 48),

            if (wards.isEmpty) ...[
              // Empty State Wards
              _buildEmptyState(
                theme,
                isDark,
                icon: LucideIcons.hotel,
                title: 'No Wards Configured',
                subtitle:
                    'Admins can set up inpatient wards and bed capacities in the Settings tab.',
              ),
            ] else ...[
              // Selection & Summary Grid
              LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth > 800;
                  return Flex(
                    direction: isWide ? Axis.horizontal : Axis.vertical,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Ward Selector Selector
                      Expanded(
                        flex: isWide ? 4 : 0,
                        child: Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF1E293B)
                                : Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFE2E8F0),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Select Hospital Ward',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 16),
                              DropdownButtonFormField<String>(
                                initialValue: selectedWardId,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Select Ward',
                                  border: OutlineInputBorder(),
                                  prefixIcon: Icon(LucideIcons.hotel),
                                ),
                                items: wards.map((ward) {
                                  return DropdownMenuItem<String>(
                                    value: ward.id,
                                    child: Text('${ward.name} (${ward.code})'),
                                  );
                                }).toList(),
                                onChanged: (val) {
                                  setState(() {
                                    selectedWardId = val;
                                  });
                                  _updateUrl();
                                },
                              ),
                              const SizedBox(height: 16),
                              // Display simple ward code list for quick switching
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: wards.map((w) {
                                  final isCurrent = w.id == selectedWardId;
                                  return ChoiceChip(
                                    label: Text(w.code),
                                    selected: isCurrent,
                                    selectedColor: const Color(
                                      0xFF14B8A6,
                                    ).withValues(alpha: 0.15),
                                    labelStyle: TextStyle(
                                      color: isCurrent
                                          ? const Color(0xFF14B8A6)
                                          : (isDark
                                                ? Colors.white70
                                                : Colors.black87),
                                      fontWeight: isCurrent
                                          ? FontWeight.bold
                                          : FontWeight.normal,
                                    ),
                                    onSelected: (selected) {
                                      if (selected) {
                                        setState(() {
                                          selectedWardId = w.id;
                                        });
                                        _updateUrl();
                                      }
                                    },
                                  );
                                }).toList(),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (isWide)
                        const SizedBox(width: 24)
                      else
                        const SizedBox(height: 16),

                      // Selected Ward occupancy summary card
                      Expanded(
                        flex: isWide ? 8 : 0,
                        child: selectedWard == null
                            ? const SizedBox.shrink()
                            : _buildWardSummaryCard(
                                theme,
                                isDark,
                                selectedWard,
                                wardAdmissions.length,
                              ),
                      ),
                    ],
                  );
                },
              ),

              const SizedBox(height: 32),

              // Admitted Patients List Section
              Text(
                'Currently Admitted Patients',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 16),

              if (wardAdmissions.isEmpty) ...[
                _buildEmptyState(
                  theme,
                  isDark,
                  icon: LucideIcons.userMinus,
                  title: 'No Admitted Patients',
                  subtitle:
                      'There are no active patient admissions logged in this ward currently.',
                ),
              ] else ...[
                Column(
                  children: List.generate(wardAdmissions.length, (index) {
                    final admission = wardAdmissions[index];
                    final patient = patientCtrl.patients.firstWhereOrNull(
                      (p) => p.id == admission.patientId,
                    );

                    if (patient == null) return const SizedBox.shrink();

                    return _buildAdmittedPatientCard(
                      context,
                      theme,
                      isDark,
                      patient,
                      admission,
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

  Widget _buildWardSummaryCard(
    ThemeData theme,
    bool isDark,
    Ward ward,
    int occupiedBeds,
  ) {
    final occupancyRate = ward.capacity > 0
        ? (occupiedBeds / ward.capacity)
        : 0.0;
    final isOverloaded = occupancyRate >= 0.85;

    Color progressColor = const Color(0xFF0D9488); // Teal
    if (isOverloaded) {
      progressColor = Colors.orange;
    }
    if (occupancyRate >= 1.0) {
      progressColor = Colors.red;
    }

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
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ward.name,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Ward Code: ${ward.code} • Capacity: ${ward.capacity} Beds',
                    style: const TextStyle(fontSize: 13, color: Colors.grey),
                  ),
                ],
              ),
              if (isOverloaded)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Row(
                    children: [
                      Icon(
                        LucideIcons.alertTriangle,
                        size: 14,
                        color: Colors.red,
                      ),
                      SizedBox(width: 6),
                      Text(
                        'High Occupancy',
                        style: TextStyle(
                          color: Colors.red,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Occupancy Rate',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                '$occupiedBeds / ${ward.capacity} Beds (${(occupancyRate * 100).toStringAsFixed(0)}%)',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: progressColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: occupancyRate.clamp(0.0, 1.0),
              minHeight: 10,
              backgroundColor: isDark
                  ? const Color(0xFF334155)
                  : const Color(0xFFF1F5F9),
              valueColor: AlwaysStoppedAnimation<Color>(progressColor),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAdmittedPatientCard(
    BuildContext context,
    ThemeData theme,
    bool isDark,
    Patient patient,
    ClinicalService admission,
  ) {
    final now = DateTime.now();
    final admissionTime = admission.admissionDateTime ?? admission.timestamp;
    final diff = now.difference(admissionTime);

    String stayDuration = 'Admitted today';
    if (diff.inDays > 0) {
      stayDuration =
          '${diff.inDays} ${diff.inDays == 1 ? "day" : "days"} admitted';
    } else if (diff.inHours > 0) {
      stayDuration =
          '${diff.inHours} ${diff.inHours == 1 ? "hr" : "hrs"} admitted';
    } else {
      stayDuration = 'Admitted < 1 hr ago';
    }

    final isDaycare = admission.isDaycare == true;
    final accentColor = isDaycare
        ? const Color(0xFF8B5CF6)
        : const Color(0xFF3B82F6);
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final borderColor = isDark
        ? const Color(0xFF334155)
        : const Color(0xFFE2E8F0);
    final subtextColor = isDark
        ? const Color(0xFF94A3B8)
        : const Color(0xFF64748B);

    // Fetch Ward information if available
    final ward = patientCtrl.wards.firstWhereOrNull(
      (w) => w.id == admission.wardNumber,
    );
    final wardCode =
        ward?.code ??
        (admission.wardNumber != null && admission.wardNumber!.isNotEmpty
            ? admission.wardNumber!
            : 'Ward');
    final bedName =
        admission.bedNumber != null && admission.bedNumber!.isNotEmpty
        ? admission.bedNumber!
        : 'Unassigned';

    // Linked surgery check
    SurgeryActionOrder? surgicalRecord;
    if (Get.isRegistered<SurgeryController>()) {
      final surgeryCtrl = Get.find<SurgeryController>();
      surgicalRecord = surgeryCtrl.surgeries.firstWhereOrNull(
        (s) => s.encounterId == admission.id,
      );
    }

    // Pending lab / radiology counts
    final pendingLabs = patientCtrl.allLabRequests
        .where((r) => r.encounterId == admission.id && !r.isCompleted)
        .length;
    final pendingRad = patientCtrl.allRadiologyRequests
        .where((r) => r.encounterId == admission.id && !r.isCompleted)
        .length;

    // Vitals check
    final hasVitals = patientCtrl.allVitals.any(
      (v) => v.encounterId == admission.id,
    );

    final procedureName =
        surgicalRecord?.operationName ??
        surgicalRecord?.preOpDiagnosis ??
        'Surgery';

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Left Color Accent Bar
              Container(
                width: 6,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: isDaycare
                        ? [const Color(0xFFA855F7), const Color(0xFF7C3AED)]
                        : [const Color(0xFF3B82F6), const Color(0xFF1D4ED8)],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
              ),

              // 2. Main Card Content
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Top Row: Bed/Ward Badge + Stay Timer + Quick Action
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          // Bed & Ward Badge
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: accentColor.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: accentColor.withValues(alpha: 0.25),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  LucideIcons.bed,
                                  size: 15,
                                  color: accentColor,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '$wardCode • Bed $bedName',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: accentColor,
                                    letterSpacing: 0.2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),

                          // Admission Type Badge (Inpatient vs Daycare)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              isDaycare ? 'DAYCARE' : 'INPATIENT',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.5,
                                color: isDark
                                    ? Colors.white70
                                    : const Color(0xFF475569),
                              ),
                            ),
                          ),

                          const Spacer(),

                          // Stay Duration Tag
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(
                                0xFF0D9488,
                              ).withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: const Color(
                                  0xFF0D9488,
                                ).withValues(alpha: 0.2),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  LucideIcons.clock,
                                  size: 13,
                                  color: Color(0xFF0D9488),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  stayDuration,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF0D9488),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 14),

                      // Patient Demographics Row
                      Row(
                        children: [
                          // Avatar Circle with Gender Styling
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                colors: patient.gender == Gender.female
                                    ? [
                                        const Color(0xFFEC4899),
                                        const Color(0xFFBE185D),
                                      ]
                                    : (patient.gender == Gender.male
                                          ? [
                                              const Color(0xFF3B82F6),
                                              const Color(0xFF1D4ED8),
                                            ]
                                          : [
                                              const Color(0xFF8B5CF6),
                                              const Color(0xFF6D28D9),
                                            ]),
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color:
                                      (patient.gender == Gender.female
                                              ? const Color(0xFFEC4899)
                                              : const Color(0xFF3B82F6))
                                          .withValues(alpha: 0.3),
                                  blurRadius: 8,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            child: Center(
                              child: Text(
                                patient.name.isNotEmpty
                                    ? patient.name[0].toUpperCase()
                                    : 'P',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 18,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),

                          // Patient Identity Details
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        patient.name,
                                        style: theme.textTheme.titleMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 16,
                                            ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: accentColor.withValues(
                                          alpha: 0.1,
                                        ),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        patient.gender.name.toUpperCase(),
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: accentColor,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  children: [
                                    Text(
                                      'Age: ${patient.ageString}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: subtextColor,
                                      ),
                                    ),
                                    Text(
                                      '•',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: subtextColor,
                                      ),
                                    ),
                                    Text(
                                      'ID: ${patient.nationalId}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: subtextColor,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    if (admission.icrcId != null &&
                                        admission.icrcId!.isNotEmpty) ...[
                                      Text(
                                        '•',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: subtextColor,
                                        ),
                                      ),
                                      Text(
                                        'ICRC: ${admission.icrcId}',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: Color(0xFF0D9488),
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),

                          // Action Button: View Patient Chart
                          const SizedBox(width: 12),
                          ElevatedButton.icon(
                            onPressed: () {
                              patientCtrl.selectedPatient.value = patient;
                              context.go('/patients/${patient.id}');
                            },
                            icon: const Icon(
                              LucideIcons.fileSpreadsheet,
                              size: 15,
                            ),
                            label: const Text(
                              'Chart',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0D9488),
                              foregroundColor: Colors.white,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            icon: const Icon(LucideIcons.arrowRight, size: 18),
                            tooltip: 'Encounter Details',
                            style: IconButton.styleFrom(
                              backgroundColor: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFF1F5F9),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            onPressed: () {
                              context.go(
                                '/encounter/${admission.id}',
                                extra: {
                                  'patient': patient,
                                  'encounter': admission,
                                },
                              );
                            },
                          ),
                        ],
                      ),

                      // Bottom Metadata Bar: Vitals, Doctor, Linked Surgery & Pending Labs
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          // Attending Doctor / Provider
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                LucideIcons.userCheck,
                                size: 13,
                                color: subtextColor,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'Created By: ${Get.isRegistered<AuthController>() ? Get.find<AuthController>().getUserName(admission.createdBy) : (admission.createdBy ?? "N/A")}',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: subtextColor,
                                ),
                              ),
                            ],
                          ),

                          // Vitals summary pill if present
                          if (hasVitals) ...[
                            Builder(
                              builder: (ctx) {
                                final latestVital = patientCtrl.allVitals
                                    .firstWhereOrNull(
                                      (v) => v.encounterId == admission.id,
                                    );
                                if (latestVital == null)
                                  return const SizedBox.shrink();
                                return Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(
                                      0xFF10B981,
                                    ).withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        LucideIcons.activity,
                                        size: 12,
                                        color: Color(0xFF10B981),
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        [
                                          if (latestVital.bloodPressure !=
                                                  null &&
                                              latestVital
                                                  .bloodPressure!
                                                  .isNotEmpty)
                                            'BP: ${latestVital.bloodPressure}',
                                          if (latestVital.heartRate != null)
                                            'HR: ${latestVital.heartRate} bpm',
                                          if (latestVital.temperature != null)
                                            '${latestVital.temperature}°C',
                                        ].join(' • '),
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF10B981),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ],

                          // Linked Surgical Status
                          if (surgicalRecord != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(
                                  0xFFF59E0B,
                                ).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    LucideIcons.scissors,
                                    size: 12,
                                    color: Color(0xFFD97706),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    'Surgery: $procedureName',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFFD97706),
                                    ),
                                  ),
                                ],
                              ),
                            ),

                          // Pending Lab Requests badge
                          if (pendingLabs > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(
                                  0xFF3B82F6,
                                ).withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    LucideIcons.flaskConical,
                                    size: 12,
                                    color: Color(0xFF3B82F6),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    '$pendingLabs Labs Pending',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF3B82F6),
                                    ),
                                  ),
                                ],
                              ),
                            ),

                          // Pending Radiology badge
                          if (pendingRad > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(
                                  0xFF8B5CF6,
                                ).withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    LucideIcons.scan,
                                    size: 12,
                                    color: Color(0xFF8B5CF6),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    '$pendingRad Imaging Pending',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF8B5CF6),
                                    ),
                                  ),
                                ],
                              ),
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
      ),
    );
  }

  Widget _buildEmptyState(
    ThemeData theme,
    bool isDark, {
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        children: [
          Icon(icon, size: 48, color: isDark ? Colors.white38 : Colors.black26),
          const SizedBox(height: 16),
          Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.grey, fontSize: 13),
          ),
        ],
      ),
    );
  }
}
