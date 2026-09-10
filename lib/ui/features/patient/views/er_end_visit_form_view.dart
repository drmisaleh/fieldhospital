import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:board_datetime_picker/board_datetime_picker.dart';

import '../../../../data/models/clinical_entry.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/outpatient_clinic.dart';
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

  DischargeType _selectedType = DischargeType.dischargeHome;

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
        (_enc.dischargeDateTime != null || _enc.dischargeType != null);

    _summaryCtrl.text = '';
    _hospitalCtrl.text = _enc.referredHospitalName ?? '';

    // Find any existing follow-up encounter for this ER visit
    final allEnc = dashCtrl.allEncounters.isNotEmpty
        ? dashCtrl.allEncounters
        : PatientScope.of(context).selectedPatientEncounters;
    final followUp = allEnc.firstWhereOrNull(
      (e) => e.parentEncounterId == _enc.id,
    );

    // Determine initial discharge type
    if (_enc.dischargeType != null) {
      _selectedType = _enc.dischargeType!;
    } else if (_enc.referredHospitalName != null && _enc.referredHospitalName!.isNotEmpty) {
      _selectedType = DischargeType.referToHospital;
    } else if (followUp != null) {
      if (followUp.type == ServiceType.opd) {
        _selectedType = DischargeType.scheduleOpd;
      } else if (followUp.type == ServiceType.admission && followUp.isAdmissionScheduled == true) {
        _selectedType = DischargeType.scheduledAdmission;
      } else if (followUp.type == ServiceType.admission) {
        _selectedType = DischargeType.proceededToAdmission;
      } else {
        _selectedType = DischargeType.dischargeHome;
      }
    } else {
      _selectedType = DischargeType.dischargeHome;
    }

    // Pre-populate specific details based on _selectedType & followUp
    if (_selectedType == DischargeType.scheduleOpd) {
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
    } else if (_selectedType == DischargeType.scheduledAdmission) {
      if (followUp != null) {
        _isScheduledDaycare = followUp.isDaycare ?? false;
        if (followUp.admissionDateTime != null) {
          _scheduledAdmDate = followUp.admissionDateTime!;
        }
      } else if (_enc.isDaycare == true) {
        _isScheduledDaycare = true;
      }
    } else if (_selectedType == DischargeType.proceededToAdmission) {
      if (followUp != null) {
        _selectedWardId = followUp.wardNumber;
        _bedCtrl.text = followUp.bedNumber ?? '';
      } else {
        _selectedWardId = _enc.wardNumber;
        _bedCtrl.text = _enc.bedNumber ?? '';
      }
    }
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
      DischargeType.dischargeHome,
      LucideIcons.home,
      'Discharge Home',
      Color(0xFF10B981),
    ),
    (
      DischargeType.referToHospital,
      LucideIcons.landmark,
      'Refer to Another Hospital',
      Color(0xFFD97706),
    ),
    (
      DischargeType.scheduleOpd,
      LucideIcons.clipboardList,
      'Schedule OPD Follow-up',
      Color(0xFF0D9488),
    ),
    (
      DischargeType.proceededToAdmission,
      LucideIcons.hotel,
      'Proceed to Inpatient Admission',
      Color(0xFF6366F1),
    ),
    (
      DischargeType.scheduledAdmission,
      LucideIcons.calendarCheck,
      'Schedule Admission',
      Color(0xFF3B82F6),
    ),
  ];

  /// True when the combined 'Schedule Admission' tile is active.
  bool get _isSchedulingAdmission =>
      _selectedType == DischargeType.scheduledAdmission;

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

    final patientCtrl = Get.find<PatientController>();
    final dashCtrl = Get.find<DashboardController>();
    final authCtrl = Get.find<AuthController>();

    try {
      // Find any existing follow-up
      final existingFollowUp = dashCtrl.allEncounters.firstWhereOrNull(
        (e) => e.parentEncounterId == _enc.id,
      );

      String? newFollowUpId;

      // ── OPD: create the follow-up directly here ───────────────────────────
      if (_selectedType == DischargeType.scheduleOpd) {
        // Delete mismatched follow-up if it exists
        if (existingFollowUp != null &&
            existingFollowUp.type != ServiceType.opd) {
          await patientCtrl.deleteEncounter(existingFollowUp.id);
        }

        // Create or update the OPD encounter
        if (existingFollowUp == null ||
            existingFollowUp.type != ServiceType.opd) {
          final opdEncounter = ClinicalService(
            id: '', // Firestore will assign
            patientId: _patientId,
            type: ServiceType.opd,
            timestamp: DateTime.now(),
            createdBy: authCtrl.user.value?.uid,
            admissionDateTime: _opdDate,
            parentEncounterId: _enc.id,
            isAdmissionScheduled: true,
            clinicId: _selectedClinic?.id,
            clinicName: _selectedClinic?.name,
          );
          newFollowUpId = await patientCtrl.addEncounterAndGetId(opdEncounter);
          if (_opdReasonCtrl.text.trim().isNotEmpty && newFollowUpId != null) {
            final entry = ClinicalEntry(
              id: '',
              encounterId: newFollowUpId,
              patientId: _patientId,
              type: ClinicalEntryType.initialAssessment,
              authorId: authCtrl.user.value?.uid ?? '',
              authorName: authCtrl.user.value?.name ?? 'Unknown',
              authorRole: 'Provider',
              createdAt: DateTime.now(),
              initialAssessment: InitialAssessmentData(
                chiefComplaint: _opdReasonCtrl.text.trim(),
                hpi: '',
                pastMedicalHistory: '',
                physicalExam: PhysicalExamData(generalAppearance: ''),
              ),
            );
            await patientCtrl.addClinicalEntry(entry);
          }
        } else {
          // Update the existing OPD follow-up with new date / reason
          final updatedOpd = existingFollowUp.copyWith(
            admissionDateTime: _opdDate,
            clinicId: _selectedClinic?.id,
            clinicName: _selectedClinic?.name,
          );
          await patientCtrl.updateEncounter(updatedOpd);
          newFollowUpId = existingFollowUp.id;
        }

      // ── Inpatient Admission: create inline ───────────────────────────────
      } else if (_selectedType == DischargeType.proceededToAdmission) {
        if (existingFollowUp != null &&
            existingFollowUp.type != ServiceType.admission) {
          await patientCtrl.deleteEncounter(existingFollowUp.id);
        }
        if (existingFollowUp == null ||
            existingFollowUp.type != ServiceType.admission) {
          final admissionEncounter = ClinicalService(
            id: '',
            patientId: _patientId,
            type: ServiceType.admission,
            timestamp: DateTime.now(),
            createdBy: authCtrl.user.value?.uid,
            icrcId: _enc.icrcId,
            admissionDateTime: DateTime.now(),
            wardNumber: _selectedWardId,
            bedNumber: _bedCtrl.text.trim().isNotEmpty
                ? _bedCtrl.text.trim()
                : null,
            parentEncounterId: _enc.id,
          );
          newFollowUpId =
              await patientCtrl.addEncounterAndGetId(admissionEncounter);
        } else {
          // Update ward/bed on existing admission follow-up
          final updatedAdmission = existingFollowUp.copyWith(
            wardNumber: _selectedWardId,
            bedNumber: _bedCtrl.text.trim().isNotEmpty
                ? _bedCtrl.text.trim()
                : null,
          );
          await patientCtrl.updateEncounter(updatedAdmission);
          newFollowUpId = existingFollowUp.id;
        }

        // ── Scheduled Admission (incl. Daycare): create placeholder encounter ─
      } else if (_isSchedulingAdmission) {
        _selectedType = DischargeType.scheduledAdmission;

        final expectedType = ServiceType.admission;
        if (existingFollowUp != null &&
            (existingFollowUp.type != expectedType ||
                existingFollowUp.isAdmissionScheduled != true ||
                existingFollowUp.isDaycare != _isScheduledDaycare)) {
          await patientCtrl.deleteEncounter(existingFollowUp.id);
        }
        if (existingFollowUp == null ||
            existingFollowUp.type != expectedType ||
            existingFollowUp.isAdmissionScheduled != true ||
            existingFollowUp.isDaycare != _isScheduledDaycare) {
          final schedEncounter = ClinicalService(
            id: '',
            patientId: _patientId,
            type: ServiceType.admission,
            isDaycare: _isScheduledDaycare,
            timestamp: DateTime.now(),
            createdBy: authCtrl.user.value?.uid,
            icrcId: _enc.icrcId,
            admissionDateTime: _scheduledAdmDate,
            parentEncounterId: _enc.id,
            isAdmissionScheduled: true,
          );
          newFollowUpId =
              await patientCtrl.addEncounterAndGetId(schedEncounter);
        } else {
          // Just update the date
          final updatedSched = existingFollowUp.copyWith(
            admissionDateTime: _scheduledAdmDate,
          );
          await patientCtrl.updateEncounter(updatedSched);
          newFollowUpId = existingFollowUp.id;
        }

      // ── All other types (dischargeHome, referToHospital): clean up follow-up
      } else {
        if (existingFollowUp != null) {
          await patientCtrl.deleteEncounter(existingFollowUp.id);
        }
      }

      // ── Save discharge summary as a ClinicalEntry ──────────────────────────
      if (_summaryCtrl.text.trim().isNotEmpty) {
        final summaryEntry = ClinicalEntry(
          id: '',
          encounterId: _enc.id,
          patientId: _patientId,
          type: ClinicalEntryType.genericNote,
          authorId: authCtrl.user.value?.uid ?? '',
          authorName: authCtrl.user.value?.name ?? 'Unknown',
          authorRole: 'Provider',
          createdAt: DateTime.now(),
          genericNote: GenericNoteData(
            title: 'Discharge Summary',
            content: _summaryCtrl.text.trim(),
            category: 'Discharge Summary',
          ),
        );
        await patientCtrl.addClinicalEntry(summaryEntry);
      }

      // ── Save the ER encounter metadata ────────────────────────────────────
      final updated = _enc.copyWith(
        dischargeDateTime: _enc.dischargeDateTime ?? DateTime.now(),
        referredHospitalName: _selectedType == DischargeType.referToHospital
            ? _hospitalCtrl.text.trim()
            : null,
        clearReferredHospitalName: _selectedType != DischargeType.referToHospital,
        dischargeType: _selectedType,
        followUpEncounterId: newFollowUpId ?? _enc.followUpEncounterId,
      );
      await patientCtrl.updateEncounter(updated);

      if (!mounted) return;
      Navigator.of(context).pop();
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
              // The combined 'Schedule Admission' tile covers both
              // scheduledAdmission and daycare stored values.
              final isSelected = dtype == DischargeType.scheduledAdmission
                  ? _isSchedulingAdmission
                  : _selectedType == dtype;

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
              child: _selectedType == DischargeType.scheduleOpd
                  ? _buildOpdFollowUpSection(isDark)
                  : const SizedBox.shrink(),
            ),

            // ── Admission fields (inline, shown when proceededToAdmission) ──
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeInOut,
              child: _selectedType == DischargeType.proceededToAdmission
                  ? _buildAdmissionSection(isDark)
                  : const SizedBox.shrink(),
            ),

            // ── Schedule Admission fields (daycare checkbox + date) ───────
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeInOut,
              child: _isSchedulingAdmission
                  ? _buildScheduleAdmissionSection(isDark)
                  : const SizedBox.shrink(),
            ),

            // ── Hospital name (only for Refer) ──────────────────────────────
            if (_selectedType == DischargeType.referToHospital) ...[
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

  Widget _buildScheduleAdmissionSection(bool isDark) {
    const admColor = Color(0xFF3B82F6);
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
              const Icon(LucideIcons.calendarCheck, size: 16, color: admColor),
              const SizedBox(width: 8),
              Text(
                'Admission Scheduling Details',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: isDark ? Colors.white : const Color(0xFF1D4ED8),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Daycare checkbox
          InkWell(
            onTap: () => setState(() {
              _isScheduledDaycare = !_isScheduledDaycare;
              _selectedType = DischargeType.scheduledAdmission;
            }),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: _isScheduledDaycare
                          ? const Color(0xFF8B5CF6)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: _isScheduledDaycare
                            ? const Color(0xFF8B5CF6)
                            : Colors.grey,
                        width: 1.5,
                      ),
                    ),
                    child: _isScheduledDaycare
                        ? const Icon(
                            LucideIcons.check,
                            size: 14,
                            color: Colors.white,
                          )
                        : null,
                  ),
                  const SizedBox(width: 12),
                  const Icon(
                    LucideIcons.scissors,
                    size: 16,
                    color: Color(0xFF8B5CF6),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Daycare Admission',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: _isScheduledDaycare
                                ? const Color(0xFF8B5CF6)
                                : (isDark ? Colors.white70 : Colors.black87),
                          ),
                        ),
                        const Text(
                          'Check if this is a day procedure (no overnight stay)',
                          style: TextStyle(fontSize: 11, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 12),

          // Date & time picker tile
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
      ),
    );
  }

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

  Widget _buildAdmissionSection(bool isDark) {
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
          const SizedBox(height: 12),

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
