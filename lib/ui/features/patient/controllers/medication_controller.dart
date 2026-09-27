import 'dart:async';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import '../../../../data/models/clinical_plan_model.dart';
import '../../../../data/models/medication_models.dart';
import '../../../../data/models/staged_medication_change.dart';
import '../../../../data/services/auth_service.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../common/widgets/app_toast.dart';
import '../../../../data/services/database_service.dart';
import '../../../../data/models/allergen_catalog.dart';
import '../../../../data/models/patient_allergy.dart';
import '../../../../data/services/allergy_conflict_engine.dart';
import 'patient_controller.dart';
import '../../../../data/services/medication_scheduler_service.dart';
import '../../../../data/services/clinical_plan_templates.dart';
import '../../../../data/models/fluid_calculators.dart';
import '../../../../data/models/fluid_mar.dart';
import '../../../../data/models/fluid_record.dart';
import '../../../../data/models/transfusion.dart';
import '../../../../data/models/vital_entry.dart';
import '../../../../data/models/drug_product.dart';
import '../../../../data/models/prescription.dart';

/// Thrown by [MedicationController.recordAdministration] when a PRN dose
/// would exceed its configured interval/dose-count/cumulative-amount
/// safety limit and no override was supplied. The UI-visible reason for
/// the block is preserved in [reason] so a caller can prompt the clinician
/// for a mandatory override reason and resubmit with allowOverride: true.
class PrnLimitExceededException implements Exception {
  final String reason;
  PrnLimitExceededException(this.reason);
  @override
  String toString() => reason;
}

/// Thrown by [MedicationController.recordAdministration] when an administration
/// is attempted on a medication order that is currently ON HOLD without an explicit
/// clinical override justification.
class MedicationOnHoldException implements Exception {
  final String message;
  MedicationOnHoldException(this.message);
  @override
  String toString() => message;
}

/// Thrown when a drug about to be prescribed or given runs into an allergy
/// on the patient's record and nobody has said why to go ahead anyway
/// (docs/allergy-design.md). [fromServer] when the database refused it,
/// having checked the record itself.
class AllergyConflictException implements Exception {
  final String medicationName;
  final List<AllergyConflict> conflicts;
  final bool fromServer;
  AllergyConflictException(this.medicationName, this.conflicts, {this.fromServer = false});

  AllergyConflictTier? get worstTier => AllergyConflictEngine.worst(conflicts);

  bool get documentedAnaphylaxis => conflicts.any((c) => c.reactions.contains(AllergyReaction.anaphylaxis));

  String get message =>
      '$medicationName runs into the allergy record: '
      '${conflicts.map((c) => c.substance).join(', ')}.';

  @override
  String toString() => message;
}

/// Thrown when a dose is charted against a slot that already has one. A
/// second tap on a charted cell must not give the patient a second dose on
/// paper, decrement ward stock twice, or post a bolus to the balance twice.
class DuplicateAdministrationException implements Exception {
  final MedicationAdministrationRecord existing;
  DuplicateAdministrationException(this.existing);

  String get message {
    final at = existing.administeredTime ?? existing.createdAt;
    final hh = at.hour.toString().padLeft(2, '0');
    final mm = at.minute.toString().padLeft(2, '0');
    return 'This dose is already charted as ${existing.status.displayName} at $hh:$mm. '
        'Amend that record rather than charting it again.';
  }

  @override
  String toString() => message;
}

class MedicationController extends GetxController {
  final DatabaseService _db = Get.find<DatabaseService>();

  /// The patient's allergy record, read fresh at each check so an allergy
  /// added after the chart opened still counts; null while it has not
  /// loaded, when the check fetches it. The callback itself is null when
  /// this controller has no patient behind it, as in an unbound test.
  final PatientAllergyProfile? Function()? _allergyProfile;
  final AllergyCatalog Function() _allergyCatalog;

  MedicationController({
    PatientAllergyProfile? Function()? allergyProfile,
    AllergyCatalog Function()? allergyCatalog,
  })  : _allergyProfile = allergyProfile,
        _allergyCatalog = allergyCatalog ??
            (() => Get.isRegistered<PatientController>()
                ? Get.find<PatientController>().allergyCatalog
                : AllergyCatalog.seeded);

  static DrugUnderCheck drugOf(MedicationOrder order) => DrugUnderCheck(
        drugProductId: order.drugProductId,
        medicationName: order.medicationName,
        genericName: order.genericName,
      );

  /// Every allergy [order]'s drug runs into, against the record as loaded;
  /// empty when there is none to check. The form calls this as the drug is
  /// picked.
  List<AllergyConflict> allergyConflicts(MedicationOrder order) {
    final profile = _allergyProfile?.call();
    if (profile == null) return const [];
    return AllergyConflictEngine.check(
      catalog: _allergyCatalog(),
      allergies: profile.entries,
      drug: drugOf(order),
    );
  }

  /// [allergyConflicts], but never against a record that has not loaded:
  /// a cold chart fetches it first. A check skipped because the cache was
  /// empty is no check.
  Future<List<AllergyConflict>> checkAllergies(MedicationOrder order) async {
    final lookup = _allergyProfile;
    if (lookup == null) return const [];
    final entries = lookup()?.entries ?? await _db.getPatientAllergiesOnce(order.patientId);
    return AllergyConflictEngine.check(
      catalog: _allergyCatalog(),
      allergies: entries,
      drug: drugOf(order),
    );
  }

  /// Refuses an order that runs into the allergy record unless the
  /// prescriber has given a reason good enough for its tier. The form asks
  /// for that reason before it submits; this is the backstop for every
  /// other way an order reaches the database through this controller.
  Future<void> _guardAllergy(MedicationOrder order) async {
    final conflicts = await checkAllergies(order);
    if (AllergyConflictEngine.overrideProblem(conflicts, order.allergyOverrideReason) != null) {
      throw AllergyConflictException(order.medicationName, conflicts);
    }
  }

  /// Puts the prescriber's reason on the order's trail once the row exists.
  Future<void> _logAllergyOverride(
    String orderId,
    MedicationOrder order, {
    String? performedById,
    String? planId,
  }) async {
    final reason = (order.allergyOverrideReason ?? '').trim();
    if (reason.isEmpty) return;
    final conflicts = (await checkAllergies(order)).where((c) => c.tier != AllergyConflictTier.info);
    await _db.logMedicationOrderAction(
      MedicationOrderActionLog(
        id: '',
        medicationOrderId: orderId,
        medicationName: order.medicationName,
        actionType: MedicationOrderActionType.allergyOverride,
        performedById: performedById,
        performedAt: DateTime.now(),
        reason: reason,
        notes: conflicts.isEmpty
            ? 'Prescribed against the allergy record'
            : 'Allergy record: ${conflicts.map((c) => '${c.substance} (${c.tier.displayName.toLowerCase()})').join(', ')}',
        planId: planId,
      ),
    );
  }

  final RxList<MedicationOrder> orders = <MedicationOrder>[].obs;
  final RxList<MedicationAdministrationRecord> administrations =
      <MedicationAdministrationRecord>[].obs;
  final RxList<DoseOccurrence> occurrences = <DoseOccurrence>[].obs;
  // The encounter's fluid balance, for replacement doses worked out from
  // the losses charted.
  final RxList<FluidRecord> fluidRecords = <FluidRecord>[].obs;
  // The patient's transfusion observations, across encounters - a past
  // reaction shows on later blood orders.
  final RxList<TransfusionObservation> transfusionObservations = <TransfusionObservation>[].obs;
  final Rxn<MedicationChartProjection> chartProjection =
      Rxn<MedicationChartProjection>();

  final RxBool isLoading = false.obs;
  final RxString selectedShiftFilter = 'All'.obs; // All, Morning, Afternoon, Evening, DueNow, Upcoming, PRN, STAT, Continuous, History

  String? _boundEncounterId;

  /// The encounter whose orders and MAR this controller is streaming.
  String? get boundEncounterId => _boundEncounterId;
  String? _boundPatientId;
  bool _isScheduledBatch = false;
  final Set<String> _autoCompletingOrderIds = {};

  // Held explicitly so bindEncounter can tear them down before rebinding —
  // RxList.bindStream does NOT cancel a prior subscription on a second call,
  // and ever() workers are not auto-disposed either. Without this, switching
  // the bound encounter (e.g. navigating between patients while this
  // singleton controller survives) leaves the previous encounter's stream
  // still live and racing the new one into the same RxLists, and multiplies
  // the auto-completion workers on every rebind.
  StreamSubscription<List<MedicationOrder>>? _ordersSub;
  StreamSubscription<List<MedicationAdministrationRecord>>? _adminsSub;
  StreamSubscription<List<DoseOccurrence>>? _occurrencesSub;
  StreamSubscription<List<FluidRecord>>? _fluidSub;
  StreamSubscription<List<TransfusionObservation>>? _transfusionSub;
  Worker? _ordersWorker;
  Worker? _adminsWorker;
  Worker? _occurrencesWorker;

  String? _sessionPlanId;
  String? _sessionPlanTitle;
  String? get sessionPlanId => _sessionPlanId;
  String? get sessionPlanTitle => _sessionPlanTitle;
  String? get currentEncounterId => _boundEncounterId;
  String? get currentPatientId => _boundPatientId;

  /// In-memory queue of staged medication changes awaiting confirmation into a Clinical Plan.
  final RxList<StagedMedicationChange> stagedChanges = <StagedMedicationChange>[].obs;

  /// Ensures a single active Clinical Management Plan exists for the current user and session.
  /// Combines all start and adjust actions from the medication workspace into this plan.
  Future<String> ensureSessionPlanId({String? clinicianName}) async {
    if (_sessionPlanId != null && _sessionPlanId!.isNotEmpty) {
      return _sessionPlanId!;
    }

    final patientId = _boundPatientId;
    final encounterId = _boundEncounterId;
    if (patientId == null || encounterId == null) {
      return '';
    }

    final plan = await _db.ensureActivePlanForEncounter(
      patientId: patientId,
      encounterId: encounterId,
      clinicianName: clinicianName,
    );

    _sessionPlanId = plan.id;
    _sessionPlanTitle = plan.title;
    return plan.id;
  }

