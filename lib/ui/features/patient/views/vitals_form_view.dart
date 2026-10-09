import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:board_datetime_picker/board_datetime_picker.dart';
import '../controllers/patient_controller.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/user_profile.dart';
import '../../../../data/repositories/auth_repository.dart';
import '../../dashboard/controllers/dashboard_controller.dart';
import '../../../widgets/vitals_trend_chart.dart';
import '../../workspace/widgets/patient_scope.dart';
import '../../../../app/routes/app_links.dart';
import 'package:icrc_fieldhospital/app/utils/clinical_number.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import '../../workspace/widgets/workspace_back.dart';

class VitalsFormView extends StatefulWidget {
  final String? encounterIdParam;
  const VitalsFormView({super.key, this.encounterIdParam});

  @override
  State<VitalsFormView> createState() => _VitalsFormViewState();
}

class _VitalsFormViewState extends State<VitalsFormView> {
  final _formKey = GlobalKey<FormState>();

  late Patient patient;
  late ClinicalService encounter;

  /// A closed visit takes no new vitals and no edits (ClinicalService.isClosed).
  bool _closed = false;
  VitalEntry? existingVital;

  final bpCtrl = TextEditingController();
  final hrCtrl = TextEditingController();
  final tempCtrl = TextEditingController();
  final rrCtrl = TextEditingController();
  final spo2Ctrl = TextEditingController();
  final oxygenSourceCtrl = TextEditingController();
  final oxygenFlowRateCtrl = TextEditingController();
  final bgCtrl = TextEditingController();
  final urineOutputCtrl = TextEditingController();

