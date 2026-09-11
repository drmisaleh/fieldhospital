import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:board_datetime_picker/board_datetime_picker.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/outpatient_clinic.dart';
import '../../../../data/services/service_provider.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../dashboard/controllers/dashboard_controller.dart';
import '../controllers/patient_controller.dart';
import '../../workspace/widgets/patient_scope.dart';
import '../../../../app/routes/app_routes.dart';

class ErEndVisitFormView extends StatefulWidget {
  final String? encounterId;

  const ErEndVisitFormView({super.key, this.encounterId});

  @override
  State<ErEndVisitFormView> createState() => _ErEndVisitFormViewState();
}

class _ErEndVisitFormViewState extends State<ErEndVisitFormView> {
  final _formKey = GlobalKey<FormState>();

  late ClinicalService _enc;
  late String _patientId;
  bool _isEditing = false;

  EncounterDisposition _selectedType = EncounterDisposition.dischargeHome;
  bool _isAdmitImmediate = true;

  // Controllers
  late TextEditingController _summaryCtrl;
  late TextEditingController _hospitalCtrl;
  late TextEditingController _opdReasonCtrl;
  late TextEditingController _bedCtrl;

  // Follow-up dates
  DateTime _opdDate = DateTime.now().add(const Duration(days: 3));
  String? _selectedWardId;

  // Scheduled admission fields (combined scheduledAdmission + daycare)
  bool _isScheduledDaycare = false;
  DateTime _scheduledAdmDate = DateTime.now().add(const Duration(days: 7));

  // OPD follow-up fields
  OutpatientClinic? _selectedClinic;
  bool _isSaving = false;

  bool _initialized = false;

  /// The encounter's open disposition order, if a clinician placed one.
  /// Ending the visit carries it out rather than leaving it pending.
  DispositionActionOrder? _openOrder;

