import 'dart:async';

import 'package:board_datetime_picker/board_datetime_picker.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:flutter/material.dart';
import 'encounter/encounter_vitals_section.dart' show vitalsAge;
import '../controllers/patient_session_registry.dart';
import '../../../../app/theme/app_theme.dart' show AppThemeContext;
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_plan_model.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/outpatient_clinic.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/services/service_provider.dart';
import '../../auth/controllers/auth_controller.dart';
import '../controllers/patient_controller.dart';
import '../views/clinical_plan_form_view.dart';
import '../../../../data/models/prescription.dart';
import 'prescription_list_widget.dart';
import 'follow_up_decisions.dart';
import '../../../../data/models/care_unit_routing.dart';
import '../../common/widgets/app_tab_bar.dart';
import '../../workspace/widgets/patient_scope.dart';
import '../../../../data/models/checkpoint_form.dart';
import '../../../design_system/design_system.dart' show AppSpacing;
import 'checkpoint_forms/checkpoint_forms_hold_banner.dart';

/// The one discharge form. Every encounter, of any type, ends by carrying
/// out a disposition order here - home, admission, internal transfer,
/// referral, OPD follow-up, against advice or death - with the bedside
/// checklist and what was confirmed at the bedside recorded on the order.
/// [begin] is the way in.
class DischargeEncounterDialog extends StatefulWidget {
  final ClinicalService encounter;
  final String patientId;
  final DispositionActionOrder pendingDispositionOrder;
  final VoidCallback? onDischargeComplete;

  const DischargeEncounterDialog({
    super.key,
    required this.encounter,
    required this.patientId,
    required this.pendingDispositionOrder,
    this.onDischargeComplete,
  });

  static Future<void> show(
    BuildContext context, {
    required ClinicalService encounter,
    required String patientId,
    required DispositionActionOrder pendingDispositionOrder,
    VoidCallback? onDischargeComplete,
  }) {
    return showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => DischargeEncounterDialog(
        encounter: encounter,
        patientId: patientId,
        pendingDispositionOrder: pendingDispositionOrder,
        onDischargeComplete: onDischargeComplete,
      ),
    );
  }

  /// Ends a visit the one way there is: carries out its open disposition
  /// order, or - for a clinician who can place one - opens the plan form on
  /// Disposition / Referral to order it first.
  static Future<void> begin(
    BuildContext context, {
    required ClinicalService encounter,
    Patient? patient,
  }) async {
    final db = Get.find<PatientController>().patientRepo.db;
    final actions = await db.getActionsForEncounterStream(encounter.id).first;
    final open = actions
        .whereType<DispositionActionOrder>()
        .where((o) => o.isOpen)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    if (!context.mounted) return;

    if (open.isNotEmpty) {
      await show(
        context,
        encounter: encounter,
        patientId: encounter.patientId,
        pendingDispositionOrder: open.first,
      );
      return;
    }
    if (Get.find<AuthController>().can(AppPermissions.createClinicalPlan)) {
      ClinicalPlanFormView.open(
        context,
        encounterId: encounter.id,
        encounter: encounter,
        patient: patient,
        section: ActionCategory.disposition,
        type: PlanType.dispositionPlan,
      );
      return;
    }
    AppToast.snackbar(
      'No disposition ordered',
      "A clinician orders the disposition from a plan's Disposition / "
          'Referral section; it can then be carried out here.',
    );
  }

  @override
  State<DischargeEncounterDialog> createState() => _DischargeEncounterDialogState();
}

class _DischargeEncounterDialogState extends State<DischargeEncounterDialog> {
  final _formKey = GlobalKey<FormState>();

  /// As ordered; the dialog carries the order out, it does not change it.
  late final EncounterDisposition _selectedDisposition;

  // Controllers
  final _summaryCtrl = TextEditingController();
  final _instructionsCtrl = TextEditingController();
  final _hospitalCtrl = TextEditingController();
  final _targetDeptCtrl = TextEditingController();
  final _receivingDocCtrl = TextEditingController();
  final _receivingContactCtrl = TextEditingController();
  final _transferReasonCtrl = TextEditingController();
  final _bedCtrl = TextEditingController();
  final _opdReasonCtrl = TextEditingController();
  final _medicationsCtrl = TextEditingController();
  final _enRouteCtrl = TextEditingController();
  final _checklistReasonCtrl = TextEditingController();

