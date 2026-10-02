import 'package:flutter/material.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'medication_supply_badge.dart';
import 'medication_verification_badge.dart';
import 'package:get/get.dart';
import '../../auth/controllers/auth_controller.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:intl/intl.dart';
import '../../../../data/models/medication_models.dart';
import '../../../../data/services/medication_scheduler_service.dart';
import '../controllers/medication_controller.dart';
import 'allergy_override_dialog.dart';
import 'administer_medication_dialog.dart';
import 'unified_medication_form_dialog.dart';
import 'medication_action_dialogs.dart';
import 'infusion_action_dialog.dart';
import 'staged_medication_plan_dialog.dart';
import 'medication_plan_history_badge.dart';
import 'medication_version_badge.dart';
import 'quick_adjust_medication_dialog.dart';
import 'quick_titrate_medication_dialog.dart';
import 'fluid_mar_section.dart';
import '../../../../data/models/fluid_mar.dart';
import '../../../../data/models/transfusion.dart';
import '../../workspace/widgets/patient_scope.dart';
import '../../../../app/theme/app_theme.dart';

class MedicationChartWidget extends StatefulWidget {
  final String patientId;
  final String encounterId;
  final String planId;
  final String? diagnosisId;
  final double? patientWeightKg;
  final bool isPhysician;
  final bool isErEncounter;

  const MedicationChartWidget({
    super.key,
    required this.patientId,
    required this.encounterId,
    required this.planId,
    this.diagnosisId,
    this.patientWeightKg,
    this.isPhysician = true,
    this.isErEncounter = false,
  });

  @override
  State<MedicationChartWidget> createState() => _MedicationChartWidgetState();
}