  /// Bind streams for a specific encounter with strict ID Tracking Guard.
  void bindEncounter({required String patientId, required String encounterId}) {
    if (_boundEncounterId == encounterId) return;

    _disposeBindings();

    _boundPatientId = patientId;
    _boundEncounterId = encounterId;
    _sessionPlanId = null;
    _sessionPlanTitle = null;
    stagedChanges.clear();
    isLoading.value = true;

    // Clear stale data from the previous encounter immediately — otherwise
    // the old encounter's orders/administrations remain visible (and
    // feed course-completion/PRN checks) until the new streams' first
    // emission arrives.
    orders.clear();
    administrations.clear();
    occurrences.clear();
    fluidRecords.clear();
    transfusionObservations.clear();
    chartProjection.value = null;

    // Subscribed manually (not via RxList.bindStream) so we get a real
    // StreamSubscription handle back to cancel on rebind/close — bindStream
    // stores its subscription in GetX's private internal bookkeeping, tied
    // to widget-observation lifecycle rather than this controller's.
    _ordersSub = _db.getMedicationOrdersForEncounterStream(encounterId).listen(orders.assignAll);
    _adminsSub = _db
        .getMedicationAdministrationsForEncounterStream(encounterId)
        .listen(administrations.assignAll);
    _occurrencesSub = _db.getDoseOccurrencesForEncounterStream(encounterId).listen(occurrences.assignAll);
    _fluidSub = _db.getFluidRecordsForEncounterStream(encounterId).listen(fluidRecords.assignAll);
    _transfusionSub = _db
        .getTransfusionObservationsForPatientStream(patientId)
        .listen(transfusionObservations.assignAll);

    // Batch update chart projection when any stream changes
    _ordersWorker = ever(orders, (_) => _scheduleProjectionUpdate());
    _adminsWorker = ever(administrations, (_) => _scheduleProjectionUpdate());
    _occurrencesWorker = ever(occurrences, (_) => _scheduleProjectionUpdate());

    _scheduleProjectionUpdate();
    isLoading.value = false;
  }

  void _disposeBindings() {
    _ordersSub?.cancel();
    _adminsSub?.cancel();
    _occurrencesSub?.cancel();
    _fluidSub?.cancel();
    _transfusionSub?.cancel();
    _ordersWorker?.dispose();
    _adminsWorker?.dispose();
    _occurrencesWorker?.dispose();
    _ordersSub = null;
    _adminsSub = null;
    _occurrencesSub = null;
    _fluidSub = null;
    _transfusionSub = null;
    _ordersWorker = null;
    _adminsWorker = null;
    _occurrencesWorker = null;
  }

  @override
  void onClose() {
    _disposeBindings();
    super.onClose();
  }

  /// Batch multi-collection stream updates using scheduleMicrotask
  void _scheduleProjectionUpdate() {
    if (!_isScheduledBatch) {
      _isScheduledBatch = true;
      scheduleMicrotask(() {
        _isScheduledBatch = false;
        _recalculateChartProjectionAndCourses();
      });
    }
  }

  void _recalculateChartProjectionAndCourses() {
    // Defensive guard: even with subscriptions properly cancelled on
    // rebind, never let an order belonging to a different encounter than
    // the currently-bound one drive auto-completion or the chart
    // projection — a queued microtask from just before a rebind must not
    // touch the newly-bound patient's data.
    final activeOrdersList = orders.where((o) => o.encounterId == _boundEncounterId).toList();
    final marList = administrations.where((m) => m.encounterId == _boundEncounterId).toList();
    final occList = occurrences.where((o) => o.encounterId == _boundEncounterId).toList();

    // Check for automatic course completions
    for (final order in activeOrdersList) {
      if (order.status == MedicationOrderStatus.active) {
        final isFinished = MedicationSchedulerService.checkAndCompleteOrderCourse(
          order,
          occList,
          marList,
        );
        if (isFinished) {
          _autoCompleteOrder(order);
        }
      }
    }

    final proj = MedicationSchedulerService.projectChart(
      orders: activeOrdersList,
      marRecords: marList,
      existingOccurrences: occList,
    );
    chartProjection.value = proj;

    _topUpDoseOccurrenceHorizons(activeOrdersList, occList);
  }

  // Guards against firing a duplicate top-up write for the same order while
  // one is already in flight — this runs on every chart recalculation (i.e.
  // every stream update), and the top-up's own save would otherwise
  // re-trigger this method via the occurrences stream before the first
  // write lands.
  final Set<String> _topUpInFlightOrderIds = {};

  /// Opportunistically extends any active order's dose-occurrence horizon
  /// that's running low, whenever this patient's medication chart is open.
  /// See [MedicationSchedulerService.topUpDoseOccurrences] for why this is
  /// needed and why it's safe to call on every recalculation.
  void _topUpDoseOccurrenceHorizons(
    List<MedicationOrder> activeOrdersList,
    List<DoseOccurrence> occList,
  ) {
    for (final order in activeOrdersList) {
      if (_topUpInFlightOrderIds.contains(order.id)) continue;
      final newOccurrences =
          MedicationSchedulerService.topUpDoseOccurrences(order, occList);
      if (newOccurrences.isEmpty) continue;

      _topUpInFlightOrderIds.add(order.id);
      _db.saveDoseOccurrences(newOccurrences).catchError((e) {
        debugPrint('Failed to extend dose occurrence horizon for order ${order.id}: $e');
      }).whenComplete(() => _topUpInFlightOrderIds.remove(order.id));
    }
  }

  /// Auto-completes a finished order's course. Guarded against duplicate
  /// concurrent writes (repeated stream emissions can re-trigger this for
  /// the same order before the first write lands), awaited so a failure is
  /// caught rather than silently dropped, and logged to the audit trail
  /// like every other status transition.
  Future<void> _autoCompleteOrder(MedicationOrder order) async {
    if (_autoCompletingOrderIds.contains(order.id)) return;
    _autoCompletingOrderIds.add(order.id);
    try {
      await _db.updateMedicationOrderStatus(
        order.id,
        MedicationOrderStatus.completed,
        clinicianName: 'System Engine',
        reason: 'Medication course reached endpoint automatically.',
      );
      await _db.logMedicationOrderAction(
        MedicationOrderActionLog(
          id: '',
          medicationOrderId: order.id,
          medicationName: order.medicationName,
          actionType: MedicationOrderActionType.autoComplete,
          performedAt: DateTime.now(),
          reason: 'Medication course reached endpoint automatically.',
        ),
      );
    } catch (e) {
      debugPrint('Failed to auto-complete medication order ${order.id}: $e');
    } finally {
      _autoCompletingOrderIds.remove(order.id);
    }
  }

  /// Evaluates PRN availability for a given PRN order.
  PrnAvailabilityResult checkPrnAvailability(MedicationOrder order) {
    return MedicationSchedulerService.isPrnAvailable(
      order,
      administrations.toList(),
      orders: orders.toList(),
    );
  }

  /// Physician Action: Prescribe a new medication order (START).
  Future<String> prescribeMedication(MedicationOrder order) async {
    await _guardAllergy(order);
    try {
      isLoading.value = true;

      // Ensure valid planId for Action Center integration (single plan for user & session)
      String planId = order.planId;
      if (planId.isEmpty) {
        planId = await ensureSessionPlanId();
      }

      final isContinuous = order.scheduleType == MedicationScheduleType.continuous ||
          order.schedule.kind == ScheduleKind.continuous;
      final orderWithPlan = isContinuous
          ? order.copyWith(
              planId: planId,
              status: MedicationOrderStatus.onHold,
              infusionState: order.infusionState ??
                  MedicationInfusionState(
                    status: 'paused',
                    pausedAtRate: order.schedule.infusionRate,
                  ),
            )
          : order.copyWith(planId: planId);
      final id = await _db.createMedicationOrder(orderWithPlan);

      // Pre-calculate initial occurrences for the new order
      final initialOccurrences = MedicationSchedulerService.calculateDoseOccurrences(
        orderWithPlan.copyWith(id: id),
      );
      if (initialOccurrences.isNotEmpty) {
        await _db.saveDoseOccurrences(initialOccurrences);
      }

      final activeUser = Get.isRegistered<AuthController>() ? Get.find<AuthController>().user.value : null;

      // Log ADD action
      await _db.logMedicationOrderAction(
        MedicationOrderActionLog(
          id: '',
          medicationOrderId: id,
          medicationName: order.medicationName,
          actionType: MedicationOrderActionType.add,
          performedById: activeUser?.uid,
          performedAt: DateTime.now(),
          reason: 'Initial prescription activated',
          planId: planId,
        ),
      );
      await _logAllergyOverride(id, order, performedById: activeUser?.uid, planId: planId);

      _showSnackbar(
        'Action Plan Synchronized',
        'ADD: ${order.medicationName} activated and linked to Action Center',
        backgroundColor: const Color(0xFF059669),
        colorText: Colors.white,
        duration: const Duration(seconds: 3),
      );

      return id;
    } catch (e) {
      _showSnackbar(
        'Prescription Failed',
        '${order.medicationName} was NOT started: $e',
        backgroundColor: const Color(0xFFDC2626),
        colorText: Colors.white,
        duration: const Duration(seconds: 6),
      );
      rethrow;
    } finally {
      isLoading.value = false;
    }
  }

  /// Physician Action: Hold medication order (HOLD).
  Future<void> holdMedicationOrder({
    required String orderId,
    required String clinicianName,
    String? clinicianId,
    String? reason,
    String? instructions,
  }) async {
    final order = orders.firstWhereOrNull((o) => o.id == orderId);
    final medName = order?.medicationName ?? 'Medication';

    try {
      // Ensure valid planId for Action Center integration (single plan for user & session)
      final planId = await ensureSessionPlanId();

      await _db.updateMedicationOrderStatus(
        orderId,
        MedicationOrderStatus.onHold,
        clinicianName: clinicianName,
        clinicianId: clinicianId,
        reason: reason ?? 'Placed on hold by clinician',
        planId: planId.isNotEmpty ? planId : null,
      );

      // Log HOLD action
      await _db.logMedicationOrderAction(
        MedicationOrderActionLog(
          id: '',
          medicationOrderId: orderId,
          medicationName: medName,
          actionType: MedicationOrderActionType.hold,
          performedById: clinicianId,
          performedAt: DateTime.now(),
          reason: reason ?? 'Placed on hold',
          notes: instructions,
          planId: planId.isNotEmpty ? planId : null,
        ),
      );

      _showSnackbar(
        'Action Plan Synchronized',
        'HOLD: $medName placed ON HOLD in Action Center',
        backgroundColor: const Color(0xFFD97706),
        colorText: Colors.white,
        duration: const Duration(seconds: 3),
      );
    } catch (e) {
      _showSnackbar(
        'Hold Failed',
        '$medName was NOT placed on hold: $e',
        backgroundColor: const Color(0xFFDC2626),
        colorText: Colors.white,
        duration: const Duration(seconds: 6),
      );
      rethrow;
    }
  }