  // Inpatient Admission / Transfer fields
  bool _isImmediate = true;
  bool _isDaycare = false;
  DateTime _scheduledAdmissionDate = DateTime.now().add(const Duration(days: 7));
  String? _selectedWardId;

  // Referral fields
  String _transportMode = 'ICRC Ambulance';
  String _escortPersonnel = 'Nurse Only';

  // OPD Follow-up fields
  OutpatientClinic? _selectedClinic;
  DateTime _opdFollowUpDate = DateTime.now().add(const Duration(days: 3));

  // Condition at discharge. No default: it used to start at 'Stable' and
  // was saved whether or not anyone chose it, on every disposition - a death
  // included.
  String? _conditionAtDischarge;

  /// Whether this disposition records the condition the patient left in:
  /// a patient going home, with or against advice. An admission, a transfer
  /// or a referral hands the patient on; a death has no condition to record.
  bool get _asksCondition => const {
        EncounterDisposition.dischargeHome,
        EncounterDisposition.leftAgainstMedicalAdvice,
      }.contains(_selectedDisposition);

  // Verification Checklist items. Unticked to start: ticking an item is the
  // verification, and any left unticked needs a reason before finalizing.
  // A death is verified against its own list.
  late final Map<String, bool> _checklist =
      _selectedDisposition == EncounterDisposition.deceased
      ? {
          'Death confirmed and time of death recorded': false,
          'Next of kin informed': false,
          'Lines, tubes and drains managed per policy': false,
          'Body identified and tagged': false,
          'Belongings recorded and handed over': false,
        }
      : {
          'Vital signs checked and clinically stable': false,
          'IV lines, catheters, or drains removed or secured': false,
          'Surgical wounds & dressings inspected and clean': false,
          'Prescriptions and medications dispensed / explained': false,
          'Personal belongings & ID returned to patient / family': false,
          'Red flag symptoms and return precautions reviewed': false,
        };

  bool _isExecuting = false;

  /// The follow-ups this encounter ordered that nobody has closed: each is
  /// decided here - kept on the patient, done, or cancelled - or the
  /// discharge is refused (apply_follow_up_decisions).
  final _followUpDecisions = FollowUpDecisionsController();
  List<FollowUpActionOrder> _openFollowUps = const [];
  bool _followUpsLoaded = false;

  /// The checkpoint forms this encounter owes; those that hold discharge
  /// are named above the order, and the discharge waits for them.
  List<CheckpointFormDue> _formsDue = const [];
  bool get _formsHold =>
      _selectedDisposition != EncounterDisposition.internalTransfer &&
      _formsDue.any((d) => d.holdsDischarge);
  StreamSubscription<List<FollowUpActionOrder>>? _followUpsSub;

  /// An internal transfer leaves the encounter open, and its follow-ups too.
  bool get _decidesFollowUps =>
      _selectedDisposition != EncounterDisposition.internalTransfer;

  @override
  void initState() {
    super.initState();
    _initFromExisting();
    Get.find<PatientController>()
        .patientRepo
        .getCheckpointFormsDue(widget.encounter.id)
        .then((due) {
      if (mounted) setState(() => _formsDue = due);
    }, onError: (_) {
      // The server holds the discharge anyway, and names the forms.
    });
    _followUpsSub = Get.find<PatientController>()
        .patientRepo
        .db
        .getOpenFollowUpsForPatientStream(widget.patientId)
        .listen((all) {
      if (!mounted) return;
      setState(() {
        _openFollowUps = all.where((f) => f.encounterId == widget.encounter.id).toList();
        _followUpsLoaded = true;
      });
    }, onError: (_) {
      // The server still refuses an undecided discharge, and says why.
      if (mounted) setState(() => _followUpsLoaded = true);
    });
  }