class _MedicationChartWidgetState extends State<MedicationChartWidget>
    with SingleTickerProviderStateMixin {
  late MedicationController _medController;
  late TabController _viewTabController;
  final ScrollController _matrixScrollController = ScrollController();
  final ScrollController _prnScrollController = ScrollController();

  DateTime _selectedDate = DateTime.now();

  @override
  void initState() {
    super.initState();
    // Resolved by patient id rather than through the scope: this runs in
    // initState, where an inherited lookup is not allowed, and the widget
    // already knows whose chart it is.
    _medController = PatientScope.medicationsFor(widget.patientId);

    _medController.bindEncounter(
      patientId: widget.patientId,
      encounterId: widget.encounterId,
    );

    _viewTabController = TabController(length: 4, vsync: this);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollToCurrentHour();
    });
  }

  @override
  void dispose() {
    _matrixScrollController.dispose();
    _prnScrollController.dispose();
    _viewTabController.dispose();
    super.dispose();
  }

  void _scrollToCurrentHour() {
    if (!mounted) return;
    final isToday = DateUtils.isSameDay(_selectedDate, DateTime.now());
    if (!isToday) return;

    final currentHour = DateTime.now().hour;
    final hourWidth = _MarGridDimensions.of(context).hourWidth;
    final double targetOffset = ((currentHour * hourWidth) - 2 * hourWidth);

    if (_matrixScrollController.hasClients) {
      final offset = targetOffset.clamp(
        0.0,
        _matrixScrollController.position.maxScrollExtent,
      );
      _matrixScrollController.animateTo(
        offset,
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeOutCubic,
      );
    }
    if (_prnScrollController.hasClients) {
      final offset = targetOffset.clamp(
        0.0,
        _prnScrollController.position.maxScrollExtent,
      );
      _prnScrollController.animateTo(
        offset,
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _openStartDialog() {
    showDialog(
      context: context,
      builder: (ctx) => UnifiedMedicationFormDialog(
        patientId: widget.patientId,
        encounterId: widget.encounterId,
        planId: widget.planId.isNotEmpty
            ? widget.planId
            : (_medController.sessionPlanId ?? ''),
        diagnosisId: widget.diagnosisId,
        patientWeightKg: widget.patientWeightKg,
        isErEncounter: widget.isErEncounter,
        mode: UnifiedMedicationFormMode.start,
        onSubmit: (order, {changes, adjustmentReason}) async {
          _medController.stageStart(order);
        },
      ),
    );
  }

  void _openAdjustDialog([MedicationOrder? initialOrder]) {
    // Prescriptions are taken at home, and changed from their own list.
    final activeOrders = _medController.orders
        .where(
          (o) =>
              !o.isPrescription &&
              (o.status == MedicationOrderStatus.active ||
                  o.status == MedicationOrderStatus.onHold),
        )
        .toList();
    if (initialOrder != null) {
      showDialog(
        context: context,
        builder: (ctx) => UnifiedMedicationFormDialog(
          patientId: widget.patientId,
          encounterId: widget.encounterId,
          planId: widget.planId.isNotEmpty
              ? widget.planId
              : (_medController.sessionPlanId ?? ''),
          diagnosisId: widget.diagnosisId,
          patientWeightKg: widget.patientWeightKg,
          isErEncounter: widget.isErEncounter,
          mode: UnifiedMedicationFormMode.adjust,
          originalOrder: initialOrder,
          onSubmit: (newOrder, {changes, adjustmentReason}) async {
            _medController.stageAdjust(
              originalOrder: initialOrder,
              newOrder: newOrder,
              changes: changes,
              adjustmentReason: adjustmentReason,
            );
          },
        ),
      );
    } else {
      showDialog(
        context: context,
        builder: (ctx) => SelectMedicationToAdjustDialog(
          activeOrders: activeOrders,
          onSelected: (selectedOrder) => _openQuickAdjustDialog(selectedOrder),
        ),
      );
    }
  }

  // Default entry point for adjusting an order — dose/route/frequency/
  // duration only, no drug field at all. The full prescribing form
  // (_openAdjustDialog) is reachable from here only as an explicit escape
  // hatch for schedule types this dialog doesn't cover.
  void _openQuickAdjustDialog(MedicationOrder order) {
    showDialog(
      context: context,
      builder: (ctx) => QuickAdjustMedicationDialog(
        order: order,
        onStage: (newOrder, {changes, adjustmentReason}) {
          _medController.stageAdjust(
            originalOrder: order,
            newOrder: newOrder,
            changes: changes,
            adjustmentReason: adjustmentReason,
          );
        },
        onUseFullForm: () => _openAdjustDialog(order),
      ),
    );
  }

  void _openQuickTitrateDialog(MedicationOrder order) {
    showDialog(
      context: context,
      builder: (ctx) => QuickTitrateMedicationDialog(
        order: order,
        onStage: (newOrder, reason) {
          _medController.stageAdjust(
            originalOrder: order,
            newOrder: newOrder,
            adjustmentReason: reason,
          );
        },
      ),
    );
  }

  void _openHoldDialog([MedicationOrder? initialOrder]) {
    final activeOrders = _medController.orders
        .where((o) => !o.isPrescription && o.status == MedicationOrderStatus.active)
        .toList();
    showDialog(
      context: context,
      builder: (ctx) => HoldMedicationDialog(
        activeOrders: activeOrders,
        initialSelectedOrderId: initialOrder?.id,
        onHoldConfirmed:
            (order, clinicianName, clinicianId, reason, instructions) async {
              _medController.stageHold(
                order: order,
                clinicianName: clinicianName,
                clinicianId: clinicianId,
                reason: reason,
                instructions: instructions,
              );
            },
      ),
    );
  }

  void _openResumeDialog([MedicationOrder? initialOrder]) {
    final heldOrders = _medController.orders
        .where((o) => !o.isPrescription && o.status == MedicationOrderStatus.onHold)
        .toList();
    showDialog(
      context: context,
      builder: (ctx) => ResumeMedicationDialog(
        heldOrders: heldOrders,
        initialSelectedOrderId: initialOrder?.id,
        onResumeConfirmed: (order, clinicianName, clinicianId, notes) async {
          _medController.stageResume(
            order: order,
            clinicianName: clinicianName,
            clinicianId: clinicianId,
            notes: notes,
          );
        },
      ),
    );
  }

  void _openStopDialog([MedicationOrder? initialOrder]) {
    final activeOrHeldOrders = _medController.orders
        .where(
          (o) =>
              !o.isPrescription &&
              (o.status == MedicationOrderStatus.active ||
                  o.status == MedicationOrderStatus.onHold),
        )
        .toList();
    showDialog(
      context: context,
      builder: (ctx) => StopMedicationDialog(
        activeOrders: activeOrHeldOrders,
        initialSelectedOrderId: initialOrder?.id,
        onStopConfirmed: (order, clinicianName, clinicianId, reason) async {
          _medController.stageStop(
            order: order,
            clinicianName: clinicianName,
            clinicianId: clinicianId,
            reason: reason,
          );
        },
      ),
    );
  }

  void _openStagedPlanDialog() {
    StagedMedicationPlanDialog.show(
      context,
      medicationController: _medController,
    );
  }

  void _openAdministerDialog(
    MedicationOrder order, [
    MedicationChartSlot? slot,
  ]) {
    // A slot that is already charted is shown, not charted again.
    if (slot != null) {
      final charted = slot.administrationRecord ??
          _medController.administrations.firstWhereOrNull(
            (m) =>
                m.medicationOrderId == order.id &&
                m.status.countsAsAdministered &&
                ((m.doseOccurrenceId != null && m.doseOccurrenceId == slot.occurrence.id) ||
                    (m.scheduledTime != null &&
                        m.scheduledTime!.difference(slot.scheduledTime).abs() <
                            const Duration(minutes: 30))),
          );
      if (charted != null && charted.status.countsAsAdministered) {
        AppToast.snackbar(
          'Already Charted',
          DuplicateAdministrationException(charted).message,
          backgroundColor: const Color(0xFFD97706),
          colorText: Colors.white,
          icon: const Icon(LucideIcons.info, color: Colors.white),
        );
        return;
      }
    }
    // A replacement dose is worked out from the losses in its window.
    if (slot != null &&
        ReplacementDose.isReplacementOrder(order) &&
        !order.isOnHold &&
        slot.occurrence.status != DoseOccurrenceStatus.administered) {
      final dose = ReplacementDose.forOccurrence(order, slot.occurrence, _medController.fluidRecords.toList());
      if (dose != null) {
        _giveReplacement(order, dose);
        return;
      }
    }
    showDialog(
      context: context,
      builder: (ctx) => AdministerMedicationDialog(
        order: order,
        slot: slot,
        onDocumented:
            ({
              required status,
              required doseGiven,
              required routeUsed,
              String? administeredBy,
              administeredById,
              witnessId,
              actualTime,
              reasonNotGiven,
              notes,
              bool overrideHold = false,
              String? overrideReason,
            }) => _recordAdministrationWithPrnGuard(
              order: order,
              slot: slot,
              status: status,
              doseGiven: doseGiven,
              routeUsed: routeUsed,
              administeredById: administeredById,
              witnessId: witnessId,
              actualTime: actualTime,
              reasonNotGiven: reasonNotGiven,
              notes: notes,
              overrideHold: overrideHold,
              overrideReason: overrideReason,
            ),
      ),
    );
  }

  /// Records an administration, re-checked server-side against live PRN
  /// safety limits (interval / dose-count / cumulative-amount) inside
  /// [MedicationController.recordAdministration]. If that check blocks the
  /// dose, prompts the clinician for a mandatory override reason and — only
  /// if one is given — resubmits with the override, which is written to the
  /// audit trail. Declining the override means the dose is NOT recorded.
  Future<void> _recordAdministrationWithPrnGuard({
    required MedicationOrder order,
    MedicationChartSlot? slot,
    required AdministrationStatus status,
    required String doseGiven,
    required String routeUsed,
    String? administeredById,
    String? witnessId,
    DateTime? actualTime,
    String? reasonNotGiven,
    String? notes,
    bool overridePrnLimit = false,
    bool overrideHold = false,
    String? overrideReason,
    bool overrideAllergy = false,
    String? overrideAllergyReason,
  }) async {
    try {
      await _medController.recordAdministration(
        medicationOrderId: order.id,
        doseOccurrenceId: slot?.occurrence.id,
        patientId: widget.patientId,
        encounterId: widget.encounterId,
        scheduledTime: slot?.scheduledTime,
        administeredTime: actualTime,
        administeredById: administeredById,
        witnessId: witnessId,
        doseGiven: doseGiven,
        administeredDoseUnit: order.unit,
        routeUsed: routeUsed,
        status: status,
        reasonNotGiven: reasonNotGiven,
        notes: notes,
        overridePrnLimit: overridePrnLimit,
        overrideHold: overrideHold,
        overrideReason: overrideReason,
        overrideAllergy: overrideAllergy,
        overrideAllergyReason: overrideAllergyReason,
      );
      AppToast.snackbar(
        'Administration Recorded',
        '${order.medicationName} marked as ${status.displayName}.',
        backgroundColor: const Color(0xFF065F46),
        colorText: Colors.white,
        icon: const Icon(LucideIcons.checkCircle2, color: Colors.white),
      );
    } on PrnLimitExceededException catch (e) {
      if (!mounted) return;
      final reason = await _promptPrnOverrideReason(e.reason);
      if (reason == null || reason.trim().isEmpty) {
        AppToast.snackbar(
          'Not Recorded',
          'PRN dose was NOT recorded: ${e.reason}',
          backgroundColor: const Color(0xFFDC2626),
          colorText: Colors.white,
          icon: const Icon(LucideIcons.shieldAlert, color: Colors.white),
        );
        return;
      }
      await _recordAdministrationWithPrnGuard(
        order: order,
        slot: slot,
        status: status,
        doseGiven: doseGiven,
        routeUsed: routeUsed,
        administeredById: administeredById,
        witnessId: witnessId,
        actualTime: actualTime,
        reasonNotGiven: reasonNotGiven,
        notes: notes,
        overridePrnLimit: true,
        overrideHold: overrideHold,
        overrideReason: reason,
        overrideAllergy: overrideAllergy,
        overrideAllergyReason: overrideAllergyReason,
      );
    } on AllergyConflictException catch (e) {
      if (!mounted) return;
      final reason = await AllergyOverrideDialog.show(
        context,
        drugs: [DrugConflicts(e.medicationName, e.conflicts)],
        administering: true,
        prescriberReason: e.prescriberReason,
      );
      // Cancelled; or, for a conflict nobody has accepted yet, no reason.
      if (reason == null || (reason.trim().isEmpty && !e.acknowledgedByPrescriber)) {
        AppToast.snackbar(
          'Not Recorded',
          'Dose was NOT given: ${e.message}',
          backgroundColor: const Color(0xFFDC2626),
          colorText: Colors.white,
          icon: const Icon(LucideIcons.shieldAlert, color: Colors.white),
        );
        return;
      }
      await _recordAdministrationWithPrnGuard(
        order: order,
        slot: slot,
        status: status,
        doseGiven: doseGiven,
        routeUsed: routeUsed,
        administeredById: administeredById,
        witnessId: witnessId,
        actualTime: actualTime,
        reasonNotGiven: reasonNotGiven,
        notes: notes,
        overridePrnLimit: overridePrnLimit,
        overrideHold: overrideHold,
        overrideReason: overrideReason,
        overrideAllergy: true,
        overrideAllergyReason: reason,
      );
    } on DuplicateAdministrationException catch (e) {
      if (!mounted) return;
      AppToast.snackbar(
        'Already Charted',
        e.message,
        backgroundColor: const Color(0xFFD97706),
        colorText: Colors.white,
        icon: const Icon(LucideIcons.info, color: Colors.white),
      );
    } on MedicationOnHoldException catch (e) {
      if (!mounted) return;
      AppToast.snackbar(
        'Medication On Hold',
        e.message,
        backgroundColor: const Color(0xFFD97706),
        colorText: Colors.white,
        icon: const Icon(LucideIcons.circlePause, color: Colors.white),
      );
    }
  }

  Future<String?> _promptPrnOverrideReason(String blockReason) {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(LucideIcons.shieldAlert, color: Color(0xFFDC2626)),
            SizedBox(width: 8),
            Text('PRN Safety Limit Reached'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(blockReason),
            const SizedBox(height: 12),
            const Text(
              'Overriding requires a clinical justification. This will be recorded to the audit trail.',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Override Reason *',
                hintText:
                    'e.g. Physician verbally ordered dose despite interval, patient in severe pain',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('Cancel — Do Not Administer'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              if (controller.text.trim().isEmpty) return;
              Navigator.of(ctx).pop(controller.text.trim());
            },
            child: const Text('Override & Record'),
          ),
        ],
      ),
    );
  }

  DoseOccurrence _findOrCreateOccurrence(
    MedicationOrder order,
    DateTime scheduledDateTime, {
    DoseOccurrenceStatus status = DoseOccurrenceStatus.scheduled,
  }) {
    final generatedId = MedicationSchedulerService.generateOccurrenceId(
      order.id,
      scheduledDateTime,
    );

    final existing = _medController.occurrences.firstWhereOrNull(
      (o) =>
          o.id == generatedId ||
          (o.medicationOrderId == order.id &&
              o.scheduledDateTime
                      .difference(scheduledDateTime)
                      .abs()
                      .inMinutes <
                  5),
    );

    if (existing != null) {
      return existing;
    }

    return DoseOccurrence(
      id: generatedId,
      medicationOrderId: order.id,
      patientId: order.patientId,
      encounterId: order.encounterId,
      scheduledDateTime: scheduledDateTime,
      dose: order.dose,
      doseUnit: order.unit,
      route: order.route,
      createdAt: order.createdAt,
      status: status,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Column(
        children: [
          // Header Bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: const BoxDecoration(
              color: Color(0xFF0F172A),
              borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
            ),
            child: Row(
              children: [
                const Icon(
                  LucideIcons.pill,
                  color: Color(0xFF34D399),
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Flexible(
                            child: Text(
                              'Medication Chart & MAR Workspace',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (widget.isErEncounter) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFDC2626),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    LucideIcons.siren,
                                    color: Colors.white,
                                    size: 12,
                                  ),
                                  SizedBox(width: 4),
                                  Text(
                                    'ER MODE: STAT ONLY',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                      const Text(
                        'Synchronized Clinical Projection • Order is Source of Truth',
                        style: TextStyle(
                          color: Color(0xFFCBD5E1),
                          fontSize: 11,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF059669),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                      ),
                      icon: const Icon(LucideIcons.plusCircle, size: 15),
                      label: const Text(
                        'ADD',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                      onPressed: _openStartDialog,
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.amber.shade800,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                      ),
                      icon: const Icon(LucideIcons.sliders, size: 15),
                      label: const Text(
                        'ADJUST',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                      onPressed: () => _openAdjustDialog(),
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFD97706),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                      ),
                      icon: const Icon(LucideIcons.pause, size: 15),
                      label: const Text(
                        'HOLD',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                      onPressed: () => _openHoldDialog(),
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.action,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                      ),
                      icon: const Icon(LucideIcons.play, size: 15),
                      label: const Text(
                        'RESUME',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                      onPressed: () => _openResumeDialog(),
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFDC2626),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                      ),
                      icon: const Icon(LucideIcons.square, size: 15),
                      label: const Text(
                        'STOP',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                      onPressed: () => _openStopDialog(),
                    ),
                    Obx(() {
                      final count = _medController.stagedChanges.length;
                      if (count == 0) return const SizedBox.shrink();
                      return ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF10B981),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          elevation: 3,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                        icon: const Icon(LucideIcons.clipboardCheck, size: 15),
                        label: Text(
                          'STAGED PLAN ($count)',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                        onPressed: _openStagedPlanDialog,
                      );
                    }),
                  ],
                ),
              ],
            ),
          ),

          // Staged Changes Banner
          Obx(() {
            final staged = _medController.stagedChanges.toList();
            if (staged.isEmpty) return const SizedBox.shrink();

            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFECFDF5),
                border: Border(
                  bottom: BorderSide(
                    color: const Color(0xFF059669).withValues(alpha: 0.3),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF059669).withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      LucideIcons.clipboardList,
                      color: Color(0xFF059669),
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '${staged.length} Staged Change${staged.length == 1 ? "" : "s"}:',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      color: Color(0xFF065F46),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: staged.map((item) {
                          final color = item.changeType.color;
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: Chip(
                              visualDensity: VisualDensity.compact,
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                              backgroundColor: color.withValues(alpha: 0.12),
                              side: BorderSide(
                                color: color.withValues(alpha: 0.3),
                              ),
                              label: Text(
                                '${item.changeType.displayName}: ${item.medicationName}',
                                style: TextStyle(
                                  color: color,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              deleteIcon: const Icon(LucideIcons.x, size: 13),
                              deleteIconColor: color,
                              onDeleted: () =>
                                  _medController.removeStagedChange(item.id),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFFDC2626),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: () => _medController.clearStagedChanges(),
                    child: const Text(
                      'Discard',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                  const SizedBox(width: 6),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF059669),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    icon: const Icon(LucideIcons.checkCheck, size: 14),
                    label: const Text(
                      'Review & Confirm Plan',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    onPressed: _openStagedPlanDialog,
                  ),
                ],
              ),
            );
          }),

          // Workspace View Tabs
          Container(
            color: Colors.grey.shade100,
            child: TabBar(
              controller: _viewTabController,
              isScrollable: false,
              labelColor: const Color(0xFF059669),
              unselectedLabelColor: const Color(0xFF475569),
              indicatorColor: const Color(0xFF059669),
              indicatorWeight: 3,
              tabs: const [
                Tab(
                  icon: Icon(LucideIcons.grid3x3, size: 16),
                  text: '24-Hour eMAR Matrix Board',
                ),
                Tab(
                  icon: Icon(LucideIcons.listTodo, size: 16),
                  text: 'Action-Oriented View',
                ),
                Tab(
                  icon: Icon(LucideIcons.archive, size: 16),
                  text: 'Completed & Discontinued',
                ),
                Tab(
                  icon: Icon(LucideIcons.history, size: 16),
                  text: 'MAR Audit History',
                ),
              ],
            ),
          ),

          // Tab Views
          Expanded(
            child: Obx(() {
              if (_medController.isLoading.value) {
                return const Center(child: CircularProgressIndicator());
              }

              final proj = _medController.chartProjection.value;
              if (proj == null) {
                return const Center(
                  child: Text('Initializing Medication Chart...'),
                );
              }

              return TabBarView(
                physics: const NeverScrollableScrollPhysics(),
                controller: _viewTabController,
                children: [
                  _buildMatrixBoardView(proj),
                  _buildActionOrientedView(proj),
                  _buildCompletedDiscontinuedOrdersView(),
                  _buildMarHistoryView(proj),
                ],
              );
            }),
          ),
        ],
      ),
    );
  }

  // Timeline Shift Matrix View
  Widget _buildMatrixBoardView(MedicationChartProjection proj) {
    final scheduledOrders = proj.activeOrders
        .where((o) => o.scheduleType == MedicationScheduleType.scheduled)
        .toList();

    // Filter pending STAT orders: once administered (given or a late/delayed
    // charting of the same dose), remove from active Matrix view.
    final pendingStatOrders = proj.statOrders.where((o) {
      // A fluid bolus and a blood unit are given in the Fluids section.
      if (BolusProgress.isBolusOrder(o) || TransfusionProgress.isTransfusionOrder(o)) return false;
      final isGivenInAdmin = _medController.administrations.any(
        (m) => m.medicationOrderId == o.id && m.status.countsAsAdministered,
      );
      final isGivenInOcc = _medController.occurrences.any(
        (occ) =>
            occ.medicationOrderId == o.id &&
            occ.status == DoseOccurrenceStatus.administered,
      );
      return !isGivenInAdmin && !isGivenInOcc;
    }).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Toolbar: Date Navigator + Legend Bar
          _buildMatrixToolbar(),
          const SizedBox(height: 12),

          // Part 1: STAT Immediate Tasks (APPEARS FIRST IF PENDING!)
          if (pendingStatOrders.isNotEmpty) ...[
            _buildStatOrdersSection(pendingStatOrders),
            const SizedBox(height: 16),
          ],

          // Part 2: Scheduled Medications Matrix Table
          _buildScheduledMatrixTable(scheduledOrders, proj),
          const SizedBox(height: 16),

          // Part 3: PRN On-Demand Orders (if any)
          if (proj.prnOrders.isNotEmpty) ...[
            _buildPrnOrdersSection(proj.prnOrders, proj),
            const SizedBox(height: 16),
          ],

          // Fluids: bags running out, boluses to start or complete
          FluidMarSection(
            orders: proj.activeOrders,
            administrations: _medController.administrations.toList(),
            occurrences: _medController.occurrences.toList(),
            fluidRecords: _medController.fluidRecords.toList(),
            onChangeBag: (order) =>
                _openInfusionActionDialog(order, InfusionActionMode.changeBag),
            onStartBolus: _startBolus,
            onCompleteBolus: _completeBolus,
            onPumpReading: _recordPumpReading,
            onGiveReplacement: _giveReplacement,
            transfusionObservations: _medController.transfusionObservations.toList(),
            onStartUnit: _startTransfusionUnit,
            onUnitCheck: _recordTransfusionCheck,
            onCompleteUnit: _completeTransfusionUnit,
            onReaction: _recordTransfusionReaction,
          ),

          // Part 4: Continuous Infusions (if any)
          if (proj.continuousOrders.isNotEmpty) ...[
            _buildContinuousOrdersSection(proj.continuousOrders),
            const SizedBox(height: 16),
          ],
        ],
      ),
    );
  }

  Widget _buildMatrixToolbar() {
    final isToday = DateUtils.isSameDay(_selectedDate, DateTime.now());
    final dateStr = DateFormat('EEE, MMM d').format(_selectedDate);

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          // Date Selector Chips
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: const Icon(LucideIcons.chevronLeft, size: 18),
                onPressed: () {
                  setState(() {
                    _selectedDate = _selectedDate.subtract(
                      const Duration(days: 1),
                    );
                  });
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => _scrollToCurrentHour(),
                  );
                },
              ),
              ChoiceChip(
                label: Text(
                  isToday ? '● Today ($dateStr)' : dateStr,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                selected: true,
                selectedColor: const Color(0xFF059669),
                labelStyle: const TextStyle(color: Colors.white),
                onSelected: (_) {},
              ),
              const SizedBox(width: 6),
              IconButton(
                icon: const Icon(LucideIcons.chevronRight, size: 18),
                onPressed: () {
                  setState(() {
                    _selectedDate = _selectedDate.add(const Duration(days: 1));
                  });
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => _scrollToCurrentHour(),
                  );
                },
              ),
              IconButton(
                icon: const Icon(
                  LucideIcons.calendar,
                  size: 18,
                  color: Color(0xFF059669),
                ),
                tooltip: 'Select Date',
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _selectedDate,
                    firstDate: DateTime.now().subtract(
                      const Duration(days: 30),
                    ),
                    lastDate: DateTime.now().add(const Duration(days: 30)),
                  );
                  if (picked != null) {
                    setState(() => _selectedDate = picked);
                    WidgetsBinding.instance.addPostFrameCallback(
                      (_) => _scrollToCurrentHour(),
                    );
                  }
                },
              ),
              if (isToday) ...[
                const SizedBox(width: 8),
                InkWell(
                  onTap: _scrollToCurrentHour,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFDF5),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFF10B981)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          LucideIcons.locateFixed,
                          size: 12,
                          color: Color(0xFF059669),
                        ),
                        SizedBox(width: 4),
                        Text(
                          'Scroll to Now',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF065F46),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          // Legend Bar
          Wrap(
            spacing: 12,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _buildLegendBadge('Overdue / Due', const Color(0xFFEF4444)),
              _buildLegendBadge('Given', const Color(0xFF10B981)),
              _buildLegendBadge('Held / Refused', const Color(0xFFF59E0B)),
              _buildLegendBadge('Scheduled', const Color(0xFF3B82F6)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLegendBadge(String label, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: Color(0xFF475569)),
        ),
      ],
    );
  }

  Widget _buildScheduledMatrixTable(
    List<MedicationOrder> orders,
    MedicationChartProjection proj,
  ) {
    if (orders.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.grey.shade200),
        ),
        child: const Center(
          child: Text(
            'No Scheduled Medication Regimens Active for this Patient.',
            style: TextStyle(color: Colors.grey, fontStyle: FontStyle.italic),
          ),
        ),
      );
    }

    final hours = List.generate(24, (i) => i);
    final isToday = DateUtils.isSameDay(_selectedDate, DateTime.now());
    final currentHour = DateTime.now().hour;
    final dims = _MarGridDimensions.of(context);
    final rowHeight = widget.isPhysician
        ? dims.physicianRowHeight
        : dims.nurseRowHeight;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Left Pinned Regimen Info Column
            SizedBox(
              width: dims.regimenWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Left Header Cell
                  Container(
                    height: dims.headerHeight,
                    color: const Color(0xFFF8FAFC),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    alignment: Alignment.centerLeft,
                    child: const Text(
                      'Active Regimen & Dosage',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                        color: Color(0xFF334155),
                      ),
                    ),
                  ),
                  const Divider(height: 1),

                  // Left Regimen Rows
                  ...orders.map((order) {
                    return Container(
                      height: rowHeight,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      alignment: Alignment.centerLeft,
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: Colors.grey.shade200),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  order.medicationName,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (order.formulation != null)
                                Flexible(
                                  child: Text(
                                    ' ${order.formulation}',
                                    style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              MedicationVersionBadge(order: order),
                              MedicationVerificationBadge(order: order),
                              MedicationSupplyBadge(order: order),
                              MedicationPlanHistoryBadge(orderId: order.id),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${order.dose} ${order.unit} ${order.route} • ${order.frequency}',
                            style: const TextStyle(
                              fontSize: 10,
                              color: Color(0xFF475569),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (order.indication != null &&
                              order.indication!.isNotEmpty)
                            Text(
                              'Ind: ${order.indication}',
                              style: const TextStyle(
                                fontSize: 9,
                                color: Colors.grey,
                                fontStyle: FontStyle.italic,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          if (widget.isPhysician) ...[
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 8,
                              children: [
                                if (order.status ==
                                    MedicationOrderStatus.active) ...[
                                  InkWell(
                                    onTap: () => _openQuickTitrateDialog(order),
                                    child: const Text(
                                      'Titrate',
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: Color(0xFF0D9488),
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  InkWell(
                                    onTap: () => _openQuickAdjustDialog(order),
                                    child: const Text(
                                      'Adjust',
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: AppTheme.action,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  InkWell(
                                    onTap: () => _openHoldDialog(order),
                                    child: const Text(
                                      'Hold',
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: Color(0xFFD97706),
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  InkWell(
                                    onTap: () => _openStopDialog(order),
                                    child: const Text(
                                      'Stop',
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: Color(0xFFDC2626),
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ] else if (order.status ==
                                    MedicationOrderStatus.onHold) ...[
                                  InkWell(
                                    onTap: () => _openResumeDialog(order),
                                    child: const Text(
                                      'Resume',
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: Color(0xFF059669),
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  InkWell(
                                    onTap: () => _openStopDialog(order),
                                    child: const Text(
                                      'Stop',
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: Color(0xFFDC2626),
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  InkWell(
                                    onTap: () => _openQuickAdjustDialog(order),
                                    child: const Text(
                                      'Adjust',
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: AppTheme.action,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ] else ...[
                                  Text(
                                    order.status.displayName,
                                    style: const TextStyle(
                                      fontSize: 9,
                                      color: Colors.grey,
                                      fontStyle: FontStyle.italic,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),

            // Divider line separating pinned column and grid
            Container(
              width: 1,
              height: dims.headerHeight + (rowHeight * orders.length),
              color: Colors.grey.shade300,
            ),

            // Right Scrollable 24-Hour Grid
            Expanded(
              child: SingleChildScrollView(
                controller: _matrixScrollController,
                scrollDirection: Axis.horizontal,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Matrix Header Hours Row
                    Container(
                      height: dims.headerHeight,
                      color: const Color(0xFFF8FAFC),
                      child: Row(
                        children: hours.map((h) {
                          final hStr = '${h.toString().padLeft(2, '0')}:00';
                          final isCurrentHour = isToday && h == currentHour;
                          final isShiftStart =
                              h == 0 || h == 6 || h == 12 || h == 18;

                          if (isCurrentHour) {
                            return Container(
                              width: dims.hourWidth,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: const Color(0xFF059669),
                                border: Border.all(
                                  color: const Color(0xFF047857),
                                  width: 1.5,
                                ),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 1,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: const Text(
                                      'NOW',
                                      style: TextStyle(
                                        fontSize: 8,
                                        fontWeight: FontWeight.w900,
                                        color: Color(0xFF059669),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 1),
                                  Text(
                                    hStr,
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }

                          return Container(
                            width: dims.hourWidth,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: isShiftStart
                                  ? const Color(0xFFECFDF5)
                                  : null,
                              border: Border(
                                right: BorderSide(color: Colors.grey.shade200),
                              ),
                            ),
                            child: Text(
                              hStr,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: isShiftStart
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                                color: isShiftStart
                                    ? const Color(0xFF059669)
                                    : const Color(0xFF64748B),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const Divider(height: 1),

                    // Order Dose Rows
                    ...orders.map((order) {
                      final dailySlots =
                          MedicationSchedulerService.generateDailyTimeSlots(
                            order,
                            _selectedDate,
                          );

                      return Container(
                        height: rowHeight,
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(color: Colors.grey.shade200),
                          ),
                        ),
                        child: Row(
                          children: hours.map((h) {
                            final isCurrentHour = isToday && h == currentHour;
                            final matchingSlotTime = dailySlots
                                .firstWhereOrNull((st) => st.hour == h);

                            return Container(
                              width: dims.hourWidth,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 2,
                                vertical: 8,
                              ),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: isCurrentHour
                                    ? const Color(0xFFECFDF5)
                                    : null,
                                border: Border(
                                  left: isCurrentHour
                                      ? const BorderSide(
                                          color: Color(0xFF10B981),
                                          width: 1.5,
                                        )
                                      : BorderSide.none,
                                  right: isCurrentHour
                                      ? const BorderSide(
                                          color: Color(0xFF10B981),
                                          width: 1.5,
                                        )
                                      : BorderSide(color: Colors.grey.shade100),
                                ),
                              ),
                              child: matchingSlotTime == null
                                  ? Text(
                                      '·',
                                      style: TextStyle(
                                        color: isCurrentHour
                                            ? const Color(0xFF059669)
                                            : Colors.grey,
                                        fontSize: 16,
                                        fontWeight: isCurrentHour
                                            ? FontWeight.bold
                                            : FontWeight.normal,
                                      ),
                                    )
                                  : _buildMatrixCell(
                                      order,
                                      matchingSlotTime,
                                      proj,
                                    ),
                            );
                          }).toList(),
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMatrixCell(
    MedicationOrder order,
    DateTime slotTime,
    MedicationChartProjection proj,
  ) {
    final mar = proj.marHistory.firstWhereOrNull(
      (m) =>
          m.medicationOrderId == order.id &&
          m.scheduledTime != null &&
          m.scheduledTime!.year == slotTime.year &&
          m.scheduledTime!.month == slotTime.month &&
          m.scheduledTime!.day == slotTime.day &&
          m.scheduledTime!.hour == slotTime.hour,
    );

    final timeLabel = DateFormat('HH:mm').format(slotTime);
    final now = DateTime.now();

    if (mar != null) {
      if (mar.status.countsAsAdministered) {
        final isDelayedStatus = mar.status == AdministrationStatus.delayed;
        final adminTimeStr = mar.administeredTime != null
            ? DateFormat('HH:mm').format(mar.administeredTime!)
            : timeLabel;
        final tooltipMsg = isDelayedStatus
            ? 'Delayed dose given at $adminTimeStr by ${Get.find<AuthController>().getUserName(mar.administeredById, fallback: "Nurse")}${mar.notes != null && mar.notes!.isNotEmpty ? "\nNote: ${mar.notes}" : ""}'
            : 'Given at $adminTimeStr by ${Get.find<AuthController>().getUserName(mar.administeredById, fallback: "Nurse")}';

        return Tooltip(
          message: tooltipMsg,
          child: InkWell(
            onTap: () => _openAdministerDialog(
              order,
              MedicationChartSlot(
                order: order,
                occurrence: DoseOccurrence(
                  id: MedicationSchedulerService.generateOccurrenceId(
                    order.id,
                    slotTime,
                  ),
                  medicationOrderId: order.id,
                  patientId: order.patientId,
                  encounterId: order.encounterId,
                  scheduledDateTime: slotTime,
                  dose: order.dose,
                  doseUnit: order.unit,
                  route: order.route,
                  createdAt: order.createdAt,
                  status: DoseOccurrenceStatus.administered,
                ),
                scheduledTime: slotTime,
                shiftName: MedicationSchedulerService.getShiftName(slotTime),
                administrationRecord: mar,
                displayStatus: mar.status,
              ),
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 4),
              decoration: BoxDecoration(
                color: isDelayedStatus
                    ? const Color(0xFFF3E8FF)
                    : const Color(0xFFECFDF5),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: isDelayedStatus
                      ? const Color(0xFFA855F7)
                      : const Color(0xFF10B981),
                ),
              ),
              child: Column(
                children: [
                  Icon(
                    isDelayedStatus
                        ? LucideIcons.clockCheck
                        : LucideIcons.check,
                    size: 12,
                    color: isDelayedStatus
                        ? const Color(0xFF7E22CE)
                        : const Color(0xFF059669),
                  ),
                  Text(
                    adminTimeStr,
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                      color: isDelayedStatus
                          ? const Color(0xFF6B21A8)
                          : const Color(0xFF065F46),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      } else {
        return Tooltip(
          message: '${mar.status.displayName}: ${mar.reasonNotGiven ?? ''}',
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF3C7),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFFF59E0B)),
            ),
            child: Column(
              children: [
                const Icon(
                  LucideIcons.circleAlert,
                  size: 12,
                  color: Color(0xFFD97706),
                ),
                Text(
                  mar.status.displayName,
                  style: const TextStyle(
                    fontSize: 8,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF92400E),
                  ),
                ),
              ],
            ),
          ),
        );
      }
    }

    final isPast = now.isAfter(slotTime.add(const Duration(minutes: 30)));
    final isDueNow = now.difference(slotTime).abs().inMinutes <= 30;

    Color bgColor;
    Color borderColor;
    Color textColor;
    IconData icon;

    if (order.isOnHold) {
      bgColor = const Color(0xFFFEF3C7);
      borderColor = const Color(0xFFF59E0B);
      textColor = const Color(0xFFB45309);
      icon = LucideIcons.circlePause;
    } else if (isPast) {
      bgColor = const Color(0xFFFEF2F2);
      borderColor = const Color(0xFFF87171);
      textColor = const Color(0xFF991B1B);
      icon = LucideIcons.alertTriangle;
    } else if (isDueNow) {
      bgColor = const Color(0xFFFFFBEB);
      borderColor = const Color(0xFFF59E0B);
      textColor = const Color(0xFF92400E);
      icon = LucideIcons.clock;
    } else {
      bgColor = const Color(0xFFEFF6FF);
      borderColor = const Color(0xFF3B82F6);
      textColor = const Color(0xFF1E40AF);
      icon = LucideIcons.calendarClock;
    }

    final slotObj = MedicationChartSlot(
      order: order,
      occurrence: _findOrCreateOccurrence(
        order,
        slotTime,
        status: order.isOnHold
            ? DoseOccurrenceStatus.held
            : (isPast
                ? DoseOccurrenceStatus.omitted
                : DoseOccurrenceStatus.scheduled),
      ),
      scheduledTime: slotTime,
      shiftName: MedicationSchedulerService.getShiftName(slotTime),
      displayStatus: order.isOnHold
          ? AdministrationStatus.held
          : (isPast
              ? AdministrationStatus.missed
              : AdministrationStatus.scheduled),
      isDueNow: !order.isOnHold && isDueNow,
      isOverdue: !order.isOnHold && isPast,
    );

    return Tooltip(
      message: order.isOnHold
          ? 'Medication is ON HOLD ($timeLabel). Click to document held state or clinical override.'
          : 'Scheduled: $timeLabel',
      child: InkWell(
        onTap: () => _openAdministerDialog(order, slotObj),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 4),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            children: [
              Icon(icon, size: 11, color: textColor),
              Text(
                order.isOnHold ? 'HELD' : timeLabel,
                style: TextStyle(
                  fontSize: order.isOnHold ? 9 : 10,
                  fontWeight: FontWeight.bold,
                  color: textColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatOrdersSection(List<MedicationOrder> statOrders) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            Icon(LucideIcons.zap, color: Color(0xFFDC2626), size: 18),
            SizedBox(width: 6),
            Text(
              'STAT Immediate Tasks',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 14,
                color: Color(0xFF991B1B),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: statOrders.length,
          itemBuilder: (ctx, idx) {
            final order = statOrders[idx];
            return Card(
              color: const Color(0xFFFEF2F2),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: const BorderSide(color: Color(0xFFEF4444)),
              ),
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: const Icon(LucideIcons.zap, color: Color(0xFFDC2626)),
                title: Row(
                  children: [
                    Flexible(
                      child: Text(
                        order.medicationName,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    MedicationVersionBadge(order: order),
                    MedicationVerificationBadge(order: order),
                    MedicationSupplyBadge(order: order),
                    MedicationPlanHistoryBadge(orderId: order.id),
                  ],
                ),
                subtitle: Text(
                  '${order.dose} ${order.unit} ${order.route} STAT',
                ),
                trailing: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(LucideIcons.checkCircle2, size: 16),
                  label: const Text(
                    'GIVE STAT NOW',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                  ),
                  onPressed: () => _openAdministerDialog(order),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildPrnOrdersSection(
    List<MedicationOrder> prnOrders,
    MedicationChartProjection proj,
  ) {
    if (prnOrders.isEmpty) return const SizedBox.shrink();

    final hours = List.generate(24, (i) => i);
    final isToday = DateUtils.isSameDay(_selectedDate, DateTime.now());
    final currentHour = DateTime.now().hour;
    final dims = _MarGridDimensions.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(
              LucideIcons.clockAlert,
              color: Color(0xFFD97706),
              size: 18,
            ),
            const SizedBox(width: 6),
            const Text(
              'PRN Regimens',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 14,
                color: Color(0xFF92400E),
              ),
            ),
            const SizedBox(width: 12),
            // Takes the rest of the row and wraps rather than overflowing
            // at a large text size.
            Expanded(
              child: Text(
                'Click any hour cell to record a PRN administration',
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 11,
                  color: Colors.amber.shade900,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.amber.shade300),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Left Pinned PRN Regimen Info Column
                SizedBox(
                  width: dims.regimenWidth,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header
                      Container(
                        height: dims.headerHeight,
                        color: const Color(0xFFFFFBEB),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        alignment: Alignment.centerLeft,
                        child: const Text(
                          'PRN Regimen & Parameters',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                            color: Color(0xFF92400E),
                          ),
                        ),
                      ),
                      const Divider(height: 1),

                      // PRN Rows
                      ...prnOrders.map((order) {
                        return Container(
                          height: dims.prnRowHeight,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          alignment: Alignment.centerLeft,
                          decoration: BoxDecoration(
                            border: Border(
                              bottom: BorderSide(color: Colors.amber.shade100),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      order.medicationName,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (order.isOnHold)
                                    Container(
                                      margin: const EdgeInsets.only(left: 4),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 1,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFEF3C7),
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(
                                          color: const Color(0xFFF59E0B),
                                        ),
                                      ),
                                      child: const Text(
                                        'ON HOLD',
                                        style: TextStyle(
                                          fontSize: 8,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF92400E),
                                        ),
                                      ),
                                    ),
                                  MedicationVersionBadge(order: order),
                                  MedicationVerificationBadge(order: order),
                                  MedicationSupplyBadge(order: order),
                                  MedicationPlanHistoryBadge(orderId: order.id),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${order.dose} ${order.unit} ${order.route}',
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: Color(0xFF92400E),
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                'Min Int: ${order.minimumIntervalMinutes ?? 0}m • Max: ${order.maxDailyDose ?? 'N/A'}',
                                style: const TextStyle(
                                  fontSize: 9,
                                  color: Color(0xFFB45309),
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (widget.isPhysician) ...[
                                const SizedBox(height: 2),
                                Row(
                                  children: [
                                    if (order.status ==
                                        MedicationOrderStatus.active) ...[
                                      InkWell(
                                        onTap: () => _openQuickTitrateDialog(order),
                                        child: const Text(
                                          'Titrate',
                                          style: TextStyle(
                                            fontSize: 10,
                                            color: Color(0xFF0D9488),
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      InkWell(
                                        onTap: () => _openQuickAdjustDialog(order),
                                        child: const Text(
                                          'Adjust',
                                          style: TextStyle(
                                            fontSize: 10,
                                            color: AppTheme.action,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ],
                                    const SizedBox(width: 8),
                                    if (order.status ==
                                        MedicationOrderStatus.onHold)
                                      InkWell(
                                        onTap: () => _openResumeDialog(order),
                                        child: const Text(
                                          'Resume',
                                          style: TextStyle(
                                            fontSize: 10,
                                            color: Color(0xFF059669),
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      )
                                    else
                                      InkWell(
                                        onTap: () => _openHoldDialog(order),
                                        child: const Text(
                                          'Hold',
                                          style: TextStyle(
                                            fontSize: 10,
                                            color: Color(0xFFD97706),
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    const SizedBox(width: 8),
                                    InkWell(
                                      onTap: () => _openStopDialog(order),
                                      child: const Text(
                                        'Stop',
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: Color(0xFFDC2626),
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                ),

                // Divider line separating pinned column and grid
                Container(
                  width: 1,
                  height: dims.headerHeight +
                      (dims.prnRowHeight * prnOrders.length),
                  color: Colors.amber.shade300,
                ),

                // Right Scrollable 24-Hour Grid
                Expanded(
                  child: SingleChildScrollView(
                    controller: _prnScrollController,
                    scrollDirection: Axis.horizontal,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Matrix Header Hours Row
                        Container(
                          height: dims.headerHeight,
                          color: const Color(0xFFFFFBEB),
                          child: Row(
                            children: hours.map((h) {
                              final hStr = '${h.toString().padLeft(2, '0')}:00';
                              final isCurrentHour = isToday && h == currentHour;
                              final isShiftStart =
                                  h == 0 || h == 6 || h == 12 || h == 18;

                              if (isCurrentHour) {
                                return Container(
                                  width: dims.hourWidth,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFD97706),
                                    border: Border.all(
                                      color: const Color(0xFFB45309),
                                      width: 1.5,
                                    ),
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                          vertical: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(
                                            4,
                                          ),
                                        ),
                                        child: const Text(
                                          'NOW',
                                          style: TextStyle(
                                            fontSize: 8,
                                            fontWeight: FontWeight.w900,
                                            color: Color(0xFFD97706),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 1),
                                      Text(
                                        hStr,
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }

                              return Container(
                                width: dims.hourWidth,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: isShiftStart
                                      ? const Color(0xFFFEF3C7)
                                      : null,
                                  border: Border(
                                    right: BorderSide(
                                      color: Colors.amber.shade200,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  hStr,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: isShiftStart
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                    color: isShiftStart
                                        ? const Color(0xFFB45309)
                                        : const Color(0xFF78350F),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                        const Divider(height: 1),

                        // Order Rows
                        ...prnOrders.map((order) {
                          return Container(
                            height: dims.prnRowHeight,
                            decoration: BoxDecoration(
                              border: Border(
                                bottom: BorderSide(
                                  color: Colors.amber.shade100,
                                ),
                              ),
                            ),
                            child: Row(
                              children: hours.map((h) {
                                final isCurrentHour =
                                    isToday && h == currentHour;
                                final slotTime = DateTime(
                                  _selectedDate.year,
                                  _selectedDate.month,
                                  _selectedDate.day,
                                  h,
                                  0,
                                );

                                // Check if MAR record exists at this hour
                                final mar = proj.marHistory.firstWhereOrNull(
                                  (m) =>
                                      m.medicationOrderId == order.id &&
                                      ((m.administeredTime != null &&
                                              m.administeredTime!.year ==
                                                  _selectedDate.year &&
                                              m.administeredTime!.month ==
                                                  _selectedDate.month &&
                                              m.administeredTime!.day ==
                                                  _selectedDate.day &&
                                              m.administeredTime!.hour == h) ||
                                          (m.scheduledTime != null &&
                                              m.scheduledTime!.year ==
                                                  _selectedDate.year &&
                                              m.scheduledTime!.month ==
                                                  _selectedDate.month &&
                                              m.scheduledTime!.day ==
                                                  _selectedDate.day &&
                                              m.scheduledTime!.hour == h)),
                                );

                                if (mar != null) {
                                  return Container(
                                    width: dims.hourWidth,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 2,
                                      vertical: 8,
                                    ),
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: isCurrentHour
                                          ? const Color(0xFFFEF3C7)
                                          : null,
                                      border: Border(
                                        right: BorderSide(
                                          color: Colors.amber.shade100,
                                        ),
                                      ),
                                    ),
                                    child: _buildMatrixCell(
                                      order,
                                      slotTime,
                                      proj,
                                    ),
                                  );
                                }

                                final slotObj = MedicationChartSlot(
                                  order: order,
                                  occurrence: _findOrCreateOccurrence(
                                    order,
                                    slotTime,
                                  ),
                                  scheduledTime: slotTime,
                                  shiftName:
                                      MedicationSchedulerService.getShiftName(
                                        slotTime,
                                      ),
                                  displayStatus: AdministrationStatus.scheduled,
                                );

                                return Container(
                                  width: dims.hourWidth,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 3,
                                    vertical: 10,
                                  ),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: isCurrentHour
                                        ? const Color(0xFFFFFBEB)
                                        : null,
                                    border: Border(
                                      right: BorderSide(
                                        color: Colors.amber.shade100,
                                      ),
                                    ),
                                  ),
                                  child: Tooltip(
                                    message: order.isOnHold
                                        ? 'PRN order is ON HOLD (${DateFormat('HH:00').format(slotTime)}). Tap to document held state or clinical override.'
                                        : 'Click to record PRN dose for ${DateFormat('HH:00').format(slotTime)}',
                                    child: InkWell(
                                      onTap: () =>
                                          _openAdministerDialog(order, slotObj),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 10,
                                          horizontal: 10,
                                        ),
                                        decoration: BoxDecoration(
                                          color: order.isOnHold
                                              ? const Color(0xFFFEF3C7)
                                              : (isCurrentHour
                                                  ? const Color(0xFFFEF3C7)
                                                  : const Color(0xFFFFFBEB)),
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                          border: Border.all(
                                            color: order.isOnHold
                                                ? const Color(0xFFF59E0B)
                                                : (isCurrentHour
                                                    ? const Color(0xFFF59E0B)
                                                    : const Color(0xFFFDE68A)),
                                          ),
                                        ),
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Icon(
                                              order.isOnHold
                                                  ? LucideIcons.circlePause
                                                  : LucideIcons.plus,
                                              size: 11,
                                              color: order.isOnHold
                                                  ? const Color(0xFFD97706)
                                                  : (isCurrentHour
                                                      ? const Color(0xFFD97706)
                                                      : const Color(0xFFB45309)),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _startBolus(MedicationOrder order) async {
    if (AlbuminDose.isAlbumin(order)) {
      final albumin = await showDialog<AlbuminStart>(
        context: context,
        builder: (_) => AlbuminStartDialog(order: order, witnesses: _witnessChoices()),
      );
      if (albumin == null) return;
      await _transfusionStep(
        'Albumin Not Started',
        () => _medController.startBolus(order: order, lotNumber: albumin.lotNumber, witnessId: albumin.witnessId),
      );
      return;
    }
    final start = await showBolusStartDialog(context, order);
    if (start != true) return;
    try {
      await _medController.startBolus(order: order);
    } catch (e) {
      AppToast.snackbar('Bolus Not Started', e is StateError ? e.message : '$e',
          backgroundColor: const Color(0xFFDC2626), colorText: Colors.white);
    }
  }

  Future<void> _completeBolus(MedicationOrder order) async {
    final result = await showDialog<BolusCompletion>(
      context: context,
      builder: (_) => BolusCompleteDialog(order: order, requireVitals: AlbuminDose.needsVitals(order)),
    );
    if (result == null) return;
    try {
      await _medController.completeBolus(
        order: order,
        volumeMl: result.volumeMl,
        reassessment: result.reassessment,
      );
    } catch (e) {
      AppToast.snackbar('Bolus Not Recorded', e is StateError ? e.message : '$e',
          backgroundColor: const Color(0xFFDC2626), colorText: Colors.white);
    }
  }

  Future<void> _recordPumpReading(MedicationOrder order) async {
    final reading = await showDialog<PumpReading>(
      context: context,
      builder: (_) => PumpReadingDialog(order: order, bag: BagProgress.of(order, DateTime.now())),
    );
    if (reading == null) return;
    try {
      await _medController.recordPumpReading(
        order: order,
        bagInfusedMl: reading.bagInfusedMl,
        notes: reading.notes,
      );
    } catch (e) {
      AppToast.snackbar('Pump Reading Not Recorded', e is StateError ? e.message : '$e',
          backgroundColor: const Color(0xFFDC2626), colorText: Colors.white);
    }
  }

  Future<void> _giveReplacement(MedicationOrder order, ReplacementDose dose) async {
    final given = await showDialog<ReplacementGiven>(
      context: context,
      builder: (_) => ReplacementDoseDialog(order: order, dose: dose),
    );
    if (given == null) return;
    try {
      await _medController.giveReplacement(
        order: order,
        dose: dose,
        volumeMl: given.volumeMl,
        notes: given.notes,
      );
    } catch (e) {
      AppToast.snackbar('Replacement Not Recorded', e is StateError ? e.message : '$e',
          backgroundColor: const Color(0xFFDC2626), colorText: Colors.white);
    }
  }

  /// The other staff who may co-sign a blood unit's bedside check.
  Map<String, String> _witnessChoices() {
    final auth = Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;
    final me = auth?.user.value?.uid;
    final users = [...?auth?.userCache.values]..sort((a, b) => a.name.compareTo(b.name));
    return {for (final u in users) if (u.uid != me) u.uid: u.name};
  }

  Future<void> _transfusionStep(String failure, Future<Object?> Function() step) async {
    try {
      await step();
    } catch (e) {
      AppToast.snackbar(failure, e is StateError ? e.message : '$e',
          backgroundColor: const Color(0xFFDC2626), colorText: Colors.white);
    }
  }

  Future<void> _startTransfusionUnit(MedicationOrder order) async {
    final start = await showDialog<TransfusionStart>(
      context: context,
      builder: (_) => TransfusionStartDialog(order: order, witnesses: _witnessChoices()),
    );
    if (start == null) return;
    await _transfusionStep(
      'Unit Not Started',
      () => _medController.startTransfusionUnit(
        order: order,
        unitNumber: start.unitNumber,
        bloodUnitId: start.bloodUnitId,
        witnessId: start.witnessId,
        baseline: start.baseline,
        notes: start.notes,
      ),
    );
  }

  Future<void> _recordTransfusionCheck(MedicationOrder order, TransfusionUnit unit) async {
    final result = await showDialog<TransfusionVitals>(
      context: context,
      builder: (_) => TransfusionVitalsDialog(
        order: order,
        unit: unit,
        completion: false,
        maxMinutes: _medController.transfusionProgress(order).maxMinutes,
      ),
    );
    if (result == null) return;
    if (result.reactionSuspected) return _recordTransfusionReaction(order, unit);
    await _transfusionStep(
      'Check Not Recorded',
      () => _medController.recordTransfusionCheck(order: order, unit: unit, vitals: result.vitals!, notes: result.notes),
    );
  }

  Future<void> _completeTransfusionUnit(MedicationOrder order, TransfusionUnit unit) async {
    final result = await showDialog<TransfusionVitals>(
      context: context,
      builder: (_) => TransfusionVitalsDialog(
        order: order,
        unit: unit,
        completion: true,
        maxMinutes: _medController.transfusionProgress(order).maxMinutes,
      ),
    );
    if (result == null) return;
    if (result.reactionSuspected) return _recordTransfusionReaction(order, unit);
    await _transfusionStep(
      'Unit Not Completed',
      () => _medController.completeTransfusionUnit(
        order: order,
        unit: unit,
        volumeMl: result.volumeMl!,
        vitals: result.vitals!,
        notes: result.notes,
      ),
    );
  }

  Future<void> _recordTransfusionReaction(MedicationOrder order, TransfusionUnit unit) async {
    final result = await showDialog<TransfusionReactionRecord>(
      context: context,
      barrierDismissible: false,
      builder: (_) => TransfusionReactionDialog(order: order, unit: unit),
    );
    if (result == null) return;
    await _transfusionStep(
      'Reaction Not Recorded',
      () => _medController.stopTransfusionForReaction(
        order: order,
        unit: unit,
        reaction: result.reaction,
        volumeMl: result.volumeMl,
        vitals: result.vitals,
      ),
    );
  }

  void _openInfusionActionDialog(
    MedicationOrder order, [
    InfusionActionMode mode = InfusionActionMode.titrate,
  ]) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => InfusionActionDialog(
        order: order,
        initialMode: mode,
        onActionCompleted:
            ({
              required mode,
              required rate,
              administeredBy,
              administeredById,
              witness,
              witnessId,
              lineSite,
              pumpChannel,
              rationale,
              vitalTrigger,
              bagVolumeMl,
              fluidLot,
              actionTime,
              notes,
            }) async {
              try {
                await _medController.recordContinuousInfusionAction(
                  medicationOrderId: order.id,
                  patientId: widget.patientId,
                  encounterId: widget.encounterId,
                  actionType: mode.name,
                  rate: rate,
                  administeredById: administeredById,
                  witnessId: witnessId,
                  lineSite: lineSite,
                  pumpChannel: pumpChannel,
                  rationale: rationale,
                  vitalTrigger: vitalTrigger,
                  bagVolumeMl: bagVolumeMl,
                  fluidLot: fluidLot,
                  actionTime: actionTime,
                  notes: notes,
                );
              } on StateError catch (e) {
                // The infusion dialog has already closed by the time this
                // async callback resolves — surface the rejection clearly
                // rather than letting it fail silently.
                AppToast.snackbar(
                  'Infusion Action Not Recorded',
                  e.message,
                  backgroundColor: const Color(0xFFDC2626),
                  colorText: Colors.white,
                  icon: const Icon(
                    LucideIcons.shieldAlert,
                    color: Colors.white,
                  ),
                  duration: const Duration(seconds: 6),
                );
              }
            },
      ),
    );
  }

  Widget _buildContinuousOrdersSection(List<MedicationOrder> continuousOrders) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(
              LucideIcons.activity,
              color: AppTheme.action,
              size: 18,
            ),
            const SizedBox(width: 6),
            const Text(
              'Continuous Infusions',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 14,
                color: Color(0xFF1E40AF),
              ),
            ),
            const Spacer(),
            Text(
              '${continuousOrders.length} active infusion${continuousOrders.length == 1 ? "" : "s"}',
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey.shade600,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: continuousOrders.length,
          itemBuilder: (ctx, idx) {
            final order = continuousOrders[idx];
            final statusStr = order.currentInfusionStatus ?? 'paused';

            // Find MAR history for this infusion order
            final orderMars =
                _medController.administrations
                    .where((m) => m.medicationOrderId == order.id)
                    .toList()
                  ..sort(
                    (a, b) =>
                        b.administeredTime!.compareTo(a.administeredTime!),
                  );
            final lastMar = orderMars.isNotEmpty ? orderMars.first : null;

            final hasBeenStarted = orderMars.any((m) {
              final d = (m.doseGiven ?? '').toLowerCase();
              return d.contains('start') ||
                  (m.status == AdministrationStatus.given &&
                      !d.contains('pause') &&
                      !d.contains('hold'));
            });
            final isNeverStarted = !hasBeenStarted &&
                (order.status == MedicationOrderStatus.onHold ||
                    order.currentInfusionRate == null);
            final isPaused = !isNeverStarted &&
                (statusStr == 'paused' ||
                    order.status == MedicationOrderStatus.onHold);
            final isStopped = statusStr == 'stopped' ||
                order.status == MedicationOrderStatus.discontinued;
            final isRunning = !isNeverStarted &&
                !isPaused &&
                !isStopped &&
                order.status == MedicationOrderStatus.active;

            final runningRate = isPaused || isNeverStarted
                ? (order.pausedAtRate ??
                      order.infusionRate ??
                      order.schedule.infusionRate ??
                      'rate not set')
                : (order.currentInfusionRate ??
                      order.infusionRate ??
                      order.schedule.infusionRate ??
                      'rate not set');
            final targetGoal =
                order.titrationTarget ?? order.schedule.titrationTarget;
            final minLimit =
                order.minInfusionRate ?? order.schedule.minInfusionRate;
            final maxLimit =
                order.maxInfusionRate ?? order.schedule.maxInfusionRate;
            final carrierStr =
                (order.carrierFluid != null && order.carrierFluid!.isNotEmpty)
                ? order.carrierFluid!
                : 'None (Neat)';

            Color statusColor = const Color(0xFF2563EB);
            String statusLabel = 'RUNNING';
            if (isNeverStarted) {
              statusColor = const Color(0xFF0D9488);
              statusLabel = 'ON HOLD (READY TO START)';
            } else if (isPaused) {
              statusColor = const Color(0xFFD97706);
              statusLabel = 'PAUSED / ON HOLD';
            } else if (isStopped) {
              statusColor = const Color(0xFF6B7280);
              statusLabel = 'STOPPED';
            }

            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: statusColor.withAlpha(80),
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withAlpha(8),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Top Header Bar
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withAlpha(15),
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(10),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: statusColor,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (!isPaused && !isStopped)
                                Container(
                                  width: 6,
                                  height: 6,
                                  margin: const EdgeInsets.only(right: 5),
                                  decoration: const BoxDecoration(
                                    color: Colors.white,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              Text(
                                statusLabel,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      order.medicationName,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15,
                                        color: Color(0xFF111827),
                                      ),
                                    ),
                                  ),
                                  MedicationVersionBadge(order: order),
                                  MedicationVerificationBadge(order: order),
                                  MedicationSupplyBadge(order: order),
                                  MedicationPlanHistoryBadge(orderId: order.id),
                                ],
                              ),
                              Text(
                                '${order.dose} ${order.unit} in $carrierStr • ${order.route}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey.shade700,
                                ),
                              ),
                              if (order.totalVolumeInfusedMl != null)
                                Text(
                                  'Infused: ${order.totalVolumeInfusedMl!.round()} mL (to last event)',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.grey.shade700,
                                  ),
                                ),
                              if (FluidPurposeBadge.describe(order) != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: FluidPurposeBadge(order: order),
                                ),
                            ],
                          ),
                        ),
                        Text(
                          'Started: ${DateFormat('dd MMM, HH:mm').format(order.startAt)}',
                          style: TextStyle(
                            fontSize: 11,
                            color: Colors.grey.shade600,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Middle Metrics & Live Rate Bar
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            // Big Rate Metric Card
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEFF6FF),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFF93C5FD),
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    LucideIcons.activity,
                                    size: 20,
                                    color: AppTheme.action,
                                  ),
                                  const SizedBox(width: 8),
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'CURRENT RUNNING RATE',
                                        style: TextStyle(
                                          fontSize: 9,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF1E40AF),
                                        ),
                                      ),
                                      Text(
                                        runningRate,
                                        style: const TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w900,
                                          color: Color(0xFF1E3A8A),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            // Target & Guardrail Pills
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (targetGoal != null &&
                                      targetGoal.isNotEmpty)
                                    Container(
                                      margin: const EdgeInsets.only(bottom: 4),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF0FDF4),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: const Color(0xFF86EFAC),
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            LucideIcons.target,
                                            size: 12,
                                            color: Color(0xFF16A34A),
                                          ),
                                          const SizedBox(width: 4),
                                          Flexible(
                                            child: Text(
                                              'Target: $targetGoal',
                                              style: const TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: Color(0xFF166534),
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  if (minLimit != null || maxLimit != null)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFFFBEB),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: const Color(0xFFFDE68A),
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            LucideIcons.shieldAlert,
                                            size: 12,
                                            color: Color(0xFFD97706),
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            'Safety Limits: ${minLimit ?? "0"} – ${maxLimit ?? "Max"}',
                                            style: const TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: Color(0xFF92400E),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),

                        // Last Event documentation banner if available
                        if (lastMar != null) ...[
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF9FAFB),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: const Color(0xFFE5E7EB),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  LucideIcons.history,
                                  size: 13,
                                  color: Color(0xFF6B7280),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'Last Event: ${lastMar.doseGiven ?? "Documented"} at ${DateFormat('HH:mm').format(lastMar.administeredTime!)} by ${Get.find<AuthController>().getUserName(lastMar.administeredById, fallback: "Nurse")}'
                                    '${lastMar.witnessId != null ? " (Witness: ${Get.find<AuthController>().getUserName(lastMar.witnessId)})" : ""}'
                                    '${lastMar.notes != null ? " • ${lastMar.notes}" : ""}',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFF4B5563),
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],

                        // 24-Hour Continuous Timeline Visual Ribbon (Dynamic Hour-by-Hour)
                        const SizedBox(height: 12),
                        _buildInfusionHourlyRibbon(order, orderMars),

                        // Action Buttons Toolbar
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (isNeverStarted)
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF059669),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 8,
                                  ),
                                  textStyle: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                icon: const Icon(LucideIcons.play, size: 14),
                                label: const Text('Start Infusion'),
                                onPressed: () => _openInfusionActionDialog(
                                  order,
                                  InfusionActionMode.start,
                                ),
                              ),
                            if (isPaused)
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF059669),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 8,
                                  ),
                                  textStyle: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                icon: const Icon(LucideIcons.playCircle, size: 14),
                                label: const Text('Resume Infusion'),
                                onPressed: () => _openInfusionActionDialog(
                                  order,
                                  InfusionActionMode.resume,
                                ),
                              ),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppTheme.action,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                textStyle: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              icon: const Icon(LucideIcons.sliders, size: 14),
                              label: const Text('Titrate Rate'),
                              onPressed: () => _openInfusionActionDialog(
                                order,
                                InfusionActionMode.titrate,
                              ),
                            ),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF7C3AED),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                textStyle: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              icon: const Icon(LucideIcons.refreshCw, size: 14),
                              label: const Text('Change Bag'),
                              onPressed: () => _openInfusionActionDialog(
                                order,
                                InfusionActionMode.changeBag,
                              ),
                            ),
                            if (isRunning)
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFFD97706),
                                  side: const BorderSide(
                                    color: Color(0xFFD97706),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  textStyle: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                icon: const Icon(LucideIcons.pause, size: 14),
                                label: const Text('Pause / Hold'),
                                onPressed: () => _openInfusionActionDialog(
                                  order,
                                  InfusionActionMode.pause,
                                ),
                              ),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFFDC2626),
                                side: const BorderSide(
                                  color: Color(0xFFDC2626),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                textStyle: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              icon: const Icon(LucideIcons.square, size: 14),
                              label: const Text('Stop / Wean'),
                              onPressed: () => _openInfusionActionDialog(
                                order,
                                InfusionActionMode.stop,
                              ),
                            ),
                            if (widget.isPhysician) ...[
                              TextButton.icon(
                                icon: const Icon(LucideIcons.slidersHorizontal, size: 14),
                                label: const Text(
                                  'Quick Titrate',
                                  style: TextStyle(fontSize: 12),
                                ),
                                onPressed: () => _openQuickTitrateDialog(order),
                              ),
                              TextButton.icon(
                                icon: const Icon(LucideIcons.edit3, size: 14),
                                label: const Text(
                                  'Adjust Rx',
                                  style: TextStyle(fontSize: 12),
                                ),
                                onPressed: () => _openQuickAdjustDialog(order),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Dynamic 24-Hour Continuous Timeline Visual Ribbon Helpers
  // ---------------------------------------------------------------------------
  Widget _buildInfusionHourlyRibbon(
    MedicationOrder order,
    List<MedicationAdministrationRecord> orderMars,
  ) {
    final now = DateTime.now();
    final isToday = DateUtils.isSameDay(_selectedDate, now);
    final sortedMars = List<MedicationAdministrationRecord>.from(orderMars)
      ..sort(
        (a, b) => (a.administeredTime ?? DateTime(1970)).compareTo(
          b.administeredTime ?? DateTime(1970),
        ),
      );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text(
              '24-Hour Timeline Ribbon:',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.bold,
                color: Color(0xFF64748B),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '(Hover or tap for status)',
              style: TextStyle(fontSize: 10, color: Colors.grey.shade400),
            ),
            const Spacer(),
            // Compact Status Legend
            _buildRibbonLegendChip(const Color(0xFF2563EB), 'Active'),
            const SizedBox(width: 8),
            _buildRibbonLegendChip(const Color(0xFFF59E0B), 'Paused'),
            const SizedBox(width: 8),
            _buildRibbonLegendChip(const Color(0xFFCBD5E1), 'Inactive'),
            const SizedBox(width: 8),
            _buildRibbonLegendChip(const Color(0xFF64748B), 'Stopped'),
          ],
        ),
        const SizedBox(height: 5),
        Container(
          height: 26,
          decoration: BoxDecoration(
            color: const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: const Color(0xFFCBD5E1)),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: Row(
              children: [
                for (int hour = 0; hour < 24; hour++)
                  Expanded(
                    child: _buildHourlyRibbonSegment(
                      hour: hour,
                      order: order,
                      sortedMars: sortedMars,
                      now: now,
                      isToday: isToday,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRibbonLegendChip(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 3),
        Text(
          label,
          style: const TextStyle(
            fontSize: 9,
            color: Color(0xFF64748B),
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  Widget _buildHourlyRibbonSegment({
    required int hour,
    required MedicationOrder order,
    required List<MedicationAdministrationRecord> sortedMars,
    required DateTime now,
    required bool isToday,
  }) {
    final slotStart = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
      hour,
      0,
    );
    final slotEnd = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
      hour,
      59,
      59,
    );
    final isCurrentHour = isToday && now.hour == hour;
    final isFutureHour = slotStart.isAfter(now);

    Color segmentBg;
    Color textColor;
    String statusDesc;

    // Find the first start MAR record
    final startMars = sortedMars.where((m) {
      final d = (m.doseGiven ?? '').toLowerCase();
      return d.contains('start') ||
          (m.status == AdministrationStatus.given &&
              !d.contains('pause') &&
              !d.contains('hold'));
    }).toList();
    final firstStartMar = startMars.isNotEmpty ? startMars.first : null;

    // 1. Check if after order stop / discontinue
    if ((order.stopAt != null && order.stopAt!.isBefore(slotStart)) ||
        (order.discontinuedAt != null &&
            order.discontinuedAt!.isBefore(slotStart))) {
      final stopTime = order.stopAt ?? order.discontinuedAt!;
      segmentBg = const Color(0xFFE2E8F0);
      textColor = const Color(0xFF64748B);
      statusDesc =
          'Stopped / Discontinued at ${DateFormat('HH:mm').format(stopTime)}';
    }
    // 2. Inactive: Before order creation OR between when drug was added and first start
    else if (firstStartMar == null || slotEnd.isBefore(firstStartMar.administeredTime!)) {
      segmentBg = const Color(0xFFE2E8F0);
      textColor = const Color(0xFF64748B);
      final addedTimeStr = DateFormat('HH:mm').format(order.createdAt);
      statusDesc =
          'Inactive – Awaiting initial start by nurse (Prescribed at $addedTimeStr)';
    }
    // 3. After first start: evaluate MAR action timeline strictly up to slotEnd
    else {
      final marsUpToSlot = sortedMars
          .where(
            (m) =>
                m.administeredTime != null &&
                !m.administeredTime!.isAfter(slotEnd),
          )
          .toList();

      if (marsUpToSlot.isNotEmpty) {
        final lastMar = marsUpToSlot.last;
        final doseText = lastMar.doseGiven ?? '';
        final isPauseEvent =
            lastMar.status == AdministrationStatus.held ||
            doseText.toLowerCase().contains('pause') ||
            doseText.toLowerCase().contains('hold');
        final isStopEvent = doseText.toLowerCase().contains('stop');

        if (isStopEvent) {
          segmentBg = const Color(0xFFE2E8F0);
          textColor = const Color(0xFF64748B);
          statusDesc =
              'Stopped / Weaned at ${DateFormat('HH:mm').format(lastMar.administeredTime!)}';
        } else if (isPauseEvent) {
          // Paused interval
          segmentBg = isFutureHour
              ? const Color(0xFFFEF3C7)
              : const Color(0xFFF59E0B);
          textColor = isFutureHour ? const Color(0xFF92400E) : Colors.white;
          final pauseTimeStr = DateFormat('HH:mm').format(lastMar.administeredTime!);
          final reasonStr = lastMar.reasonNotGiven ?? lastMar.notes ?? 'Paused';
          statusDesc = 'Paused / On Hold (Paused at $pauseTimeStr • $reasonStr)';
        } else {
          // Active interval: Rich continuous infusion information
          segmentBg = isFutureHour
              ? const Color(0xFF93C5FD)
              : const Color(0xFF2563EB);
          textColor = Colors.white;
          final currentRate = lastMar.doseGiven ?? order.currentInfusionRate ?? order.infusionRate ?? order.schedule.infusionRate ?? 'Active rate';
          final targetStr = order.titrationTarget ?? order.schedule.titrationTarget ?? 'None';
          final carrier = (order.carrierFluid != null && order.carrierFluid!.isNotEmpty) ? ' in ${order.carrierFluid}' : '';
          final concentration = order.schedule.concentration != null ? ' (${order.schedule.concentration})' : '';
          statusDesc = isFutureHour
              ? 'Active (Scheduled Infusion @ $currentRate)'
              : 'Active Running: ${order.medicationName}$concentration$carrier @ $currentRate | Target: $targetStr';
        }
      } else {
        segmentBg = const Color(0xFFE2E8F0);
        textColor = const Color(0xFF64748B);
        statusDesc = 'Inactive – Awaiting start';
      }
    }

    final hourLabel = '${hour.toString().padLeft(2, '0')}:00';
    final tooltipMessage = '$hourLabel – $statusDesc';

    return Tooltip(
      message: tooltipMessage,
      waitDuration: const Duration(milliseconds: 150),
      child: Container(
        decoration: BoxDecoration(
          color: segmentBg,
          border: Border(
            right: BorderSide(color: Colors.white.withAlpha(160), width: 1),
            top: isCurrentHour
                ? const BorderSide(color: Color(0xFF1D4ED8), width: 2.5)
                : BorderSide.none,
            bottom: isCurrentHour
                ? const BorderSide(color: Color(0xFF1D4ED8), width: 2.5)
                : BorderSide.none,
          ),
        ),
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (isCurrentHour)
                Container(
                  width: 3,
                  height: 3,
                  margin: const EdgeInsets.only(bottom: 1),
                  decoration: const BoxDecoration(
                    color: Color(0xFF1D4ED8),
                    shape: BoxShape.circle,
                  ),
                ),
              Text(
                '$hour',
                style: TextStyle(
                  fontSize: 8.5,
                  fontWeight: isCurrentHour ? FontWeight.w900 : FontWeight.w600,
                  color: isCurrentHour ? const Color(0xFF1D4ED8) : textColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Completed & Discontinued Medications View
  // ---------------------------------------------------------------------------
  Widget _buildCompletedDiscontinuedOrdersView() {
    final inactiveOrders =
        _medController.orders
            .where(
              (o) =>
                  !o.isPrescription &&
                  (o.status == MedicationOrderStatus.discontinued ||
                      o.status == MedicationOrderStatus.completed ||
                      o.status == MedicationOrderStatus.cancelled),
            )
            .toList()
          ..sort(
            (a, b) => (b.discontinuedAt ?? b.stopAt ?? b.updatedAt).compareTo(
              a.discontinuedAt ?? a.stopAt ?? a.updatedAt,
            ),
          );

    if (inactiveOrders.isEmpty) {
      return _buildEmptyState(
        icon: LucideIcons.archive,
        title: 'No Discontinued or Completed Medications',
        subtitle:
            'All inactive, adjusted, or completed medication regimens for this encounter will appear here.',
        color: const Color(0xFF64748B),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: inactiveOrders.length,
      itemBuilder: (ctx, idx) {
        final order = inactiveOrders[idx];
        final isDiscontinued =
            order.status == MedicationOrderStatus.discontinued;
        final isCompleted = order.status == MedicationOrderStatus.completed;

        final startDate = order.startAt;
        final endDate = order.discontinuedAt ?? order.stopAt ?? order.updatedAt;
        final durationDiff = endDate.difference(startDate);

        final durationStr = durationDiff.inHours < 24
            ? '${durationDiff.inHours}h ${durationDiff.inMinutes % 60}m'
            : '${durationDiff.inDays} days ${durationDiff.inHours % 24}h';

        // Count administered doses from _medController.administrations
        final givenCount = _medController.administrations
            .where(
              (m) =>
                  m.medicationOrderId == order.id &&
                  m.status.countsAsAdministered,
            )
            .length;
        final heldCount = _medController.administrations
            .where(
              (m) =>
                  m.medicationOrderId == order.id &&
                  m.status == AdministrationStatus.held,
            )
            .length;
        final refusedCount = _medController.administrations
            .where(
              (m) =>
                  m.medicationOrderId == order.id &&
                  m.status == AdministrationStatus.refused,
            )
            .length;

        final endReason = order.discontinueReason?.isNotEmpty == true
            ? order.discontinueReason!
            : (isCompleted
                  ? 'Prescribed course completed successfully'
                  : 'Discontinued by clinician');

        final replacementOrder = _medController.orders.firstWhereOrNull(
          (o) => o.parentOrderId == order.id,
        );

        final isAdjusted =
            isDiscontinued &&
            (replacementOrder != null ||
                (order.discontinueReason?.toLowerCase().contains('adjust') ==
                    true));

        final diffMap = replacementOrder != null
            ? order.computeDiff(replacementOrder)
            : <String, Map<String, String>>{};

        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isAdjusted
                  ? const Color(0xFFFDE68A)
                  : (isDiscontinued
                        ? const Color(0xFFFECDD3)
                        : (isCompleted
                              ? const Color(0xFFBFDBFE)
                              : Colors.grey.shade300)),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.03),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Card Top Header
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: isAdjusted
                      ? const Color(0xFFFFFBEB)
                      : (isDiscontinued
                            ? const Color(0xFFFFF1F2)
                            : (isCompleted
                                  ? const Color(0xFFEFF6FF)
                                  : Colors.grey.shade50)),
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(9),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      isAdjusted
                          ? LucideIcons.sliders
                          : (isDiscontinued
                                ? LucideIcons.ban
                                : (isCompleted
                                      ? LucideIcons.checkCircle2
                                      : LucideIcons.xCircle)),
                      size: 18,
                      color: isAdjusted
                          ? const Color(0xFFD97706)
                          : (isDiscontinued
                                ? const Color(0xFFE11D48)
                                : (isCompleted
                                      ? const Color(0xFF2563EB)
                                      : Colors.grey)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                '${order.medicationName} ${order.dose} ${order.unit}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: isAdjusted
                                      ? const Color(0xFFFEF3C7)
                                      : const Color(0xFFE2E8F0),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  'v${order.version}',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: isAdjusted
                                        ? const Color(0xFFB45309)
                                        : const Color(0xFF475569),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Text(
                            'Route: ${order.route} | Frequency: ${order.frequency} | Type: ${order.scheduleType.displayName}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: isAdjusted
                            ? const Color(0xFFFEF3C7)
                            : (isDiscontinued
                                  ? const Color(0xFFFFE4E6)
                                  : (isCompleted
                                        ? const Color(0xFFDBEAFE)
                                        : Colors.grey.shade200)),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isAdjusted
                              ? const Color(0xFFFCD34D)
                              : (isDiscontinued
                                    ? const Color(0xFFFDA4AF)
                                    : (isCompleted
                                          ? const Color(0xFF93C5FD)
                                          : Colors.grey.shade300)),
                        ),
                      ),
                      child: Text(
                        isAdjusted
                            ? 'ADJUSTED (REPLACED BY v${replacementOrder?.version ?? (order.version + 1)})'
                            : order.status.displayName.toUpperCase(),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: isAdjusted
                              ? const Color(0xFFB45309)
                              : (isDiscontinued
                                    ? const Color(0xFF9F1239)
                                    : (isCompleted
                                          ? const Color(0xFF1E40AF)
                                          : Colors.grey.shade700)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const Divider(height: 1),

              // Card Body with Info Grid
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Start & End Timestamps
                    Row(
                      children: [
                        Expanded(
                          child: _buildInfoItem(
                            icon: LucideIcons.playCircle,
                            iconColor: const Color(0xFF059669),
                            label: 'Started At',
                            value: DateFormat(
                              'MMM dd, yyyy • HH:mm',
                            ).format(startDate),
                          ),
                        ),
                        Expanded(
                          child: _buildInfoItem(
                            icon: LucideIcons.stopCircle,
                            iconColor: isAdjusted
                                ? const Color(0xFFD97706)
                                : (isDiscontinued
                                      ? const Color(0xFFE11D48)
                                      : const Color(0xFF2563EB)),
                            label: isAdjusted
                                ? 'Adjusted / Replaced At'
                                : (isDiscontinued
                                      ? 'Discontinued At'
                                      : 'Ended At'),
                            value:
                                '${DateFormat('MMM dd, yyyy • HH:mm').format(endDate)} ($durationStr)',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Doses / Continuous Infusion Administered Summary
                    if (order.scheduleType ==
                            MedicationScheduleType.continuous ||
                        order.schedule.kind == ScheduleKind.continuous) ...[
                      Row(
                        children: [
                          Expanded(
                            child: _buildInfoItem(
                              icon: LucideIcons.activity,
                              iconColor: const Color(0xFF2563EB),
                              label: 'Final Rate / Carrier',
                              value:
                                  '${order.currentInfusionRate ?? order.infusionRate ?? order.schedule.infusionRate ?? "Stopped"} • ${(order.carrierFluid != null && order.carrierFluid!.isNotEmpty) ? order.carrierFluid! : "Neat"}',
                            ),
                          ),
                          Expanded(
                            child: _buildInfoItem(
                              icon: LucideIcons.history,
                              iconColor: const Color(0xFF7C3AED),
                              label: 'Infusion Lifecycle Actions',
                              value:
                                  '$givenCount Actions Recorded ($heldCount Pauses)',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                    ] else ...[
                      Row(
                        children: [
                          Expanded(
                            child: _buildInfoItem(
                              icon: LucideIcons.syringe,
                              iconColor: const Color(0xFF7C3AED),
                              label: 'Doses Administered (v${order.version})',
                              value:
                                  '$givenCount Given • $heldCount Held • $refusedCount Refused',
                            ),
                          ),
                          Expanded(
                            child: _buildInfoItem(
                              icon: LucideIcons.calendar,
                              iconColor: const Color(0xFF0EA5E9),
                              label: 'Start Date',
                              value: DateFormat(
                                'MMM dd, yyyy HH:mm',
                              ).format(order.startAt),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                    ],

                    // Reason for End Box
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: isAdjusted
                            ? const Color(0xFFFFFBEB)
                            : (isDiscontinued
                                  ? const Color(0xFFFFF1F2)
                                  : const Color(0xFFF8FAFC)),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: isAdjusted
                              ? const Color(0xFFFDE68A)
                              : (isDiscontinued
                                    ? const Color(0xFFFECDD3)
                                    : const Color(0xFFE2E8F0)),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            isAdjusted
                                ? LucideIcons.sliders
                                : LucideIcons.fileText,
                            size: 15,
                            color: isAdjusted
                                ? const Color(0xFFD97706)
                                : (isDiscontinued
                                      ? const Color(0xFFE11D48)
                                      : const Color(0xFF64748B)),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: RichText(
                              text: TextSpan(
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF334155),
                                ),
                                children: [
                                  TextSpan(
                                    text: isAdjusted
                                        ? 'Adjustment Reason: '
                                        : 'Reason for End: ',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: isAdjusted
                                          ? const Color(0xFFB45309)
                                          : (isDiscontinued
                                                ? const Color(0xFF9F1239)
                                                : const Color(0xFF0F172A)),
                                    ),
                                  ),
                                  TextSpan(text: endReason),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // What Changed Diff Breakdown Box (If Adjusted & Replacement Found)
                    if (isAdjusted && diffMap.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFFCD34D)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(
                                  LucideIcons.gitCommit,
                                  size: 14,
                                  color: Color(0xFFB45309),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'What Changed in Version ${replacementOrder?.version ?? (order.version + 1)}:',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFFB45309),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: diffMap.entries.map((e) {
                                return Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: const Color(0xFFF59E0B),
                                    ),
                                  ),
                                  child: RichText(
                                    text: TextSpan(
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Color(0xFF1E293B),
                                      ),
                                      children: [
                                        TextSpan(
                                          text: '${e.key}: ',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        TextSpan(
                                          text: '${e.value['from']} ',
                                          style: const TextStyle(
                                            decoration:
                                                TextDecoration.lineThrough,
                                            color: Color(0xFFEF4444),
                                          ),
                                        ),
                                        const TextSpan(text: '→ '),
                                        TextSpan(
                                          text: '${e.value['to']}',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: Color(0xFF059669),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildInfoItem({
    required IconData icon,
    required Color iconColor,
    required String label,
    required String value,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 15, color: iconColor),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF64748B),
                ),
              ),
              const SizedBox(height: 1),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF0F172A),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMarHistoryView(MedicationChartProjection proj) {
    if (proj.marHistory.isEmpty) {
      return _buildEmptyState(
        icon: LucideIcons.history,
        title: 'No Administration Logs Yet',
        subtitle: 'History will automatically update as doses are documented.',
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: proj.marHistory.length,
      itemBuilder: (ctx, idx) {
        final mar = proj.marHistory[idx];
        final order =
            _medController.orders.firstWhereOrNull(
              (o) => o.id == mar.medicationOrderId,
            ) ??
            proj.activeOrders.firstWhereOrNull(
              (o) => o.id == mar.medicationOrderId,
            );

        final drugName =
            (order?.medicationName != null && order!.medicationName.isNotEmpty)
            ? order.medicationName
            : ((mar.medicationName != null && mar.medicationName!.isNotEmpty)
                  ? mar.medicationName!
                  : 'Medication');

        final adminTimeStr = mar.administeredTime != null
            ? _formatDateTime(mar.administeredTime!)
            : 'Unknown';

        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: _getStatusColor(
                mar.status,
              ).withValues(alpha: 0.15),
              child: Icon(
                _getStatusIcon(mar.status),
                color: _getStatusColor(mar.status),
                size: 20,
              ),
            ),
            title: Text(
              '$drugName • ${mar.status.displayName}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Text(
              'Administered by ${Get.find<AuthController>().getUserName(mar.administeredById, fallback: "Nurse")} at $adminTimeStr\nDose: ${mar.doseGiven ?? 'N/A'} via ${mar.routeUsed ?? 'N/A'}${mar.notes != null && mar.notes!.isNotEmpty ? ' • Note: ${mar.notes}' : ''}',
              style: const TextStyle(fontSize: 12),
            ),
          ),
        );
      },
    );
  }

  Widget _buildEmptyState({
    required IconData icon,
    required String title,
    required String subtitle,
    Color color = Colors.grey,
  }) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 48, color: color),
          const SizedBox(height: 12),
          Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: const TextStyle(color: Colors.grey, fontSize: 13),
          ),
        ],
      ),
    );
  }

  Color _getStatusColor(AdministrationStatus status) {
    switch (status) {
      case AdministrationStatus.given:
        return const Color(0xFF059669);
      case AdministrationStatus.held:
        return Colors.amber;
      case AdministrationStatus.missed:
        return Colors.orange;
      case AdministrationStatus.refused:
        return Colors.red;
      case AdministrationStatus.delayed:
        return Colors.purple;
      case AdministrationStatus.notAvailable:
        return Colors.grey;
      case AdministrationStatus.scheduled:
        return Colors.blue;
    }
  }

  IconData _getStatusIcon(AdministrationStatus status) {
    switch (status) {
      case AdministrationStatus.given:
        return LucideIcons.check;
      case AdministrationStatus.held:
        return LucideIcons.pause;
      case AdministrationStatus.missed:
        return LucideIcons.clock;
      case AdministrationStatus.refused:
        return LucideIcons.x;
      case AdministrationStatus.delayed:
        return LucideIcons.timer;
      case AdministrationStatus.notAvailable:
        return LucideIcons.alertTriangle;
      case AdministrationStatus.scheduled:
        return LucideIcons.calendar;
    }
  }

  String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  String _formatDateTime(DateTime dt) {
    return '${dt.day}/${dt.month} ${_formatTime(dt)}';
  }

  // ---------------------------------------------------------------------------
  // Action-Oriented Medication View
  // ---------------------------------------------------------------------------
  Widget _buildActionOrientedView(MedicationChartProjection proj) {
    return DefaultTabController(
      length: 6,
      child: Column(
        children: [
          Container(
            color: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: TabBar(
              isScrollable: true,
              labelColor: const Color(0xFF059669),
              unselectedLabelColor: Colors.grey.shade600,
              indicatorColor: const Color(0xFF059669),
              tabs: [
                Tab(text: 'Due Now (${proj.dueNowSlots.length})'),
                Tab(text: 'Upcoming (${proj.upcomingSlots.length})'),
                Tab(
                  text:
                      'Completed (${proj.marHistory.where((m) => m.status.countsAsAdministered).length})',
                ),
                Tab(text: 'PRN Available (${proj.prnOrders.length})'),
                Tab(
                  text:
                      'Held / Not Given (${proj.marHistory.where((m) => m.status != AdministrationStatus.given).length})',
                ),
                Tab(text: 'Continuous (${proj.continuousOrders.length})'),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: TabBarView(
              physics: const NeverScrollableScrollPhysics(),
              children: [
                _buildActionSlotsList(
                  proj.dueNowSlots,
                  'No medications currently due now.',
                ),
                _buildActionSlotsList(
                  proj.upcomingSlots,
                  'No upcoming medications due in next 6 hours.',
                ),
                _buildCompletedMarList(
                  proj.marHistory
                      .where((m) => m.status.countsAsAdministered)
                      .toList(),
                ),
                _buildPrnActionList(proj.prnOrders),
                _buildCompletedMarList(
                  proj.marHistory
                      .where((m) => m.status != AdministrationStatus.given)
                      .toList(),
                ),
                _buildContinuousOrdersSection(proj.continuousOrders),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionSlotsList(
    List<MedicationChartSlot> slots,
    String emptyMessage,
  ) {
    if (slots.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            emptyMessage,
            style: const TextStyle(
              color: Colors.grey,
              fontStyle: FontStyle.italic,
            ),
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: slots.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (ctx, idx) {
        final slot = slots[idx];
        return Card(
          elevation: 1,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(
              color: slot.isOverdue
                  ? Colors.red.shade300
                  : Colors.grey.shade300,
            ),
          ),
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: slot.isOverdue
                  ? Colors.red.shade100
                  : Colors.blue.shade100,
              child: Icon(
                slot.isOverdue ? LucideIcons.alertTriangle : LucideIcons.clock,
                color: slot.isOverdue
                    ? Colors.red.shade800
                    : Colors.blue.shade800,
                size: 20,
              ),
            ),
            title: Text(
              slot.order.medicationName,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (slot.order.formulation != null) Text(slot.order.formulation!),
                Text(
                  '${slot.order.dose} ${slot.order.unit} ${slot.order.route} • ${slot.order.frequency}',
                ),
                Text(
                  'Scheduled Target: ${DateFormat('HH:mm').format(slot.scheduledTime)} (${slot.shiftName} Shift)',
                  style: TextStyle(
                    color: slot.isOverdue
                        ? Colors.red.shade800
                        : Colors.grey.shade700,
                    fontWeight: slot.isOverdue
                        ? FontWeight.bold
                        : FontWeight.normal,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
            trailing: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF059669),
                foregroundColor: Colors.white,
              ),
              icon: const Icon(LucideIcons.syringe, size: 16),
              label: const Text('Administer'),
              onPressed: () => _openAdministerDialog(slot.order, slot),
            ),
            onTap: () => _showOccurrenceDetailsDialog(slot),
          ),
        );
      },
    );
  }

  Widget _buildCompletedMarList(List<MedicationAdministrationRecord> records) {
    if (records.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'No administration records found.',
            style: TextStyle(color: Colors.grey, fontStyle: FontStyle.italic),
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: records.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (ctx, idx) {
        final mar = records[idx];
        return Card(
          elevation: 1,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: _getStatusColor(
                mar.status,
              ).withValues(alpha: 0.2),
              child: Icon(
                _getStatusIcon(mar.status),
                color: _getStatusColor(mar.status),
                size: 20,
              ),
            ),
            title: Text(
              mar.medicationName ?? 'Medication',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Status: ${mar.status.displayName} • Dose: ${mar.doseGiven ?? "1 dose"} ${mar.routeUsed ?? ""}',
                ),
                Text(
                  'Administered: ${mar.administeredTime != null ? DateFormat('MMM d, HH:mm').format(mar.administeredTime!) : "N/A"} by ${Get.find<AuthController>().getUserName(mar.administeredById, fallback: "Nurse")}',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
                if (mar.reasonNotGiven != null &&
                    mar.reasonNotGiven!.isNotEmpty)
                  Text(
                    'Reason: ${mar.reasonNotGiven}',
                    style: const TextStyle(fontSize: 12, color: Colors.amber),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildPrnActionList(List<MedicationOrder> prnOrders) {
    if (prnOrders.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'No active PRN medication orders.',
            style: TextStyle(color: Colors.grey, fontStyle: FontStyle.italic),
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: prnOrders.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (ctx, idx) {
        final order = prnOrders[idx];
        final avail = _medController.checkPrnAvailability(order);

        return Card(
          elevation: 1,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(
              color: avail.isAvailable
                  ? const Color(0xFF10B981)
                  : Colors.grey.shade300,
            ),
          ),
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: avail.isAvailable
                  ? const Color(0xFFECFDF5)
                  : Colors.grey.shade100,
              child: Icon(
                LucideIcons.clockAlert,
                color: avail.isAvailable
                    ? const Color(0xFF059669)
                    : Colors.grey,
                size: 20,
              ),
            ),
            title: Text(
              order.medicationName,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (order.formulation != null) Text(order.formulation!),
                Text(
                  '${order.dose} ${order.unit} ${order.route} PRN (${order.schedule.prnIndication ?? order.indication ?? "As Needed"})',
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: avail.isAvailable
                            ? const Color(0xFFECFDF5)
                            : Colors.amber.shade50,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: avail.isAvailable
                              ? const Color(0xFF10B981)
                              : Colors.amber,
                        ),
                      ),
                      child: Text(
                        avail.isAvailable ? 'PRN AVAILABLE' : 'COOLDOWN ACTIVE',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: avail.isAvailable
                              ? const Color(0xFF065F46)
                              : Colors.amber.shade900,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      avail.remainingDoses24h >= 0
                          ? 'Remaining: ${avail.remainingDoses24h} doses/24h'
                          : (avail.remainingAmount24h != null
                                ? 'Remaining: ${avail.remainingAmount24h} ${avail.amountUnit ?? ""}/24h'
                                : 'No 24h dose-count limit configured'),
                      style: const TextStyle(fontSize: 11, color: Colors.grey),
                    ),
                  ],
                ),
                if (!avail.isAvailable && avail.reason != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      avail.reason!,
                      style: const TextStyle(fontSize: 11, color: Colors.red),
                    ),
                  ),
              ],
            ),
            trailing: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: avail.isAvailable
                    ? const Color(0xFF059669)
                    : Colors.grey,
                foregroundColor: Colors.white,
              ),
              icon: const Icon(LucideIcons.syringe, size: 16),
              label: const Text('Give PRN Dose'),
              onPressed: avail.isAvailable
                  ? () => _openAdministerDialog(order)
                  : null,
            ),
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Occurrence Details Dialog Modal
  // ---------------------------------------------------------------------------
  void _showOccurrenceDetailsDialog(MedicationChartSlot slot) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(LucideIcons.pill, color: Color(0xFF059669)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    slot.order.medicationName,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                  if (slot.order.formulation != null)
                    Text(
                      slot.order.formulation!,
                      style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
                    ),
                ],
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Regimen: ${slot.order.formattedRegimen}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              _buildDetailRow(
                ctx,
                'Scheduled Time',
                DateFormat('yyyy-MM-dd HH:mm').format(slot.scheduledTime),
              ),
              _buildDetailRow(ctx, 'Status', slot.displayStatus.displayName),
              _buildDetailRow(
                ctx,
                'Ordered Dose',
                '${slot.order.dose} ${slot.order.unit} ${slot.order.route}',
              ),
              _buildDetailRow(ctx, 'Occurrence ID', slot.occurrence.id),
              if (slot.administrationRecord != null) ...[
                const Divider(),
                _buildDetailRow(
                  ctx,
                  'Actual Admin Time',
                  slot.administrationRecord!.administeredTime != null
                      ? DateFormat(
                          'yyyy-MM-dd HH:mm',
                        ).format(slot.administrationRecord!.administeredTime!)
                      : 'N/A',
                ),
                _buildDetailRow(
                  ctx,
                  'Administered Dose',
                  '${slot.administrationRecord!.doseGiven ?? slot.order.dose} ${slot.administrationRecord!.administeredDoseUnit ?? slot.order.unit}',
                ),
                _buildDetailRow(
                  ctx,
                  'Administered By',
                  Get.find<AuthController>().getUserName(
                    slot.administrationRecord!.administeredById,
                    fallback: 'Clinician',
                  ),
                ),
                if (slot.administrationRecord!.witnessId != null)
                  _buildDetailRow(
                    ctx,
                    'Witness',
                    Get.find<AuthController>().getUserName(
                      slot.administrationRecord!.witnessId,
                    ),
                  ),
                if (slot.administrationRecord!.reasonNotGiven != null &&
                    slot.administrationRecord!.reasonNotGiven!.isNotEmpty)
                  _buildDetailRow(
                    ctx,
                    'Reason Not Given',
                    slot.administrationRecord!.reasonNotGiven!,
                  ),
                if (slot.administrationRecord!.notes != null &&
                    slot.administrationRecord!.notes!.isNotEmpty)
                  _buildDetailRow(ctx, 'Notes', slot.administrationRecord!.notes!),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
          if (slot.administrationRecord == null)
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF059669),
                foregroundColor: Colors.white,
              ),
              icon: const Icon(LucideIcons.check, size: 16),
              label: const Text('Administer Now'),
              onPressed: () {
                Navigator.of(ctx).pop();
                _openAdministerDialog(slot.order, slot);
              },
            ),
        ],
      ),
    );
  }

  Widget _buildDetailRow(BuildContext context, String label, String value) {
    final labelText = Text(
      '$label:',
      style: const TextStyle(
        fontWeight: FontWeight.bold,
        fontSize: 12,
        color: Colors.grey,
      ),
    );
    final valueText = Text(
      value,
      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
    );

    // The label column grows with the text. It sits beside the value while
    // it takes at most half of what the dialog has; past that the label goes
    // above the value. A LayoutBuilder is not an option here: AlertDialog
    // sizes its content by intrinsic width. The dialog's content is about
    // the screen less its insets (2 x 40) and padding (2 x 24).
    final labelWidth = AppDimensions.scaled(context, 140);
    final available = MediaQuery.sizeOf(context).width - 128;
    final sideBySide =
        AppDimensions.textFactor(context) <= 1.0 || labelWidth * 2 <= available;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: sideBySide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: labelWidth, child: labelText),
                Expanded(child: valueText),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [labelText, const SizedBox(height: 2), valueText],
            ),
    );
  }
}

/// The sizes the medication administration grid's pinned regimen column,
/// header row and scrolled hour grid must agree on, grown with the user's
/// text size so the text inside them fits. Computed once per build and
/// shared, so the pinned column and the grid stay lined up.
class _MarGridDimensions {
  const _MarGridDimensions({
    required this.regimenWidth,
    required this.headerHeight,
    required this.hourWidth,
    required this.nurseRowHeight,
    required this.physicianRowHeight,
    required this.prnRowHeight,
  });

  factory _MarGridDimensions.of(BuildContext context) {
    double s(double logical) => AppDimensions.scaled(context, logical);
    return _MarGridDimensions(
      regimenWidth: s(240),
      headerHeight: s(40),
      hourWidth: s(56),
      nurseRowHeight: s(76),
      physicianRowHeight: s(88),
      prnRowHeight: s(88),
    );
  }

  /// The pinned regimen column.
  final double regimenWidth;

  /// The header row over both the pinned column and the hour grid.
  final double headerHeight;

  /// One hour of the 24-hour grid.
  final double hourWidth;

  /// A scheduled regimen's row, without and with the physician's actions.
  final double nurseRowHeight;
  final double physicianRowHeight;

  /// A PRN regimen's row.
  final double prnRowHeight;
}