  /// Physician Action: Resume medication order (RESUME).
  Future<void> resumeMedicationOrder({
    required String orderId,
    required String clinicianName,
    String? clinicianId,
    String? notes,
  }) async {
    final order = orders.firstWhereOrNull((o) => o.id == orderId);
    final medName = order?.medicationName ?? 'Medication';

    try {
      // Ensure valid planId for Action Center integration (single plan for user & session)
      final planId = await ensureSessionPlanId();

      await _db.updateMedicationOrderStatus(
        orderId,
        MedicationOrderStatus.active,
        clinicianName: clinicianName,
        clinicianId: clinicianId,
        reason: 'Resumed by clinician',
        planId: planId.isNotEmpty ? planId : null,
      );

      // Backfill past scheduled occurrences during hold duration to HELD with automated MAR
      if (order != null) {
        await _backfillHeldOccurrencesOnResume(
          orderId: orderId,
          order: order,
          patientId: order.patientId,
          encounterId: order.encounterId,
          clinicianId: clinicianId,
        );
      }

      // Log RESUME action
      await _db.logMedicationOrderAction(
        MedicationOrderActionLog(
          id: '',
          medicationOrderId: orderId,
          medicationName: medName,
          actionType: MedicationOrderActionType.resume,
          performedById: clinicianId,
          performedAt: DateTime.now(),
          reason: 'Order resumed',
          notes: notes,
          planId: planId.isNotEmpty ? planId : null,
        ),
      );

      _showSnackbar(
        'Action Plan Synchronized',
        'RESUME: $medName RESUMED in Action Center',
        backgroundColor: const Color(0xFF059669),
        colorText: Colors.white,
        duration: const Duration(seconds: 3),
      );
    } catch (e) {
      _showSnackbar(
        'Resume Failed',
        '$medName was NOT resumed: $e',
        backgroundColor: const Color(0xFFDC2626),
        colorText: Colors.white,
        duration: const Duration(seconds: 6),
      );
      rethrow;
    }
  }

  /// When resuming a held medication order, automatically mark all occurrences
  /// scheduled during the hold period up to [resumeTime] that have not yet been documented
  /// as Held, creating automated MAR records.
  Future<void> _backfillHeldOccurrencesOnResume({
    required String orderId,
    required MedicationOrder order,
    required String patientId,
    required String encounterId,
    String? clinicianId,
    DateTime? resumeTime,
  }) async {
    final now = resumeTime ?? DateTime.now();
    final pastOccurrences = occurrences.where((o) =>
        o.medicationOrderId == orderId &&
        !o.scheduledDateTime.isAfter(now) &&
        (o.status == DoseOccurrenceStatus.scheduled || o.status == DoseOccurrenceStatus.due)
    ).toList();

    final List<DoseOccurrence> updatedOccs = [];
    for (final occ in pastOccurrences) {
      final existingMar = administrations.firstWhereOrNull((m) =>
          m.medicationOrderId == orderId &&
          (m.doseOccurrenceId == occ.id ||
              (m.scheduledTime != null &&
                  m.scheduledTime!.difference(occ.scheduledDateTime).abs().inMinutes < 5)));

      if (existingMar == null) {
        final autoMar = MedicationAdministrationRecord(
          id: '',
          medicationOrderId: orderId,
          doseOccurrenceId: occ.id,
          patientId: patientId,
          encounterId: encounterId,
          scheduledTime: occ.scheduledDateTime,
          administeredTime: occ.scheduledDateTime,
          administeredById: clinicianId,
          doseGiven: '0',
          administeredDoseUnit: order.unit,
          routeUsed: order.route,
          status: AdministrationStatus.held,
          reasonNotGiven: 'Medication was on hold by clinician',
          notes: 'Automatically documented as held upon order resumption.',
          createdAt: now,
        );
        try {
          await _db.recordMedicationAdministration(autoMar);
        } catch (_) {}
        updatedOccs.add(occ.copyWith(status: DoseOccurrenceStatus.held));
      } else if (existingMar.status == AdministrationStatus.scheduled) {
        updatedOccs.add(occ.copyWith(status: DoseOccurrenceStatus.held));
      }
    }

    if (updatedOccs.isNotEmpty) {
      try {
        await _db.saveDoseOccurrences(updatedOccs);
      } catch (_) {}
    }
  }

  /// Physician Action: Stop medication order (STOP).
  Future<void> discontinueMedicationOrder({
    required String orderId,
    required String clinicianName,
    String? clinicianId,
    String? reason,
  }) async {
    final order = orders.firstWhereOrNull((o) => o.id == orderId);
    final medName = order?.medicationName ?? 'Medication';

    try {
      // Ensure valid planId for Action Center integration (single plan for user & session)
      final planId = await ensureSessionPlanId();

      await _db.updateMedicationOrderStatus(
        orderId,
        MedicationOrderStatus.discontinued,
        clinicianName: clinicianName,
        clinicianId: clinicianId,
        reason: reason ?? 'Discontinued by clinician',
        planId: planId.isNotEmpty ? planId : null,
      );

      // Cancel future scheduled occurrences
      final now = DateTime.now();
      final futureOccs = occurrences.where((o) =>
          o.medicationOrderId == orderId &&
          o.scheduledDateTime.isAfter(now) &&
          o.status == DoseOccurrenceStatus.scheduled).toList();

      if (futureOccs.isNotEmpty) {
        final updatedOccs = futureOccs
            .map((o) => o.copyWith(status: DoseOccurrenceStatus.cancelled))
            .toList();
        await _db.saveDoseOccurrences(updatedOccs);
      }

      // Log STOP action
      await _db.logMedicationOrderAction(
        MedicationOrderActionLog(
          id: '',
          medicationOrderId: orderId,
          medicationName: medName,
          actionType: MedicationOrderActionType.stop,
          performedById: clinicianId,
          performedAt: DateTime.now(),
          reason: reason ?? 'Discontinued',
          planId: planId.isNotEmpty ? planId : null,
        ),
      );

      _showSnackbar(
        'Action Plan Synchronized',
        'STOP: $medName STOPPED in Action Center',
        backgroundColor: const Color(0xFFDC2626),
        colorText: Colors.white,
        duration: const Duration(seconds: 3),
      );
    } catch (e) {
      _showSnackbar(
        'Stop Failed',
        '$medName was NOT stopped: $e',
        backgroundColor: const Color(0xFFDC2626),
        colorText: Colors.white,
        duration: const Duration(seconds: 6),
      );
      rethrow;
    }
  }

  /// Physician Action: Modify medication regimen (ADJUST).
  /// Preserves historical prescriptions while effective date updates future schedule.
  ///
  /// Discontinuing the original order, cancelling its future occurrences,
  /// creating the new version, seeding its occurrences, and writing the
  /// audit log entry all happen in one Firestore batch (see
  /// [DatabaseService.modifyMedicationOrderAtomic]) — a mid-sequence
  /// failure can never leave the patient with no active order for the drug.
  Future<String> modifyRegimen({
    required String originalOrderId,
    required MedicationOrder newOrder,
    required DateTime effectiveDate,
    Map<String, Map<String, String>>? changes,
    String? adjustmentReason,
  }) async {
    await _guardAllergy(newOrder);
    try {
      final origOrder = orders.firstWhereOrNull((o) => o.id == originalOrderId);
      final medName = origOrder?.medicationName ?? newOrder.medicationName;
      final computedChanges = changes ?? origOrder?.computeDiff(newOrder);
      final reason = adjustmentReason ?? 'Modified to version ${newOrder.version}: ${newOrder.formattedRegimen}';

      // Ensure valid planId for Action Center integration (single plan for user & session)
      String planId = newOrder.planId;
      if (planId.isEmpty) {
        planId = await ensureSessionPlanId();
      }
      final orderWithPlan = newOrder.copyWith(planId: planId);

      final newId = await _db.modifyMedicationOrderAtomic(
        originalOrderId: originalOrderId,
        newOrder: orderWithPlan,
        effectiveDate: effectiveDate,
        adjustmentReason: reason,
        changes: computedChanges,
      );
      final activeUser = Get.isRegistered<AuthController>() ? Get.find<AuthController>().user.value : null;
      await _logAllergyOverride(newId, newOrder, performedById: activeUser?.uid, planId: planId);

      _showSnackbar(
        'Action Plan Synchronized',
        'ADJUST: $medName regimen MODIFIED (v${newOrder.version}) in Action Center',
        backgroundColor: const Color(0xFF2563EB),
        colorText: Colors.white,
        duration: const Duration(seconds: 3),
      );

      return newId;
    } catch (e) {
      _showSnackbar(
        'Regimen Adjustment Failed',
        'The change was NOT saved: $e',
        backgroundColor: const Color(0xFFDC2626),
        colorText: Colors.white,
        duration: const Duration(seconds: 6),
      );
      rethrow;
    }
  }