  void _initFromExisting() {
    final order = widget.pendingDispositionOrder;
    _selectedDisposition = order.disposition;
    _isImmediate = order.isImmediate ?? true;
    _isDaycare = order.isDaycare ?? false;
    if (order.scheduledDate != null) {
      _scheduledAdmissionDate = order.scheduledDate!;
      _opdFollowUpDate = order.scheduledDate!;
    }
    _targetDeptCtrl.text = order.targetDepartment ?? '';
    _transferReasonCtrl.text = order.transferReason ?? '';
    _bedCtrl.text = order.bedNumber ?? '';
    _hospitalCtrl.text = order.receivingFacility ?? '';
    _receivingDocCtrl.text = order.receivingPhysician ?? '';
    _receivingContactCtrl.text = order.receivingContact ?? '';
    _enRouteCtrl.text = order.enRouteSupport ?? '';
    // An older value outside the shared lists would crash the dropdown.
    if (kReferralTransportModes.contains(order.transportMode)) {
      _transportMode = order.transportMode!;
    }
    if (kReferralEscorts.contains(order.escortPersonnel)) {
      _escortPersonnel = order.escortPersonnel!;
    }
    _instructionsCtrl.text = order.instructions ?? '';
    _summaryCtrl.text = order.dischargeSummary ?? '';
    if (order.takeHomeMedications != null && order.takeHomeMedications!.isNotEmpty) {
      // Lines the prescriptions wrote are shown by the prescriptions themselves.
      final prescribed = _currentPrescriptionLines().toSet();
      _medicationsCtrl.text = order.takeHomeMedications!.where((m) => !prescribed.contains(m)).join('\n');
    }
    if (order.conditionAtDisposition != null && order.conditionAtDisposition!.isNotEmpty) {
      _conditionAtDischarge = order.conditionAtDisposition!;
    }

    final patCtrl = Get.find<PatientController>();
    if (_selectedWardId == null && patCtrl.wards.isNotEmpty) {
      final match = patCtrl.wards.firstWhereOrNull(
        (w) => widget.encounter.isOnWard(w),
      );
      _selectedWardId = match?.id ?? _suggestedWardId(patCtrl);
    }
  }

