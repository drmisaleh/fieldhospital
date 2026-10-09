import 'package:flutter/material.dart';
import 'package:icrc_fieldhospital/app/utils/clinical_number.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:go_router/go_router.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:board_datetime_picker/board_datetime_picker.dart';
import '../controllers/patient_controller.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/anthropometric_measurement.dart';
import '../../../../data/models/user_profile.dart';
import '../../../../data/repositories/auth_repository.dart';
import '../../dashboard/controllers/dashboard_controller.dart';
import '../../../widgets/anthropometric_trend_chart.dart';
import '../../workspace/widgets/patient_scope.dart';
import '../../../../app/routes/app_links.dart';
import '../../workspace/widgets/workspace_back.dart';

class AnthropometricsFormView extends StatefulWidget {
  final String? patientIdParam;
  final String? encounterIdParam;

  const AnthropometricsFormView({
    super.key,
    this.patientIdParam,
    this.encounterIdParam,
  });

  @override
  State<AnthropometricsFormView> createState() =>
      _AnthropometricsFormViewState();
}

typedef AnthropometricsHistoryView = AnthropometricsFormView;

class _AnthropometricsFormViewState extends State<AnthropometricsFormView> {
  final _formKey = GlobalKey<FormState>();

  Patient? patient;
  ClinicalService? encounter;
  AnthropometricMeasurement? existingAnthropometric;