  /// Nursing Action: Record administration event in MAR and update corresponding DoseOccurrence.
  ///
  /// For PRN orders, re-checks [MedicationSchedulerService.isPrnAvailable]
  /// against live administration history at commit time — not just the
  /// value the UI button was gated on at build time, which can be stale by
  /// the time the nurse submits. If the dose would exceed the configured
  /// interval/dose-count/cumulative-amount limit, this throws
  /// [PrnLimitExceededException] unless [overridePrnLimit] is true, in which
  /// case a non-empty [overrideReason] is required and is both appended to
  /// the MAR record's notes and written to the audit trail.
  Future<String> recordAdministration({
    required String medicationOrderId,
    String? doseOccurrenceId,
    required String patientId,
    required String encounterId,
    DateTime? scheduledTime,
    DateTime? administeredTime,
    String? administeredBy,
    String? administeredById,
    String? witness,
    String? witnessId,
    required String doseGiven,
    String? administeredDoseUnit,
    required String routeUsed,
    required AdministrationStatus status,
    String? reasonNotGiven,
    String? notes,
    bool overridePrnLimit = false,
    String? overrideReason,
    bool overrideHold = false,
    String? overrideHoldReason,
    bool overrideAllergy = false,
    String? overrideAllergyReason,
    String? eventType,
    double? volumeMl,
    String? lotNumber,
  }) async {
    var targetOrder = orders.firstWhereOrNull((o) => o.id == medicationOrderId);
    if (targetOrder == null && status.countsAsAdministered) {
      // The bound list is empty for a moment after a rebind, and every
      // safety check below reads the order. A check that is skipped because
      // the cache is cold is no check: fetch the order, and refuse the dose
      // if it cannot be found.
      final fresh = await _db.getMedicationOrdersForEncounterOnce(encounterId);
      targetOrder = fresh.firstWhereOrNull((o) => o.id == medicationOrderId);
      if (targetOrder == null) {
        throw StateError(
          'The order for this dose could not be loaded, so it was not charted. '
          'Reload the chart and try again.',
        );
      }
    }
    final actualTime = administeredTime ?? DateTime.now();
    final activeUser = Get.isRegistered<AuthController>() ? Get.find<AuthController>().user.value : null;
    final effectiveAdministeredById = administeredById ?? activeUser?.uid;

    String? effectiveNotes = notes;
    final effectiveOverrideReason = (overrideHoldReason != null && overrideHoldReason.trim().isNotEmpty)
        ? overrideHoldReason.trim()
        : overrideReason?.trim();

    // Guard: Medication order is currently on hold
    if (targetOrder != null &&
        targetOrder.isOnHold &&
        status.countsAsAdministered) {
      if (!overrideHold) {
        throw MedicationOnHoldException(
          'Medication "${targetOrder.medicationName}" is currently ON HOLD. Routine administration is suspended.',
        );
      }
      if (effectiveOverrideReason == null || effectiveOverrideReason.isEmpty) {
        throw ArgumentError('overrideReason is required when overrideHold is true.');
      }
      effectiveNotes = [
        'HOLD OVERRIDDEN ($effectiveOverrideReason)',
        if (effectiveNotes != null && effectiveNotes.isNotEmpty) effectiveNotes,
      ].join(' • ');
      await _db.logMedicationOrderAction(
        MedicationOrderActionLog(
          id: '',
          medicationOrderId: medicationOrderId,
          medicationName: targetOrder.medicationName,
          actionType: MedicationOrderActionType.holdOverride,
          performedById: effectiveAdministeredById,
          performedAt: DateTime.now(),
          reason: effectiveOverrideReason,
          notes: 'Administered while order status was onHold',
        ),
      );
    }

    // Guard: the drug matches the patient's allergy record. The prescriber
    // may have overridden it; the nurse giving the dose still has to know,
    // and say so.
    if (targetOrder != null && status.countsAsAdministered) {
      // An intolerance is shown, not asked about.
      final matches = (await checkAllergies(targetOrder))
          .where((c) => c.tier != AllergyConflictTier.info)
          .toList();
      if (matches.isNotEmpty) {
        if (!overrideAllergy) {
          throw AllergyConflictException(targetOrder.medicationName, matches);
        }
        final allergyReason = (overrideAllergyReason ?? '').trim();
        if (allergyReason.isEmpty) {
          throw ArgumentError('overrideAllergyReason is required when overrideAllergy is true.');
        }
        effectiveNotes = [
          'ALLERGY OVERRIDDEN (${matches.map((c) => c.substance).join(', ')}): $allergyReason',
          if (effectiveNotes != null && effectiveNotes.isNotEmpty) effectiveNotes,
        ].join(' • ');
        await _db.logMedicationOrderAction(
          MedicationOrderActionLog(
            id: '',
            medicationOrderId: medicationOrderId,
            medicationName: targetOrder.medicationName,
            actionType: MedicationOrderActionType.allergyOverride,
            performedById: effectiveAdministeredById,
            performedAt: DateTime.now(),
            reason: allergyReason,
            notes: 'Administered although the allergy record matches: '
                '${matches.map((c) => '${c.substance} (${c.tier.displayName.toLowerCase()})').join(', ')}',
          ),
        );
      }
    }

    if (targetOrder != null &&
        targetOrder.scheduleType == MedicationScheduleType.prn &&
        status.countsAsAdministered) {
      final avail = MedicationSchedulerService.isPrnAvailable(
        targetOrder,
        administrations.toList(),
        orders: orders.toList(),
      );
      if (!avail.isAvailable) {
        if (!overridePrnLimit) {
          throw PrnLimitExceededException(avail.reason ?? 'PRN safety limit exceeded.');
        }
        if (overrideReason == null || overrideReason.trim().isEmpty) {
          throw ArgumentError('overrideReason is required when overridePrnLimit is true.');
        }
        effectiveNotes = [
          'PRN LIMIT OVERRIDDEN (${avail.reason ?? 'limit exceeded'}): ${overrideReason.trim()}',
          if (notes != null && notes.isNotEmpty) notes,
        ].join(' • ');
        await _db.logMedicationOrderAction(
          MedicationOrderActionLog(
            id: '',
            medicationOrderId: medicationOrderId,
            medicationName: targetOrder.medicationName,
            actionType: MedicationOrderActionType.prnOverride,
            performedById: effectiveAdministeredById,
            performedAt: DateTime.now(),
            reason: overrideReason.trim(),
            notes: avail.reason,
          ),
        );
      }
    }

    // Resolve matching DoseOccurrence from occurrences list if available
    DoseOccurrence? matchedOcc;
    if (doseOccurrenceId != null && doseOccurrenceId.isNotEmpty) {
      matchedOcc = occurrences.firstWhereOrNull((o) =>
          o.id == doseOccurrenceId ||
          MedicationSchedulerService.generateOccurrenceId(
                o.medicationOrderId,
                o.scheduledDateTime,
              ) ==
              doseOccurrenceId);
    }
    if (matchedOcc == null && scheduledTime != null) {
      matchedOcc = occurrences.firstWhereOrNull((o) =>
          o.medicationOrderId == medicationOrderId &&
          o.scheduledDateTime.difference(scheduledTime).abs().inMinutes < 5);
    }

    // Guard: this slot is already charted. A PRN or infusion event has no
    // slot and is not affected; a scheduled dose is one record per slot.
    if (status.countsAsAdministered) {
      final slotOccurrenceIds = <String>{
        if (matchedOcc != null) matchedOcc.id,
        if (doseOccurrenceId != null && doseOccurrenceId.isNotEmpty) doseOccurrenceId,
      };
      final already = administrations.firstWhereOrNull((m) {
        if (m.medicationOrderId != medicationOrderId || !m.status.countsAsAdministered) return false;
        if (m.doseOccurrenceId != null && slotOccurrenceIds.contains(m.doseOccurrenceId)) return true;
        final slot = scheduledTime ?? matchedOcc?.scheduledDateTime;
        return slot != null &&
            m.scheduledTime != null &&
            m.scheduledTime!.difference(slot).abs() < const Duration(minutes: 30);
      });
      if (already != null) throw DuplicateAdministrationException(already);
      if (matchedOcc != null && matchedOcc.status == DoseOccurrenceStatus.administered) {
        final byOccurrence = administrations.firstWhereOrNull(
          (m) => m.status.countsAsAdministered && m.doseOccurrenceId == matchedOcc!.id,
        );
        if (byOccurrence != null) throw DuplicateAdministrationException(byOccurrence);
      }
    }

    final isDoseOccUuid = doseOccurrenceId != null &&
        RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
            .hasMatch(doseOccurrenceId);
    final effectiveDoseOccurrenceId = matchedOcc != null &&
            RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
                .hasMatch(matchedOcc.id)
        ? matchedOcc.id
        : (isDoseOccUuid ? doseOccurrenceId : null);

    final record = MedicationAdministrationRecord(
      id: '',
      medicationOrderId: medicationOrderId,
      doseOccurrenceId: effectiveDoseOccurrenceId,
      medicationName: targetOrder?.medicationName,
      patientId: patientId,
      encounterId: encounterId,
      scheduledTime: scheduledTime,
      administeredTime: actualTime,
      administeredById: effectiveAdministeredById,
      witnessId: witnessId,
      doseGiven: doseGiven,
      administeredDoseUnit: administeredDoseUnit ?? targetOrder?.unit,
      routeUsed: routeUsed,
      status: status,
      reasonNotGiven: reasonNotGiven,
      notes: effectiveNotes,
      createdAt: DateTime.now(),
      eventType: eventType,
      volumeMl: volumeMl,
      lotNumber: lotNumber != null && lotNumber.trim().isNotEmpty ? lotNumber.trim() : null,
    );

    final adminId = await _db.recordMedicationAdministration(record);

    // Update DoseOccurrence if matched
    if (matchedOcc != null) {
      DoseOccurrenceStatus occStatus = DoseOccurrenceStatus.administered;
      if (status == AdministrationStatus.held) {
        occStatus = DoseOccurrenceStatus.held;
      } else if (status == AdministrationStatus.refused) {
        occStatus = DoseOccurrenceStatus.refused;
      } else if (status == AdministrationStatus.missed || status == AdministrationStatus.notAvailable) {
        occStatus = DoseOccurrenceStatus.notGiven;
      }

      final updatedOcc = matchedOcc.copyWith(
        status: occStatus,
        administrationEventId: adminId,
      );
      await _db.saveDoseOccurrences([updatedOcc]);
    }

    // A dose given on the ward comes off the ward's own shelf
    // (20260915100000). It warns on a shortfall but never blocks the dose:
    // the administration above already stands, and an inventory number is
    // not a reason to undo a clinically needed dose.
    if (status.countsAsAdministered && targetOrder != null) {
      await _takeDoseOffWardStock(
        order: targetOrder,
        adminId: adminId,
        doseGiven: doseGiven,
        encounterId: encounterId,
        witnessId: witnessId,
      );
    }

    _scheduleProjectionUpdate();
    return adminId;
  }

  /// Takes one administered dose off the ward's stock: the encounter's
  /// ward, whole dispensing units (rounded up), first to expire first.
  /// Skipped quietly when the dose can't be counted in dispensing units
  /// (no formulary product, or a strength that doesn't convert) or the
  /// patient is not on a ward — OPD and ER doses have no ward shelf. A
  /// shortfall warns the nurse, who can still chart the dose and raise a
  /// requisition; the ledger is never allowed to go negative.
  Future<void> _takeDoseOffWardStock({
    required MedicationOrder order,
    required String adminId,
    required String doseGiven,
    required String encounterId,
    String? witnessId,
  }) async {
    final productId = order.drugProductId;
    if (productId == null || productId.isEmpty) return;
    final dose = double.tryParse(doseGiven.trim());
    if (dose == null || dose <= 0) return;

    List<DrugProduct> products;
    try {
      products = await _db.getDrugProductsStream().first;
    } catch (_) {
      return; // No formulary to count the dose in; nothing to take off.
    }
    DrugProduct? product;
    for (final p in products) {
      if (p.id == productId) product = p;
    }
    if (product == null) return;
    final units = PrescriptionQuantity.unitsPerDose(dose, order.unit, product);
    if (units == null || units <= 0) return;

    try {
      await _db.administerMedicationStock(
        encounterId: encounterId,
        drugProductId: productId,
        units: (units - 1e-9).ceilToDouble(),
        referenceId: adminId,
        witnessId: witnessId,
      );
    } on StateError catch (e) {
      // Not being on a ward is the normal case off the inpatient side.
      if (e.message.contains('not on a ward')) return;
      _showSnackbar(
        'Ward Stock Not Updated',
        '${order.medicationName}: ${e.message}',
        backgroundColor: const Color(0xFFD97706),
        duration: const Duration(seconds: 6),
      );
    }
  }

  /// Nursing Action: Amend finalized administration record with audited trail.
  Future<void> amendAdministration({
    required String adminId,
    required String newStatus,
    required String reason,
    String? clinicianName,
    String? clinicianId,
  }) async {
    final activeUser = Get.isRegistered<AuthController>() ? Get.find<AuthController>().user.value : null;
    await _db.amendMedicationAdministration(
      adminId,
      newStatus: newStatus,
      reason: reason,
      clinicianName: clinicianName ?? activeUser?.name,
      clinicianId: clinicianId ?? activeUser?.uid,
    );
  }