  @override
  void initState() {
    super.initState();
    _summaryCtrl = TextEditingController();
    _hospitalCtrl = TextEditingController();
    _opdReasonCtrl = TextEditingController();
    _bedCtrl = TextEditingController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      _initData();
    }
  }

  void _initData() {
    final rawArgs = Get.arguments;
    Map<String, dynamic>? args = (rawArgs is Map<String, dynamic>) ? rawArgs : null;

    if (args == null) {
      try {
        final extra = GoRouterState.of(context).extra;
        if (extra is Map<String, dynamic>) {
          args = extra;
        }
      } catch (_) {}
    }

    final dashCtrl = Get.find<DashboardController>();
    final patientCtrl = Get.find<PatientController>();

    final targetId = widget.encounterId ?? args?['encounterId'];
    final foundEnc = targetId != null
        ? (dashCtrl.allEncounters.firstWhereOrNull((e) => e.id == targetId) ??
           PatientScope.of(context).selectedPatientEncounters.firstWhereOrNull((e) => e.id == targetId))
        : null;

    _enc = (args?['encounter'] as ClinicalService?) ?? foundEnc ?? ClinicalService(
      id: targetId ?? 'temp',
      patientId: args?['patientId'] ?? '',
      type: ServiceType.er,
      timestamp: DateTime.now(),
      createdBy: 'Staff',
    );

    _patientId = args?['patientId'] as String? ?? _enc.patientId;
    _isEditing = (args?['isEditing'] as bool?) ??
        (_enc.dischargeDateTime != null || _enc.disposition != null);

    _summaryCtrl.text = '';
    _hospitalCtrl.text = _enc.referredHospitalName ?? '';

    // Find any existing follow-up encounter for this ER visit
    final allEnc = dashCtrl.allEncounters.isNotEmpty
        ? dashCtrl.allEncounters
        : PatientScope.of(context).selectedPatientEncounters;
    final followUp = allEnc.firstWhereOrNull(
      (e) => e.parentEncounterId == _enc.id,
    );

    // Determine initial disposition
    if (_enc.disposition != null) {
      _selectedType = _enc.disposition!;
    } else if (_enc.referredHospitalName != null && _enc.referredHospitalName!.isNotEmpty) {
      _selectedType = EncounterDisposition.referToHospital;
    } else if (followUp != null) {
      if (followUp.type == ServiceType.opd) {
        _selectedType = EncounterDisposition.scheduleOpd;
      } else if (followUp.type == ServiceType.admission) {
        _selectedType = EncounterDisposition.inpatientAdmission;
        _isAdmitImmediate = followUp.isAdmissionScheduled != true;
        _isScheduledDaycare = followUp.isDaycare ?? false;
      } else {
        _selectedType = EncounterDisposition.dischargeHome;
      }
    } else {
      _selectedType = EncounterDisposition.dischargeHome;
    }

    // Pre-populate specific details based on _selectedType & followUp
    if (_selectedType == EncounterDisposition.scheduleOpd) {
      if (followUp != null) {
        _opdReasonCtrl.text = '';
        if (followUp.admissionDateTime != null) {
          _opdDate = followUp.admissionDateTime!;
        } else {
          _opdDate = followUp.timestamp;
        }
        _selectedClinic = patientCtrl.outpatientClinics.firstWhereOrNull(
          (c) => c.id == followUp.clinicId || c.name == followUp.clinicName,
        );
      }
    } else if (_selectedType == EncounterDisposition.inpatientAdmission) {
      if (followUp != null) {
        _isScheduledDaycare = followUp.isDaycare ?? false;
        _isAdmitImmediate = followUp.isAdmissionScheduled != true;
        if (followUp.admissionDateTime != null) {
          _scheduledAdmDate = followUp.admissionDateTime!;
        }
        _selectedWardId = followUp.wardNumber ?? _enc.wardNumber;
        _bedCtrl.text = followUp.bedNumber ?? _enc.bedNumber ?? '';
      } else {
        _selectedWardId = _enc.wardNumber;
        _bedCtrl.text = _enc.bedNumber ?? '';
        if (_enc.isDaycare == true) {
          _isScheduledDaycare = true;
        }
      }
    }
    _loadOpenOrder();
  }

  Future<void> _loadOpenOrder() async {
    final patientCtrl = Get.find<PatientController>();
    final actions = await patientCtrl.patientRepo.db
        .getActionsForEncounterStream(_enc.id)
        .first;
    final open = actions
        .whereType<DispositionActionOrder>()
        .where((o) => o.isOpen)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    if (!mounted || open.isEmpty) return;
    final order = open.first;

    setState(() {
      _openOrder = order;
      // A visit not yet ended starts from what was ordered, when it is one
      // this form offers.
      if (_enc.disposition != null ||
          !_options.any((o) => o.$1 == order.disposition)) {
        return;
      }
      _selectedType = order.disposition;
      switch (order.disposition) {
        case EncounterDisposition.referToHospital:
          _hospitalCtrl.text = order.receivingFacility ?? _hospitalCtrl.text;
        case EncounterDisposition.scheduleOpd:
          _opdDate = order.followUpDate ?? order.scheduledDate ?? _opdDate;
          _selectedClinic = patientCtrl.outpatientClinics.firstWhereOrNull(
                (c) => c.id == order.targetClinicId,
              ) ??
              _selectedClinic;
        case EncounterDisposition.inpatientAdmission:
          _isAdmitImmediate = order.isImmediate ?? true;
          _isScheduledDaycare = order.isDaycare ?? false;
          if (order.scheduledDate != null) {
            _scheduledAdmDate = order.scheduledDate!;
          }
          // Only a ward the dropdown lists, or it cannot show the value.
          if (patientCtrl.wards.any((w) => w.id == order.targetWardId)) {
            _selectedWardId = order.targetWardId;
          }
          _bedCtrl.text = order.bedNumber ?? _bedCtrl.text;
        default:
          break;
      }
    });
  }

  @override
  void dispose() {
    _summaryCtrl.dispose();
    _hospitalCtrl.dispose();
    _opdReasonCtrl.dispose();
    _bedCtrl.dispose();
    super.dispose();
  }

  // ─── Disposition options ─────────────────────────────────────────────────────

  static const _options = [
    (
      EncounterDisposition.dischargeHome,
      LucideIcons.home,
      'Discharge Home',
      Color(0xFF10B981),
    ),
    (
      EncounterDisposition.referToHospital,
      LucideIcons.landmark,
      'Refer to Another Hospital',
      Color(0xFFD97706),
    ),
    (
      EncounterDisposition.scheduleOpd,
      LucideIcons.clipboardList,
      'Schedule OPD Follow-up',
      Color(0xFF0D9488),
    ),
    (
      EncounterDisposition.inpatientAdmission,
      LucideIcons.hotel,
      'Inpatient Admission',
      Color(0xFF6366F1),
    ),
    (
      EncounterDisposition.leftAgainstMedicalAdvice,
      LucideIcons.alertTriangle,
      'Left Against Medical Advice (LAMA)',
      Color(0xFFF97316),
    ),
    (
      EncounterDisposition.deceased,
      LucideIcons.heartCrack,
      'Deceased',
      Color(0xFF64748B),
    ),
  ];

  // ─── OPD date picker ─────────────────────────────────────────────────────────

  Future<void> _pickOpdDate() async {
    final picked = await showBoardDateTimePicker(
      context: context,
      pickerType: DateTimePickerType.datetime,
      initialDate: _opdDate,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _opdDate = picked;
    });
  }

  // ─── Scheduled admission date picker ────────────────────────────────────────

  Future<void> _pickScheduledAdmDate() async {
    final picked = await showBoardDateTimePicker(
      context: context,
      pickerType: DateTimePickerType.datetime,
      initialDate: _scheduledAdmDate,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _scheduledAdmDate = picked;
    });
  }

  // ─── Save logic ──────────────────────────────────────────────────────────────

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isSaving = true);

    final authCtrl = Get.find<AuthController>();

    try {
      await ServiceProvider.to.executeEncounterDischarge(
        encounterId: _enc.id,
        patientId: _patientId,
        dispositionOrderId: _openOrder?.id,
        disposition: _selectedType,
        executedById: authCtrl.user.value?.uid ?? 'Staff',
        dischargeSummary: _summaryCtrl.text.trim().isNotEmpty ? _summaryCtrl.text.trim() : null,
        receivingFacility: _selectedType == EncounterDisposition.referToHospital
            ? _hospitalCtrl.text.trim()
            : null,
        wardId: _selectedType == EncounterDisposition.inpatientAdmission && _isAdmitImmediate
            ? _selectedWardId
            : null,
        bedNumber: _selectedType == EncounterDisposition.inpatientAdmission && _isAdmitImmediate
            ? _bedCtrl.text.trim()
            : null,
        opdFollowUpDate: _selectedType == EncounterDisposition.scheduleOpd ? _opdDate : null,
        clinicId: _selectedClinic?.id,
        clinicName: _selectedClinic?.name,
        isDaycare: _isScheduledDaycare,
        isImmediate: _isAdmitImmediate,
        scheduledAdmissionDate: _selectedType == EncounterDisposition.inpatientAdmission && !_isAdmitImmediate
            ? _scheduledAdmDate
            : null,
      );

      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (err) {
      if (mounted) {
        Get.snackbar(
          'Error',
          'Failed to complete visit: $err',
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: Colors.red.shade700,
          colorText: Colors.white,
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  // ─── Build ───────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final headerColor = _isEditing
        ? const Color(0xFFF59E0B)
        : const Color(0xFFEF4444);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(LucideIcons.chevronLeft),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go(Routes.ER_PORTAL);
            }
          },
        ),
        title: Row(
          children: [
            Icon(
              _isEditing ? LucideIcons.pencil : LucideIcons.doorOpen,
              size: 18,
              color: headerColor,
            ),
            const SizedBox(width: 10),
            Text(
              _isEditing ? 'Edit ER Disposition' : 'End ER Visit',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            icon: _isSaving
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    _isEditing ? LucideIcons.save : LucideIcons.doorOpen,
                    size: 16,
                  ),
            label: Text(_isEditing ? 'Update' : 'Save & End Visit'),
            style: TextButton.styleFrom(
              foregroundColor: headerColor,
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
            onPressed: _isSaving ? null : _save,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.only(left: 20, right: 20, bottom: 20, top: 0),
          children: [
            // ── Editing warning banner ──────────────────────────────────────
            if (_isEditing) ...[
              Container(
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 20),
                decoration: BoxDecoration(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
                  ),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(LucideIcons.info, size: 16, color: Color(0xFFF59E0B)),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Editing the disposition updates the discharge summary and referral. '
                        'Changing disposition type may create or remove follow-up records.',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF92400E),
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // ── Discharged-at read-only info ────────────────────────────────
            if (_isEditing && _enc.dischargeDateTime != null) ...[
              _buildInfoCard(isDark, [
                (
                  LucideIcons.doorOpen,
                  'Discharged at',
                  DateFormat(
                    'MMM dd, yyyy • HH:mm',
                  ).format(_enc.dischargeDateTime!),
                ),
              ]),
              const SizedBox(height: 20),
            ],

            // ── The open disposition order this carries out ──────────────────
            if (_openOrder != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 20),
                decoration: BoxDecoration(
                  color: const Color(0xFF0D9488).withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: const Color(0xFF0D9488).withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(LucideIcons.clipboardCheck, size: 16, color: Color(0xFF0D9488)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Saving carries out the open order "${_openOrder!.title}". '
                        'Choosing a different disposition below changes what is recorded.',
                        style: const TextStyle(fontSize: 12, height: 1.4),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // ── Disposition selector label ──────────────────────────────────
            Text(
              'Discharge Disposition',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Select how this ER visit is being concluded.',
              style: TextStyle(fontSize: 12, color: Colors.grey[600]),
            ),
            const SizedBox(height: 12),

            // ── Option tiles ────────────────────────────────────────────────
            ..._options.map((opt) {
              final (dtype, icon, label, color) = opt;
              final isSelected = _selectedType == dtype;

              return GestureDetector(
                onTap: () => setState(() {
                  _selectedType = dtype;
                }),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? color.withValues(alpha: isDark ? 0.15 : 0.08)
                        : (isDark ? const Color(0xFF1E293B) : Colors.white),
                    border: Border.all(
                      color: isSelected
                          ? color
                          : (isDark ? Colors.white12 : Colors.black12),
                      width: isSelected ? 2 : 1,
                    ),
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: isSelected
                        ? [
                            BoxShadow(
                              color: color.withValues(alpha: 0.15),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ]
                        : null,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: color.withValues(
                            alpha: isSelected ? 0.2 : 0.08,
                          ),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(icon, size: 18, color: color),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          label,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: isSelected
                                ? FontWeight.w700
                                : FontWeight.normal,
                            color: isSelected
                                ? color
                                : (isDark ? Colors.white70 : Colors.black87),
                          ),
                        ),
                      ),
                      if (isSelected)
                        Icon(LucideIcons.checkCircle2, size: 20, color: color),
                    ],
                  ),
                ),
              );
            }),

            const SizedBox(height: 4),

            // ── OPD follow-up fields (inline, shown when scheduleOpd) ───────
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeInOut,
              child: _selectedType == EncounterDisposition.scheduleOpd
                  ? _buildOpdFollowUpSection(isDark)
                  : const SizedBox.shrink(),
            ),

            // ── Admission fields (inline, shown when inpatientAdmission) ──
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeInOut,
              child: _selectedType == EncounterDisposition.inpatientAdmission
                  ? _buildInpatientAdmissionSection(isDark)
                  : const SizedBox.shrink(),
            ),

            // ── Hospital name (only for Refer) ──────────────────────────────
            if (_selectedType == EncounterDisposition.referToHospital) ...[
              const SizedBox(height: 8),
              TextFormField(
                controller: _hospitalCtrl,
                decoration: const InputDecoration(
                  labelText: 'Referred Hospital Name',
                  hintText: 'Enter the name of the receiving hospital',
                  prefixIcon: Icon(LucideIcons.landmark, size: 18),
                ),
                validator: (val) => val == null || val.trim().isEmpty
                    ? 'Hospital name is required'
                    : null,
              ),
              const SizedBox(height: 16),
            ],

            if (_selectedType == EncounterDisposition.leftAgainstMedicalAdvice) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF97316).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFF97316).withValues(alpha: 0.3)),
                ),
                child: const Row(
                  children: [
                    Icon(LucideIcons.alertTriangle, size: 18, color: Color(0xFFF97316)),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Left Against Medical Advice (LAMA): Verify that the refusal of treatment / AMA waiver form has been signed by the patient or legal guardian.',
                        style: TextStyle(fontSize: 12, color: Color(0xFFF97316)),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],

            if (_selectedType == EncounterDisposition.deceased) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF64748B).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFF64748B).withValues(alpha: 0.3)),
                ),
                child: const Row(
                  children: [
                    Icon(LucideIcons.heartCrack, size: 18, color: Color(0xFF64748B)),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Patient Deceased: Please ensure death confirmation, time of death, and morgue transfer documentation are recorded in the notes below.',
                        style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],

            // ── Discharge summary ───────────────────────────────────────────
            const SizedBox(height: 8),
            TextFormField(
              controller: _summaryCtrl,
              decoration: const InputDecoration(
                labelText: 'Discharge Summary / Notes',
                hintText: 'Brief summary of the visit outcome',
                prefixIcon: Icon(LucideIcons.fileText, size: 18),
                alignLabelWithHint: true,
              ),
              maxLines: 5,
              validator: (val) => val == null || val.trim().isEmpty
                  ? 'Discharge summary is required'
                  : null,
            ),

            const SizedBox(height: 32),

            // ── Primary CTA ─────────────────────────────────────────────────
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                icon: _isSaving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Icon(
                        _isEditing ? LucideIcons.save : LucideIcons.doorOpen,
                        size: 18,
                      ),
                label: Text(
                  _isEditing ? 'Update Disposition' : 'Save & End Visit',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: headerColor,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _isSaving ? null : _save,
              ),
            ),

            const SizedBox(height: 10),

            // ── Cancel ──────────────────────────────────────────────────────
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: () {
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go(Routes.ER_PORTAL);
                  }
                },
                child: const Text('Cancel'),
              ),
            ),

            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  // ─── Schedule admission inline section ─────────────────────────────────────



  // ─── OPD follow-up inline section ───────────────────────────────────────────

  Widget _buildOpdFollowUpSection(bool isDark) {
    const opdColor = Color(0xFF0D9488);
    return Container(
      margin: const EdgeInsets.only(top: 8, bottom: 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: opdColor.withValues(alpha: isDark ? 0.12 : 0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: opdColor.withValues(alpha: 0.35),
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                LucideIcons.calendarPlus,
                size: 16,
                color: opdColor,
              ),
              const SizedBox(width: 8),
              Text(
                'OPD Appointment Details',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: isDark ? Colors.white : const Color(0xFF0F766E),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Outpatient Clinic Dropdown
          Obx(() {
            final patientCtrl = Get.find<PatientController>();
            final clinics = patientCtrl.outpatientClinics;
            return DropdownButtonFormField<OutpatientClinic>(
              initialValue: _selectedClinic,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Select Outpatient Clinic',
                prefixIcon: Icon(LucideIcons.stethoscope, size: 18),
                hintText: 'Choose Clinic...',
              ),
              items: [
                const DropdownMenuItem<OutpatientClinic>(
                  value: null,
                  child: Text('General / Unassigned OPD Clinic'),
                ),
                ...clinics.map((c) => DropdownMenuItem<OutpatientClinic>(
                      value: c,
                      child: Text(
                        '${c.name} (${c.code}) — ${c.formattedDays} [${c.formattedHours}]',
                        overflow: TextOverflow.ellipsis,
                      ),
                    )),
              ],
              onChanged: (clinic) {
                setState(() {
                  _selectedClinic = clinic;
                  if (clinic != null && !clinic.operatesOn(_opdDate)) {
                    _opdDate = clinic.getNextAvailableDate(_opdDate);
                  }
                });
              },
            );
          }),
          const SizedBox(height: 12),

          if (_selectedClinic != null) ...[
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: opdColor.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: opdColor.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  const Icon(LucideIcons.calendarDays, size: 16, color: opdColor),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Clinic Schedule: ${_selectedClinic!.formattedDays} (${_selectedClinic!.formattedHours})',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: opdColor),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: _selectedClinic!.operatesOn(_opdDate)
                          ? Colors.green.withValues(alpha: 0.15)
                          : Colors.amber.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      _selectedClinic!.operatesOn(_opdDate) ? 'Aligned' : 'Auto-Oriented',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: _selectedClinic!.operatesOn(_opdDate) ? Colors.green : Colors.amber.shade900,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          // Date tile
          InkWell(
            onTap: _pickOpdDate,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isDark ? Colors.white12 : Colors.black12,
                ),
              ),
              child: Row(
                children: [
                  const Icon(LucideIcons.calendar, size: 18, color: opdColor),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Appointment Date & Time',
                          style: TextStyle(fontSize: 11, color: Colors.grey),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          DateFormat('EEEE, MMM dd, yyyy • hh:mm a').format(
                            _opdDate,
                          ),
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    LucideIcons.chevronRight,
                    size: 16,
                    color: Colors.grey,
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 12),

          // Reason field
          TextFormField(
            controller: _opdReasonCtrl,
            decoration: const InputDecoration(
              labelText: 'Reason for OPD Follow-up (optional)',
              hintText: 'e.g. wound check, medication review…',
              prefixIcon: Icon(LucideIcons.messageSquare, size: 18),
              alignLabelWithHint: true,
            ),
            maxLines: 2,
          ),
        ],
      ),
    );
  }

  // ─── Inpatient admission inline section ────────────────────────────────────

  Widget _buildInpatientAdmissionSection(bool isDark) {
    const admColor = Color(0xFF6366F1);
    final patientCtrl = Get.find<PatientController>();

    return Container(
      margin: const EdgeInsets.only(top: 8, bottom: 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: admColor.withValues(alpha: isDark ? 0.12 : 0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: admColor.withValues(alpha: 0.35),
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            children: [
              const Icon(LucideIcons.hotel, size: 16, color: admColor),
              const SizedBox(width: 8),
              Text(
                'Inpatient Admission Details',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: isDark ? Colors.white : const Color(0xFF4338CA),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Timing toggle: Immediate vs Scheduled
          Row(
            children: [
              Expanded(
                child: ChoiceChip(
                  label: const Center(child: Text('Admit Immediately (Now)')),
                  selected: _isAdmitImmediate,
                  onSelected: (v) => setState(() => _isAdmitImmediate = true),
                  selectedColor: admColor.withValues(alpha: 0.2),
                  labelStyle: TextStyle(
                    fontWeight: _isAdmitImmediate ? FontWeight.bold : FontWeight.normal,
                    color: _isAdmitImmediate ? admColor : null,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ChoiceChip(
                  label: const Center(child: Text('Schedule for Later')),
                  selected: !_isAdmitImmediate,
                  onSelected: (v) => setState(() => _isAdmitImmediate = false),
                  selectedColor: admColor.withValues(alpha: 0.2),
                  labelStyle: TextStyle(
                    fontWeight: !_isAdmitImmediate ? FontWeight.bold : FontWeight.normal,
                    color: !_isAdmitImmediate ? admColor : null,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Daycare toggle
          InkWell(
            onTap: () => setState(() => _isScheduledDaycare = !_isScheduledDaycare),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: _isScheduledDaycare
                      ? const Color(0xFF8B5CF6)
                      : (isDark ? Colors.white12 : Colors.black12),
                  width: _isScheduledDaycare ? 1.5 : 1,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    _isScheduledDaycare ? LucideIcons.checkSquare : LucideIcons.square,
                    size: 18,
                    color: _isScheduledDaycare ? const Color(0xFF8B5CF6) : Colors.grey,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Daycare Admission (Observation / Ambulatory Procedure)',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // Read-only: pre-filled from ER encounter
          if (_enc.icrcId != null) ...[
            _buildReadOnlyRow(
              isDark,
              LucideIcons.hash,
              'ICRC ID',
              _enc.icrcId!,
              admColor,
            ),
            const SizedBox(height: 8),
          ],

          if (_isAdmitImmediate) ...[
            // Ward dropdown (required)
            Obx(() {
              final wardList = patientCtrl.wards;
              if (wardList.isEmpty) {
                return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.orange.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: Colors.orange.withValues(alpha: 0.3),
                    ),
                  ),
                  child: const Row(
                    children: [
                      Icon(LucideIcons.alertTriangle,
                          size: 14, color: Colors.orange),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'No wards configured. Please add wards in Settings first.',
                          style: TextStyle(fontSize: 12, color: Colors.orange),
                        ),
                      ),
                    ],
                  ),
                );
              }
              return DropdownButtonFormField<String>(
                initialValue: _selectedWardId,
                decoration: const InputDecoration(
                  labelText: 'Ward *',
                  hintText: 'Select a ward',
                  prefixIcon: Icon(LucideIcons.building2, size: 18),
                ),
                items: wardList.map((w) {
                  return DropdownMenuItem<String>(
                    value: w.id,
                    child: Text('${w.name} (${w.code})'),
                  );
                }).toList(),
                onChanged: (val) => setState(() => _selectedWardId = val),
                validator: (val) =>
                    val == null ? 'Please select a ward' : null,
              );
            }),

            const SizedBox(height: 12),

            // Bed number (optional)
            TextFormField(
              controller: _bedCtrl,
              decoration: const InputDecoration(
                labelText: 'Bed Number (optional)',
                hintText: 'e.g. 3A, 7, ICU-2',
                prefixIcon: Icon(LucideIcons.layoutGrid, size: 18),
              ),
            ),
          ] else ...[
            // Scheduled admission date & time picker
            InkWell(
              onTap: _pickScheduledAdmDate,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E293B) : Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isDark ? Colors.white12 : Colors.black12,
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      LucideIcons.calendarDays,
                      size: 18,
                      color: admColor,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Scheduled Admission Date & Time',
                            style: TextStyle(fontSize: 11, color: Colors.grey),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            DateFormat('EEEE, MMM dd, yyyy • hh:mm a').format(
                              _scheduledAdmDate,
                            ),
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      LucideIcons.chevronRight,
                      size: 16,
                      color: Colors.grey,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: admColor.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Row(
                children: [
                  Icon(LucideIcons.info, size: 13, color: admColor),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Ward, bed, and clinical details will be added when the patient checks in.',
                      style: TextStyle(fontSize: 11, color: admColor),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildReadOnlyRow(
    bool isDark,
    IconData icon,
    String label,
    String value,
    Color accentColor,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark ? Colors.white10 : Colors.black12,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 14, color: accentColor),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 10,
                    color: Colors.grey,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ─── Info card ───────────────────────────────────────────────────────────────

  Widget _buildInfoCard(bool isDark, List<(IconData, String, String)> rows) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: isDark ? Colors.white10 : Colors.black12),
      ),
      child: Column(
        children: rows.map((row) {
          final (icon, label, value) = row;
          return Row(
            children: [
              Icon(icon, size: 14, color: Colors.grey),
              const SizedBox(width: 8),
              Text(
                '$label: ',
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          );
        }).toList(),
      ),
    );
  }
}