  final weightCtrl = TextEditingController();
  final heightCtrl = TextEditingController();
  final muacCtrl = TextEditingController();
  final headCtrl = TextEditingController();
  final waistCtrl = TextEditingController();
  final hipCtrl = TextEditingController();
  final notesCtrl = TextEditingController();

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
      AnthropometricMeasurement? activeMeasurement =
          args?['existingAnthropometric'] as AnthropometricMeasurement?;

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
        // Bound through the scope, not the global shim: the shim
        // resolves to whichever chart is focused, and this screen reads
        // back through PatientScope. Binding one and reading the other
        // is what left a tab empty until another encounter was opened.
        PatientScope.sessionOrFocused(
          context,
        ).bindEncounterAnthropometrics(encounter!.id);
        resolvedPatient ??= patientCtrl.patients.firstWhereOrNull(
          (p) => p.id == encounter!.patientId,
        );
      }

      if (resolvedPatient == null) {
        String? pId = widget.patientIdParam;
        try {
          final routerState = GoRouterState.of(context);
          pId ??=
              routerState.pathParameters['patientId'] ??
              routerState.uri.queryParameters['patientId'];
        } catch (_) {}

        if (pId != null && pId.isNotEmpty) {
          resolvedPatient =
              patientCtrl.patients.firstWhereOrNull((p) => p.id == pId) ??
              PatientScope.of(context).selectedPatient.value;
        }
      }

      if (resolvedPatient != null) {
        patient = resolvedPatient;
        patientCtrl.selectPatientById(patient!.id);
      }

      existingAnthropometric = activeMeasurement;
      _loadAnthropometricToForm(existingAnthropometric);
      _bindDrafts();
      isInitialized = true;
    }
  }

  void _loadAnthropometricToForm(AnthropometricMeasurement? m) {
    final authCtrl = Get.isRegistered<AuthController>()
        ? Get.find<AuthController>()
        : null;
    selectedRecorderId =
        m?.recordedById ?? m?.createdBy ?? authCtrl?.user.value?.uid;

    if (m != null) {
      weightCtrl.text = m.weight?.toString() ?? '';
      heightCtrl.text = m.height?.toString() ?? '';
      muacCtrl.text = m.muac?.toString() ?? '';
      headCtrl.text = m.headCircumference?.toString() ?? '';
      waistCtrl.text = m.waistCircumference?.toString() ?? '';
      hipCtrl.text = m.hipCircumference?.toString() ?? '';
      notesCtrl.text = m.notes ?? '';
      selectedDateTime = m.timestamp;
    } else {
      weightCtrl.clear();
      heightCtrl.clear();
      muacCtrl.clear();
      headCtrl.clear();
      waistCtrl.clear();
      hipCtrl.clear();
      notesCtrl.clear();
      selectedDateTime = DateTime.now();
    }
  }

  void _clearForNewRecord() {
    setState(() {
      existingAnthropometric = null;
      _loadAnthropometricToForm(null);
    });
    AppToast.snackbar(
      'New Record Ready',
      'Form reset to enter new physical measurement parameters.',
      snackPosition: SnackPosition.BOTTOM,
    );
  }

  /// Keep measurements typed but not yet saved across a tab switch. Bound
  /// after the record is loaded, so a saved measurement wins over a draft.
  void _bindDrafts() {
    final draft = PatientScope.sessionOrFocused(context).drafts.form(
      'anthropometrics:${encounter?.id ?? patient?.id ?? 'unscoped'}',
    );
    draft.bindText('weight', weightCtrl);
    draft.bindText('height', heightCtrl);
    draft.bindText('muac', muacCtrl);
    draft.bindText('head', headCtrl);
    draft.bindText('waist', waistCtrl);
    draft.bindText('hip', hipCtrl);
    draft.bindText('notes', notesCtrl);
  }

  @override
  void dispose() {
    weightCtrl.dispose();
    heightCtrl.dispose();
    muacCtrl.dispose();
    headCtrl.dispose();
    waistCtrl.dispose();
    hipCtrl.dispose();
    notesCtrl.dispose();
    super.dispose();
  }

  void _navigateBack() {
    // With nothing to go back to, the record the measurements belong to,
    // rather than whatever the path happened to spell.
    context.goBack(
      fallback: encounter != null
          ? AppLinks.encounter(encounter!.id)
          : patient != null
          ? AppLinks.patient(patient!.id)
          : AppLinks.patients,
    );
  }

  Future<void> _saveAnthropometrics() async {
    if (patient == null) {
      AppToast.snackbar(
        'Error',
        'No patient context resolved to attach measurement.',
      );
      return;
    }

    // A decimal comma is read ("12,5"); anything else that is not a number
    // is refused by name, not saved as if the field were empty.
    final unreadable = ClinicalNumber.unreadable(decimals: {
      'Weight': weightCtrl.text,
      'Height': heightCtrl.text,
      'MUAC': muacCtrl.text,
      'Head circumference': headCtrl.text,
      'Waist': waistCtrl.text,
      'Hip': hipCtrl.text,
    });
    if (unreadable.isNotEmpty) {
      AppToast.error('Check the numbers', ClinicalNumber.unreadableMessage(unreadable));
      return;
    }

    final double? weight = ClinicalNumber.parse(weightCtrl.text);
    final double? height = ClinicalNumber.parse(heightCtrl.text);
    final double? muac = ClinicalNumber.parse(muacCtrl.text);
    final double? head = ClinicalNumber.parse(headCtrl.text);
    final double? waist = ClinicalNumber.parse(waistCtrl.text);
    final double? hip = ClinicalNumber.parse(hipCtrl.text);

    if (weight == null && height == null && muac == null && head == null) {
      AppToast.snackbar(
        'Validation Error',
        'Please enter at least Weight, Height, or MUAC measurement.',
        backgroundColor: const Color(0xFFEF4444),
        colorText: Colors.white,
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

      final record = AnthropometricMeasurement(
        id: existingAnthropometric?.id ?? UniqueKey().toString(),
        patientId: patient!.id,
        encounterId: encounter?.id,
        timestamp: selectedDateTime,
        weight: weight,
        height: height,
        muac: muac,
        headCircumference: head,
        waistCircumference: waist,
        hipCircumference: hip,
        recordedById:
            selectedRecorderId ??
            existingAnthropometric?.recordedById ??
            currentUserId,
        createdBy: existingAnthropometric?.createdBy ?? currentUserId,
        notes: notesCtrl.text.trim().isNotEmpty ? notesCtrl.text.trim() : null,
      );

      if (existingAnthropometric != null) {
        await patientCtrl.updateAnthropometricMeasurement(record);
      } else {
        await patientCtrl.addAnthropometricMeasurement(record);
      }

      // Saved: the chart no longer holds unsaved work.
      if (mounted) {
        PatientScope.sessionOrFocused(context).drafts.discard(
          'anthropometrics:${encounter?.id ?? patient?.id ?? 'unscoped'}',
        );
      }

      _navigateBack();
    } on Object {
      // The controller said why; the form stays open with the measurements
      // in it and the draft kept, to be saved again.
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Color _getBmiColor(String? category) {
    if (category == null) return Colors.grey;
    if (category == 'Underweight') return Colors.blue;
    if (category == 'Normal weight') return const Color(0xFF10B981);
    if (category == 'Overweight') return Colors.orange;
    return Colors.red;
  }

  Color _getMuacColor(String? category) {
    if (category == null) return Colors.grey;
    if (category.contains('SAM')) return Colors.red;
    if (category.contains('MAM')) return Colors.orange;
    return const Color(0xFF10B981);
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

  @override
  Widget build(BuildContext context) {
    final patientCtrl = Get.find<PatientController>();
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    if (patient == null) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Anthropometric Parameters'),
          leading: IconButton(
            icon: const Icon(LucideIcons.chevronLeft),
            onPressed: _navigateBack,
          ),
        ),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          existingAnthropometric != null
              ? 'Edit Anthropometrics'
              : 'Record Anthropometrics',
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
                existingAnthropometric != null
                    ? 'Update Record'
                    : 'Save Record',
              ),
              // A closed visit is read-only (ClinicalService.isClosed).
              onPressed: _isSaving || (encounter?.isClosed ?? false)
                  ? null
                  : _saveAnthropometrics,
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
            final inputCard = _buildAnthropometricsInputCard(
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
                    // Left Column: Patient Header, Time Picker, & Form Inputs
                    Expanded(
                      flex: 11,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          patientBanner,
                          const SizedBox(height: 16),
                          dateTimeBanner,
                          const SizedBox(height: 16),
                          inputCard,
                        ],
                      ),
                    ),
                    const SizedBox(width: 24),

                    // Right Column: Growth Trend Canvas Chart & Historical Table
                    Expanded(
                      flex: 13,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Obx(() {
                            final measurements =
                                PatientScope.of(
                                  context,
                                ).selectedPatientAnthropometrics.isNotEmpty
                                ? PatientScope.of(
                                    context,
                                  ).selectedPatientAnthropometrics
                                : patientCtrl.allAnthropometrics
                                      .where((a) => a.patientId == patient!.id)
                                      .toList();

                            if (measurements.isEmpty)
                              return const SizedBox.shrink();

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
                                  child: AnthropometricTrendChart(
                                    measurements: measurements,
                                  ),
                                ),
                                const SizedBox(height: 16),
                              ],
                            );
                          }),
                          Obx(
                            () => _buildHistoricalAnthropometricsTable(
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
                  inputCard,
                  const SizedBox(height: 20),
                  Obx(() {
                    final measurements =
                        PatientScope.of(
                          context,
                        ).selectedPatientAnthropometrics.isNotEmpty
                        ? PatientScope.of(
                            context,
                          ).selectedPatientAnthropometrics
                        : patientCtrl.allAnthropometrics
                              .where((a) => a.patientId == patient!.id)
                              .toList();

                    if (measurements.isEmpty) return const SizedBox.shrink();

                    return Column(
                      children: [
                        AnthropometricTrendChart(measurements: measurements),
                        const SizedBox(height: 20),
                      ],
                    );
                  }),
                  Obx(
                    () => _buildHistoricalAnthropometricsTable(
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
              LucideIcons.scale,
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
                  patient!.name,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  'ICRC / ID: ${patient!.nationalId}${encounter != null ? ' • Encounter #${encounter!.id.substring(0, encounter!.id.length.clamp(0, 8))}' : ''}',
                  style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (encounter != null) ...[
            const SizedBox(width: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF0D9488).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                encounter!.type.displayName,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF0D9488),
                ),
              ),
            ),
          ],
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
                    'Measurement Timestamp',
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
              final result = await showBoardDateTimePicker(
                context: context,
                pickerType: DateTimePickerType.datetime,
                initialDate: selectedDateTime,
              );
              if (result != null) {
                setState(() => selectedDateTime = result);
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _buildAnthropometricsInputCard(
    BuildContext context,
    ThemeData theme,
    bool isDark,
    bool isWideScreen,
  ) {
    final patientCtrl = Get.find<PatientController>();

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
              const Icon(LucideIcons.ruler, color: Color(0xFF0D9488), size: 20),
              const SizedBox(width: 8),
              Text(
                'Anthropometric Parameters',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Mode Indicator Banner (New vs Edited vs Historic)
          Obx(() {
            final measurements =
                PatientScope.of(
                  context,
                ).selectedPatientAnthropometrics.isNotEmpty
                ? PatientScope.of(context).selectedPatientAnthropometrics
                : patientCtrl.allAnthropometrics
                      .where((a) => a.patientId == patient!.id)
                      .toList();

            final isHistoric =
                existingAnthropometric != null &&
                measurements.isNotEmpty &&
                existingAnthropometric!.timestamp !=
                    measurements.last.timestamp;

            final bannerColor = existingAnthropometric == null
                ? const Color(0xFF10B981)
                : (isHistoric
                      ? const Color(0xFF8B5CF6)
                      : const Color(0xFFF59E0B));

            final bannerText = existingAnthropometric == null
                ? 'NEW ANTHROPOMETRIC RECORD'
                : (isHistoric
                      ? 'EDITING HISTORIC ENTRY'
                      : 'EDITING LATEST MEASUREMENT');

            final bannerDescription = existingAnthropometric == null
                ? 'Creating a new physical growth record for this patient.'
                : (isHistoric
                      ? 'Editing a previous historical measurement from ${DateFormat('MMM dd, HH:mm').format(existingAnthropometric!.timestamp)}.'
                      : 'Modifying the latest recorded measurement entry.');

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
                            existingAnthropometric == null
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
                                  if (existingAnthropometric != null)
                                    Text(
                                      '• ${DateFormat('MMM dd, HH:mm').format(existingAnthropometric!.timestamp)}',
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
                    if (existingAnthropometric != null)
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
                          'Record New Entry',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        onPressed: _clearForNewRecord,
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
              final creatorName = existingAnthropometric?.createdBy != null
                  ? (authCtrl?.getUserName(existingAnthropometric!.createdBy) ??
                        existingAnthropometric!.createdBy!)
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

          // Core Metrics: Weight & Height
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: weightCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Weight (kg)',
                    hintText: 'e.g. 70.5',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(
                      LucideIcons.scale,
                      size: 18,
                      color: Color(0xFF3B82F6),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: heightCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Height (cm)',
                    hintText: 'e.g. 175.0',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(
                      LucideIcons.ruler,
                      size: 18,
                      color: Color(0xFF8B5CF6),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Live Computed BMI Banner Card
          Builder(
            builder: (context) {
              final w = ClinicalNumber.parse(weightCtrl.text);
              final h = ClinicalNumber.parse(heightCtrl.text);

              if (w != null && h != null && h > 0) {
                final hM = h / 100.0;
                final bmi = w / (hM * hM);
                String category = 'Normal weight';
                if (bmi < 18.5) {
                  category = 'Underweight';
                } else if (bmi < 25.0) {
                  category = 'Normal weight';
                } else if (bmi < 30.0) {
                  category = 'Overweight';
                } else {
                  category = 'Obese';
                }

                final color = _getBmiColor(category);

                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: color.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      Icon(LucideIcons.activity, size: 18, color: color),
                      const SizedBox(width: 10),
                      Text(
                        'Computed BMI: ${bmi.toStringAsFixed(1)} kg/m²',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: color,
                          fontSize: 13,
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          category,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }
              return const SizedBox.shrink();
            },
          ),
          const SizedBox(height: 16),

          // Secondary Metrics: MUAC & Head Circumference
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: muacCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'MUAC (cm)',
                    hintText: 'e.g. 14.2',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(
                      LucideIcons.heartPulse,
                      size: 18,
                      color: Color(0xFFF59E0B),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: headCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Head Circumference (cm)',
                    hintText: 'e.g. 42.0',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(
                      LucideIcons.circle,
                      size: 18,
                      color: Color(0xFF059669),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Additional Circumferences (Waist & Hip)
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: waistCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Waist (cm)',
                    hintText: 'e.g. 80.0',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: hipCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Hip (cm)',
                    hintText: 'e.g. 95.0',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Clinical Notes
          TextFormField(
            controller: notesCtrl,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Clinical Notes / Growth Observations',
              hintText: 'Add optional observations...',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHistoricalAnthropometricsTable(
    BuildContext context,
    PatientController patientCtrl,
    bool isDark,
    bool isWideScreen,
  ) {
    final rawList =
        PatientScope.of(context).selectedPatientAnthropometrics.isNotEmpty
        ? PatientScope.of(context).selectedPatientAnthropometrics
        : patientCtrl.allAnthropometrics
              .where((a) => a.patientId == patient!.id)
              .toList();

    final sorted = List<AnthropometricMeasurement>.from(rawList)
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));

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
                const SizedBox(width: 8),
                Text(
                  'Anthropometric Measurement History (${sorted.length})',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          if (sorted.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24.0),
              child: Center(
                child: Text(
                  'No anthropometric measurements recorded yet.',
                  style: TextStyle(color: Colors.grey),
                ),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: sorted.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final item = sorted[index];
                final dateStr = DateFormat(
                  'MMM dd, yyyy • HH:mm',
                ).format(item.timestamp);

                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  title: Row(
                    children: [
                      Text(
                        dateStr,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (item.bmiCategory != null) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: _getBmiColor(
                              item.bmiCategory,
                            ).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            item.bmiCategory!,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: _getBmiColor(item.bmiCategory),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                      ],
                      if (item.muacCategory != null) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: _getMuacColor(
                              item.muacCategory,
                            ).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            item.muacCategory!,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: _getMuacColor(item.muacCategory),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 4.0),
                    child: Text(
                      'Weight: ${item.weight?.toStringAsFixed(1) ?? '--'} kg • Height: ${item.height?.toStringAsFixed(1) ?? '--'} cm • BMI: ${item.bmi?.toStringAsFixed(1) ?? '--'}${item.muac != null ? ' • MUAC: ${item.muac!.toStringAsFixed(1)} cm' : ''}\nRecorded by ${Get.find<AuthController>().getUserName(item.recordedById, fallback: 'Staff')}',
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark
                            ? Colors.grey[400]
                            : const Color(0xFF475569),
                      ),
                    ),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(LucideIcons.pencil, size: 16),
                        tooltip: 'Edit Record',
                        onPressed: () {
                          setState(() {
                            existingAnthropometric = item;
                            _loadAnthropometricToForm(item);
                          });
                        },
                      ),
                      IconButton(
                        icon: const Icon(
                          LucideIcons.trash2,
                          size: 16,
                          color: Colors.red,
                        ),
                        tooltip: 'Delete Record',
                        onPressed: () async {
                          final confirm = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('Delete Measurement'),
                              content: const Text(
                                'Are you sure you want to delete this anthropometric measurement record?',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child: const Text('Cancel'),
                                ),
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: const Text(
                                    'Delete',
                                    style: TextStyle(color: Colors.red),
                                  ),
                                ),
                              ],
                            ),
                          );
                          if (confirm == true) {
                            await patientCtrl.deleteAnthropometricMeasurement(
                              item.id,
                            );
                          }
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}