  /// Bedside Nursing Action: Record continuous infusion lifecycle event (Start, Titrate, Bag Change, Pause, Resume, Stop).
  /// Bedside Nursing Action: Record continuous infusion lifecycle event.
  ///
  /// Enforces the infusion as a real state machine rather than letting any
  /// action silently reactivate or misrepresent the order's status:
  /// - titrate/changeBag are rejected unless the order is currently active
  ///   (they must never reactivate an order a physician placed on hold or
  ///   discontinued).
  /// - resume is rejected unless the order is currently on hold.
  /// - pause moves the order to onHold (not left dangling as "active" while
  ///   physically not running) and preserves the rate it was running at in
  ///   [MedicationOrder.pausedAtRate] — [MedicationOrder.currentInfusionRate]
  ///   is cleared, since it means "currently running at this rate".
  /// - stop clears currentInfusionRate entirely rather than leaving a stale
  ///   rate that would still render as "live".
  /// Every action type writes a [MedicationOrderActionLog] entry, not just
  /// stop — a titration from 5 to 20 units/hr must be audit-visible, not
  /// only present as MAR free text.
  Future<String> recordContinuousInfusionAction({
    required String medicationOrderId,
    required String patientId,
    required String encounterId,
    required String actionType, // 'start', 'titrate', 'changeBag', 'pause', 'resume', 'stop'
    required String rate,
    String? administeredBy,
    String? administeredById,
    String? witness,
    String? witnessId,
    String? lineSite,
    String? pumpChannel,
    String? rationale,
    String? vitalTrigger,
    double? bagVolumeMl,
    String? fluidLot,
    DateTime? actionTime,
    String? notes,
  }) async {
    final targetOrder = orders.firstWhereOrNull((o) => o.id == medicationOrderId);
    if (targetOrder == null) {
      throw StateError('Medication order $medicationOrderId not found — cannot record infusion action.');
    }
    final eventTime = actionTime ?? DateTime.now();
    final activeUser = Get.isRegistered<AuthController>() ? Get.find<AuthController>().user.value : null;
    final effectiveAdministeredById = administeredById ?? activeUser?.uid;

    if (actionType == 'changeBag' && targetOrder.status == MedicationOrderStatus.discontinued) {
      throw StateError('Cannot changeBag — this infusion order is discontinued.');
    }
    if (actionType == 'resume' && targetOrder.status != MedicationOrderStatus.onHold) {
      throw StateError('Cannot resume — this infusion order is not currently on hold.');
    }
    if (actionType == 'start' && targetOrder.status == MedicationOrderStatus.active && targetOrder.currentInfusionStatus == 'running') {
      throw StateError('Cannot start — this infusion is already running.');
    }

    AdministrationStatus adminStatus = AdministrationStatus.given;
    if (actionType == 'pause') {
      adminStatus = AdministrationStatus.held;
    } else if (actionType == 'stop') {
      adminStatus = AdministrationStatus.given;
    }

    final fullNotes = [
      if (rationale != null && rationale.isNotEmpty) 'Rationale: $rationale',
      if (vitalTrigger != null && vitalTrigger.isNotEmpty) 'Trigger: $vitalTrigger',
      if (lineSite != null && lineSite.isNotEmpty) 'Line: $lineSite',
      if (pumpChannel != null && pumpChannel.isNotEmpty) 'Device: $pumpChannel',
      if (bagVolumeMl != null) 'Bag Vol: ${bagVolumeMl.toInt()}mL',
      if (fluidLot != null && fluidLot.isNotEmpty) 'Lot: $fluidLot',
      if (notes != null && notes.isNotEmpty) notes,
    ].join(' • ');

    final record = MedicationAdministrationRecord(
      id: '',
      medicationOrderId: medicationOrderId,
      medicationName: targetOrder.medicationName,
      patientId: patientId,
      encounterId: encounterId,
      scheduledTime: eventTime,
      administeredTime: eventTime,
      administeredById: effectiveAdministeredById,
      witnessId: witnessId,
      doseGiven: 'Infusion @ $rate ($actionType)',
      administeredDoseUnit: targetOrder.dosingUnit ?? targetOrder.unit,
      routeUsed: targetOrder.route,
      status: adminStatus,
      reasonNotGiven: actionType == 'pause' ? (rationale ?? 'Infusion paused') : null,
      notes: fullNotes,
      createdAt: DateTime.now(),
      eventType: actionType == 'changeBag' ? 'bagChange' : actionType,
      bagVolumeMl: bagVolumeMl,
      lotNumber: (fluidLot != null && fluidLot.isNotEmpty) ? fluidLot : null,
      lineSite: (lineSite != null && lineSite.isNotEmpty) ? lineSite : null,
      device: (pumpChannel != null && pumpChannel.isNotEmpty) ? pumpChannel : null,
    );

    // The order's next state. recordInfusionEvent writes it together with
    // the MAR record and the trail entry, in one transaction.
    String statusStr = targetOrder.currentInfusionStatus ?? 'running';
    MedicationOrderStatus orderStatus = targetOrder.status;
    String? nextCurrentInfusionRate = rate;
    String? nextPausedAtRate = targetOrder.pausedAtRate;

    MedicationOrderActionType logType;
    String logReason;

    switch (actionType) {
      case 'start':
      case 'resume':
      case 'changeBag':
        statusStr = 'running';
        orderStatus = MedicationOrderStatus.active;
        nextPausedAtRate = null;
        nextCurrentInfusionRate = rate;
        logType = actionType == 'start'
            ? MedicationOrderActionType.start
            : (actionType == 'resume' ? MedicationOrderActionType.resume : MedicationOrderActionType.adjust);
        logReason = switch (actionType) {
          'start' => 'Continuous infusion started @ $rate',
          'resume' => 'Continuous infusion resumed @ $rate',
          'changeBag' => 'Infusion bag changed, running @ $rate',
          _ => 'Infusion rate titrated to $rate',
        };
        break;
      case 'titrate':
        if (targetOrder.status == MedicationOrderStatus.onHold ||
            targetOrder.currentInfusionStatus == 'paused') {
          // If paused, keep it paused with the updated rate
          statusStr = 'paused';
          orderStatus = MedicationOrderStatus.onHold;
          nextCurrentInfusionRate = null;
          nextPausedAtRate = rate;
          logType = MedicationOrderActionType.adjust;
          logReason = rationale != null && rationale.isNotEmpty
              ? 'Infusion rate adjusted to $rate while paused: $rationale'
              : 'Infusion rate adjusted to $rate (remains paused)';
        } else {
          // If running, stop current segment & start new running rate
          statusStr = 'running';
          orderStatus = MedicationOrderStatus.active;
          nextPausedAtRate = null;
          nextCurrentInfusionRate = rate;
          logType = MedicationOrderActionType.adjust;
          logReason = rationale != null && rationale.isNotEmpty
              ? 'Infusion rate titrated to $rate: $rationale'
              : 'Infusion rate titrated to $rate';
        }
        break;
      case 'pause':
        statusStr = 'paused';
        orderStatus = MedicationOrderStatus.onHold;
        nextCurrentInfusionRate = null; // not running — must not read as a live rate
        nextPausedAtRate = rate;
        logType = MedicationOrderActionType.hold;
        logReason = rationale ?? 'Continuous infusion paused';
        break;
      case 'stop':
        statusStr = 'stopped';
        orderStatus = MedicationOrderStatus.discontinued;
        nextCurrentInfusionRate = null;
        nextPausedAtRate = null;
        logType = MedicationOrderActionType.stop;
        logReason = (rationale != null && rationale.isNotEmpty) ? rationale : 'Continuous infusion stopped / weaned';
        break;
      default:
        logType = MedicationOrderActionType.adjust;
        logReason = 'Infusion event: $actionType @ $rate';
    }

    // Re-checked immediately before writing (not just against the possibly-
    // stale in-memory `targetOrder` above) — a narrow field-level update
    // instead of a whole-document overwrite, so this can't clobber
    // unrelated fields or silently apply over a status another clinician
    // changed in the meantime.
    final requiredStatuses = switch (actionType) {
      'changeBag' => [MedicationOrderStatus.active],
      'titrate' => [MedicationOrderStatus.active, MedicationOrderStatus.onHold],
      'resume' => [MedicationOrderStatus.onHold],
      'start' => [MedicationOrderStatus.onHold, MedicationOrderStatus.active],
      _ => <MedicationOrderStatus>[],
    };

    // The running rate as a volume, so the database can count what is
    // infused; null for a rate it can't convert (e.g. mcg/kg/min).
    final nextRateMlPerHr = statusStr == 'running'
        ? MedicationInfusionState.mlPerHour(
            nextCurrentInfusionRate,
            dose: targetOrder.dose,
            unit: targetOrder.unit,
            carrierFluid: targetOrder.carrierFluid,
            concentration: targetOrder.concentration,
          )
        : null;

    // A new bag goes up at the start and at each bag change - its volume, so
    // the MAR can show what is left: as charted, else the order's volume in
    // mL, else its carrier bag's.
    final newBag = actionType == 'start' || actionType == 'changeBag';
    final bagVolume = newBag
        ? (bagVolumeMl ?? _orderBagVolumeMl(targetOrder))
        : null;

    final adminId = await _db.recordInfusionEvent(
      administration: record.copyWith(rateMlPerHr: nextRateMlPerHr),
      actionLog: MedicationOrderActionLog(
        id: '',
        medicationOrderId: medicationOrderId,
        medicationName: targetOrder.medicationName,
        actionType: logType,
        performedById: effectiveAdministeredById,
        performedAt: eventTime,
        reason: logReason,
      ),
      eventTime: eventTime,
      requiredCurrentStatuses: requiredStatuses,
      nextStatus: orderStatus,
      nextState: MedicationInfusionState(
        currentRate: nextCurrentInfusionRate,
        status: statusStr,
        pausedAtRate: nextPausedAtRate,
        rateMlPerHr: nextRateMlPerHr,
        bagVolumeMl: bagVolume,
      ),
      newBag: newBag,
      stop: actionType == 'stop',
      discontinuedBy: activeUser?.name ?? 'Nurse',
      discontinuedById: effectiveAdministeredById,
      discontinueReason: logReason,
    );

    _scheduleProjectionUpdate();

    _showSnackbar(
      'Infusion Event Documented',
      '${actionType.toUpperCase()}: ${targetOrder.medicationName} @ $rate recorded',
      backgroundColor: const Color(0xFF059669),
      colorText: Colors.white,
      duration: const Duration(seconds: 3),
    );

    return adminId;
  }

  /// The volume of [order]'s bag: its own volume when it is dosed in mL (a
  /// fluid), else the carrier bag's ("250 mL Normal Saline 0.9%").
  static double? _orderBagVolumeMl(MedicationOrder order) {
    final orderVolume = order.unit.trim().toLowerCase() == 'ml'
        ? double.tryParse(order.dose.trim())
        : null;
    final profile = order.fluidProfile;
    if (profile != null && orderVolume != null) {
      // A fluid order's dose is the whole course. A 1000 mL maintenance
      // order is one bag; 11 200 mL of Parkland or a full deficit is not,
      // and tracking it as one meant the bag-change prompt never came. A
      // course bigger than any bag the product comes in starts with a full
      // standard bag; the nurse charts a different one at the start.
      if (BolusProgress.isBolusOrder(order) || TransfusionProgress.isTransfusionOrder(order)) {
        return orderVolume;
      }
      final product = FluidFormulary.builtIn.firstWhereOrNull((p) => p.id == profile.productId);
      final sizes = product?.volumesMl ?? const <double>[];
      if (sizes.isEmpty) return orderVolume <= 1000 ? orderVolume : null;
      if (sizes.contains(orderVolume)) return orderVolume;
      final largest = sizes.reduce((a, b) => a > b ? a : b);
      return orderVolume < largest ? orderVolume : largest;
    }
    if (orderVolume != null) return orderVolume;
    final carrier = RegExp(r'^\s*(\d+(?:\.\d+)?)\s*ml\b', caseSensitive: false)
        .firstMatch(order.carrierFluid ?? '');
    return carrier != null ? double.parse(carrier.group(1)!) : null;
  }