  @override
  void dispose() {
    _summaryCtrl.dispose();
    _instructionsCtrl.dispose();
    _hospitalCtrl.dispose();
    _targetDeptCtrl.dispose();
    _receivingDocCtrl.dispose();
    _receivingContactCtrl.dispose();
    _transferReasonCtrl.dispose();
    _bedCtrl.dispose();
    _opdReasonCtrl.dispose();
    _medicationsCtrl.dispose();
    _enRouteCtrl.dispose();
    _checklistReasonCtrl.dispose();
    _followUpsSub?.cancel();
    _followUpDecisions.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final authCtrl = Get.find<AuthController>();
    final patCtrl = Get.find<PatientController>();

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820, maxHeight: 860),
        child: Column(
          children: [
            // Header
            _buildHeader(theme, authCtrl),

            // Body
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // The order being carried out
                      _buildDoctorOrderBanner(theme, authCtrl),

                      if (_formsHold) ...[
                        CheckpointFormsHoldBanner(due: _formsDue),
                        const SizedBox(height: AppSpacing.lg),
                      ],

                      // Disposition, as ordered
                      _buildSectionTitle(theme, 'Disposition', LucideIcons.checkCircle),
                      const SizedBox(height: 8),
                      _buildOrderedDisposition(theme),
                      const SizedBox(height: 20),

                      // Dynamic Disposition Fields
                      _buildDynamicFields(theme, patCtrl),
                      const SizedBox(height: 20),

                      // Nurse Verification Checklist
                      _buildChecklistSection(theme),
                      const SizedBox(height: 20),

                      // What becomes of the follow-ups this visit ordered
                      if (_decidesFollowUps && _openFollowUps.isNotEmpty) ...[
                        FollowUpDecisionsSection(
                          followUps: _openFollowUps,
                          controller: _followUpDecisions,
                          mayCancel: authCtrl.can(AppPermissions.createClinicalPlan),
                        ),
                        const SizedBox(height: 20),
                      ],

                      // Discharge Summary & Take-home Meds
                      _buildSummarySection(theme),
                    ],
                  ),
                ),
              ),
            ),

            // Footer / Actions
            _buildFooter(theme, authCtrl),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(ThemeData theme, AuthController authCtrl) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: _selectedDisposition.color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(_selectedDisposition.icon, color: _selectedDisposition.color, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Patient Discharge & Transfer Management',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                const SizedBox(height: 2),
                Text(
                  'Encounter #${widget.encounter.id.substring(0, widget.encounter.id.length.clamp(0, 8))} • ${widget.encounter.type.name.toUpperCase()}',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(LucideIcons.x, size: 20),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  Widget _buildDoctorOrderBanner(ThemeData theme, AuthController authCtrl) {
    final order = widget.pendingDispositionOrder;
    final doctorName = order.requestedById != null
        ? authCtrl.getUserName(order.requestedById!)
        : 'Attending Clinician';

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.blue.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.blue.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(LucideIcons.stethoscope, color: Colors.blue, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'Doctor Order: ${order.disposition.displayName}',
                      style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.blue, fontSize: 13),
                    ),
                    const Spacer(),
                    Text(
                      'Ordered by $doctorName',
                      style: theme.textTheme.bodySmall?.copyWith(fontSize: 11, fontStyle: FontStyle.italic),
                    ),
                  ],
                ),
                if (order.instructions != null && order.instructions!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Instructions: ${order.instructions}',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(ThemeData theme, String title, IconData icon) {
    return Row(
      children: [
        Icon(icon, size: 16, color: theme.colorScheme.primary),
        const SizedBox(width: 6),
        Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
        ),
      ],
    );
  }

  Widget _buildOrderedDisposition(ThemeData theme) {
    // An order is carried out as written. Sending the patient somewhere else
    // is a change to the order - cancel it and place another - not something
    // decided while carrying it out.
    final d = _selectedDisposition;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: d.color.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: d.color, width: 1.8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(d.icon, size: 16, color: d.color),
              const SizedBox(width: 8),
              Text(
                d.displayName,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: d.color,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'To send the patient somewhere else, cancel this order and place a '
          'new one.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _buildDynamicFields(ThemeData theme, PatientController patCtrl) {
    switch (_selectedDisposition) {
      case EncounterDisposition.inpatientAdmission:
        return _buildInpatientAdmissionFields(theme, patCtrl);
      case EncounterDisposition.internalTransfer:
        return _buildInternalTransferFields(theme, patCtrl);
      case EncounterDisposition.referToHospital:
        return _buildReferralFields(theme);
      case EncounterDisposition.scheduleOpd:
        return _buildOpdFields(theme, patCtrl);
      case EncounterDisposition.dischargeHome:
      case EncounterDisposition.leftAgainstMedicalAdvice:
      case EncounterDisposition.deceased:
        return _buildHomeOrDischargeFields(theme);
    }
  }

  Widget _buildInpatientAdmissionFields(ThemeData theme, PatientController patCtrl) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.dividerColor),
      ),
      // ListTile paints its ink on the nearest Material; without this
      // it would be hidden under the decorated container.
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: AppTabBar<bool>(
                    selectedValue: _isImmediate,
                    items: const [
                      AppTabItem<bool>(
                        value: true,
                        label: 'Admit Immediately',
                        icon: LucideIcons.bedSingle,
                      ),
                      AppTabItem<bool>(
                        value: false,
                        label: 'Schedule for Later Date',
                        icon: LucideIcons.calendarDays,
                      ),
                    ],
                    onSelected: (val) => setState(() => _isImmediate = val),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            CheckboxListTile(
              title: const Text('Daycare / Elective Ambulatory Admission', style: TextStyle(fontSize: 13)),
              value: _isDaycare,
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              onChanged: (val) => setState(() => _isDaycare = val ?? false),
            ),
            if (!_isImmediate) ...[
              const SizedBox(height: 8),
              ListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                  side: BorderSide(color: theme.dividerColor),
                ),
                leading: const Icon(LucideIcons.calendar, size: 18),
                title: const Text('Scheduled Admission Date & Time', style: TextStyle(fontSize: 12)),
                subtitle: Text(
                  DateFormat('EEE, MMM d, yyyy - HH:mm').format(_scheduledAdmissionDate),
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                trailing: const Icon(LucideIcons.chevronRight, size: 16),
                onTap: () async {
                  final picked = await showBoardDateTimePicker(
                    context: context,
                    pickerType: DateTimePickerType.datetime,
                    initialDate: _scheduledAdmissionDate,
                  );
                  if (picked != null) setState(() => _scheduledAdmissionDate = picked);
                },
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<String>(
                    initialValue: _wardOptions(patCtrl).any((o) => o.ward.id == _selectedWardId)
                        ? _selectedWardId
                        : null,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Target Ward *',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: _wardItems(_wardOptions(patCtrl)),
                    onChanged: (val) => setState(() => _selectedWardId = val),
                    validator: (v) => v == null ? 'Please select a ward' : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _bedCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Bed Number',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Wards this patient may go to, ranked by CareUnitRouter: their service
  /// line's wards, its overflow, then the rest. Wards that do not admit the
  /// patient's gender are left out, since the database would refuse them.
  List<WardOption> _wardOptions(PatientController patCtrl) {
    final patient = patCtrl.patients.firstWhereOrNull((p) => p.id == widget.patientId);
    return CareUnitRouter.wardOptions(
      gender: patient?.gender ?? Gender.other,
      serviceLineId: widget.encounter.serviceLineId,
      wards: patCtrl.wards,
      occupancy: CareUnitRouter.wardOccupancy(patCtrl.allEncounters, patCtrl.wards),
    );
  }

  String? _suggestedWardId(PatientController patCtrl) {
    final options = _wardOptions(patCtrl);
    return (CareUnitRouter.suggestWard(options) ?? (options.isEmpty ? null : options.first))?.ward.id;
  }

  List<DropdownMenuItem<String>> _wardItems(List<WardOption> options) {
    return options.map((o) {
      final w = o.ward;
      final beds = w.capacity > 0 ? ' • ${o.occupied}/${w.capacity}${o.isFull ? ' FULL' : ''}' : '';
      final fit = switch (o.fit) {
        WardFit.primary => '',
        WardFit.overflow => ' • overflow',
        WardFit.other => ' • other',
      };
      return DropdownMenuItem<String>(value: w.id, child: Text('${w.name} (${w.code})$beds$fit'));
    }).toList();
  }

  Widget _buildInternalTransferFields(ThemeData theme, PatientController patCtrl) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.indigo.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.indigo.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.indigo.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(6),
            ),
            child: const Row(
              children: [
                Icon(LucideIcons.info, size: 16, color: Colors.indigo),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Internal transfer keeps the active encounter open and moves bed/ward with clinical handover notes.',
                    style: TextStyle(fontSize: 11, color: Colors.indigo),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                flex: 2,
                child: DropdownButtonFormField<String>(
                  initialValue: _wardOptions(patCtrl).any((o) => o.ward.id == _selectedWardId)
                      ? _selectedWardId
                      : null,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Destination Ward / Unit *',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: _wardItems(_wardOptions(patCtrl)),
                  onChanged: (val) => setState(() => _selectedWardId = val),
                  validator: (v) => v == null ? 'Please select a target ward' : null,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: _bedCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Target Bed',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _transferReasonCtrl,
            decoration: const InputDecoration(
              labelText: 'Clinical Transfer Indication / Handover Summary *',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            maxLines: 2,
            validator: (v) => (v == null || v.trim().isEmpty) ? 'Please enter transfer reason' : null,
          ),
        ],
      ),
    );
  }

  Widget _buildReferralFields(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.amber.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.amber.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _hospitalCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Receiving Hospital / Facility *',
                    border: OutlineInputBorder(),
                    isDense: true,
                    prefixIcon: Icon(LucideIcons.landmark, size: 16),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'Please enter hospital name' : null,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: _targetDeptCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Target Department / Specialty',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _transportMode,
                  decoration: const InputDecoration(
                    labelText: 'Transport Mode',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    for (final mode in kReferralTransportModes)
                      DropdownMenuItem(value: mode, child: Text(mode)),
                  ],
                  onChanged: (val) => setState(
                    () => _transportMode = val ?? kReferralTransportModes.first,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _escortPersonnel,
                  decoration: const InputDecoration(
                    labelText: 'Medical Escort',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    for (final escort in kReferralEscorts)
                      DropdownMenuItem(value: escort, child: Text(escort)),
                  ],
                  onChanged: (val) =>
                      setState(() => _escortPersonnel = val ?? 'Nurse Only'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _receivingDocCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Receiving Physician',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: _receivingContactCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Contact Number',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _enRouteCtrl,
            decoration: const InputDecoration(
              labelText: 'En-route Support (O2, monitor, infusions)',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOpdFields(ThemeData theme, PatientController patCtrl) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.teal.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.teal.withValues(alpha: 0.2)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<OutpatientClinic>(
                  initialValue: _selectedClinic,
                  decoration: const InputDecoration(
                    labelText: 'Outpatient Clinic *',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: patCtrl.outpatientClinics.map((c) {
                    return DropdownMenuItem<OutpatientClinic>(
                      value: c,
                      child: Text(c.name),
                    );
                  }).toList(),
                  onChanged: (val) => setState(() => _selectedClinic = val),
                  validator: (v) => v == null ? 'Please select a clinic' : null,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ListTile(
                  dense: true,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                    side: BorderSide(color: theme.dividerColor),
                  ),
                  leading: const Icon(LucideIcons.calendar, size: 18),
                  title: const Text('Follow-up Date', style: TextStyle(fontSize: 11)),
                  subtitle: Text(
                    DateFormat('EEE, MMM d, yyyy').format(_opdFollowUpDate),
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  trailing: const Icon(LucideIcons.chevronRight, size: 16),
                  onTap: () async {
                    final picked = await showBoardDateTimePicker(
                      context: context,
                      pickerType: DateTimePickerType.date,
                      initialDate: _opdFollowUpDate,
                    );
                    if (picked != null) setState(() => _opdFollowUpDate = picked);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _opdReasonCtrl,
            decoration: const InputDecoration(
              labelText: 'Clinic Visit Purpose / Chief Complaint',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHomeOrDischargeFields(ThemeData theme) {
    if (!_asksCondition) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('Condition at Discharge (required):', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
              const SizedBox(width: 12),
              Wrap(
                spacing: 8,
                children: ['Stable', 'Improved', 'Unchanged', 'Guarded'].map((cond) {
                  final isSel = _conditionAtDischarge == cond;
                  return ChoiceChip(
                    label: Text(cond, style: const TextStyle(fontSize: 12)),
                    selected: isSel,
                    onSelected: (val) => setState(() => _conditionAtDischarge = cond),
                  );
                }).toList(),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// The encounter's last set of vitals and how old it is, for the
  /// checklist; or that there are none.
  String _latestVitalsLine() {
    if (!Get.isRegistered<PatientSessionRegistry>()) {
      return 'Check the latest vitals on the chart';
    }
    final session = PatientScope.sessionFor(widget.patientId);
    // Opened from a ward list, the session may be following another of the
    // patient's encounters; say so rather than "none".
    if (session.boundVitalsEncounterId != widget.encounter.id) {
      return 'Check the latest vitals on the chart';
    }
    final vitals = session.selectedEncounterVitals
        .where((v) => v.encounterId == widget.encounter.id)
        .toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    if (vitals.isEmpty) return 'No vitals recorded on this encounter';
    final v = vitals.first;
    final parts = [
      if (v.bloodPressure != null) 'BP ${v.bloodPressure}',
      if (v.heartRate != null) 'HR ${v.heartRate}',
      if (v.temperature != null) 'T ${v.temperature}°C',
      if (v.spo2 != null) 'SpO₂ ${v.spo2}%',
      if (v.respiratoryRate != null) 'RR ${v.respiratoryRate}',
    ];
    return 'Last: ${parts.join(' · ')} — ${vitalsAge(v.timestamp)}';
  }

  Widget _buildChecklistSection(ThemeData theme) {
    final completedCount = _checklist.values.where((v) => v).length;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.clipboardCheck, size: 16, color: Colors.teal),
              const SizedBox(width: 8),
              const Text(
                'Bedside Verification Checklist',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: completedCount == _checklist.length
                      ? Colors.green.withValues(alpha: 0.15)
                      : Colors.orange.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '$completedCount/${_checklist.length} verified',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: completedCount == _checklist.length ? Colors.green : Colors.orange,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ..._checklist.keys.map((item) {
            // Its own Material: the box around the checklist is painted, and
            // would hide the tile's ink.
            return Material(
              type: MaterialType.transparency,
              child: CheckboxListTile(
                title: Text(item, style: const TextStyle(fontSize: 12)),
                // The vitals item is ticked against the last set, shown with
                // its age: a tick over vitals from yesterday verifies nothing.
                subtitle: item.startsWith('Vital signs')
                    ? Text(_latestVitalsLine(), style: context.text.caption)
                    : null,
                value: _checklist[item],
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                onChanged: (val) => setState(() => _checklist[item] = val ?? false),
              ),
            );
          }),
          if (completedCount < _checklist.length) ...[
            const SizedBox(height: 8),
            TextFormField(
              controller: _checklistReasonCtrl,
              decoration: const InputDecoration(
                labelText: 'Reason for the unchecked items *',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              maxLines: 2,
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? 'Say why these items were not verified'
                  : null,
            ),
          ],
        ],
      ),
    );
  }

  /// Whether the patient is leaving hospital, and so may take medicines home.
  bool get _goesHome => const {
        EncounterDisposition.dischargeHome,
        EncounterDisposition.leftAgainstMedicalAdvice,
        EncounterDisposition.referToHospital,
        EncounterDisposition.scheduleOpd,
      }.contains(_selectedDisposition);

  /// The visit's current prescriptions, as the lines the order keeps.
  Iterable<String> _currentPrescriptionLines() => PatientScope.medicationsFor(widget.patientId)
      .orders
      .where((o) => o.encounterId == widget.encounter.id && o.isPrescription && o.isLive)
      .map(Prescriptions.takeHomeLine);

  Widget _buildSummarySection(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionTitle(theme, 'Clinical Summary & Patient Instructions', LucideIcons.fileText),
        const SizedBox(height: 8),
        TextFormField(
          controller: _summaryCtrl,
          decoration: const InputDecoration(
            labelText: 'Discharge Summary / Handover Note',
            border: OutlineInputBorder(),
            alignLabelWithHint: true,
          ),
          maxLines: 3,
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _instructionsCtrl,
          decoration: const InputDecoration(
            labelText: 'Discharge Instructions & Precautions for Patient',
            border: OutlineInputBorder(),
            alignLabelWithHint: true,
          ),
          maxLines: 2,
        ),
        const SizedBox(height: 12),
        if (_goesHome) ...[
          TakeHomePrescriptionsPanel(
            patientId: widget.patientId,
            encounterId: widget.encounter.id,
          ),
          const SizedBox(height: 12),
        ],
        TextFormField(
          controller: _medicationsCtrl,
          decoration: const InputDecoration(
            labelText: 'Other take-home items (one per line)',
            helperText: 'Medicines go in as prescriptions, so the pharmacy can supply them.',
            border: OutlineInputBorder(),
            alignLabelWithHint: true,
          ),
          maxLines: 2,
        ),
      ],
    );
  }

  Widget _buildFooter(ThemeData theme, AuthController authCtrl) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(16)),
        border: Border(top: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          OutlinedButton(
            onPressed: _isExecuting ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          const SizedBox(width: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: _selectedDisposition.color,
            ),
            icon: _isExecuting
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : Icon(_selectedDisposition.icon, size: 18),
            label: Text(_isExecuting
                ? 'Finalizing...'
                : (_selectedDisposition == EncounterDisposition.internalTransfer
                    ? 'Execute Transfer'
                    : 'Finalize & Discharge')),
            onPressed: _isExecuting || _formsHold
                ? null
                : () => _executeDischarge(authCtrl),
          ),
        ],
      ),
    );
  }

  Future<void> _executeDischarge(AuthController authCtrl) async {
    if (_decidesFollowUps && !_followUpsLoaded) {
      AppToast.snackbar(
        'One moment',
        "This visit's open follow-ups are still loading; each needs a decision.",
      );
      return;
    }
    if (!_formKey.currentState!.validate()) return;
    if (_asksCondition && _conditionAtDischarge == null) {
      AppToast.snackbar(
        'Condition at discharge',
        'Choose the condition the patient is leaving in.',
      );
      return;
    }

    final patCtrl = Get.find<PatientController>();
    final currentUserId = authCtrl.user.value?.uid ?? 'staff';

    // Take-home medicines: the visit's current prescriptions, then anything
    // else typed (a dressing kit, say). Kept on the order as lines, for the
    // pharmacy's notice and the discharge record.
    final medsList = {
      ..._currentPrescriptionLines(),
      ..._medicationsCtrl.text.split('\n').map((s) => s.trim()).where((s) => s.isNotEmpty),
    }.toList();

    // Verified checklist items
    final verifiedItems = _checklist.entries
        .where((e) => e.value)
        .map((e) => e.key)
        .toList();

    // What was confirmed here, kept on the order beside what was ordered.
    String? text(TextEditingController c) =>
        c.text.trim().isNotEmpty ? c.text.trim() : null;
    final isReferral =
        _selectedDisposition == EncounterDisposition.referToHospital;
    final execution = DispositionExecution(
      conditionAtDischarge: _asksCondition ? _conditionAtDischarge : null,
      instructions: text(_instructionsCtrl),
      takeHomeMedications: medsList.isNotEmpty ? medsList : null,
      verifiedChecklist: verifiedItems,
      checklistExceptions: verifiedItems.length < _checklist.length
          ? text(_checklistReasonCtrl)
          : null,
      receivingFacility: isReferral ? text(_hospitalCtrl) : null,
      transportMode: isReferral ? _transportMode : null,
      escortPersonnel: isReferral ? _escortPersonnel : null,
      enRouteSupport: isReferral ? text(_enRouteCtrl) : null,
      receivingPhysician: isReferral ? text(_receivingDocCtrl) : null,
      receivingContact: isReferral ? text(_receivingContactCtrl) : null,
      followUpDecisions:
          _decidesFollowUps ? _followUpDecisions.decisionsFor(_openFollowUps) : null,
    );

    setState(() => _isExecuting = true);

    try {
      final ward = patCtrl.wards.firstWhereOrNull((w) => w.id == _selectedWardId);

      await ServiceProvider.to.executeEncounterDischarge(
        encounterId: widget.encounter.id,
        patientId: widget.patientId,
        dispositionOrderId: widget.pendingDispositionOrder.id,
        disposition: _selectedDisposition,
        dischargeDateTime: DateTime.now(),
        dischargeSummary: _summaryCtrl.text.trim().isNotEmpty ? _summaryCtrl.text.trim() : null,
        isDaycare: _isDaycare,
        isImmediate: _isImmediate,
        scheduledAdmissionDate: _scheduledAdmissionDate,
        targetDepartment: _targetDeptCtrl.text.trim().isNotEmpty ? _targetDeptCtrl.text.trim() : null,
        wardId: _selectedWardId,
        wardName: ward?.name,
        bedNumber: _bedCtrl.text.trim().isNotEmpty ? _bedCtrl.text.trim() : null,
        transferReason: _transferReasonCtrl.text.trim().isNotEmpty ? _transferReasonCtrl.text.trim() : null,
        clinicId: _selectedClinic?.id,
        clinicName: _selectedClinic?.name,
        opdFollowUpDate: _opdFollowUpDate,
        opdReason: _opdReasonCtrl.text.trim().isNotEmpty ? _opdReasonCtrl.text.trim() : null,
        receivingFacility: _hospitalCtrl.text.trim().isNotEmpty ? _hospitalCtrl.text.trim() : null,
        execution: execution,
        executedById: currentUserId,
      );

      if (mounted) {
        Navigator.of(context).pop();
        AppToast.snackbar(
          'Success',
          'Patient disposition finalized: ${_selectedDisposition.displayName}',
          backgroundColor: Colors.green.withValues(alpha: 0.15),
          colorText: Colors.green,
          snackPosition: SnackPosition.BOTTOM,
        );
        widget.onDischargeComplete?.call();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isExecuting = false);
        AppToast.snackbar(
          'Discharge Error',
          'Failed to execute discharge: $e',
          backgroundColor: Colors.red.withValues(alpha: 0.15),
          colorText: Colors.red,
          snackPosition: SnackPosition.BOTTOM,
        );
      }
    }
  }
}
