import 'dart:async';

import 'package:flutter/material.dart';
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
import 'amend_dose_dialog.dart';
import 'medication_plan_history_badge.dart';
import 'medication_version_badge.dart';
import 'quick_adjust_medication_dialog.dart';
import 'quick_titrate_medication_dialog.dart';
import 'fluid_mar_section.dart';
import '../../../../data/models/fluid_mar.dart';
import '../../../../data/models/transfusion.dart';
import '../../workspace/widgets/patient_scope.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

class MedicationChartWidget extends StatefulWidget {
  final String patientId;
  final String encounterId;
  final String planId;
  final String? diagnosisId;
  final double? patientWeightKg;

  /// What the viewer may do here, each by its own permission: start a
  /// medication (prescribe_medication), change one - titrate, adjust,
  /// hold, stop (modify_medication_order) - and chart a dose or an infusion
  /// event (administer_medication). The tab gated all of it on "may edit
  /// the encounter", which every nurse holds: a nurse was offered Stop, a
  /// surgeon a dose, and the database refused them after the form was
  /// filled in.
  final bool canPrescribe;
  final bool canModify;
  final bool canAdminister;
  final bool isErEncounter;

  /// Put first on the header row: the tab's switch between the medicines
  /// given here and the ones taken home, so it costs no row of its own.
  final Widget? leading;

  const MedicationChartWidget({
    super.key,
    required this.patientId,
    required this.encounterId,
    required this.planId,
    this.diagnosisId,
    this.patientWeightKg,
    this.canPrescribe = true,
    this.canModify = true,
    this.canAdminister = true,
    this.isErEncounter = false,
    this.leading,
  });

  @override
  State<MedicationChartWidget> createState() => _MedicationChartWidgetState();
}

/// The history sheet's two pages.
enum _HistoryPage { doses, orders }

class _MedicationChartWidgetState extends State<MedicationChartWidget> {
  late MedicationController _medController;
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