  static String _fmtMl(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

  /// Starts a fluid bolus (docs/fluid-therapy-design.md §6.1). The start is a
  /// MAR record with no volume; the volume is posted when the bolus is
  /// completed, and only the completion counts as a dose for the course.
  /// Albumin records its batch ([lotNumber], required) and, by ward policy,
  /// a second nurse ([witnessId]).
  Future<String> startBolus({
    required MedicationOrder order,
    DateTime? at,
    String? notes,
    String? lotNumber,
    String? witnessId,
  }) {
    final minutes = order.fluidProfile?.bolusDurationMinutes;
    final pending = occurrences.firstWhereOrNull((o) =>
        o.medicationOrderId == order.id && o.status != DoseOccurrenceStatus.administered);
    return recordAdministration(
      medicationOrderId: order.id,
      doseOccurrenceId: pending?.id,
      patientId: order.patientId,
      encounterId: order.encounterId,
      scheduledTime: pending?.scheduledDateTime,
      administeredTime: at,
      doseGiven: 'Bolus started',
      administeredDoseUnit: '',
      routeUsed: order.route,
      status: AdministrationStatus.given,
      witnessId: witnessId,
      notes: [
        'Bolus started - ${order.dose} ${order.unit}${minutes != null ? ' over $minutes min' : ''}',
        if (lotNumber != null && lotNumber.trim().isNotEmpty) 'Batch ${lotNumber.trim()}',
        if (notes != null && notes.isNotEmpty) notes,
      ].join(' • '),
      eventType: BolusProgress.startEvent,
      lotNumber: lotNumber,
    );
  }

  /// Records a running bolus as completed, with the volume actually given -
  /// posted to the fluid balance - and the reassessment.
  Future<String> completeBolus({
    required MedicationOrder order,
    required double volumeMl,
    required String reassessment,
    DateTime? at,
  }) {
    final end = at ?? DateTime.now();
    final start = BolusProgress.of(order, administrations).runningStart?.administeredTime;
    final minutes = start != null ? end.difference(start).inMinutes : null;
    return recordAdministration(
      medicationOrderId: order.id,
      patientId: order.patientId,
      encounterId: order.encounterId,
      administeredTime: end,
      doseGiven: _fmtMl(volumeMl),
      administeredDoseUnit: 'mL',
      routeUsed: order.route,
      status: AdministrationStatus.given,
      notes: 'Bolus completed: ${_fmtMl(volumeMl)} mL${minutes != null ? ' over $minutes min' : ''}'
          ' • Reassessment: $reassessment',
      eventType: BolusProgress.completeEvent,
      volumeMl: volumeMl,
    );
  }

  /// A pump volume check (docs/fluid-therapy-design.md §6.2): [bagInfusedMl]
  /// is what the pump says has run in from the current bag. It overrides
  /// the estimate - the difference is booked to the fluid balance and noted
  /// on the MAR - and leaves the infusion as it was.
  Future<String> recordPumpReading({
    required MedicationOrder order,
    required double bagInfusedMl,
    DateTime? at,
    String? notes,
  }) async {
    final state = order.infusionState;
    if (state == null || (state.status != 'running' && state.status != 'paused')) {
      throw StateError('A pump reading is taken from a running or paused infusion.');
    }
    final eventTime = at ?? DateTime.now();
    final activeUser = Get.isRegistered<AuthController>() ? Get.find<AuthController>().user.value : null;
    final reading = '${_fmtMl(bagInfusedMl)} mL';
    final adminId = await _db.recordInfusionEvent(
      administration: MedicationAdministrationRecord(
        id: '',
        medicationOrderId: order.id,
        medicationName: order.medicationName,
        patientId: order.patientId,
        encounterId: order.encounterId,
        scheduledTime: eventTime,
        administeredTime: eventTime,
        administeredById: activeUser?.uid,
        doseGiven: 'Pump reading $reading',
        administeredDoseUnit: 'mL',
        routeUsed: order.route,
        status: AdministrationStatus.given,
        notes: notes != null && notes.isNotEmpty ? notes : null,
        createdAt: DateTime.now(),
        eventType: 'volumeCheck',
        rateMlPerHr: state.rateMlPerHr,
      ),
      actionLog: MedicationOrderActionLog(
        id: '',
        medicationOrderId: order.id,
        medicationName: order.medicationName,
        actionType: MedicationOrderActionType.adjust,
        performedById: activeUser?.uid,
        performedAt: eventTime,
        reason: 'Pump volume check: $reading from this bag',
      ),
      eventTime: eventTime,
      requiredCurrentStatuses: [order.status],
      nextStatus: order.status,
      nextState: MedicationInfusionState(
        currentRate: state.currentRate,
        status: state.status,
        pausedAtRate: state.pausedAtRate,
        rateMlPerHr: state.rateMlPerHr,
      ),
      pumpReadingMl: bagInfusedMl,
    );
    _scheduleProjectionUpdate();
    _showSnackbar(
      'Pump Reading Recorded',
      '${order.medicationName}: $reading from this bag',
      backgroundColor: const Color(0xFF059669),
      colorText: Colors.white,
      duration: const Duration(seconds: 3),
    );
    return adminId;
  }

  /// Gives a replacement [dose] of [order]: [volumeMl] - the losses in its
  /// window times the ratio, unless the nurse changed it - posted to the
  /// fluid balance. With nothing to replace, the dose is recorded as held.
  Future<String> giveReplacement({
    required MedicationOrder order,
    required ReplacementDose dose,
    required double volumeMl,
    DateTime? at,
    String? notes,
  }) {
    final window = '${DateFormat('HH:mm').format(dose.windowFrom)}-${DateFormat('HH:mm').format(dose.windowTo)}';
    final losses = '${dose.output.displayName.toLowerCase()} losses ${_fmtMl(dose.lostMl)} mL ($window)';
    final given = volumeMl > 0;
    return recordAdministration(
      medicationOrderId: order.id,
      doseOccurrenceId: dose.occurrence.id,
      patientId: order.patientId,
      encounterId: order.encounterId,
      scheduledTime: dose.occurrence.scheduledDateTime,
      administeredTime: at,
      doseGiven: _fmtMl(volumeMl),
      administeredDoseUnit: 'mL',
      routeUsed: order.route,
      status: given ? AdministrationStatus.given : AdministrationStatus.held,
      reasonNotGiven: given ? null : 'No ${dose.output.displayName.toLowerCase()} losses to replace ($window)',
      notes: [
        'Replacing $losses at ${_fmtMl(dose.ratio)}:1',
        if (given && (volumeMl - dose.volumeMl).abs() > 0.5) 'computed ${_fmtMl(dose.volumeMl)} mL',
        if (notes != null && notes.isNotEmpty) notes,
      ].join(' • '),
      volumeMl: given ? volumeMl : null,
    );
  }

  String? get _currentUserId =>
      Get.isRegistered<AuthController>() ? Get.find<AuthController>().user.value?.uid : null;

  /// Where [order]'s units stand.
  TransfusionProgress transfusionProgress(MedicationOrder order) =>
      TransfusionProgress.of(order, administrations, transfusionObservations);

  /// Starts a blood unit (docs/fluid-therapy-design.md §5.1) after the
  /// bedside check: [witnessId] is the second nurse who checked the
  /// patient's identity, ABO/Rh, the unit number and expiry, and [baseline]
  /// the vitals before it starts. No volume is posted until it ends.
  /// [bloodUnitId] is the bag in the registry. It is required: the server
  /// refuses a start without it (record_transfusion_event), because a typed
  /// number cannot be checked against anything.
  Future<String> startTransfusionUnit({
    required MedicationOrder order,
    required String unitNumber,
    required String bloodUnitId,
    required String witnessId,
    required VitalEntry baseline,
    DateTime? at,
    String? notes,
  }) async {
    if (!transfusionProgress(order).canStart) {
      throw StateError('No further unit can be started on this order.');
    }
    final start = at ?? DateTime.now();
    final unit = unitNumber.trim();
    final id = await _db.recordTransfusionEvent(
      medicationOrderId: order.id,
      administration: _transfusionMar(
        order,
        at: start,
        eventType: TransfusionEvent.start,
        unitNumber: unit,
        bloodUnitId: bloodUnitId,
        doseGiven: 'Unit started',
        witnessId: witnessId,
        notes: [
          'Two-nurse bedside check: patient identity, ABO/Rh, unit number, expiry',
          if (notes != null && notes.isNotEmpty) notes,
        ].join(' • '),
      ),
      observation: _transfusionObservation(order, TransfusionTimepoint.baseline,
          at: start, unitNumber: unit, bloodUnitId: bloodUnitId),
      vitals: baseline.copyWith(timestamp: start),
    );
    _scheduleProjectionUpdate();
    return id;
  }

  /// The 15-minute check of a running [unit]: its vitals.
  Future<String> recordTransfusionCheck({
    required MedicationOrder order,
    required TransfusionUnit unit,
    required VitalEntry vitals,
    DateTime? at,
    String? notes,
  }) {
    final when = at ?? DateTime.now();
    return _db.recordTransfusionEvent(
      medicationOrderId: order.id,
      observation: _transfusionObservation(order, TransfusionTimepoint.fifteenMinutes,
          at: when, unit: unit, notes: notes),
      vitals: vitals.copyWith(timestamp: when),
    );
  }

  /// Completes a [unit] with the volume given - posted to the fluid
  /// balance - and the completion vitals. A unit that ran past the order's
  /// time limit is flagged on the MAR.
  Future<String> completeTransfusionUnit({
    required MedicationOrder order,
    required TransfusionUnit unit,
    required double volumeMl,
    required VitalEntry vitals,
    DateTime? at,
    String? notes,
  }) async {
    final end = at ?? DateTime.now();
    final minutes = end.difference(unit.startedAt).inMinutes;
    final limit = transfusionProgress(order).maxMinutes;
    final id = await _db.recordTransfusionEvent(
      medicationOrderId: order.id,
      administration: _transfusionMar(
        order,
        at: end,
        eventType: TransfusionEvent.complete,
        unitNumber: unit.unitNumber,
        doseGiven: _fmtMl(volumeMl),
        volumeMl: volumeMl,
        notes: [
          'Unit ${unit.unitNumber} completed: ${_fmtMl(volumeMl)} mL over $minutes min',
          if (minutes > limit) 'RAN $minutes MIN - OVER THE $limit-MINUTE LIMIT',
          if (notes != null && notes.isNotEmpty) notes,
        ].join(' • '),
      ),
      observation: _transfusionObservation(order, TransfusionTimepoint.completion,
          at: end, unit: unit, notes: notes),
      vitals: vitals.copyWith(timestamp: end),
    );
    _scheduleProjectionUpdate();
    return id;
  }

  /// Stops a [unit] for a reaction: only [volumeMl], what ran in, is posted,
  /// and the order is put on hold for a doctor to review.
  Future<String> stopTransfusionForReaction({
    required MedicationOrder order,
    required TransfusionUnit unit,
    required TransfusionReaction reaction,
    required double volumeMl,
    required VitalEntry vitals,
    DateTime? at,
  }) async {
    final when = at ?? DateTime.now();
    final given = volumeMl > 0;
    final id = await _db.recordTransfusionEvent(
      medicationOrderId: order.id,
      administration: _transfusionMar(
        order,
        at: when,
        eventType: TransfusionEvent.reaction,
        unitNumber: unit.unitNumber,
        doseGiven: given ? _fmtMl(volumeMl) : 'Stopped',
        volumeMl: given ? volumeMl : null,
        notes: [
          'Unit ${unit.unitNumber} STOPPED - ${reaction.type.displayName} reaction'
              '${given ? ' after ${_fmtMl(volumeMl)} mL' : ''}',
          if (reaction.symptoms != null && reaction.symptoms!.isNotEmpty) 'Signs: ${reaction.symptoms}',
          if (reaction.actionsTaken != null && reaction.actionsTaken!.isNotEmpty)
            'Actions: ${reaction.actionsTaken}',
        ].join(' • '),
      ),
      observation: _transfusionObservation(order, TransfusionTimepoint.reaction,
          at: when, unit: unit, reaction: reaction),
      vitals: vitals.copyWith(timestamp: when),
      holdReason: 'Transfusion reaction (${reaction.type.displayName}) - held for a doctor to review',
    );
    _scheduleProjectionUpdate();
    _showSnackbar(
      'Transfusion Stopped',
      '${order.medicationName} is on hold for a doctor to review the reaction.',
      backgroundColor: const Color(0xFFDC2626),
      colorText: Colors.white,
      duration: const Duration(seconds: 5),
    );
    return id;
  }

  MedicationAdministrationRecord _transfusionMar(
    MedicationOrder order, {
    required DateTime at,
    required String eventType,
    required String unitNumber,
    required String doseGiven,
    String? bloodUnitId,
    double? volumeMl,
    String? witnessId,
    String? notes,
  }) {
    return MedicationAdministrationRecord(
      id: '',
      medicationOrderId: order.id,
      medicationName: order.medicationName,
      patientId: order.patientId,
      encounterId: order.encounterId,
      scheduledTime: at,
      administeredTime: at,
      administeredById: _currentUserId,
      witnessId: witnessId,
      bloodUnitId: bloodUnitId,
      doseGiven: doseGiven,
      administeredDoseUnit: volumeMl != null ? 'mL' : '',
      routeUsed: order.route,
      status: AdministrationStatus.given,
      notes: notes,
      createdAt: DateTime.now(),
      eventType: eventType,
      volumeMl: volumeMl,
      bloodUnitNumber: unitNumber,
    );
  }

  TransfusionObservation _transfusionObservation(
    MedicationOrder order,
    TransfusionTimepoint timepoint, {
    required DateTime at,
    TransfusionUnit? unit,
    String? unitNumber,
    String? bloodUnitId,
    TransfusionReaction? reaction,
    String? notes,
  }) {
    return TransfusionObservation(
      id: '',
      patientId: order.patientId,
      encounterId: order.encounterId,
      medicationOrderId: order.id,
      administrationId: unit?.start.id,
      unitNumber: unit?.unitNumber ?? unitNumber,
      bloodUnitId: bloodUnitId ?? unit?.start.bloodUnitId,
      timepoint: timepoint,
      observedAt: at,
      recordedById: _currentUserId,
      reaction: reaction,
      notes: notes != null && notes.isNotEmpty ? notes : null,
    );
  }

  /// Validates, deduplicates, and resolves conflicts when staging a medication change.
  /// Prevents multiple conflicting or redundant actions on the same medication order.
  void _applyStagedChange(StagedMedicationChange change) {
    final targetOrderId = change.originalOrder?.id;

    // 1. Newly staged ADD orders (not yet in DB)
    if (change.changeType == StagedMedicationChangeType.add) {
      final newOrder = change.newOrder;
      final newMedName = newOrder?.medicationName.trim().toLowerCase() ?? '';
      final newMedId = newOrder?.medicationId;

      // The same drug staged twice. A formulary pick is named by its generic
      // name, which every strength and form share, so two picks are the same
      // only as the same product; otherwise the name must match on the same
      // route (Metronidazole IV and Metronidazole PO are two orders).
      bool sameDrug(MedicationOrder? o) {
        if (o == null || newOrder == null) return false;
        if (newOrder.drugProductId != null && o.drugProductId != null) {
          return o.drugProductId == newOrder.drugProductId;
        }
        final sameName = (newMedName.isNotEmpty && o.medicationName.trim().toLowerCase() == newMedName) ||
            (newMedId != null && newMedId.isNotEmpty && o.medicationId == newMedId);
        return sameName && o.route == newOrder.route;
      }

      final existingAddIdx = stagedChanges.indexWhere(
        (c) => c.changeType == StagedMedicationChangeType.add && sameDrug(c.newOrder),
      );

      if (existingAddIdx != -1) {
        stagedChanges[existingAddIdx] = change;
        _showSnackbar(
          'Staged Order Updated',
          'Updated staged ADD for ${change.medicationName}',
          backgroundColor: const Color(0xFF059669),
        );
        return;
      }

      stagedChanges.add(change);
      _showSnackbar(
        'Action Staged',
        'ADD: ${change.medicationName} added to staged changes tray',
        backgroundColor: const Color(0xFF059669),
      );
      return;
    }

    // 2. Actions targeting existing orders
    if (targetOrderId != null && targetOrderId.isNotEmpty) {
      final prevChangeIdx = stagedChanges.indexWhere((c) => c.originalOrder?.id == targetOrderId);

      if (prevChangeIdx != -1) {
        final prevChange = stagedChanges[prevChangeIdx];

        // Case A: Identical action type (update in-place)
        if (prevChange.changeType == change.changeType) {
          stagedChanges[prevChangeIdx] = change;
          _showSnackbar(
            'Staged Action Updated',
            'Updated existing ${change.changeType.displayName} for ${change.medicationName}',
            backgroundColor: change.changeType.color,
          );
          return;
        }

        // Case B: STOP supersedes any previous HOLD, RESUME, or ADJUST on the same order
        if (change.changeType == StagedMedicationChangeType.stop) {
          stagedChanges.removeWhere((c) => c.originalOrder?.id == targetOrderId);
          stagedChanges.add(change);
          _showSnackbar(
            'Action Staged (Superseded)',
            'STOP: ${change.medicationName} staged (replaced previous ${prevChange.changeType.displayName})',
            backgroundColor: const Color(0xFFDC2626),
          );
          return;
        }

        // Case C: New action while already staged for STOP (replaces STOP)
        if (prevChange.changeType == StagedMedicationChangeType.stop) {
          stagedChanges.removeWhere((c) => c.originalOrder?.id == targetOrderId);
          stagedChanges.add(change);
          _showSnackbar(
            'Action Staged',
            '${change.changeType.displayName}: ${change.medicationName} staged (replaced previous STOP)',
            backgroundColor: change.changeType.color,
          );
          return;
        }

        // Case D: Staging RESUME when already staged for HOLD (or vice versa)
        if ((prevChange.changeType == StagedMedicationChangeType.hold &&
                change.changeType == StagedMedicationChangeType.resume) ||
            (prevChange.changeType == StagedMedicationChangeType.resume &&
                change.changeType == StagedMedicationChangeType.hold)) {
          final dbOrder = orders.firstWhereOrNull((o) => o.id == targetOrderId);
          final isNoOp =
              (dbOrder?.status == MedicationOrderStatus.active &&
                  change.changeType == StagedMedicationChangeType.resume) ||
              (dbOrder?.status == MedicationOrderStatus.onHold &&
                  change.changeType == StagedMedicationChangeType.hold);

          stagedChanges.removeWhere((c) => c.originalOrder?.id == targetOrderId);

          if (isNoOp) {
            _showSnackbar(
              'Staged Action Cancelled',
              'Cancelled staged ${prevChange.changeType.displayName} for ${change.medicationName} (remains ${dbOrder?.status.displayName})',
              backgroundColor: const Color(0xFF64748B),
            );
            return;
          } else {
            stagedChanges.add(change);
            _showSnackbar(
              'Action Staged',
              '${change.changeType.displayName}: ${change.medicationName} staged (replaced ${prevChange.changeType.displayName})',
              backgroundColor: change.changeType.color,
            );
            return;
          }
        }

        // Case E: Staging ADJUST when already staged for HOLD or RESUME (or vice versa)
        stagedChanges.removeWhere((c) => c.originalOrder?.id == targetOrderId);
        stagedChanges.add(change);
        _showSnackbar(
          'Action Staged',
          '${change.changeType.displayName}: ${change.medicationName} staged (replaced ${prevChange.changeType.displayName})',
          backgroundColor: change.changeType.color,
        );
        return;
      }
    }

    // Default: Add change to tray
    stagedChanges.add(change);
    _showSnackbar(
      'Action Staged',
      '${change.changeType.displayName}: ${change.medicationName} added to staged changes tray',
      backgroundColor: change.changeType.color,
    );
  }

  /// Stage a new prescription (ADD).
  void stageAdd(MedicationOrder order) {
    final activeUser = Get.isRegistered<AuthController>() ? Get.find<AuthController>().user.value : null;
    final change = StagedMedicationChange(
      id: 'staged_add_${DateTime.now().millisecondsSinceEpoch}_${stagedChanges.length}',
      changeType: StagedMedicationChangeType.add,
      newOrder: order,
      clinicianName: activeUser?.name ?? 'Clinician',
      clinicianId: activeUser?.uid,
    );
    _applyStagedChange(change);
  }

  /// Backward-compatible alias for stageAdd.
  void stageStart(MedicationOrder order) => stageAdd(order);

  /// Stage a regimen adjustment (ADJUST).
  void stageAdjust({
    required MedicationOrder originalOrder,
    required MedicationOrder newOrder,
    Map<String, Map<String, String>>? changes,
    String? adjustmentReason,
    DateTime? effectiveDate,
  }) {
    final activeUser = Get.isRegistered<AuthController>() ? Get.find<AuthController>().user.value : null;
    final computedChanges = changes ?? originalOrder.computeDiff(newOrder);
    final reason = adjustmentReason ?? 'Modified to version ${newOrder.version}: ${newOrder.formattedRegimen}';
    final change = StagedMedicationChange(
      id: 'staged_adjust_${DateTime.now().millisecondsSinceEpoch}_${stagedChanges.length}',
      changeType: StagedMedicationChangeType.adjust,
      originalOrder: originalOrder,
      newOrder: newOrder,
      changes: computedChanges,
      reason: reason,
      effectiveDate: effectiveDate ?? newOrder.startAt,
      clinicianName: activeUser?.name ?? 'Clinician',
      clinicianId: activeUser?.uid,
    );
    _applyStagedChange(change);
  }

  /// Stage placing an order on hold (HOLD).
  void stageHold({
    required MedicationOrder order,
    required String clinicianName,
    String? clinicianId,
    String? reason,
    String? instructions,
  }) {
    final change = StagedMedicationChange(
      id: 'staged_hold_${DateTime.now().millisecondsSinceEpoch}_${stagedChanges.length}',
      changeType: StagedMedicationChangeType.hold,
      originalOrder: order,
      reason: reason ?? 'Placed on hold',
      instructions: instructions,
      clinicianName: clinicianName,
      clinicianId: clinicianId,
    );
    _applyStagedChange(change);
  }

  /// Stage resuming a held order (RESUME).
  void stageResume({
    required MedicationOrder order,
    required String clinicianName,
    String? clinicianId,
    String? notes,
  }) {
    final change = StagedMedicationChange(
      id: 'staged_resume_${DateTime.now().millisecondsSinceEpoch}_${stagedChanges.length}',
      changeType: StagedMedicationChangeType.resume,
      originalOrder: order,
      instructions: notes,
      clinicianName: clinicianName,
      clinicianId: clinicianId,
    );
    _applyStagedChange(change);
  }

  /// Stage stopping / discontinuing an order (STOP).
  void stageStop({
    required MedicationOrder order,
    required String clinicianName,
    String? clinicianId,
    String? reason,
  }) {
    final change = StagedMedicationChange(
      id: 'staged_stop_${DateTime.now().millisecondsSinceEpoch}_${stagedChanges.length}',
      changeType: StagedMedicationChangeType.stop,
      originalOrder: order,
      reason: reason ?? 'Discontinued',
      clinicianName: clinicianName,
      clinicianId: clinicianId,
    );
    _applyStagedChange(change);
  }

  /// Remove an individual item from staged changes.
  void removeStagedChange(String stagedId) {
    stagedChanges.removeWhere((c) => c.id == stagedId);
  }

  /// Clear all staged changes.
  void clearStagedChanges() {
    stagedChanges.clear();
  }

  /// Commits all staged medication changes into a single new Clinical Management Plan.
  Future<String> commitStagedMedicationPlan({
    String? planTitle,
    String? summary,
    PlanType planType = PlanType.initialManagement,
  }) async {
    if (stagedChanges.isEmpty) {
      throw StateError('No staged medication changes to commit.');
    }

    try {
      isLoading.value = true;
      final patientId = (_boundPatientId != null && _boundPatientId!.isNotEmpty)
          ? _boundPatientId!
          : (stagedChanges.first.newOrder?.patientId ?? stagedChanges.first.originalOrder?.patientId ?? '');
      final encounterId = (_boundEncounterId != null && _boundEncounterId!.isNotEmpty)
          ? _boundEncounterId!
          : (stagedChanges.first.newOrder?.encounterId ?? stagedChanges.first.originalOrder?.encounterId ?? '');

      final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;

      // Create a fresh Clinical Plan milestone for this batch of changes
      final now = DateTime.now();
      final generatedSummary = ClinicalPlanTemplates.generateMedicationNarrativeSummary(stagedChanges);
      final newPlan = ClinicalPlan(
        id: '',
        patientId: patientId,
        encounterId: encounterId,
        title: planTitle != null && planTitle.trim().isNotEmpty
            ? planTitle.trim()
            : 'Medication Management Plan',
        planType: planType,
        summary: summary != null && summary.trim().isNotEmpty
            ? summary.trim()
            : generatedSummary,
        createdById: user?.uid,
        createdAt: now,
        updatedAt: now,
        status: PlanStatus.active,
      );

      final planId = await _db.createClinicalPlanWithActions(
        plan: newPlan,
        actions: [],
      );
      _sessionPlanId = planId;
      _sessionPlanTitle = newPlan.title;

      // Execute each staged change linked to this planId
      final changesToApply = List<StagedMedicationChange>.from(stagedChanges);

      // Every new regimen is checked against the allergy record before any
      // of them is written, so a refused one cannot leave the plan half
      // committed.
      for (final change in changesToApply) {
        final candidate = change.newOrder;
        if (candidate != null &&
            (change.changeType == StagedMedicationChangeType.add ||
                change.changeType == StagedMedicationChangeType.adjust)) {
          await _guardAllergy(candidate);
        }
      }

      for (final change in changesToApply) {
        switch (change.changeType) {
          case StagedMedicationChangeType.add:
            if (change.newOrder != null) {
              final isCont = change.newOrder!.scheduleType == MedicationScheduleType.continuous ||
                  change.newOrder!.schedule.kind == ScheduleKind.continuous;
              final orderWithPlan = isCont
                  ? change.newOrder!.copyWith(
                      planId: planId,
                      status: MedicationOrderStatus.onHold,
                      infusionState: change.newOrder!.infusionState ??
                          MedicationInfusionState(
                            status: 'paused',
                            pausedAtRate: change.newOrder!.schedule.infusionRate,
                          ),
                    )
                  : change.newOrder!.copyWith(planId: planId);
              final id = await _db.createMedicationOrder(orderWithPlan);
              final initialOccurrences = MedicationSchedulerService.calculateDoseOccurrences(
                orderWithPlan.copyWith(id: id),
              );
              if (initialOccurrences.isNotEmpty) {
                await _db.saveDoseOccurrences(initialOccurrences);
              }
              await _db.logMedicationOrderAction(
                MedicationOrderActionLog(
                  id: '',
                  medicationOrderId: id,
                  medicationName: orderWithPlan.medicationName,
                  actionType: MedicationOrderActionType.add,
                  performedById: change.clinicianId,
                  performedAt: now,
                  reason: orderWithPlan.indication ?? 'Prescription added via clinical plan',
                  planId: planId,
                ),
              );
              await _logAllergyOverride(id, orderWithPlan, performedById: change.clinicianId, planId: planId);
            }
            break;

          case StagedMedicationChangeType.adjust:
            if (change.originalOrder != null && change.newOrder != null) {
              final orderWithPlan = change.newOrder!.copyWith(planId: planId);
              final newId = await _db.modifyMedicationOrderAtomic(
                originalOrderId: change.originalOrder!.id,
                newOrder: orderWithPlan,
                effectiveDate: change.effectiveDate,
                adjustmentReason: change.reason ?? 'Regimen adjusted via clinical plan',
                changes: change.changes,
              );
              await _logAllergyOverride(newId, orderWithPlan, performedById: change.clinicianId, planId: planId);
            }
            break;

          case StagedMedicationChangeType.hold:
            if (change.originalOrder != null) {
              await _db.updateMedicationOrderStatus(
                change.originalOrder!.id,
                MedicationOrderStatus.onHold,
                clinicianName: change.clinicianName,
                clinicianId: change.clinicianId,
                reason: change.reason ?? 'Placed on hold via clinical plan',
                planId: planId,
              );
              await _db.logMedicationOrderAction(
                MedicationOrderActionLog(
                  id: '',
                  medicationOrderId: change.originalOrder!.id,
                  medicationName: change.originalOrder!.medicationName,
                  actionType: MedicationOrderActionType.hold,
                  performedById: change.clinicianId,
                  performedAt: now,
                  reason: change.reason ?? 'Placed on hold',
                  notes: change.instructions,
                  planId: planId,
                ),
              );
            }
            break;

          case StagedMedicationChangeType.resume:
            if (change.originalOrder != null) {
              final orderId = change.originalOrder!.id;
              await _db.updateMedicationOrderStatus(
                orderId,
                MedicationOrderStatus.active,
                clinicianName: change.clinicianName,
                clinicianId: change.clinicianId,
                reason: 'Resumed via clinical plan',
                planId: planId,
              );
              // Backfill past scheduled occurrences during hold duration to HELD with automated MAR
              await _backfillHeldOccurrencesOnResume(
                orderId: orderId,
                order: change.originalOrder!,
                patientId: patientId,
                encounterId: encounterId,
                clinicianId: change.clinicianId,
                resumeTime: now,
              );
              await _db.logMedicationOrderAction(
                MedicationOrderActionLog(
                  id: '',
                  medicationOrderId: orderId,
                  medicationName: change.originalOrder!.medicationName,
                  actionType: MedicationOrderActionType.resume,
                  performedById: change.clinicianId,
                  performedAt: now,
                  reason: 'Order resumed',
                  notes: change.instructions,
                  planId: planId,
                ),
              );
            }
            break;

          case StagedMedicationChangeType.stop:
            if (change.originalOrder != null) {
              await _db.updateMedicationOrderStatus(
                change.originalOrder!.id,
                MedicationOrderStatus.discontinued,
                clinicianName: change.clinicianName,
                clinicianId: change.clinicianId,
                reason: change.reason ?? 'Discontinued via clinical plan',
                planId: planId,
              );
              // Cancel future occurrences
              final futureOccs = occurrences.where((o) =>
                  o.medicationOrderId == change.originalOrder!.id &&
                  o.scheduledDateTime.isAfter(now) &&
                  o.status == DoseOccurrenceStatus.scheduled).toList();
              if (futureOccs.isNotEmpty) {
                await _db.saveDoseOccurrences(
                  futureOccs.map((o) => o.copyWith(status: DoseOccurrenceStatus.cancelled)).toList(),
                );
              }
              await _db.logMedicationOrderAction(
                MedicationOrderActionLog(
                  id: '',
                  medicationOrderId: change.originalOrder!.id,
                  medicationName: change.originalOrder!.medicationName,
                  actionType: MedicationOrderActionType.stop,
                  performedById: change.clinicianId,
                  performedAt: now,
                  reason: change.reason ?? 'Discontinued',
                  planId: planId,
                ),
              );
            }
            break;
        }
      }

      final count = stagedChanges.length;
      stagedChanges.clear();

      _showSnackbar(
        'Medication Plan Activated',
        'Successfully confirmed and applied $count staged medication change(s)',
        backgroundColor: const Color(0xFF10B981),
        duration: const Duration(seconds: 4),
      );

      return planId;
    } catch (e) {
      _showSnackbar(
        'Failed to Confirm Plan',
        'Could not commit staged medication plan: $e',
        backgroundColor: const Color(0xFFDC2626),
        duration: const Duration(seconds: 6),
      );
      rethrow;
    } finally {
      isLoading.value = false;
    }
  }

  void _showSnackbar(
    String title,
    String message, {
    Color? backgroundColor,
    Color? colorText,
    Duration? duration,
  }) {
    if (!Get.testMode) {
      AppToast.snackbar(
        title,
        message,
        backgroundColor: backgroundColor,
        colorText: colorText,
        duration: duration,
      );
    }
  }
}