  int painLevel = 0;
  String? respiratoryDistress = 'none';
  String? capillaryRefill;
  String? consciousLevel;
  DateTime selectedDateTime = DateTime.now();
  String? selectedRecorderId;
  bool isInitialized = false;
  bool _isSaving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!isInitialized) {
      Map<String, dynamic>? args;
      try {
        final routerExtra = GoRouterState.of(context).extra;
        if (routerExtra is Map<String, dynamic>) args = routerExtra;
      } catch (_) {}
      args ??=
          ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
      if (args == null && Get.arguments is Map<String, dynamic>) {
        args = Get.arguments as Map<String, dynamic>;
      }

      ClinicalService? resolvedEncounter =
          args?['encounter'] as ClinicalService?;
      Patient? resolvedPatient = args?['patient'] as Patient?;
      VitalEntry? activeVital = args?['existingVital'] as VitalEntry?;

      final patientCtrl = Get.find<PatientController>();
      final dashCtrl = Get.isRegistered<DashboardController>()
          ? Get.find<DashboardController>()
          : null;

      if (resolvedEncounter == null) {
        String? encId = widget.encounterIdParam;
        try {
          final routerState = GoRouterState.of(context);
          encId ??=
              routerState.pathParameters['encounterId'] ??
              routerState.pathParameters['erEncounterId'] ??
              routerState.uri.queryParameters['encounterId'];
        } catch (_) {}

        if (encId != null && encId.isNotEmpty) {
          resolvedEncounter =
              dashCtrl?.allEncounters.firstWhereOrNull((e) => e.id == encId) ??
              PatientScope.of(context).selectedPatientEncounters
                  .firstWhereOrNull((e) => e.id == encId);
        }
      }

      if (resolvedEncounter != null) {
        encounter = resolvedEncounter;
        _closed = resolvedEncounter.isClosed;
        // Bound through the scope, not the global shim: the shim
        // resolves to whichever chart is focused, and this screen reads
        // back through PatientScope. Binding one and reading the other
        // is what left a tab empty until another encounter was opened.
        PatientScope.sessionOrFocused(
          context,
        ).bindEncounterVitals(encounter.id);
        resolvedPatient ??= patientCtrl.patients.firstWhereOrNull(
          (p) => p.id == encounter.patientId,
        );
      }

      if (resolvedPatient != null) {
        patient = resolvedPatient;
      }

      existingVital = activeVital;

      _loadVitalToForm(existingVital);
      _bindDrafts();
      isInitialized = true;
    }
  }

  void _loadVitalToForm(VitalEntry? v) {
    final authCtrl = Get.isRegistered<AuthController>()
        ? Get.find<AuthController>()
        : null;
    selectedRecorderId =
        v?.takenBy ?? v?.createdBy ?? authCtrl?.user.value?.uid;

    if (v != null) {
      bpCtrl.text = v.bloodPressure ?? '';
      hrCtrl.text = v.heartRate?.toString() ?? '';
      tempCtrl.text = v.temperature?.toString() ?? '';
      rrCtrl.text = v.respiratoryRate?.toString() ?? '';
      spo2Ctrl.text = v.spo2?.toString() ?? '';
      painLevel = v.painLevel ?? 0;
      selectedDateTime = v.timestamp;
      respiratoryDistress = v.respiratoryDistress ?? 'none';
      oxygenSourceCtrl.text = v.oxygenSource ?? '';
      oxygenFlowRateCtrl.text = v.oxygenFlowRate?.toString() ?? '';
      capillaryRefill = v.capillaryRefill;
      consciousLevel = v.consciousLevel;
      bgCtrl.text = v.bloodGlucoseLevel?.toString() ?? '';
      urineOutputCtrl.text = v.urineOutput?.toString() ?? '';
    } else {
      bpCtrl.clear();
      hrCtrl.clear();
      tempCtrl.clear();
      rrCtrl.clear();
      spo2Ctrl.clear();
      painLevel = 0;
      selectedDateTime = DateTime.now();
      respiratoryDistress = 'none';
      oxygenSourceCtrl.clear();
      oxygenFlowRateCtrl.clear();
      capillaryRefill = null;
      consciousLevel = null;
      bgCtrl.clear();
      urineOutputCtrl.clear();
    }
  }

  void _clearForNewVital() {
    setState(() {
      existingVital = null;
      _loadVitalToForm(null);
    });
    AppToast.snackbar(
      'New Entry Ready',
      'Form reset to record a new set of vital signs.',
      snackPosition: SnackPosition.BOTTOM,
    );
  }

  /// Keep what has been typed across a tab switch.
  ///
  /// Charts are not kept mounted — leaving one disposes this form — so the
  /// text lives on the chart's session instead. Bound after
  /// [_loadVitalToForm], which means a saved record always wins over a draft.
  void _bindDrafts() {
    final draft = PatientScope.sessionOrFocused(
      context,
    ).drafts.form('vitals:${encounter.id}');
    draft.bindText('bp', bpCtrl);
    draft.bindText('hr', hrCtrl);
    draft.bindText('temp', tempCtrl);
    draft.bindText('rr', rrCtrl);
    draft.bindText('spo2', spo2Ctrl);
    draft.bindText('oxygenSource', oxygenSourceCtrl);
    draft.bindText('oxygenFlowRate', oxygenFlowRateCtrl);
    draft.bindText('bg', bgCtrl);
    draft.bindText('urineOutput', urineOutputCtrl);
  }

  @override
  void dispose() {
    bpCtrl.dispose();
    hrCtrl.dispose();
    tempCtrl.dispose();
    rrCtrl.dispose();
    spo2Ctrl.dispose();
    oxygenSourceCtrl.dispose();
    oxygenFlowRateCtrl.dispose();
    bgCtrl.dispose();
    urineOutputCtrl.dispose();
    super.dispose();
  }

  Color _getPainColor(int score) {
    if (score == 0) return const Color(0xFF10B981);
    if (score <= 3) return const Color(0xFF3B82F6);
    if (score <= 6) return const Color(0xFFF59E0B);
    return const Color(0xFFEF4444);
  }

  Future<UserProfile?> _showStaffSelectionSheet(BuildContext context) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final authCtrl = Get.find<AuthController>();
    List<UserProfile> users = authCtrl.userCache.values.toList();
    if (users.isEmpty) {
      try {
        final fetched = await Get.find<AuthRepository>().getAllUsers();
        users = fetched;
      } catch (_) {}
    }
    if (!context.mounted) return null;

    return showModalBottomSheet<UserProfile>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        String searchQuery = '';
        String selectedRoleFilter = 'all';

        return StatefulBuilder(
          builder: (context, setSheetState) {
            final filtered = users.where((u) {
              if (selectedRoleFilter == 'nurse' && !u.isNurse) return false;
              if (selectedRoleFilter == 'doctor' && !u.isDoctor) return false;
              if (searchQuery.trim().isEmpty) return true;
              final q = searchQuery.toLowerCase().trim();
              final rName = authCtrl.getRoleDisplayName(u.role).toLowerCase();
              return u.displayName.toLowerCase().contains(q) ||
                  u.email.toLowerCase().contains(q) ||
                  rName.contains(q);
            }).toList();

            return Container(
              height: MediaQuery.of(context).size.height * 0.7,
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0F172A) : Colors.white,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(20),
                ),
              ),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                    child: Column(
                      children: [
                        Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: isDark ? Colors.grey[700] : Colors.grey[300],
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            const Icon(
                              LucideIcons.userCheck,
                              size: 20,
                              color: Color(0xFF0D9488),
                            ),
                            const SizedBox(width: 8),
                            const Text(
                              'Select Clinician or Nurse',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const Spacer(),
                            IconButton(
                              icon: const Icon(LucideIcons.x, size: 20),
                              onPressed: () => Navigator.of(context).pop(),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          decoration: InputDecoration(
                            hintText: 'Search clinician or nurse by name...',
                            prefixIcon: const Icon(
                              LucideIcons.search,
                              size: 18,
                            ),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onChanged: (v) =>
                              setSheetState(() => searchQuery = v),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            FilterChip(
                              label: const Text(
                                'All Staff',
                                style: TextStyle(fontSize: 11),
                              ),
                              selected: selectedRoleFilter == 'all',
                              onSelected: (_) => setSheetState(
                                () => selectedRoleFilter = 'all',
                              ),
                            ),
                            const SizedBox(width: 6),
                            FilterChip(
                              label: const Text(
                                'Nurses',
                                style: TextStyle(fontSize: 11),
                              ),
                              selected: selectedRoleFilter == 'nurse',
                              onSelected: (_) => setSheetState(
                                () => selectedRoleFilter = 'nurse',
                              ),
                            ),
                            const SizedBox(width: 6),
                            FilterChip(
                              label: const Text(
                                'Doctors / Clinicians',
                                style: TextStyle(fontSize: 11),
                              ),
                              selected: selectedRoleFilter == 'doctor',
                              onSelected: (_) => setSheetState(
                                () => selectedRoleFilter = 'doctor',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: filtered.isEmpty
                        ? Center(
                            child: Text(
                              'No matching staff found',
                              style: TextStyle(
                                color: isDark
                                    ? Colors.grey[400]
                                    : Colors.grey[600],
                              ),
                            ),
                          )
                        : ListView.separated(
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) =>
                                const Divider(height: 1),
                            itemBuilder: (context, i) {
                              final u = filtered[i];
                              return ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: const Color(
                                    0xFF0D9488,
                                  ).withValues(alpha: 0.15),
                                  child: Icon(
                                    u.isDoctor
                                        ? LucideIcons.stethoscope
                                        : LucideIcons.userCheck,
                                    size: 18,
                                    color: const Color(0xFF0D9488),
                                  ),
                                ),
                                title: Text(
                                  u.displayName,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 14,
                                  ),
                                ),
                                subtitle: Text(
                                  '${authCtrl.getRoleDisplayName(u.role)} • ${u.email}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: isDark
                                        ? Colors.grey[400]
                                        : Colors.grey[600],
                                  ),
                                ),
                                onTap: () => Navigator.of(context).pop(u),
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  String _getPainLabel(int score) {
    if (score == 0) return '0 - No Pain';
    if (score <= 3) return '$score - Mild Pain';
    if (score <= 6) return '$score - Moderate Pain';
    if (score <= 9) return '$score - Severe Pain';
    return '10 - Worst Possible Pain';
  }

  void _navigateBack() {
    // `/vital` only ever hangs off the encounter chart now, so stripping
    // the suffix and building the chart link are the same thing.
    context.goBack(fallback: AppLinks.encounter(encounter.id));
  }

  @override
  Widget build(BuildContext context) {
    final patientCtrl = Get.find<PatientController>();
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          existingVital != null ? 'Edit Vital Signs' : 'Record New Vital Signs',
        ),
        leading: IconButton(
          icon: const Icon(LucideIcons.chevronLeft),
          onPressed: _navigateBack,
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16.0),
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0D9488),
                foregroundColor: Colors.white,
              ),
              icon: _isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(LucideIcons.save, size: 16),
              label: Text(
                existingVital != null ? 'Update Vitals' : 'Save Vitals',
              ),
              onPressed: _isSaving || _closed ? null : _saveVitals,
            ),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWideScreen = constraints.maxWidth >= 900;

            final patientBanner = _buildPatientHeaderCard(
              context,
              isDark,
              isWideScreen,
            );
            final dateTimeBanner = _buildDateTimeBanner(
              context,
              isDark,
              isWideScreen,
            );
            final vitalsCard = _buildVitalsInputCard(
              context,
              theme,
              isDark,
              isWideScreen,
            );

            if (isWideScreen) {
              return SingleChildScrollView(
                padding: const EdgeInsets.all(24.0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Left Column: Patient Header, Time Picker, & Inputs
                    Expanded(
                      flex: 11,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          patientBanner,
                          const SizedBox(height: 16),
                          dateTimeBanner,
                          const SizedBox(height: 16),
                          vitalsCard,
                        ],
                      ),
                    ),
                    const SizedBox(width: 24),

                    // Right Column: Vitals Telemetry Chart & Historical Table
                    Expanded(
                      flex: 13,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Obx(() {
                            final vitals = PatientScope.of(
                              context,
                            ).selectedEncounterVitals;
                            if (vitals.isEmpty) return const SizedBox.shrink();
                            return Column(
                              children: [
                                Container(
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
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          const Icon(
                                            LucideIcons.lineChart,
                                            color: Color(0xFF0D9488),
                                            size: 20,
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            'Real-Time Telemetry Trend',
                                            style: theme.textTheme.titleMedium
                                                ?.copyWith(
                                                  fontWeight: FontWeight.bold,
                                                ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 16),
                                      VitalsTrendChart(vitals: vitals),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 16),
                              ],
                            );
                          }),
                          Obx(
                            () => _buildHistoricalVitalsTable(
                              context,
                              patientCtrl,
                              isDark,
                              isWideScreen,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }

            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: 12.0,
                vertical: 16.0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  patientBanner,
                  const SizedBox(height: 16),
                  dateTimeBanner,
                  const SizedBox(height: 16),
                  vitalsCard,
                  const SizedBox(height: 20),
                  Obx(() {
                    final vitals = PatientScope.of(
                      context,
                    ).selectedEncounterVitals;
                    if (vitals.isEmpty) return const SizedBox.shrink();
                    return Column(
                      children: [
                        VitalsTrendChart(vitals: vitals),
                        const SizedBox(height: 20),
                      ],
                    );
                  }),
                  Obx(
                    () => _buildHistoricalVitalsTable(
                      context,
                      patientCtrl,
                      isDark,
                      isWideScreen,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildVitalsInputCard(
    BuildContext context,
    ThemeData theme,
    bool isDark,
    bool isWideScreen,
  ) {
    return Container(
      padding: EdgeInsets.all(isWideScreen ? 24 : 14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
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
              const Icon(
                LucideIcons.heartPulse,
                color: Color(0xFF0D9488),
                size: 20,
              ),
              const SizedBox(width: 8),
              Text(
                'Vital Signs Parameters',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Mode Indicator Banner (New vs Edited vs Historic - Spanning Full Width)
          Obx(() {
            final vitals = PatientScope.of(context).selectedEncounterVitals;
            final hasVitals = vitals.isNotEmpty;
            final isHistoric =
                existingVital != null &&
                hasVitals &&
                existingVital!.timestamp != vitals.last.timestamp;

            final bannerColor = existingVital == null
                ? const Color(0xFF10B981)
                : (isHistoric
                      ? const Color(0xFF8B5CF6)
                      : const Color(0xFFF59E0B));

            final bannerText = existingVital == null
                ? 'NEW VITAL RECORD'
                : (isHistoric
                      ? 'EDITING HISTORIC ENTRY'
                      : 'EDITING LATEST VITAL');

            final bannerDescription = existingVital == null
                ? 'Creating a new vital signs entry for this encounter.'
                : (isHistoric
                      ? 'Editing a previous historical vital entry from ${DateFormat('MMM dd, HH:mm').format(existingVital!.timestamp)}.'
                      : 'Modifying the latest recorded vital signs entry.');

            return Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: bannerColor.withValues(alpha: isDark ? 0.15 : 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: bannerColor.withValues(alpha: 0.3)),
              ),
              child: SizedBox(
                width: double.infinity,
                child: Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: bannerColor.withValues(alpha: 0.2),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            existingVital == null
                                ? LucideIcons.plusCircle
                                : (isHistoric
                                      ? LucideIcons.history
                                      : LucideIcons.pencil),
                            size: 14,
                            color: bannerColor,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Wrap(
                                spacing: 6,
                                runSpacing: 2,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    bannerText,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: 0.5,
                                      color: bannerColor,
                                    ),
                                  ),
                                  if (existingVital != null)
                                    Text(
                                      '• ${DateFormat('MMM dd, HH:mm').format(existingVital!.timestamp)}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: isDark
                                            ? Colors.grey[400]
                                            : const Color(0xFF64748B),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                bannerDescription,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: isDark
                                      ? Colors.grey[300]
                                      : const Color(0xFF475569),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (existingVital != null)
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0D9488),
                          foregroundColor: Colors.white,
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        icon: const Icon(LucideIcons.plus, size: 13),
                        label: const Text(
                          'Record New Vital',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        onPressed: _clearForNewVital,
                      ),
                  ],
                ),
              ),
            );
          }),
          const SizedBox(height: 16),

          // Dual Author Card: Measured By (Clinician / Nurse) & Created By (Session User)
          Builder(
            builder: (context) {
              final authCtrl = Get.isRegistered<AuthController>()
                  ? Get.find<AuthController>()
                  : null;
              final currentUserId = authCtrl?.user.value?.uid;
              final currentUserName =
                  authCtrl?.user.value?.name ?? 'Authenticated Staff';
              final recorderId = selectedRecorderId ?? currentUserId;
              final recorderProfile = recorderId != null
                  ? authCtrl?.userById(recorderId)
                  : authCtrl?.user.value;
              final takenByName =
                  authCtrl?.getUserName(
                    recorderId,
                    fallback: recorderProfile?.name ?? 'Staff',
                  ) ??
                  'Staff';
              final takenByRole =
                  recorderProfile?.role.displayName ??
                  (authCtrl?.user.value?.role.displayName ?? 'Clinical Staff');
              final creatorName = existingVital?.createdBy != null
                  ? (authCtrl?.getUserName(existingVital!.createdBy) ??
                        existingVital!.createdBy!)
                  : currentUserName;

              return Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF1E293B)
                      : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0),
                  ),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: const Color(
                              0xFF0D9488,
                            ).withValues(alpha: 0.12),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            recorderProfile?.isDoctor == true
                                ? LucideIcons.stethoscope
                                : LucideIcons.userCheck,
                            size: 18,
                            color: const Color(0xFF0D9488),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Measurements Taken By (Nurse / Clinician)',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: isDark
                                      ? Colors.grey[400]
                                      : const Color(0xFF64748B),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    takenByName,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                      color: isDark
                                          ? Colors.white
                                          : const Color(0xFF0F172A),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(
                                        0xFF0D9488,
                                      ).withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      takenByRole,
                                      style: const TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF0D9488),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: const Color(0xFF0D9488),
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                          ),
                          icon: const Icon(LucideIcons.users, size: 14),
                          label: const Text(
                            'Change Staff',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          onPressed: () async {
                            final picked = await _showStaffSelectionSheet(
                              context,
                            );
                            if (picked != null) {
                              setState(() {
                                selectedRecorderId = picked.uid;
                              });
                            }
                          },
                        ),
                      ],
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Divider(height: 1),
                    ),
                    Row(
                      children: [
                        Icon(
                          LucideIcons.shieldCheck,
                          size: 14,
                          color: isDark
                              ? Colors.grey[400]
                              : const Color(0xFF64748B),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Entry Created By: ',
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark
                                ? Colors.grey[400]
                                : const Color(0xFF64748B),
                          ),
                        ),
                        Text(
                          creatorName,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: isDark
                                ? Colors.grey[200]
                                : const Color(0xFF334155),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 16),

          // Core Telemetry Fields (HR, BP, Temp)
          if (isWideScreen) ...[
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: hrCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Heart Rate (HR - bpm)',
                      hintText: 'e.g. 72',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(
                        LucideIcons.heart,
                        size: 18,
                        color: Colors.redAccent,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: bpCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Blood Pressure (BP - mmHg)',
                      hintText: 'e.g. 120/80',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(
                        LucideIcons.activity,
                        size: 18,
                        color: Colors.purpleAccent,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: tempCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Temperature (Temp - °C)',
                      hintText: 'e.g. 36.8',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(
                        LucideIcons.thermometer,
                        size: 18,
                        color: Colors.orangeAccent,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ] else ...[
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: hrCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Heart Rate (HR - bpm)',
                      hintText: 'e.g. 72',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(
                        LucideIcons.heart,
                        size: 18,
                        color: Colors.redAccent,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: TextFormField(
                    controller: bpCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Blood Pressure (BP - mmHg)',
                      hintText: 'e.g. 120/80',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(
                        LucideIcons.activity,
                        size: 18,
                        color: Colors.purpleAccent,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: tempCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Temperature (Temp - °C)',
                hintText: 'e.g. 36.8',
                border: OutlineInputBorder(),
                prefixIcon: Icon(
                  LucideIcons.thermometer,
                  size: 18,
                  color: Colors.orangeAccent,
                ),
              ),
            ),
          ],

          const SizedBox(height: 20),
          const Divider(),
          const SizedBox(height: 12),

          // Respiratory Assessment & Oxygenation
          const Text(
            'Respiratory Assessment & Oxygenation',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
          ),
          const SizedBox(height: 12),

          // Respiratory Rate (RR) & Oxygen Saturation (SpO2)
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: rrCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Respiratory Rate (RR - breaths/min)',
                    hintText: 'e.g. 16',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(
                      LucideIcons.wind,
                      size: 18,
                      color: Colors.teal,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: spo2Ctrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Oxygen Saturation (SpO2 - %)',
                    hintText: 'e.g. 98',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(
                      LucideIcons.percent,
                      size: 18,
                      color: Colors.blueAccent,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Respiratory Distress Options (None, Mild, Moderate, Severe)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Respiratory Distress Level:',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final option in [
                    {
                      'key': 'none',
                      'label': 'None',
                      'color': const Color(0xFF10B981),
                    },
                    {
                      'key': 'mild',
                      'label': 'Mild',
                      'color': const Color(0xFFF59E0B),
                    },
                    {
                      'key': 'moderate',
                      'label': 'Moderate',
                      'color': const Color(0xFFF97316),
                    },
                    {
                      'key': 'severe',
                      'label': 'Severe',
                      'color': const Color(0xFFEF4444),
                    },
                  ])
                    ChoiceChip(
                      selected:
                          (respiratoryDistress ?? 'none').toLowerCase() ==
                          option['key'],
                      label: Text(option['label'] as String),
                      color: AppChip.fill(context, selected: (option['color'] as Color).withValues(
                        alpha: 0.2,
                      )),
                      side: BorderSide(
                        color:
                            (respiratoryDistress ?? 'none').toLowerCase() ==
                                option['key']
                            ? (option['color'] as Color)
                            : Colors.grey.shade400,
                      ),
                      labelStyle: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                        color:
                            (respiratoryDistress ?? 'none').toLowerCase() ==
                                option['key']
                            ? (option['color'] as Color)
                            : (isDark ? Colors.grey[300] : Colors.grey[800]),
                      ),
                      onSelected: (selected) {
                        if (selected) {
                          setState(() {
                            respiratoryDistress = option['key'] as String;
                          });
                        }
                      },
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Oxygen Source & Flow Rate
          Row(
            children: [
              Expanded(
                flex: 2,
                child: TextFormField(
                  controller: oxygenSourceCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Oxygen Source',
                    hintText: 'e.g. Room Air, Nasal Cannula, Mask',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(
                      LucideIcons.airplay,
                      size: 18,
                      color: Colors.blueAccent,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 1,
                child: TextFormField(
                  controller: oxygenFlowRateCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Flow Rate (L/min)',
                    hintText: 'e.g. 2.0',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(
                      LucideIcons.gauge,
                      size: 18,
                      color: Colors.teal,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final src in [
                'Room Air',
                'Nasal Cannula',
                'Simple Mask',
                'Venturi Mask',
                'NRB Mask',
                'CPAP/BiPAP',
                'Mechanical Vent',
              ])
                InkWell(
                  onTap: () {
                    setState(() {
                      oxygenSourceCtrl.text = src;
                    });
                  },
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isDark
                            ? const Color(0xFF475569)
                            : const Color(0xFFCBD5E1),
                      ),
                    ),
                    child: Text(
                      src,
                      style: TextStyle(
                        fontSize: 10,
                        color: isDark
                            ? Colors.grey[300]
                            : const Color(0xFF475569),
                      ),
                    ),
                  ),
                ),
            ],
          ),

          const SizedBox(height: 20),
          const Divider(),
          const SizedBox(height: 12),

          // Perfusion & Neurological (Capillary Refill & AVPU)
          const Text(
            'Perfusion & Consciousness Level',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
          ),
          const SizedBox(height: 10),

          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Capillary Refill
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Capillary Refill Time:',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final cr in ['< 2 sec', '≥ 3 sec'])
                          ChoiceChip(
                            selected: capillaryRefill == cr,
                            label: Text(cr),
                            color: AppChip.fill(context, selected: const Color(
                              0xFF0D9488,
                            ).withValues(alpha: 0.2)),
                            side: BorderSide(
                              color: capillaryRefill == cr
                                  ? const Color(0xFF0D9488)
                                  : Colors.grey.shade400,
                            ),
                            labelStyle: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                              color: capillaryRefill == cr
                                  ? const Color(0xFF0D9488)
                                  : (isDark
                                        ? Colors.grey[300]
                                        : Colors.grey[800]),
                            ),
                            onSelected: (selected) {
                              setState(() {
                                capillaryRefill = selected ? cr : null;
                              });
                            },
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),

              // Conscious Level (AVPU)
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Conscious Level (AVPU):',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final avpu in [
                          {'code': 'A', 'label': 'A - Alert'},
                          {'code': 'V', 'label': 'V - Verbal'},
                          {'code': 'P', 'label': 'P - Pain'},
                          {'code': 'U', 'label': 'U - Unresponsive'},
                        ])
                          ChoiceChip(
                            selected:
                                consciousLevel?.toUpperCase() == avpu['code'],
                            label: Text(avpu['code']!),
                            tooltip: avpu['label'],
                            color: AppChip.fill(context, selected: const Color(
                              0xFF8B5CF6,
                            ).withValues(alpha: 0.2)),
                            side: BorderSide(
                              color:
                                  consciousLevel?.toUpperCase() == avpu['code']
                                  ? const Color(0xFF8B5CF6)
                                  : Colors.grey.shade400,
                            ),
                            labelStyle: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                              color:
                                  consciousLevel?.toUpperCase() == avpu['code']
                                  ? const Color(0xFF8B5CF6)
                                  : (isDark
                                        ? Colors.grey[300]
                                        : Colors.grey[800]),
                            ),
                            onSelected: (selected) {
                              setState(() {
                                consciousLevel = selected ? avpu['code'] : null;
                              });
                            },
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),
          const Divider(),
          const SizedBox(height: 12),

          // Metabolic & Fluid Output (Blood Glucose & Urine Output)
          const Text(
            'Metabolic & Fluid Balance',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
          ),
          const SizedBox(height: 10),

          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: bgCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Blood Glucose Level (mg/dL)',
                    hintText: 'e.g. 110',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(
                      LucideIcons.droplets,
                      size: 18,
                      color: Colors.red,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: urineOutputCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Urine Output (mL)',
                    hintText: 'e.g. 350',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(
                      LucideIcons.beaker,
                      size: 18,
                      color: Colors.amber,
                    ),
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 24),
          const Divider(),
          const SizedBox(height: 16),

          // Pain Level Scale (0 to 10 Slider)
          Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    LucideIcons.smile,
                    size: 18,
                    color: Color(0xFFEC4899),
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'Pain Level Assessment (0-10 Scale)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: _getPainColor(painLevel).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: _getPainColor(painLevel)),
                ),
                child: Text(
                  _getPainLabel(painLevel),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                    color: _getPainColor(painLevel),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: _getPainColor(painLevel),
              inactiveTrackColor: isDark
                  ? Colors.white10
                  : Colors.grey.shade200,
              thumbColor: _getPainColor(painLevel),
              overlayColor: _getPainColor(painLevel).withValues(alpha: 0.2),
              valueIndicatorColor: _getPainColor(painLevel),
              valueIndicatorTextStyle: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
            child: Slider(
              value: painLevel.toDouble(),
              min: 0,
              max: 10,
              divisions: 10,
              label: '$painLevel',
              onChanged: (val) {
                setState(() => painLevel = val.toInt());
              },
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: const [
              Text(
                '0 (No Pain)',
                style: TextStyle(fontSize: 11, color: Colors.grey),
              ),
              Text(
                '5 (Moderate)',
                style: TextStyle(fontSize: 11, color: Colors.grey),
              ),
              Text(
                '10 (Worst Pain)',
                style: TextStyle(fontSize: 11, color: Colors.grey),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPatientHeaderCard(
    BuildContext context,
    bool isDark,
    bool isWideScreen,
  ) {
    return Container(
      padding: EdgeInsets.all(isWideScreen ? 16 : 12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: const Color(0xFF0D9488).withValues(alpha: 0.15),
            radius: 20,
            child: const Icon(
              LucideIcons.user,
              color: Color(0xFF0D9488),
              size: 20,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  patient.name,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  'ICRC / ID: ${patient.nationalId} • Encounter #${encounter.id.substring(0, encounter.id.length.clamp(0, 8))}',
                  style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFF0D9488).withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              encounter.type.displayName,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0D9488),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDateTimeBanner(
    BuildContext context,
    bool isDark,
    bool isWideScreen,
  ) {
    return Container(
      padding: EdgeInsets.all(isWideScreen ? 16 : 12),
      width: double.infinity,
      decoration: BoxDecoration(
        color: const Color(0xFF0D9488).withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: const Color(0xFF0D9488).withValues(alpha: 0.2),
        ),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                LucideIcons.calendar,
                size: 20,
                color: Color(0xFF0D9488),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Vitals Recording Timestamp',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0D9488),
                    ),
                  ),
                  Text(
                    DateFormat(
                      'EEEE, MMM dd, yyyy • HH:mm',
                    ).format(selectedDateTime),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ],
          ),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
            icon: const Icon(LucideIcons.clock, size: 14),
            label: const Text(
              'Change Timestamp',
              style: TextStyle(fontSize: 12),
            ),
            onPressed: () async {
              final picked = await showBoardDateTimePicker(
                context: context,
                pickerType: DateTimePickerType.datetime,
                initialDate: selectedDateTime,
              );
              if (picked != null) {
                setState(() {
                  selectedDateTime = picked;
                });
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _buildHistoricalVitalsTable(
    BuildContext context,
    PatientController patientCtrl,
    bool isDark,
    bool isWideScreen,
  ) {
    // Sort vitals by timestamp descending (newer first)
    final sortedVitals = List<VitalEntry>.from(
      PatientScope.of(context).selectedEncounterVitals,
    )..sort((a, b) => b.timestamp.compareTo(a.timestamp));

    return Container(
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
          Padding(
            padding: EdgeInsets.all(isWideScreen ? 20 : 12),
            child: Row(
              children: [
                const Icon(
                  LucideIcons.history,
                  color: Color(0xFF0D9488),
                  size: 20,
                ),
                const SizedBox(width: 10),
                Text(
                  'Vital Trends (${sortedVitals.length})',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Spacer(),
              ],
            ),
          ),
          const Divider(height: 1),

          if (sortedVitals.isEmpty) ...[
            const Padding(
              padding: EdgeInsets.all(32.0),
              child: Center(
                child: Text(
                  'No previous vital sign logs recorded for this encounter.',
                  style: TextStyle(color: Colors.grey),
                ),
              ),
            ),
          ] else ...[
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                showCheckboxColumn: false,
                columnSpacing: 20,
                headingRowColor: WidgetStateProperty.all(
                  isDark ? const Color(0xFF334155) : Colors.grey.shade100,
                ),
                columns: const [
                  DataColumn(
                    label: Text(
                      'Status',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  DataColumn(
                    label: Text(
                      'Timestamp',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  DataColumn(
                    label: Text(
                      'Taken By',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  DataColumn(
                    label: Text(
                      'HR (bpm)',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  DataColumn(
                    label: Text(
                      'BP (mmHg)',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  DataColumn(
                    label: Text(
                      'Temp (°C)',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  DataColumn(
                    label: Text(
                      'RR (bpm)',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  DataColumn(
                    label: Text(
                      'SpO2 / O2',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  DataColumn(
                    label: Text(
                      'Resp Distress',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  DataColumn(
                    label: Text(
                      'Cap Refill',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  DataColumn(
                    label: Text(
                      'AVPU',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  DataColumn(
                    label: Text(
                      'Glucose',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  DataColumn(
                    label: Text(
                      'Urine (mL)',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  DataColumn(
                    label: Text(
                      'Pain',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  DataColumn(
                    label: Text(
                      'Actions',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
                rows: sortedVitals.map((v) {
                  final isSelected = existingVital?.timestamp == v.timestamp;

                  String o2Info = v.spo2 != null ? '${v.spo2}%' : '--';
                  if (v.oxygenSource != null && v.oxygenSource!.isNotEmpty) {
                    o2Info += ' (${v.oxygenSource}';
                    if (v.oxygenFlowRate != null) {
                      o2Info += ' @ ${v.oxygenFlowRate}L/m';
                    }
                    o2Info += ')';
                  }

                  return DataRow(
                    selected: isSelected,
                    onSelectChanged: (_) {
                      setState(() {
                        existingVital = v;
                        _loadVitalToForm(v);
                      });
                    },
                    color: WidgetStateProperty.resolveWith<Color?>((states) {
                      if (isSelected) {
                        return const Color(
                          0xFFF59E0B,
                        ).withValues(alpha: isDark ? 0.25 : 0.12);
                      }
                      return null;
                    }),
                    cells: [
                      DataCell(
                        isSelected
                            ? Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(
                                    0xFFF59E0B,
                                  ).withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: const Color(0xFFF59E0B),
                                  ),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      LucideIcons.pencil,
                                      size: 10,
                                      color: Color(0xFFD97706),
                                    ),
                                    SizedBox(width: 4),
                                    Text(
                                      'Selected',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFFD97706),
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : Text(
                                sortedVitals.isNotEmpty &&
                                        v.timestamp ==
                                            sortedVitals.first.timestamp
                                    ? 'Latest'
                                    : 'Historic',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: isDark
                                      ? Colors.grey[400]
                                      : const Color(0xFF64748B),
                                ),
                              ),
                      ),
                      DataCell(
                        Text(
                          DateFormat('MMM dd, HH:mm').format(v.timestamp),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      DataCell(
                        Text(
                          v.createdBy != null
                              ? Get.find<AuthController>().getUserName(
                                  v.createdBy,
                                )
                              : '--',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      DataCell(
                        Text(
                          v.heartRate != null ? '${v.heartRate}' : '--',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      DataCell(
                        Text(
                          v.bloodPressure ?? '--',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      DataCell(
                        Text(
                          v.temperature != null ? '${v.temperature}°C' : '--',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      DataCell(
                        Text(
                          v.respiratoryRate != null
                              ? '${v.respiratoryRate}'
                              : '--',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      DataCell(
                        Text(o2Info, style: const TextStyle(fontSize: 12)),
                      ),
                      DataCell(
                        Text(
                          v.respiratoryDistress?.capitalizeFirst ?? 'None',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: v.respiratoryDistress == 'severe'
                                ? Colors.red
                                : (v.respiratoryDistress == 'moderate'
                                      ? Colors.orange
                                      : (v.respiratoryDistress == 'mild'
                                            ? Colors.amber[700]
                                            : Colors.green)),
                          ),
                        ),
                      ),
                      DataCell(
                        Text(
                          v.capillaryRefill ?? '--',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      DataCell(
                        Text(
                          v.consciousLevel != null
                              ? 'AVPU (${v.consciousLevel!.toUpperCase()})'
                              : '--',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      DataCell(
                        Text(
                          v.bloodGlucoseLevel != null
                              ? '${v.bloodGlucoseLevel} mg/dL'
                              : '--',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      DataCell(
                        Text(
                          v.urineOutput != null ? '${v.urineOutput} mL' : '--',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      DataCell(
                        v.painLevel != null
                            ? Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: _getPainColor(
                                    v.painLevel!,
                                  ).withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  '${v.painLevel}/10',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: _getPainColor(v.painLevel!),
                                  ),
                                ),
                              )
                            : const Text('--'),
                      ),
                      DataCell(
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: Icon(
                                isSelected
                                    ? LucideIcons.checkCircle2
                                    : LucideIcons.pencil,
                                size: 15,
                                color: isSelected
                                    ? const Color(0xFFD97706)
                                    : AppTheme.actionBright,
                              ),
                              onPressed: () {
                                setState(() {
                                  existingVital = v;
                                  _loadVitalToForm(v);
                                });
                              },
                            ),
                            IconButton(
                              icon: const Icon(
                                LucideIcons.trash2,
                                size: 15,
                                color: Colors.redAccent,
                              ),
                              onPressed: () =>
                                  _deleteVitalEntry(patientCtrl, v),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _saveVitals() async {
    if (_isSaving || _closed) return;

    // A decimal comma is read ("39,8"); anything else that is not a number
    // is refused by name, not saved as if the field were empty.
    final unreadable = ClinicalNumber.unreadable(
      wholes: {
        'Heart rate': hrCtrl.text,
        'Respiratory rate': rrCtrl.text,
        'SpO2': spo2Ctrl.text,
      },
      decimals: {
        'Temperature': tempCtrl.text,
        'Oxygen flow': oxygenFlowRateCtrl.text,
        'Blood glucose': bgCtrl.text,
        'Urine output': urineOutputCtrl.text,
      },
    );
    if (unreadable.isNotEmpty) {
      AppToast.error('Check the numbers', ClinicalNumber.unreadableMessage(unreadable));
      return;
    }

    final hr = ClinicalNumber.parseWhole(hrCtrl.text);
    final bp = bpCtrl.text.trim();
    final temp = ClinicalNumber.parse(tempCtrl.text);
    final rr = ClinicalNumber.parseWhole(rrCtrl.text);
    final spo2 = ClinicalNumber.parseWhole(spo2Ctrl.text);
    final respDistress = respiratoryDistress;
    final o2Source = oxygenSourceCtrl.text.trim();
    final o2Flow = ClinicalNumber.parse(oxygenFlowRateCtrl.text);
    final capRefill = capillaryRefill;
    final avpu = consciousLevel;
    final bg = ClinicalNumber.parse(bgCtrl.text);
    final urine = ClinicalNumber.parse(urineOutputCtrl.text);

    if (hr == null &&
        bp.isEmpty &&
        temp == null &&
        rr == null &&
        spo2 == null &&
        o2Flow == null &&
        bg == null &&
        urine == null &&
        (avpu == null || avpu.isEmpty) &&
        (capRefill == null || capRefill.isEmpty)) {
      AppToast.snackbar(
        'Input Required',
        'Please enter at least one vital parameter.',
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final patientCtrl = Get.find<PatientController>();
      final authCtrl = Get.isRegistered<AuthController>()
          ? Get.find<AuthController>()
          : null;
      final currentUserId = authCtrl?.user.value?.uid;

      final newEntry = VitalEntry(
        id: existingVital?.id ?? '',
        patientId: encounter.patientId,
        encounterId: encounter.id,
        timestamp: selectedDateTime,
        heartRate: hr,
        bloodPressure: bp.isNotEmpty ? bp : null,
        temperature: temp,
        respiratoryRate: rr,
        spo2: spo2,
        painLevel: painLevel,
        takenBy: selectedRecorderId ?? existingVital?.takenBy ?? currentUserId,
        createdBy: existingVital?.createdBy ?? currentUserId,
        respiratoryDistress: respDistress,
        oxygenSource: o2Source.isNotEmpty ? o2Source : null,
        oxygenFlowRate: o2Flow,
        capillaryRefill: capRefill,
        consciousLevel: avpu,
        bloodGlucoseLevel: bg,
        urineOutput: urine,
      );

      if (existingVital != null && existingVital!.id.isNotEmpty) {
        await patientCtrl.updateVitalEntry(newEntry);
      } else {
        await patientCtrl.addVitalEntry(newEntry);
      }

      // Saved: the chart no longer holds unsaved work.
      if (mounted) {
        PatientScope.sessionOrFocused(
          context,
        ).drafts.discard('vitals:${encounter.id}');
      }

      if (mounted) {
        _navigateBack();
      }
    } on Object {
      // The controller said why it failed; the form stays open with the
      // readings in it and the draft kept, to be saved again.
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Future<void> _deleteVitalEntry(
    PatientController patientCtrl,
    VitalEntry entry,
  ) async {
    await patientCtrl.deleteVitalEntry(entry.id);
  }
}