    // The scheduled and PRN grids share one hour axis: scrolling either
    // moves both, so a column is the same hour all the way down.
    _matrixScrollController.addListener(
      () => _mirror(_matrixScrollController, _prnScrollController),
    );
    _prnScrollController.addListener(
      () => _mirror(_prnScrollController, _matrixScrollController),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollToCurrentHour();
    });

    _minuteTimer = Timer.periodic(const Duration(minutes: 1), (_) => _medController.tick());
    _loadingTimer = Timer(const Duration(seconds: 4), _medController.stopWaitingForData);

    // Past midnight, a chart left on today moves to the new today: it
    // went on showing yesterday's grid.
    var lastTick = _medController.clock.value;
    _dayWorker = ever<DateTime>(_medController.clock, (now) {
      final wasToday = DateUtils.isSameDay(_selectedDate, lastTick);
      final newDay = !DateUtils.isSameDay(now, lastTick);
      lastTick = now;
      if (mounted && wasToday && newDay) setState(() => _selectedDate = now);
    });
  }

  Worker? _dayWorker;

  /// The minute clock, while this chart is on screen; and the time after
  /// which it stops waiting for a stream that has not answered.
  Timer? _minuteTimer;
  Timer? _loadingTimer;

  bool _mirroring = false;

  void _mirror(ScrollController from, ScrollController to) {
    if (_mirroring || !from.hasClients || !to.hasClients) return;
    final target = from.offset.clamp(0.0, to.position.maxScrollExtent);
    if ((to.offset - target).abs() < 0.5) return;
    _mirroring = true;
    to.jumpTo(target);
    _mirroring = false;
  }

  @override
  void dispose() {
    _minuteTimer?.cancel();
    _loadingTimer?.cancel();
    _dayWorker?.dispose();
    _matrixScrollController.dispose();
    _prnScrollController.dispose();
    super.dispose();
  }

  void _scrollToCurrentHour() {
    if (!mounted) return;
    final isToday = DateUtils.isSameDay(_selectedDate, DateTime.now());
    if (!isToday) return;

    final currentHour = DateTime.now().hour;
    final hourWidth = _MarGridDimensions.of(context).hourWidth;
    final double targetOffset = ((currentHour * hourWidth) - 2 * hourWidth);

    // One grid is animated; the other follows it (see [_mirror]).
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
    } else if (_prnScrollController.hasClients) {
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
      // Typed clinical input is not lost to a tap outside.
      barrierDismissible: false,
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
        // Typed clinical input is not lost to a tap outside.
        barrierDismissible: false,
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
        // Typed clinical input is not lost to a tap outside.
        barrierDismissible: false,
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
      // Typed clinical input is not lost to a tap outside.
      barrierDismissible: false,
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
      // Typed clinical input is not lost to a tap outside.
      barrierDismissible: false,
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
        .where(
          (o) => !o.isPrescription && o.status == MedicationOrderStatus.active,
        )
        .toList();
    showDialog(
      // Typed clinical input is not lost to a tap outside.
      barrierDismissible: false,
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
        .where(
          (o) => !o.isPrescription && o.status == MedicationOrderStatus.onHold,
        )
        .toList();
    showDialog(
      // Typed clinical input is not lost to a tap outside.
      barrierDismissible: false,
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
      // Typed clinical input is not lost to a tap outside.
      barrierDismissible: false,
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

  /// Whether the viewer may chart here; says so when not.
  bool _mayAdminister() {
    if (widget.canAdminister) return true;
    AppToast.snackbar(
      'Not Permitted',
      'Charting a dose is for whoever may give medication.',
      backgroundColor: context.colors.warning,
      colorText: Colors.white,
      icon: const Icon(LucideIcons.lock, color: Colors.white),
    );
    return false;
  }

  void _openAdministerDialog(
    MedicationOrder order, [
    MedicationChartSlot? slot,
  ]) {
    // A slot that is already charted is shown, not charted again.
    if (slot != null) {
      final charted =
          slot.administrationRecord ??
          _medController.administrations.firstWhereOrNull(
            (m) =>
                m.medicationOrderId == order.id &&
                m.status.countsAsAdministered &&
                ((m.doseOccurrenceId != null &&
                        m.doseOccurrenceId == slot.occurrence.id) ||
                    (m.scheduledTime != null &&
                        m.scheduledTime!.difference(slot.scheduledTime).abs() <
                            const Duration(minutes: 30))),
          );
      if (charted != null && charted.status.countsAsAdministered) {
        // Its record, with Amend: it was a toast that said to amend it,
        // with nowhere to do so.
        _showChartedRecord(order, slot.scheduledTime, charted);
        return;
      }
    }
    // Charting is for whoever may give medication; the dialog is not opened
    // for anyone else to fill in and be refused.
    if (!_mayAdminister()) return;
    // A replacement dose is worked out from the losses in its window.
    if (slot != null &&
        ReplacementDose.isReplacementOrder(order) &&
        !order.isOnHold &&
        slot.occurrence.status != DoseOccurrenceStatus.administered) {
      final dose = ReplacementDose.forOccurrence(
        order,
        slot.occurrence,
        _medController.fluidRecords.toList(),
      );
      if (dose != null) {
        _giveReplacement(order, dose);
        return;
      }
    }
    showDialog(
      // Typed clinical input is not lost to a tap outside.
      barrierDismissible: false,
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
              witnessAttestationId,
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
              witnessAttestationId: witnessAttestationId,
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
  /// True once the dose is charted; false when it was not, having said why.
  Future<bool> _recordAdministrationWithPrnGuard({
    required MedicationOrder order,
    MedicationChartSlot? slot,
    required AdministrationStatus status,
    required String doseGiven,
    required String routeUsed,
    String? administeredById,
    String? witnessId,
    String? witnessAttestationId,
    DateTime? actualTime,
    String? reasonNotGiven,
    String? notes,
    bool overridePrnLimit = false,
    bool overrideHold = false,
    String? overrideReason,
    String? prnOverrideReason,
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
        witnessAttestationId: witnessAttestationId,
        doseGiven: doseGiven,
        administeredDoseUnit: order.unit,
        routeUsed: routeUsed,
        status: status,
        reasonNotGiven: reasonNotGiven,
        notes: notes,
        overridePrnLimit: overridePrnLimit,
        overrideHold: overrideHold,
        overrideReason: overrideReason,
        prnOverrideReason: prnOverrideReason,
        overrideAllergy: overrideAllergy,
        overrideAllergyReason: overrideAllergyReason,
      );
      AppToast.snackbar(
        'Administration Recorded',
        '${order.medicationName} marked as ${status.displayName}.',
        backgroundColor: context.colors.successStrong,
        colorText: Colors.white,
        icon: const Icon(LucideIcons.checkCircle2, color: Colors.white),
      );
      return true;
    } on PrnLimitExceededException catch (e) {
      if (!mounted) return false;
      final reason = await _promptPrnOverrideReason(e.reason);
      if (reason == null || reason.trim().isEmpty) {
        AppToast.snackbar(
          'Not Recorded',
          'PRN dose was NOT recorded: ${e.reason}',
          backgroundColor: context.colors.danger,
          colorText: Colors.white,
          icon: const Icon(LucideIcons.shieldAlert, color: Colors.white),
        );
        return false;
      }
      return _recordAdministrationWithPrnGuard(
        order: order,
        slot: slot,
        status: status,
        doseGiven: doseGiven,
        routeUsed: routeUsed,
        administeredById: administeredById,
        witnessId: witnessId,
        witnessAttestationId: witnessAttestationId,
        actualTime: actualTime,
        reasonNotGiven: reasonNotGiven,
        notes: notes,
        overridePrnLimit: true,
        overrideHold: overrideHold,
        // The hold reason stays the hold's; the PRN reason is its own.
        overrideReason: overrideReason,
        prnOverrideReason: reason,
        overrideAllergy: overrideAllergy,
        overrideAllergyReason: overrideAllergyReason,
      );
    } on AllergyConflictException catch (e) {
      if (!mounted) return false;
      final reason = await AllergyOverrideDialog.show(
        context,
        drugs: [DrugConflicts(e.medicationName, e.conflicts)],
        administering: true,
        prescriberReason: e.prescriberReason,
      );
      // Cancelled; or, for a conflict nobody has accepted yet, no reason.
      if (reason == null ||
          (reason.trim().isEmpty && !e.acknowledgedByPrescriber)) {
        AppToast.snackbar(
          'Not Recorded',
          'Dose was NOT given: ${e.message}',
          backgroundColor: context.colors.danger,
          colorText: Colors.white,
          icon: const Icon(LucideIcons.shieldAlert, color: Colors.white),
        );
        return false;
      }
      return _recordAdministrationWithPrnGuard(
        order: order,
        slot: slot,
        status: status,
        doseGiven: doseGiven,
        routeUsed: routeUsed,
        administeredById: administeredById,
        witnessId: witnessId,
        witnessAttestationId: witnessAttestationId,
        actualTime: actualTime,
        reasonNotGiven: reasonNotGiven,
        notes: notes,
        overridePrnLimit: overridePrnLimit,
        overrideHold: overrideHold,
        overrideReason: overrideReason,
        prnOverrideReason: prnOverrideReason,
        overrideAllergy: true,
        overrideAllergyReason: reason,
      );
    } on DuplicateAdministrationException catch (e) {
      if (!mounted) return false;
      AppToast.snackbar(
        'Already Charted',
        e.message,
        backgroundColor: context.colors.warning,
        colorText: Colors.white,
        icon: const Icon(LucideIcons.info, color: Colors.white),
      );
    } on MedicationOnHoldException catch (e) {
      if (!mounted) return false;
      AppToast.snackbar(
        'Medication On Hold',
        e.message,
        backgroundColor: context.colors.warning,
        colorText: Colors.white,
        icon: const Icon(LucideIcons.circlePause, color: Colors.white),
      );
    } on DoseChartingRefused catch (e) {
      // The database's refusal: a closed order, a time not yet come.
      if (!mounted) return false;
      AppToast.snackbar(
        'Not Recorded',
        e.message,
        backgroundColor: context.colors.danger,
        colorText: Colors.white,
        icon: const Icon(LucideIcons.shieldAlert, color: Colors.white),
      );
    } catch (e) {
      // Anything else - the network, a permission - is said too, and the
      // dialog stays open with what was typed: it used to close as if saved.
      if (!mounted) return false;
      AppToast.snackbar(
        'Not Recorded',
        e is StateError ? e.message : (e is ArgumentError ? '${e.message}' : '$e'),
        backgroundColor: context.colors.danger,
        colorText: Colors.white,
        icon: const Icon(LucideIcons.shieldAlert, color: Colors.white),
      );
    }
    return false;
  }

  Future<String?> _promptPrnOverrideReason(String blockReason) {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(LucideIcons.shieldAlert, color: context.colors.danger),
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
              backgroundColor: context.colors.danger,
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

  /// The encounter's dose slots by their key, built once per projection:
  /// a cell looked through every slot of every order, up to 14 days ahead,
  /// for its own - 24 cells a row, every row, every rebuild.
  MedicationChartProjection? _indexedProjection;
  Map<String, DoseOccurrence> _occurrencesByKey = const {};

  Map<String, DoseOccurrence> _occurrenceIndex() {
    final proj = _medController.chartProjection.value;
    if (proj == null || !identical(proj, _indexedProjection)) {
      _indexedProjection = proj;
      _occurrencesByKey = {
        for (final o in _medController.occurrences)
          MedicationSchedulerService.generateOccurrenceId(o.medicationOrderId, o.scheduledDateTime): o,
      };
    }
    return _occurrencesByKey;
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

    final existing = _occurrenceIndex()[generatedId] ??
        _medController.occurrences.firstWhereOrNull(
          (o) =>
              o.medicationOrderId == order.id &&
              o.scheduledDateTime.difference(scheduledDateTime).abs().inMinutes < 5,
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
    final colors = context.colors;
    return Container(
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        border: Border.all(color: colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(),
          _buildStagedBanner(),
          Expanded(
            child: Obx(() {
              if (_medController.isLoading.value) {
                return const AppLoadingState();
              }
              final proj = _medController.chartProjection.value;
              if (proj == null) {
                return const AppLoadingState(
                  message: 'Opening the medication chart',
                );
              }
              return _buildMatrixBoardView(
                proj,
                _medController.marFilter.value,
              );
            }),
          ),
        ],
      ),
    );
  }

  /// One row: the tab's switch, what to show, then History and Add. It wraps
  /// on a narrow screen or at a large text size rather than overflowing.
  /// Adjusting, holding and stopping are on each drug's row.
  Widget _buildHeader() {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: colors.inset,
        border: Border(bottom: BorderSide(color: colors.border)),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.sm,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              if (widget.leading != null) widget.leading!,
              _buildFilterMenu(),
              if (widget.isErEncounter)
                AppBadge(
                  label: 'ER: STAT only',
                  color: colors.danger,
                  icon: LucideIcons.siren,
                ),
            ],
          ),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                key: const Key('mar-history-open'),
                onPressed: _openHistory,
                icon: const Icon(
                  LucideIcons.history,
                  size: AppDimensions.iconSm,
                ),
                label: const Text('History'),
              ),
              if (widget.canPrescribe)
                FilledButton.icon(
                  key: const Key('mar-add'),
                  onPressed: _openStartDialog,
                  icon: const Icon(LucideIcons.plus, size: AppDimensions.iconSm),
                  label: const Text('Add'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// All, or one part of the chart: what is due, PRN, infusions, held. A
  /// filter on one page, not a tab: one button beside History, styled like
  /// it, that says what is shown and how much is due.
  Widget _buildFilterMenu() {
    return Obx(() {
      final proj = _medController.chartProjection.value;
      final selected = _medController.marFilter.value;
      final counts = proj == null
          ? const <MarFilter, int>{}
          : _filterCounts(proj);
      final due = counts[MarFilter.due] ?? 0;
      final label = switch (selected) {
        MarFilter.all => due == 0 ? 'Show: All' : 'Show: All · $due due',
        _ => 'Show: ${selected.label} (${counts[selected] ?? 0})',
      };
      return MenuAnchor(
        key: const Key('mar-filters'),
        menuChildren: [
          for (final f in MarFilter.values)
            MenuItemButton(
              key: ValueKey('mar-filter-${f.name}'),
              leadingIcon: Icon(
                f == selected ? LucideIcons.check : null,
                size: AppDimensions.iconSm,
              ),
              onPressed: () {
                _medController.marFilter.value = f;
                if (f == MarFilter.all) {
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => _scrollToCurrentHour(),
                  );
                }
              },
              child: Text(
                f == MarFilter.all ? f.label : '${f.label} (${counts[f] ?? 0})',
              ),
            ),
        ],
        builder: (context, controller, _) => OutlinedButton.icon(
          key: const Key('mar-filter-open'),
          onPressed: () =>
              controller.isOpen ? controller.close() : controller.open(),
          icon: const Icon(LucideIcons.listFilter, size: AppDimensions.iconSm),
          label: Text(label),
        ),
      );
    });
  }

  Map<MarFilter, int> _filterCounts(MedicationChartProjection proj) => {
    MarFilter.due: proj.dueNowSlots.length + _pendingStatOrders(proj).length,
    MarFilter.prn: proj.prnOrders.length,
    MarFilter.infusions: _infusionOrders(proj).length,
    MarFilter.held: proj.activeOrders
        .where((o) => o.status == MedicationOrderStatus.onHold)
        .length,
  };

  /// Continuous infusions, and the fluids and blood given in the Fluids
  /// section.
  List<MedicationOrder> _infusionOrders(MedicationChartProjection proj) => proj
      .activeOrders
      .where(
        (o) =>
            o.scheduleType == MedicationScheduleType.continuous ||
            o.therapyCategory != TherapyCategory.medication,
      )
      .toList();

  /// STAT orders not yet given (given or charted late). A fluid bolus and a
  /// blood unit are given in the Fluids section.
  List<MedicationOrder> _pendingStatOrders(MedicationChartProjection proj) =>
      proj.statOrders.where((o) {
        if (BolusProgress.isBolusOrder(o) ||
            TransfusionProgress.isTransfusionOrder(o))
          return false;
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

  /// What has happened, in a sheet over the chart: every dose charted, and
  /// the orders stopped or finished. From the side on a wide screen, from
  /// the bottom on a phone.
  void _openHistory() {
    // The sheet's own choices: which page, and which statuses of dose.
    var page = _HistoryPage.doses;
    AdministrationStatus? status;
    Widget body(BuildContext sheetContext) => StatefulBuilder(
      builder: (sheetContext, setSheet) => Obx(() {
        final proj = _medController.chartProjection.value;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.md,
                AppSpacing.sm,
                0,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Medication history',
                      style: context.text.dialogTitle,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(LucideIcons.x, size: AppDimensions.iconLg),
                    onPressed: () => Navigator.of(sheetContext).pop(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: proj == null
                  ? const AppLoadingState()
                  : _buildHistoryView(
                      proj,
                      page: page,
                      status: status,
                      onPage: (p) => setSheet(() => page = p),
                      onStatus: (s) => setSheet(() => status = s),
                    ),
            ),
          ],
        );
      }),
    );

    final wide = MediaQuery.sizeOf(context).width >= AppBreakpoints.navigation;
    if (wide) {
      showGeneralDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: 'Close history',
        transitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (sheetContext, _, _) => Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Material(
            key: const Key('mar-history-sheet'),
            color: context.colors.card,
            child: SizedBox(
              width: AppDimensions.dialogLarge,
              height: double.infinity,
              child: SafeArea(child: body(sheetContext)),
            ),
          ),
        ),
        transitionBuilder: (_, animation, _, child) => SlideTransition(
          position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(
            CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
          ),
          child: child,
        ),
      );
    } else {
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: context.colors.card,
        builder: (sheetContext) => SizedBox(
          key: const Key('mar-history-sheet'),
          height: MediaQuery.sizeOf(sheetContext).height * 0.85,
          child: body(sheetContext),
        ),
      );
    }
  }

  /// The changes staged and not yet confirmed, and the way to confirm them.
  Widget _buildStagedBanner() {
    return Obx(() {
      final staged = _medController.stagedChanges.toList();
      if (staged.isEmpty) return const SizedBox.shrink();
      final colors = context.colors;
      return Container(
        key: const Key('mar-staged'),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: AppColors.tint(colors.success),
          border: Border(
            bottom: BorderSide(color: AppColors.tintBorder(colors.success)),
          ),
        ),
        child: Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '${staged.length} staged change${staged.length == 1 ? '' : 's'}',
              style: context.text.label.copyWith(
                color: colors.successStrong,
                fontWeight: FontWeight.w700,
              ),
            ),
            for (final item in staged)
              InputChip(
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                label: Text(
                  '${item.changeType.displayName}: ${item.medicationName}',
                ),
                onDeleted: () => _medController.removeStagedChange(item.id),
              ),
            TextButton(
              key: const Key('mar-discard-staged'),
              style: TextButton.styleFrom(foregroundColor: colors.danger),
              onPressed: () async {
                if (await confirmDiscardStagedChanges(context, _medController.stagedChanges.length)) {
                  _medController.clearStagedChanges();
                }
              },
              child: const Text('Discard'),
            ),
            FilledButton.icon(
              key: const Key('mar-review-staged'),
              onPressed: _openStagedPlanDialog,
              icon: const Icon(
                LucideIcons.checkCheck,
                size: AppDimensions.iconSm,
              ),
              label: const Text('Review and confirm'),
            ),
          ],
        ),
      );
    });
  }

  /// What a nurse works from: the doses due now and in the next six hours.
  List<Widget> _dueSections(MedicationChartProjection proj) => [
    _sectionTitle('Due now', proj.dueNowSlots.length),
    _buildActionSlotsList(proj.dueNowSlots, 'Nothing is due now.'),
    const SizedBox(height: AppSpacing.lg),
    _sectionTitle('Next 6 hours', proj.upcomingSlots.length),
    _buildActionSlotsList(
      proj.upcomingSlots,
      'Nothing is due in the next 6 hours.',
    ),
    const SizedBox(height: AppSpacing.lg),
  ];

  /// What has happened: every dose charted (given, held, refused), and the
  /// orders stopped or finished.
  /// What has happened, on two pages so neither is buried under the other:
  /// the doses charted, by day and newest first, and the orders that have
  /// stopped or finished.
  Widget _buildHistoryView(
    MedicationChartProjection proj, {
    required _HistoryPage page,
    required AdministrationStatus? status,
    required ValueChanged<_HistoryPage> onPage,
    required ValueChanged<AdministrationStatus?> onStatus,
  }) {
    final ended = _endedOrders();
    final switcher = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.sm,
      ),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: AppTabBar<_HistoryPage>(
          tabKey: const Key('mar-history-page'),
          fitContent: true,
          selectedValue: page,
          items: [
            AppTabItem(
              value: _HistoryPage.doses,
              label: 'Doses (${proj.marHistory.length})',
              icon: LucideIcons.syringe,
            ),
            AppTabItem(
              value: _HistoryPage.orders,
              label: 'Stopped and completed (${ended.length})',
              icon: LucideIcons.archive,
            ),
          ],
          onSelected: onPage,
        ),
      ),
    );

    return Column(
      key: const Key('mar-history'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        switcher,
        Expanded(
          child: page == _HistoryPage.doses
              ? _buildDoseHistory(proj, status, onStatus)
              : SingleChildScrollView(
                  key: const Key('mar-history-orders'),
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    0,
                    AppSpacing.lg,
                    AppSpacing.lg,
                  ),
                  child: _buildCompletedDiscontinuedOrdersView(),
                ),
        ),
      ],
    );
  }

  /// The orders of this encounter that have stopped or finished, the
  /// latest first. Prescriptions are listed with the prescriptions.
  List<MedicationOrder> _endedOrders() => _medController.orders
      .where(
        (o) =>
            !o.isPrescription &&
            (o.status == MedicationOrderStatus.discontinued ||
                o.status == MedicationOrderStatus.completed ||
                o.status == MedicationOrderStatus.cancelled),
      )
      .toList();

  /// When a charted dose happened: given, or else when it was due.
  static DateTime _doseTime(MedicationAdministrationRecord m) =>
      m.administeredTime ?? m.scheduledTime ?? m.createdAt;

  /// Every dose charted, newest first, under a line for each day; the
  /// status chips say how many of each there are and narrow the list.
  Widget _buildDoseHistory(
    MedicationChartProjection proj,
    AdministrationStatus? status,
    ValueChanged<AdministrationStatus?> onStatus,
  ) {
    final all = [...proj.marHistory]
      ..sort((a, b) => _doseTime(b).compareTo(_doseTime(a)));
    if (all.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        child: _emptyLine('No dose has been charted yet.'),
      );
    }
    final counts = <AdministrationStatus, int>{};
    for (final m in all) {
      counts[m.status] = (counts[m.status] ?? 0) + 1;
    }
    final shown = status == null
        ? all
        : all.where((m) => m.status == status).toList();

    // Day lines and doses, in one lazily built list.
    final entries = <Object>[];
    DateTime? day;
    for (final m in shown) {
      final t = _doseTime(m);
      final d = DateTime(t.year, t.month, t.day);
      if (day != d) entries.add(day = d);
      entries.add(m);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            0,
            AppSpacing.lg,
            AppSpacing.sm,
          ),
          child: Wrap(
            key: const Key('mar-history-statuses'),
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              ChoiceChip(
                label: Text('All ${all.length}'),
                selected: status == null,
                visualDensity: VisualDensity.compact,
                onSelected: (_) => onStatus(null),
              ),
              for (final s in AdministrationStatus.values)
                if ((counts[s] ?? 0) > 0)
                  ChoiceChip(
                    key: ValueKey('mar-history-status-${s.name}'),
                    avatar: Icon(
                      _getStatusIcon(s),
                      size: AppDimensions.iconXs,
                      color: _getStatusColor(s),
                    ),
                    label: Text('${s.displayName} ${counts[s]}'),
                    selected: status == s,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => onStatus(status == s ? null : s),
                  ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            key: const Key('mar-history-doses'),
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              0,
              AppSpacing.lg,
              AppSpacing.lg,
            ),
            itemCount: entries.length,
            itemBuilder: (_, i) {
              final e = entries[i];
              return e is DateTime
                  ? _doseDayLine(e)
                  : _doseRow(e as MedicationAdministrationRecord, proj);
            },
          ),
        ),
      ],
    );
  }

  Widget _doseDayLine(DateTime day) {
    final today = DateUtils.dateOnly(DateTime.now());
    final label = day == today
        ? 'Today'
        : day == today.subtract(const Duration(days: 1))
        ? 'Yesterday'
        : DateFormat('EEEE d MMMM').format(day);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md, bottom: AppSpacing.xs),
      child: Text(label, style: context.text.overline),
    );
  }

  /// One dose: when, what and how much, who charted it, and why, for a
  /// dose not given.
  Widget _doseRow(
    MedicationAdministrationRecord mar,
    MedicationChartProjection proj,
  ) {
    final colors = context.colors;
    final order =
        _medController.orders.firstWhereOrNull(
          (o) => o.id == mar.medicationOrderId,
        ) ??
        proj.activeOrders.firstWhereOrNull(
          (o) => o.id == mar.medicationOrderId,
        );
    final drug = order?.medicationName.isNotEmpty == true
        ? order!.medicationName
        : (mar.medicationName?.isNotEmpty == true
              ? mar.medicationName!
              : 'Medication');
    final dose = [
      if (mar.doseGiven?.isNotEmpty == true)
        '${mar.doseGiven} ${mar.administeredDoseUnit ?? ''}'.trim()
      else if (order != null)
        '${order.dose} ${order.unit}'.trim(),
      mar.routeUsed ?? order?.route,
      if (mar.eventType?.isNotEmpty == true) mar.eventType,
    ].whereType<String>().where((x) => x.isNotEmpty).join(' · ');
    final by = mar.administeredById == null
        ? null
        : Get.find<AuthController>().getUserName(
            mar.administeredById,
            fallback: 'Nurse',
          );
    final why = mar.reasonNotGiven?.trim();
    final note = mar.notes?.trim();
    final hue = _getStatusColor(mar.status);

    return Container(
      key: ValueKey('mar-history-dose-${mar.id}'),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.divider)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: AppDimensions.scaled(context, 48),
            child: Text(
              DateFormat('HH:mm').format(_doseTime(mar)),
              style: context.text.clinicalMeta,
            ),
          ),
          AppIconTile(
            icon: _getStatusIcon(mar.status),
            color: hue,
            size: AppIconTileSize.small,
            circle: true,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xxs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(drug, style: context.text.clinicalValue),
                    if (mar.status != AdministrationStatus.given)
                      AppBadge(label: mar.status.displayName, color: hue),
                  ],
                ),
                if (dose.isNotEmpty) Text(dose, style: context.text.bodySmall),
                if (by != null)
                  Text(
                    mar.status == AdministrationStatus.given
                        ? 'Given by $by'
                        : 'Charted by $by',
                    style: context.text.caption,
                  ),
                if (why != null && why.isNotEmpty)
                  Text(
                    'Why: $why',
                    style: context.text.bodySmall.copyWith(color: hue),
                  ),
                if (note != null && note.isNotEmpty)
                  Text(
                    note,
                    style: context.text.bodySmall.copyWith(
                      fontStyle: FontStyle.italic,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String title, int? count) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
    child: Text(
      count == null ? title : '$title ($count)',
      style: context.text.sectionTitle,
    ),
  );

  /// A section with nothing in it: one quiet line, not a full-page empty state.
  Widget _emptyLine(String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
    child: Text(
      text,
      style: context.text.bodySmall.copyWith(color: context.colors.textMuted),
    ),
  );

  // Timeline Shift Matrix View
  /// The chart on one page: STAT doses waiting, the 24-hour grid, PRN,
  /// fluids and infusions; or, with a filter, only the part asked for.
  Widget _buildMatrixBoardView(
    MedicationChartProjection proj,
    MarFilter filter,
  ) {
    final scheduledOrders = proj.activeOrders
        .where((o) => o.scheduleType == MedicationScheduleType.scheduled)
        .toList();
    final pendingStatOrders = _pendingStatOrders(proj);
    final held = proj.activeOrders
        .where((o) => o.status == MedicationOrderStatus.onHold)
        .toList();

    final fluids = FluidMarSection(
      orders: proj.activeOrders,
      bloodOrders: _medController.orders.where(TransfusionProgress.isTransfusionOrder).toList(),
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
    );
    const gap = SizedBox(height: AppSpacing.lg);

    final List<Widget> parts = switch (filter) {
      MarFilter.all => [
        _buildMatrixToolbar(),
        const SizedBox(height: AppSpacing.xs),
        if (pendingStatOrders.isNotEmpty) ...[
          _buildStatOrdersSection(pendingStatOrders),
          gap,
        ],
        _buildScheduledMatrixTable(scheduledOrders, proj),
        gap,
        if (proj.prnOrders.isNotEmpty) ...[
          _buildPrnOrdersSection(proj.prnOrders, proj),
          gap,
        ],
        fluids,
        if (proj.continuousOrders.isNotEmpty) ...[
          _buildContinuousOrdersSection(proj.continuousOrders),
          gap,
        ],
      ],
      MarFilter.due => [
        if (pendingStatOrders.isNotEmpty) ...[
          _buildStatOrdersSection(pendingStatOrders),
          gap,
        ],
        ..._dueSections(proj),
      ],
      MarFilter.prn => [
        _buildMatrixToolbar(),
        const SizedBox(height: AppSpacing.xs),
        if (proj.prnOrders.isEmpty)
          _emptyLine('No PRN medicines are ordered.')
        else
          _buildPrnOrdersSection(proj.prnOrders, proj),
        gap,
        _buildPrnActionList(proj.prnOrders),
      ],
      MarFilter.infusions => [
        fluids,
        if (proj.continuousOrders.isNotEmpty)
          _buildContinuousOrdersSection(proj.continuousOrders),
        if (_infusionOrders(proj).isEmpty)
          _emptyLine('No infusions, fluids or blood are running.'),
      ],
      MarFilter.held => [
        _buildMatrixToolbar(),
        const SizedBox(height: AppSpacing.xs),
        if (held.isEmpty)
          _emptyLine('No medicine is on hold.')
        else ...[
          if (held.any(
            (o) => o.scheduleType == MedicationScheduleType.scheduled,
          ))
            _buildScheduledMatrixTable(
              held
                  .where(
                    (o) => o.scheduleType == MedicationScheduleType.scheduled,
                  )
                  .toList(),
              proj,
            ),
          if (held.any(
            (o) => o.scheduleType == MedicationScheduleType.prn,
          )) ...[
            gap,
            _buildPrnOrdersSection(
              held
                  .where((o) => o.scheduleType == MedicationScheduleType.prn)
                  .toList(),
              proj,
            ),
          ],
          if (held.any(
            (o) => o.scheduleType == MedicationScheduleType.continuous,
          )) ...[
            gap,
            _buildContinuousOrdersSection(
              held
                  .where(
                    (o) => o.scheduleType == MedicationScheduleType.continuous,
                  )
                  .toList(),
            ),
          ],
        ],
      ],
    };

    return SingleChildScrollView(
      key: ValueKey('mar-chart-${filter.name}'),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.sm,
        AppSpacing.xs,
        AppSpacing.sm,
        AppSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: parts,
      ),
    );
  }

  /// The day shown and the way to move it, and what the cell colours mean.
  /// No box of its own: it sits on the chart and wraps when narrow.
  Widget _buildMatrixToolbar() {
    final isToday = DateUtils.isSameDay(_selectedDate, DateTime.now());
    final dateStr = DateFormat('EEE d MMM').format(_selectedDate);
    void moveTo(DateTime day) {
      setState(() => _selectedDate = day);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _scrollToCurrentHour(),
      );
    }

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.md,
      runSpacing: AppSpacing.xs,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            IconButton(
              tooltip: 'Previous day',
              icon: const Icon(
                LucideIcons.chevronLeft,
                size: AppDimensions.iconMd,
              ),
              onPressed: () =>
                  moveTo(_selectedDate.subtract(const Duration(days: 1))),
            ),
            TextButton.icon(
              key: const Key('mar-date'),
              icon: const Icon(
                LucideIcons.calendar,
                size: AppDimensions.iconSm,
              ),
              label: Text(isToday ? 'Today, $dateStr' : dateStr),
              onPressed: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _selectedDate,
                  firstDate: DateTime.now().subtract(const Duration(days: 30)),
                  lastDate: DateTime.now().add(const Duration(days: 30)),
                );
                if (picked != null) moveTo(picked);
              },
            ),
            IconButton(
              tooltip: 'Next day',
              icon: const Icon(
                LucideIcons.chevronRight,
                size: AppDimensions.iconMd,
              ),
              onPressed: () =>
                  moveTo(_selectedDate.add(const Duration(days: 1))),
            ),
            if (isToday)
              IconButton(
                tooltip: 'Scroll to now',
                icon: const Icon(
                  LucideIcons.locateFixed,
                  size: AppDimensions.iconMd,
                ),
                onPressed: _scrollToCurrentHour,
              )
            else
              TextButton(
                onPressed: () => moveTo(DateTime.now()),
                child: const Text('Today'),
              ),
          ],
        ),
        Wrap(
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _buildLegendBadge('Overdue / due', context.colors.danger),
            _buildLegendBadge('Given', context.colors.success),
            _buildLegendBadge('Held / refused', context.colors.warning),
            _buildLegendBadge('Scheduled', context.colors.info),
          ],
        ),
      ],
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
        Text(label, style: context.text.caption),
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
          color: context.colors.card,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: context.colors.border),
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
    final rowHeight = widget.canModify
        ? dims.physicianRowHeight
        : dims.nurseRowHeight;

    return Container(
      decoration: BoxDecoration(
        color: context.colors.card,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: context.colors.borderStrong),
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
                    color: context.colors.inset,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Active Regimen & Dosage',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                        color: context.colors.textSecondary,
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
                          bottom: BorderSide(color: context.colors.border),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      // The column is narrow and its rows a fixed
                                      // height: the whole regimen is a hover or a
                                      // long press away.
                                      child: Tooltip(
                                        message: order.formattedRegimen,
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
                                    ),
                                    if (order.formulation != null)
                                      Flexible(
                                        child: Text(
                                          ' ${order.formulation}',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: context.colors.textMuted,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    MedicationVersionBadge(order: order),
                                    MedicationVerificationBadge(order: order),
                                    MedicationSupplyBadge(order: order),
                                    MedicationPlanHistoryBadge(
                                      orderId: order.id,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${order.dose} ${order.unit} ${order.route} • ${order.frequency}',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: context.colors.textSecondary,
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
                              ],
                            ),
                          ),
                          _rowMenu(order),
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
              color: context.colors.borderStrong,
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
                      color: context.colors.inset,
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
                                color: context.colors.success,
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
                                    child: Text(
                                      'NOW',
                                      style: TextStyle(
                                        fontSize: 8,
                                        fontWeight: FontWeight.w900,
                                        color: context.colors.success,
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
                                  ? AppColors.tint(context.colors.success)
                                  : null,
                              border: Border(
                                right: BorderSide(color: context.colors.border),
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
                                    ? context.colors.success
                                    : context.colors.textMuted,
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
                      // Each slot's own record, matched once for the row as
                      // the projection matches them.
                      final records = MedicationSchedulerService.matchDaySlots(
                        order: order,
                        slots: dailySlots,
                        records: proj.marHistory,
                        occurrencesByKey: _occurrenceIndex(),
                      );

                      return Container(
                        height: rowHeight,
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(color: context.colors.border),
                          ),
                        ),
                        child: Row(
                          children: hours.map((h) {
                            final isCurrentHour = isToday && h == currentHour;
                            // Every slot in the hour: a q30min order has two,
                            // and the second was never drawn.
                            final slotsInHour =
                                dailySlots.where((st) => st.hour == h).toList();

                            return Container(
                              width: dims.hourWidth,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 2,
                                vertical: 8,
                              ),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: isCurrentHour
                                    ? AppColors.tint(context.colors.success)
                                    : null,
                                border: Border(
                                  left: isCurrentHour
                                      ? BorderSide(
                                          color: context.colors.success,
                                          width: 1.5,
                                        )
                                      : BorderSide.none,
                                  right: isCurrentHour
                                      ? BorderSide(
                                          color: context.colors.success,
                                          width: 1.5,
                                        )
                                      : BorderSide(color: context.colors.fill),
                                ),
                              ),
                              child: slotsInHour.isEmpty
                                  ? Text(
                                      '·',
                                      style: TextStyle(
                                        color: isCurrentHour
                                            ? context.colors.success
                                            : Colors.grey,
                                        fontSize: 16,
                                        fontWeight: isCurrentHour
                                            ? FontWeight.bold
                                            : FontWeight.normal,
                                      ),
                                    )
                                  : slotsInHour.length == 1
                                      ? _buildMatrixCell(
                                          order,
                                          slotsInHour.single,
                                          records[slotsInHour.single],
                                        )
                                      : Row(
                                          children: [
                                            for (final slot in slotsInHour)
                                              Expanded(
                                                child: _buildMatrixCell(order, slot, records[slot]),
                                              ),
                                          ],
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

  /// An hour of a PRN row in which doses were given: what, when, by whom.
  /// Never overdue - a PRN is not due - and never charted again from here.
  Widget _buildPrnGivenCell(MedicationOrder order, List<MedicationAdministrationRecord> given) {
    final colors = context.colors;
    final counted = given.where((m) => m.status.countsAsAdministered).toList();
    final latest = (given.toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt))).first;
    final auth = Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;
    final tip = [
      for (final m in given)
        '${m.status.displayName} at ${DateFormat('HH:mm').format(m.administeredTime!)}'
            '${m.doseGiven == null ? '' : ' · ${m.doseGiven} ${m.administeredDoseUnit ?? ''}'.trimRight()}'
            ' by ${auth?.getUserName(m.administeredById, fallback: 'Nurse') ?? 'Nurse'}',
    ].join('\n');
    final color = counted.isNotEmpty ? colors.success : colors.textMuted;
    return Tooltip(
      message: tip,
      child: InkWell(
        key: ValueKey('mar-prn-given-${order.id}-${latest.administeredTime!.hour}'),
        onTap: () => _showOccurrenceDetailsDialog(MedicationChartSlot(
          order: order,
          occurrence: _findOrCreateOccurrence(order, latest.administeredTime!),
          scheduledTime: latest.administeredTime!,
          shiftName: MedicationSchedulerService.getShiftName(latest.administeredTime!),
          administrationRecord: latest,
          displayStatus: latest.status,
        )),
        borderRadius: AppRadius.badgeAll,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs, horizontal: AppSpacing.xs),
          decoration: BoxDecoration(
            color: AppColors.tint(color),
            borderRadius: AppRadius.badgeAll,
            border: Border.all(color: color),
          ),
          child: Text(
            counted.length > 1 ? '✓×${counted.length}' : (counted.isEmpty ? '–' : '✓'),
            textAlign: TextAlign.center,
            style: context.text.caption.copyWith(color: color, fontWeight: FontWeight.w700),
          ),
        ),
      ),
    );
  }

  /// One scheduled slot's cell, from the record that answers for it.
  Widget _buildMatrixCell(
    MedicationOrder order,
    DateTime slotTime,
    MedicationAdministrationRecord? mar,
  ) {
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
                    : AppColors.tint(context.colors.success),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: isDelayedStatus
                      ? const Color(0xFFA855F7)
                      : context.colors.success,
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
                        : context.colors.success,
                  ),
                  Text(
                    adminTimeStr,
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                      color: isDelayedStatus
                          ? const Color(0xFF6B21A8)
                          : context.colors.successStrong,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      } else {
        // Held, refused, not given: tapped, it shows the record and offers
        // to amend it. It could not be opened at all.
        return Tooltip(
          message: '${mar.status.displayName}: ${mar.reasonNotGiven ?? ''}',
          child: InkWell(
            key: ValueKey('mar-cell-record-${mar.id}'),
            onTap: () => _showChartedRecord(order, slotTime, mar),
            child: Container(
            padding: const EdgeInsets.symmetric(vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.tint(context.colors.warning),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: context.colors.warning),
            ),
            child: Column(
              children: [
                Icon(
                  LucideIcons.circleAlert,
                  size: 12,
                  color: context.colors.warning,
                ),
                Text(
                  mar.status.displayName,
                  style: TextStyle(
                    fontSize: 8,
                    fontWeight: FontWeight.bold,
                    color: context.colors.warningStrong,
                  ),
                ),
              ],
            ),
          ),
          ),
        );
      }
    }

    final isPast = MedicationSchedulerService.isOverdueAt(slotTime, now);
    final isDueNow = MedicationSchedulerService.isDueAt(slotTime, now);

    Color bgColor;
    Color borderColor;
    Color textColor;
    IconData icon;

    if (order.isOnHold) {
      bgColor = AppColors.tint(context.colors.warning);
      borderColor = context.colors.warning;
      textColor = context.colors.warningStrong;
      icon = LucideIcons.circlePause;
    } else if (isPast) {
      bgColor = AppColors.tint(context.colors.danger);
      borderColor = const Color(0xFFF87171);
      textColor = context.colors.dangerStrong;
      icon = LucideIcons.alertTriangle;
    } else if (isDueNow) {
      bgColor = AppColors.tint(context.colors.warning);
      borderColor = context.colors.warning;
      textColor = context.colors.warningStrong;
      icon = LucideIcons.clock;
    } else {
      bgColor = AppColors.tint(context.colors.info);
      borderColor = context.colors.info;
      textColor = context.colors.infoStrong;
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

  /// A drug's own changes, on its row: titrate, adjust, hold, resume, stop.
  /// They were five coloured links under every row, which made a doctor's
  /// rows taller than a nurse's, and a header of buttons that each asked
  /// which drug first. Nothing for a nurse, or for an order that has ended.
  Widget _rowMenu(MedicationOrder order) {
    final active = order.status == MedicationOrderStatus.active;
    final held = order.status == MedicationOrderStatus.onHold;
    if (!widget.canModify || (!active && !held))
      return const SizedBox.shrink();
    final titratable =
        order.scheduleType == MedicationScheduleType.scheduled ||
        order.scheduleType == MedicationScheduleType.prn;
    return PopupMenuButton<String>(
      key: ValueKey('mar-row-menu-${order.id}'),
      tooltip: 'Change ${order.medicationName}',
      padding: EdgeInsets.zero,
      iconSize: AppDimensions.iconMd,
      icon: Icon(LucideIcons.ellipsisVertical, color: context.colors.textMuted),
      onSelected: (action) => switch (action) {
        'titrate' => _openQuickTitrateDialog(order),
        'adjust' => _openQuickAdjustDialog(order),
        'hold' => _openHoldDialog(order),
        'resume' => _openResumeDialog(order),
        _ => _openStopDialog(order),
      },
      itemBuilder: (_) => [
        if (active && titratable)
          _menuItem('titrate', 'Titrate', LucideIcons.trendingUp),
        _menuItem('adjust', 'Adjust', LucideIcons.sliders),
        if (active) _menuItem('hold', 'Hold', LucideIcons.pause),
        if (held) _menuItem('resume', 'Resume', LucideIcons.play),
        _menuItem(
          'stop',
          'Stop',
          LucideIcons.square,
          color: context.colors.danger,
        ),
      ],
    );
  }

  PopupMenuItem<String> _menuItem(
    String value,
    String label,
    IconData icon, {
    Color? color,
  }) => PopupMenuItem(
    value: value,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: AppDimensions.iconSm, color: color),
        const SizedBox(width: AppSpacing.sm),
        Text(label, style: color == null ? null : TextStyle(color: color)),
      ],
    ),
  );

  /// STAT doses ordered and not yet given: first on the chart, one card
  /// each, saying what to give, why, and how long it has been waiting.
  Widget _buildStatOrdersSection(List<MedicationOrder> statOrders) {
    final colors = context.colors;
    return Column(
      key: const Key('mar-stat'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xxs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            AppIconTile(
              icon: LucideIcons.zap,
              color: colors.danger,
              size: AppIconTileSize.small,
            ),
            Text(
              'STAT: give now',
              style: context.text.sectionTitle.copyWith(
                color: colors.dangerStrong,
              ),
            ),
            AppBadge(label: '${statOrders.length}', color: colors.danger),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        for (final order in statOrders) _statCard(order),
      ],
    );
  }

  /// One STAT dose: the drug and its badges, the dose as it is drawn up,
  /// what it is for, an allergy the prescriber overrode, and the minutes it
  /// has waited; Give now beside it when there is room, under it when not.
  Widget _statCard(MedicationOrder order) {
    final colors = context.colors;
    final instructions = order.instructions?.trim() ?? '';
    final indication = order.indication?.trim() ?? '';
    final override = order.allergyOverrideReason?.trim() ?? '';

    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xxs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(order.medicationName, style: context.text.cardTitle),
            if (order.formulation != null)
              Text(order.formulation!, style: context.text.caption),
            MedicationVersionBadge(order: order),
            MedicationVerificationBadge(order: order),
            MedicationSupplyBadge(order: order),
            MedicationPlanHistoryBadge(orderId: order.id),
          ],
        ),
        const SizedBox(height: AppSpacing.xxs),
        Text(
          [
            '${order.dose} ${order.unit}'.trim(),
            order.route,
            'once, now',
          ].where((x) => x.isNotEmpty).join(' · '),
          key: ValueKey('mar-stat-dose-${order.id}'),
          style: context.text.clinicalValue.copyWith(
            color: colors.dangerStrong,
          ),
        ),
        if (indication.isNotEmpty)
          Text('For: $indication', style: context.text.bodySmall),
        if (instructions.isNotEmpty)
          Text(
            instructions,
            style: context.text.bodySmall.copyWith(fontStyle: FontStyle.italic),
          ),
        if (override.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xxs),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  LucideIcons.shieldAlert,
                  size: AppDimensions.iconSm,
                  color: colors.warningStrong,
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    'Allergy overridden: $override',
                    style: context.text.bodySmall.copyWith(
                      color: colors.warningStrong,
                    ),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: AppSpacing.xxs),
        _StatWaiting(
          key: ValueKey('mar-stat-waiting-${order.id}'),
          since: order.startAt,
        ),
      ],
    );

    final give = FilledButton.icon(
      key: ValueKey('mar-stat-give-${order.id}'),
      style: AppButtonStyles.filledIn(colors.danger),
      onPressed: () => _openAdministerDialog(order),
      icon: const Icon(LucideIcons.syringe, size: AppDimensions.iconSm),
      label: const Text('Give now'),
    );

    return Container(
      key: ValueKey('mar-stat-${order.id}'),
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.md,
      ),
      decoration: BoxDecoration(
        color: AppColors.tint(colors.danger, alpha: AppOpacity.tint / 2),
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.tintBorder(colors.danger)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Beside the details when the card is wide enough for both;
          // under them on a phone or at a large text size.
          final wide =
              constraints.maxWidth / AppDimensions.textFactor(context) >= 520;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppIconTile(
                icon: LucideIcons.zap,
                color: colors.danger,
                size: AppIconTileSize.medium,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: wide
                    ? details
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          details,
                          const SizedBox(height: AppSpacing.sm),
                          give,
                        ],
                      ),
              ),
              if (wide) ...[const SizedBox(width: AppSpacing.md), give],
              _rowMenu(order),
            ],
          );
        },
      ),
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
        // The title and its hint wrap onto two lines rather than
        // overflowing on a phone or at a large text size.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.xxs,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  LucideIcons.clockAlert,
                  color: context.colors.warning,
                  size: 18,
                ),
                const SizedBox(width: 6),
                Text(
                  'PRN',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: context.colors.warningStrong,
                  ),
                ),
              ],
            ),
            Text(
              'Tap an hour to record a dose',
              style: TextStyle(
                fontSize: 11,
                color: context.colors.warningStrong,
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: context.colors.card,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: AppColors.tintBorder(context.colors.warning),
            ),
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
                        color: AppColors.tint(context.colors.warning),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'PRN Regimen & Parameters',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                            color: context.colors.warningStrong,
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
                              bottom: BorderSide(
                                color: AppColors.tint(context.colors.warning),
                              ),
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Tooltip(
                                            message: order.formattedRegimen,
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
                                        ),
                                        if (order.isOnHold)
                                          Container(
                                            margin: const EdgeInsets.only(
                                              left: 4,
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 5,
                                              vertical: 1,
                                            ),
                                            decoration: BoxDecoration(
                                              color: AppColors.tint(
                                                context.colors.warning,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                              border: Border.all(
                                                color: context.colors.warning,
                                              ),
                                            ),
                                            child: Text(
                                              'ON HOLD',
                                              style: TextStyle(
                                                fontSize: 8,
                                                fontWeight: FontWeight.bold,
                                                color: context
                                                    .colors
                                                    .warningStrong,
                                              ),
                                            ),
                                          ),
                                        MedicationVersionBadge(order: order),
                                        MedicationVerificationBadge(
                                          order: order,
                                        ),
                                        MedicationSupplyBadge(order: order),
                                        MedicationPlanHistoryBadge(
                                          orderId: order.id,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${order.dose} ${order.unit} ${order.route}',
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: context.colors.warningStrong,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    Text(
                                      MedicationSchedulerService.describePrnLimits(order),
                                      style: TextStyle(
                                        fontSize: 9,
                                        color: context.colors.warningStrong,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                              _rowMenu(order),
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
                  height:
                      dims.headerHeight +
                      (dims.prnRowHeight * prnOrders.length),
                  color: AppColors.tintBorder(context.colors.warning),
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
                          color: AppColors.tint(context.colors.warning),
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
                                    color: context.colors.warning,
                                    border: Border.all(
                                      color: context.colors.warningStrong,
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
                                        child: Text(
                                          'NOW',
                                          style: TextStyle(
                                            fontSize: 8,
                                            fontWeight: FontWeight.w900,
                                            color: context.colors.warning,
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
                                      ? AppColors.tint(context.colors.warning)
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
                                        ? context.colors.warningStrong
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
                          // A PRN has no slots: its doses, by the hour they
                          // were given, gathered once for the row.
                          final givenByHour = <int, List<MedicationAdministrationRecord>>{};
                          for (final m in proj.marHistory) {
                            final at = m.administeredTime;
                            if (m.medicationOrderId != order.id || at == null) continue;
                            if (!DateUtils.isSameDay(at, _selectedDate)) continue;
                            (givenByHour[at.hour] ??= []).add(m);
                          }
                          return Container(
                            height: dims.prnRowHeight,
                            decoration: BoxDecoration(
                              border: Border(
                                bottom: BorderSide(
                                  color: AppColors.tint(context.colors.warning),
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

                                final given = givenByHour[h];
                                if (given != null && given.isNotEmpty) {
                                  return Container(
                                    width: dims.hourWidth,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 2,
                                      vertical: 8,
                                    ),
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: isCurrentHour
                                          ? AppColors.tint(context.colors.warning)
                                          : null,
                                      border: Border(
                                        right: BorderSide(
                                          color: AppColors.tint(context.colors.warning),
                                        ),
                                      ),
                                    ),
                                    child: _buildPrnGivenCell(order, given),
                                  );
                                }


                                return Container(
                                  width: dims.hourWidth,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 3,
                                    vertical: 10,
                                  ),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: isCurrentHour
                                        ? AppColors.tint(context.colors.warning)
                                        : null,
                                    border: Border(
                                      right: BorderSide(
                                        color: AppColors.tint(
                                          context.colors.warning,
                                        ),
                                      ),
                                    ),
                                  ),
                                  child: Tooltip(
                                    message: order.isOnHold
                                        ? 'PRN order is ON HOLD (${DateFormat('HH:00').format(slotTime)}). Tap to document held state or clinical override.'
                                        : 'Record a PRN dose',
                                    child: InkWell(
                                      // A PRN dose has no slot: it was given
                                      // "at 09:00" when the 09 cell was
                                      // tapped, whenever it was given.
                                      onTap: () => _openAdministerDialog(order),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 10,
                                          horizontal: 10,
                                        ),
                                        decoration: BoxDecoration(
                                          color: order.isOnHold
                                              ? AppColors.tint(
                                                  context.colors.warning,
                                                )
                                              : (isCurrentHour
                                                    ? AppColors.tint(
                                                        context.colors.warning,
                                                      )
                                                    : AppColors.tint(
                                                        context.colors.warning,
                                                      )),
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                          border: Border.all(
                                            color: order.isOnHold
                                                ? context.colors.warning
                                                : (isCurrentHour
                                                      ? context.colors.warning
                                                      : AppColors.tintBorder(
                                                          context
                                                              .colors
                                                              .warning,
                                                        )),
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
                                                  ? context.colors.warning
                                                  : (isCurrentHour
                                                        ? const Color(
                                                            0xFFD97706,
                                                          )
                                                        : context
                                                              .colors
                                                              .warningStrong),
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
        // Typed clinical input is not lost to a tap outside.
        barrierDismissible: false,
        context: context,
        builder: (_) =>
            AlbuminStartDialog(order: order),
      );
      if (albumin == null) return;
      await _transfusionStep(
        'Albumin Not Started',
        () => _medController.startBolus(
          order: order,
          lotNumber: albumin.lotNumber,
          witnessId: albumin.witnessId,
          witnessAttestationId: albumin.witnessAttestationId,
        ),
      );
      return;
    }
    final start = await showBolusStartDialog(context, order);
    if (start != true) return;
    try {
      await _medController.startBolus(order: order);
    } catch (e) {
      AppToast.snackbar(
        'Bolus Not Started',
        e is StateError ? e.message : '$e',
        backgroundColor: context.colors.danger,
        colorText: Colors.white,
      );
    }
  }

  Future<void> _completeBolus(MedicationOrder order) async {
    final result = await showDialog<BolusCompletion>(
      // Typed clinical input is not lost to a tap outside.
      barrierDismissible: false,
      context: context,
      builder: (_) => BolusCompleteDialog(
        order: order,
        requireVitals: AlbuminDose.needsVitals(order),
      ),
    );
    if (result == null) return;
    try {
      await _medController.completeBolus(
        order: order,
        volumeMl: result.volumeMl,
        reassessment: result.reassessment,
      );
    } catch (e) {
      AppToast.snackbar(
        'Bolus Not Recorded',
        e is StateError ? e.message : '$e',
        backgroundColor: context.colors.danger,
        colorText: Colors.white,
      );
    }
  }

  Future<void> _recordPumpReading(MedicationOrder order) async {
    final reading = await showDialog<PumpReading>(
      // Typed clinical input is not lost to a tap outside.
      barrierDismissible: false,
      context: context,
      builder: (_) => PumpReadingDialog(
        order: order,
        bag: BagProgress.of(order, DateTime.now()),
      ),
    );
    if (reading == null) return;
    try {
      await _medController.recordPumpReading(
        order: order,
        bagInfusedMl: reading.bagInfusedMl,
        notes: reading.notes,
      );
    } catch (e) {
      AppToast.snackbar(
        'Pump Reading Not Recorded',
        e is StateError ? e.message : '$e',
        backgroundColor: context.colors.danger,
        colorText: Colors.white,
      );
    }
  }

  Future<void> _giveReplacement(
    MedicationOrder order,
    ReplacementDose dose,
  ) async {
    final given = await showDialog<ReplacementGiven>(
      // Typed clinical input is not lost to a tap outside.
      barrierDismissible: false,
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
      AppToast.snackbar(
        'Replacement Not Recorded',
        e is StateError ? e.message : '$e',
        backgroundColor: context.colors.danger,
        colorText: Colors.white,
      );
    }
  }

  Future<void> _transfusionStep(
    String failure,
    Future<Object?> Function() step,
  ) async {
    try {
      await step();
    } catch (e) {
      AppToast.snackbar(
        failure,
        e is StateError ? e.message : '$e',
        backgroundColor: context.colors.danger,
        colorText: Colors.white,
      );
    }
  }

  Future<void> _startTransfusionUnit(MedicationOrder order) async {
    final start = await showDialog<TransfusionStart>(
      // Typed clinical input is not lost to a tap outside.
      barrierDismissible: false,
      context: context,
      builder: (_) =>
          TransfusionStartDialog(order: order),
    );
    if (start == null) return;
    await _transfusionStep(
      'Unit Not Started',
      () => _medController.startTransfusionUnit(
        order: order,
        unitNumber: start.unitNumber,
        bloodUnitId: start.bloodUnitId,
        witnessId: start.witnessId,
        witnessAttestationId: start.witnessAttestationId,
        baseline: start.baseline,
        notes: start.notes,
      ),
    );
  }

  Future<void> _recordTransfusionCheck(
    MedicationOrder order,
    TransfusionUnit unit,
  ) async {
    final result = await showDialog<TransfusionVitals>(
      // Typed clinical input is not lost to a tap outside.
      barrierDismissible: false,
      context: context,
      builder: (_) => TransfusionVitalsDialog(
        order: order,
        unit: unit,
        completion: false,
        maxMinutes: _medController.transfusionProgress(order).maxMinutes,
      ),
    );
    if (result == null) return;
    if (result.reactionSuspected)
      return _recordTransfusionReaction(order, unit);
    await _transfusionStep(
      'Check Not Recorded',
      () => _medController.recordTransfusionCheck(
        order: order,
        unit: unit,
        vitals: result.vitals!,
        notes: result.notes,
      ),
    );
  }

  Future<void> _completeTransfusionUnit(
    MedicationOrder order,
    TransfusionUnit unit,
  ) async {
    final result = await showDialog<TransfusionVitals>(
      // Typed clinical input is not lost to a tap outside.
      barrierDismissible: false,
      context: context,
      builder: (_) => TransfusionVitalsDialog(
        order: order,
        unit: unit,
        completion: true,
        maxMinutes: _medController.transfusionProgress(order).maxMinutes,
      ),
    );
    if (result == null) return;
    if (result.reactionSuspected)
      return _recordTransfusionReaction(order, unit);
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

  Future<void> _recordTransfusionReaction(
    MedicationOrder order,
    TransfusionUnit unit,
  ) async {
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
    if (!_mayAdminister()) return;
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
              witnessAttestationId,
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
                  witnessAttestationId: witnessAttestationId,
                  lineSite: lineSite,
                  pumpChannel: pumpChannel,
                  rationale: rationale,
                  vitalTrigger: vitalTrigger,
                  bagVolumeMl: bagVolumeMl,
                  fluidLot: fluidLot,
                  actionTime: actionTime,
                  notes: notes,
                );
                return true;
              } catch (e) {
                // The dialog stays open with what was typed; this says why.
                AppToast.snackbar(
                  'Infusion Action Not Recorded',
                  e is StateError ? e.message : '$e',
                  backgroundColor: context.colors.danger,
                  colorText: Colors.white,
                  icon: const Icon(
                    LucideIcons.shieldAlert,
                    color: Colors.white,
                  ),
                  duration: const Duration(seconds: 6),
                );
                return false;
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
            const Icon(LucideIcons.activity, color: AppTheme.action, size: 18),
            const SizedBox(width: 6),
            Text(
              'Continuous Infusions',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 14,
                color: context.colors.infoStrong,
              ),
            ),
            const Spacer(),
            Text(
              '${continuousOrders.length} active infusion${continuousOrders.length == 1 ? "" : "s"}',
              style: TextStyle(
                fontSize: 12,
                color: context.colors.textMuted,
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
            final isNeverStarted =
                !hasBeenStarted &&
                (order.status == MedicationOrderStatus.onHold ||
                    order.currentInfusionRate == null);
            final isPaused =
                !isNeverStarted &&
                (statusStr == 'paused' ||
                    order.status == MedicationOrderStatus.onHold);
            final isStopped =
                statusStr == 'stopped' ||
                order.status == MedicationOrderStatus.discontinued;
            final isRunning =
                !isNeverStarted &&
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

            Color statusColor = context.colors.info;
            String statusLabel = 'RUNNING';
            if (isNeverStarted) {
              statusColor = context.colors.accent;
              statusLabel = 'ON HOLD (READY TO START)';
            } else if (isPaused) {
              statusColor = context.colors.warning;
              statusLabel = 'PAUSED / ON HOLD';
            } else if (isStopped) {
              statusColor = context.colors.textMuted;
              statusLabel = 'STOPPED';
            }

            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: context.colors.card,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: statusColor.withAlpha(80),
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: context.colors.textPrimary.withAlpha(8),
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
                                  color: context.colors.textSecondary,
                                ),
                              ),
                              if (order.totalVolumeInfusedMl != null)
                                Text(
                                  'Infused: ${order.totalVolumeInfusedMl!.round()} mL (to last event)',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: context.colors.textSecondary,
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
                            color: context.colors.textMuted,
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
                                color: AppColors.tint(context.colors.info),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: AppColors.tintBorder(
                                    context.colors.info,
                                  ),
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
                                      Text(
                                        'CURRENT RUNNING RATE',
                                        style: TextStyle(
                                          fontSize: 9,
                                          fontWeight: FontWeight.bold,
                                          color: context.colors.infoStrong,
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
                                        color: AppColors.tint(
                                          context.colors.success,
                                        ),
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
                                        color: AppColors.tint(
                                          context.colors.warning,
                                        ),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: AppColors.tintBorder(
                                            context.colors.warning,
                                          ),
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            LucideIcons.shieldAlert,
                                            size: 12,
                                            color: context.colors.warning,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            'Safety Limits: ${minLimit ?? "0"} – ${maxLimit ?? "Max"}',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color:
                                                  context.colors.warningStrong,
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
                                Icon(
                                  LucideIcons.history,
                                  size: 13,
                                  color: context.colors.textMuted,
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
                                  backgroundColor: context.colors.success,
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
                                  backgroundColor: context.colors.success,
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
                                icon: const Icon(
                                  LucideIcons.playCircle,
                                  size: 14,
                                ),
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
                                  foregroundColor: context.colors.warning,
                                  side: BorderSide(
                                    color: context.colors.warning,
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
                                foregroundColor: context.colors.danger,
                                side: BorderSide(color: context.colors.danger),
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
                            if (widget.canModify) ...[
                              TextButton.icon(
                                icon: const Icon(
                                  LucideIcons.slidersHorizontal,
                                  size: 14,
                                ),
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
            Text(
              '24-Hour Timeline Ribbon:',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.bold,
                color: context.colors.textMuted,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '(Hover or tap for status)',
              style: TextStyle(fontSize: 10, color: Colors.grey.shade400),
            ),
            const Spacer(),
            // Compact Status Legend
            _buildRibbonLegendChip(context.colors.info, 'Active'),
            const SizedBox(width: 8),
            _buildRibbonLegendChip(context.colors.warning, 'Paused'),
            const SizedBox(width: 8),
            _buildRibbonLegendChip(context.colors.borderStrong, 'Inactive'),
            const SizedBox(width: 8),
            _buildRibbonLegendChip(context.colors.textMuted, 'Stopped'),
          ],
        ),
        const SizedBox(height: 5),
        Container(
          height: 26,
          decoration: BoxDecoration(
            color: const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: context.colors.borderStrong),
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
          style: TextStyle(
            fontSize: 9,
            color: context.colors.textMuted,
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
      segmentBg = context.colors.border;
      textColor = context.colors.textMuted;
      statusDesc =
          'Stopped / Discontinued at ${DateFormat('HH:mm').format(stopTime)}';
    }
    // 2. Inactive: Before order creation OR between when drug was added and first start
    else if (firstStartMar == null ||
        slotEnd.isBefore(firstStartMar.administeredTime!)) {
      segmentBg = context.colors.border;
      textColor = context.colors.textMuted;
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
          segmentBg = context.colors.border;
          textColor = context.colors.textMuted;
          statusDesc =
              'Stopped / Weaned at ${DateFormat('HH:mm').format(lastMar.administeredTime!)}';
        } else if (isPauseEvent) {
          // Paused interval
          segmentBg = isFutureHour
              ? AppColors.tint(context.colors.warning)
              : context.colors.warning;
          textColor = isFutureHour
              ? context.colors.warningStrong
              : Colors.white;
          final pauseTimeStr = DateFormat(
            'HH:mm',
          ).format(lastMar.administeredTime!);
          final reasonStr = lastMar.reasonNotGiven ?? lastMar.notes ?? 'Paused';
          statusDesc =
              'Paused / On Hold (Paused at $pauseTimeStr • $reasonStr)';
        } else {
          // Active interval: Rich continuous infusion information
          segmentBg = isFutureHour
              ? AppColors.tintBorder(context.colors.info)
              : context.colors.info;
          textColor = Colors.white;
          final currentRate =
              lastMar.doseGiven ??
              order.currentInfusionRate ??
              order.infusionRate ??
              order.schedule.infusionRate ??
              'Active rate';
          final targetStr =
              order.titrationTarget ?? order.schedule.titrationTarget ?? 'None';
          final carrier =
              (order.carrierFluid != null && order.carrierFluid!.isNotEmpty)
              ? ' in ${order.carrierFluid}'
              : '';
          final concentration = order.schedule.concentration != null
              ? ' (${order.schedule.concentration})'
              : '';
          statusDesc = isFutureHour
              ? 'Active (Scheduled Infusion @ $currentRate)'
              : 'Active Running: ${order.medicationName}$concentration$carrier @ $currentRate | Target: $targetStr';
        }
      } else {
        segmentBg = context.colors.border;
        textColor = context.colors.textMuted;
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
                ? BorderSide(color: context.colors.infoStrong, width: 2.5)
                : BorderSide.none,
            bottom: isCurrentHour
                ? BorderSide(color: context.colors.infoStrong, width: 2.5)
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
                  decoration: BoxDecoration(
                    color: context.colors.infoStrong,
                    shape: BoxShape.circle,
                  ),
                ),
              Text(
                '$hour',
                style: TextStyle(
                  fontSize: 8.5,
                  fontWeight: isCurrentHour ? FontWeight.w900 : FontWeight.w600,
                  color: isCurrentHour ? context.colors.infoStrong : textColor,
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
    final inactiveOrders = _endedOrders()
      ..sort(
        (a, b) => (b.discontinuedAt ?? b.stopAt ?? b.updatedAt).compareTo(
          a.discontinuedAt ?? a.stopAt ?? a.updatedAt,
        ),
      );

    if (inactiveOrders.isEmpty) {
      return _emptyLine(
        'No medicine has been stopped or completed in this encounter.',
      );
    }

    return ListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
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
            color: context.colors.card,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isAdjusted
                  ? AppColors.tintBorder(context.colors.warning)
                  : (isDiscontinued
                        ? AppColors.tintBorder(context.colors.danger)
                        : (isCompleted
                              ? const Color(0xFFBFDBFE)
                              : context.colors.borderStrong)),
            ),
            boxShadow: [
              BoxShadow(
                color: context.colors.textPrimary.withValues(alpha: 0.03),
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
                      ? AppColors.tint(context.colors.warning)
                      : (isDiscontinued
                            ? AppColors.tint(context.colors.danger)
                            : (isCompleted
                                  ? AppColors.tint(context.colors.info)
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
                          ? context.colors.warning
                          : (isDiscontinued
                                ? context.colors.danger
                                : (isCompleted
                                      ? context.colors.info
                                      : Colors.grey)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            // Wraps on a narrow sheet; the status goes with the name.
                            spacing: AppSpacing.sm,
                            runSpacing: AppSpacing.xxs,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                '${order.medicationName} ${order.dose} ${order.unit}',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                  color: context.colors.textPrimary,
                                ),
                              ),

                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: isAdjusted
                                      ? AppColors.tint(context.colors.warning)
                                      : context.colors.border,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  'v${order.version}',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: isAdjusted
                                        ? context.colors.warningStrong
                                        : context.colors.textSecondary,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: isAdjusted
                                      ? AppColors.tint(context.colors.warning)
                                      : (isDiscontinued
                                            ? const Color(0xFFFFE4E6)
                                            : (isCompleted
                                                  ? const Color(0xFFDBEAFE)
                                                  : context.colors.border)),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: isAdjusted
                                        ? AppColors.tintBorder(
                                            context.colors.warning,
                                          )
                                        : (isDiscontinued
                                              ? const Color(0xFFFDA4AF)
                                              : (isCompleted
                                                    ? AppColors.tintBorder(
                                                        context.colors.info,
                                                      )
                                                    : context
                                                          .colors
                                                          .borderStrong)),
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
                                        ? context.colors.warningStrong
                                        : (isDiscontinued
                                              ? context.colors.dangerStrong
                                              : (isCompleted
                                                    ? context.colors.infoStrong
                                                    : context
                                                          .colors
                                                          .textSecondary)),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Text(
                            'Route: ${order.route} | Frequency: ${order.frequency} | Type: ${order.scheduleType.displayName}',
                            style: TextStyle(
                              fontSize: 12,
                              color: context.colors.textMuted,
                            ),
                          ),
                        ],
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
                            iconColor: context.colors.success,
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
                                ? context.colors.warning
                                : (isDiscontinued
                                      ? context.colors.danger
                                      : context.colors.info),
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
                              iconColor: context.colors.info,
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
                            ? AppColors.tint(context.colors.warning)
                            : (isDiscontinued
                                  ? AppColors.tint(context.colors.danger)
                                  : context.colors.inset),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: isAdjusted
                              ? AppColors.tintBorder(context.colors.warning)
                              : (isDiscontinued
                                    ? AppColors.tintBorder(
                                        context.colors.danger,
                                      )
                                    : context.colors.border),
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
                                ? context.colors.warning
                                : (isDiscontinued
                                      ? context.colors.danger
                                      : context.colors.textMuted),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: RichText(
                              text: TextSpan(
                                style: TextStyle(
                                  fontSize: 12,
                                  color: context.colors.textSecondary,
                                ),
                                children: [
                                  TextSpan(
                                    text: isAdjusted
                                        ? 'Adjustment Reason: '
                                        : 'Reason for End: ',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: isAdjusted
                                          ? context.colors.warningStrong
                                          : (isDiscontinued
                                                ? context.colors.dangerStrong
                                                : context.colors.textPrimary),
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
                          color: AppColors.tint(context.colors.warning),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: AppColors.tintBorder(context.colors.warning),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  LucideIcons.gitCommit,
                                  size: 14,
                                  color: context.colors.warningStrong,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'What Changed in Version ${replacementOrder?.version ?? (order.version + 1)}:',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: context.colors.warningStrong,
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
                                      color: context.colors.warning,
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
                                          style: TextStyle(
                                            decoration:
                                                TextDecoration.lineThrough,
                                            color: context.colors.danger,
                                          ),
                                        ),
                                        const TextSpan(text: '→ '),
                                        TextSpan(
                                          text: '${e.value['to']}',
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: context.colors.success,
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
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: context.colors.textMuted,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                value,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: context.colors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Color _getStatusColor(AdministrationStatus status) {
    switch (status) {
      case AdministrationStatus.given:
        return context.colors.success;
      case AdministrationStatus.held:
        return context.colors.warning;
      case AdministrationStatus.missed:
        return context.colors.warningStrong;
      case AdministrationStatus.refused:
        return context.colors.danger;
      case AdministrationStatus.delayed:
        return context.colors.info;
      case AdministrationStatus.notAvailable:
        return context.colors.textMuted;
      case AdministrationStatus.enteredInError:
        return context.colors.textMuted;
      case AdministrationStatus.scheduled:
        return context.colors.info;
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
      case AdministrationStatus.enteredInError:
        return LucideIcons.eraser;
      case AdministrationStatus.scheduled:
        return LucideIcons.calendar;
    }
  }

  // ---------------------------------------------------------------------------
  // Action-Oriented Medication View
  // ---------------------------------------------------------------------------
  Widget _buildActionSlotsList(
    List<MedicationChartSlot> slots,
    String emptyMessage,
  ) {
    if (slots.isEmpty) return _emptyLine(emptyMessage);

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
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
                  ? AppColors.tintBorder(context.colors.danger)
                  : context.colors.borderStrong,
            ),
          ),
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: slot.isOverdue
                  ? AppColors.tint(context.colors.danger)
                  : AppColors.tint(context.colors.info),
              child: Icon(
                slot.isOverdue ? LucideIcons.alertTriangle : LucideIcons.clock,
                color: slot.isOverdue
                    ? context.colors.dangerStrong
                    : context.colors.infoStrong,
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
                if (slot.order.formulation != null)
                  Text(slot.order.formulation!),
                Text(
                  '${slot.order.dose} ${slot.order.unit} ${slot.order.route} • ${slot.order.frequency}',
                ),
                Text(
                  'Scheduled Target: ${DateFormat('HH:mm').format(slot.scheduledTime)} (${slot.shiftName} Shift)',
                  style: TextStyle(
                    color: slot.isOverdue
                        ? context.colors.dangerStrong
                        : context.colors.textSecondary,
                    fontWeight: slot.isOverdue
                        ? FontWeight.bold
                        : FontWeight.normal,
                    fontSize: 12,
                  ),
                ),

                // Under the details, not trailing: at a large text size on a
                // phone a trailing button took the whole width.
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: context.colors.success,
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(LucideIcons.syringe, size: 16),
                      label: const Text('Administer'),
                      onPressed: () => _openAdministerDialog(slot.order, slot),
                    ),
                  ),
                ),
              ],
            ),

            onTap: () => _showOccurrenceDetailsDialog(slot),
          ),
        );
      },
    );
  }

  Widget _buildPrnActionList(List<MedicationOrder> prnOrders) {
    if (prnOrders.isEmpty) return _emptyLine('No PRN medicines are ordered.');

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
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
                  ? context.colors.success
                  : context.colors.borderStrong,
            ),
          ),
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: avail.isAvailable
                  ? AppColors.tint(context.colors.success)
                  : context.colors.fill,
              child: Icon(
                LucideIcons.clockAlert,
                color: avail.isAvailable ? context.colors.success : Colors.grey,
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
                // The status and what is left wrap rather than overflow.
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xxs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: avail.isAvailable
                            ? AppColors.tint(context.colors.success)
                            : AppColors.tint(context.colors.warning),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: avail.isAvailable
                              ? context.colors.success
                              : context.colors.warning,
                        ),
                      ),
                      child: Text(
                        avail.isAvailable ? 'PRN AVAILABLE' : 'COOLDOWN ACTIVE',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: avail.isAvailable
                              ? context.colors.successStrong
                              : context.colors.warningStrong,
                        ),
                      ),
                    ),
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
                      style: TextStyle(
                        fontSize: 11,
                        color: context.colors.danger,
                      ),
                    ),
                  ),

                // Under the details, not trailing: at a large text size on a
                // phone a trailing button took the whole width.
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: avail.isAvailable
                            ? context.colors.success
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
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Occurrence Details Dialog Modal
  // ---------------------------------------------------------------------------
  /// A charted record of [order]'s [slotTime], in the details dialog.
  void _showChartedRecord(MedicationOrder order, DateTime slotTime, MedicationAdministrationRecord record) {
    _showOccurrenceDetailsDialog(MedicationChartSlot(
      order: order,
      occurrence: _findOrCreateOccurrence(order, slotTime),
      scheduledTime: slotTime,
      shiftName: MedicationSchedulerService.getShiftName(slotTime),
      administrationRecord: record,
      displayStatus: record.status,
    ));
  }

  void _showOccurrenceDetailsDialog(MedicationChartSlot slot) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(LucideIcons.pill, color: context.colors.success),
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
                      style: TextStyle(
                        fontSize: 13,
                        color: context.colors.textMuted,
                      ),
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
                  _buildDetailRow(
                    ctx,
                    'Notes',
                    slot.administrationRecord!.notes!,
                  ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
          if (slot.administrationRecord != null &&
              widget.canAdminister &&
              (slot.administrationRecord!.eventType == null ||
                  slot.administrationRecord!.eventType == BolusProgress.startEvent ||
                  slot.administrationRecord!.eventType == BolusProgress.completeEvent))
            OutlinedButton.icon(
              key: const Key('mar-record-amend'),
              icon: const Icon(LucideIcons.filePen, size: AppDimensions.iconSm),
              label: const Text('Amend'),
              onPressed: () async {
                Navigator.of(ctx).pop();
                final amended = await AmendDoseDialog.show(
                  context,
                  order: slot.order,
                  record: slot.administrationRecord!,
                  controller: _medController,
                );
                if (amended == true && mounted) {
                  AppToast.snackbar(
                    'Record Amended',
                    '${slot.order.medicationName}: the correction is kept on the record.',
                    backgroundColor: context.colors.successStrong,
                    colorText: Colors.white,
                  );
                }
              },
            ),
          if (slot.administrationRecord == null)
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: context.colors.success,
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
    // The pinned column grows with the text but never past 45% of the
    // screen: on a phone at a large text size it was wider than the screen,
    // with no room left for a single hour.
    final screen = MediaQuery.sizeOf(context).width;
    return _MarGridDimensions(
      regimenWidth: s(240).clamp(0.0, screen * 0.45),
      headerHeight: s(40),
      hourWidth: s(56),
      // A doctor's row is no taller than a nurse's: the changes are in a
      // menu on the row, not a line of links under it.
      nurseRowHeight: s(76),
      physicianRowHeight: s(76),
      prnRowHeight: s(76),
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

/// How long a STAT dose has been waiting, from when it was ordered: muted
/// for the first quarter hour, amber past 15 minutes, red past 30. It ticks
/// by itself, once a minute; the chart only rebuilds when its data changes.
class _StatWaiting extends StatefulWidget {
  final DateTime since;

  const _StatWaiting({super.key, required this.since});

  @override
  State<_StatWaiting> createState() => _StatWaitingState();
}

class _StatWaitingState extends State<_StatWaiting> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  /// "just now", "12 min", "1 h 05 min".
  static String waited(Duration d) {
    if (d.inMinutes < 1) return 'just now';
    if (d.inMinutes < 60) return '${d.inMinutes} min';
    return '${d.inHours} h ${(d.inMinutes % 60).toString().padLeft(2, '0')} min';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final d = DateTime.now().difference(widget.since);
    final late = d.inMinutes >= 30;
    final slow = d.inMinutes >= 15;
    final hue = late
        ? colors.danger
        : (slow ? colors.warningStrong : colors.textMuted);
    final ordered = DateFormat('HH:mm').format(widget.since);
    final text = d.inMinutes < 1
        ? 'Ordered $ordered, just now'
        : 'Ordered $ordered, waiting ${waited(d)}';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(LucideIcons.timer, size: AppDimensions.iconXs, color: hue),
        const SizedBox(width: AppSpacing.xs),
        Flexible(
          child: Text(
            text,
            style: context.text.caption.copyWith(
              color: hue,
              fontWeight: slow ? FontWeight.w700 : null,
            ),
          ),
        ),
      ],
    );
  }
}
