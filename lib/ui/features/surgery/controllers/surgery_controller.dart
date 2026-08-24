import 'package:get/get.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/operation_theater.dart';
import '../../../../data/models/master_data_audit_event.dart';
import '../../../../data/repositories/surgery_repository.dart';
import '../../../../data/services/auth_service.dart';

class SurgeryController extends GetxController {
  final SurgeryRepository _surgeryRepo;

  final RxList<SurgeryActionOrder> surgeries = <SurgeryActionOrder>[].obs;
  final RxList<SurgeryActionOrder> filteredSurgeries = <SurgeryActionOrder>[].obs;

  // Filters
  final Rxn<DateTime> filterDate = Rxn<DateTime>();
  final RxString filterRoom = ''.obs;
  final RxString filterSurgeon = ''.obs;

  final RxBool isLoading = false.obs;
  final RxList<OperationTheater> operationTheaters = <OperationTheater>[].obs;
  bool _streamsBound = false;

  SurgeryController(this._surgeryRepo);

  @override
  void onInit() {
    super.onInit();

    // Streams query Supabase tables gated by `auth.uid() is not null` RLS
    // policies. This controller is registered permanent at app boot (see
    // InitialBinding), which runs before Supabase's session restore/login
    // completes, so binding unconditionally here would seed every stream
    // from an unauthenticated (RLS-empty) select that never gets re-run —
    // wait for a real session before subscribing.
    final authService = Get.find<AuthService>();
    if (authService.currentUser != null) {
      _bindDataStreams();
    }
    authService.onAuthStateChanged.listen((user) {
      if (user != null && !_streamsBound) {
        _bindDataStreams();
      }
    });

    // Set up auto-filtering
    ever(surgeries, (_) => _applyFilters());
    ever(filterDate, (_) => _applyFilters());
    ever(filterRoom, (_) => _applyFilters());
    ever(filterSurgeon, (_) => _applyFilters());
  }

  void _bindDataStreams() {
    _streamsBound = true;
    surgeries.bindStream(_surgeryRepo.getSurgicalQueue());
    operationTheaters.bindStream(_surgeryRepo.getOTsStream());
  }

  void _applyFilters() {
    var list = surgeries.toList();

    // 1. Filter by Date (comparing Year, Month, Day)
    if (filterDate.value != null) {
      final target = filterDate.value!;
      list = list.where((s) {
        final sched = s.scheduledDateTime;
        return sched.year == target.year &&
            sched.month == target.month &&
            sched.day == target.day;
      }).toList();
    }

    // 2. Filter by Room / Operation Theater
    if (filterRoom.value.isNotEmpty) {
      final room = filterRoom.value.toLowerCase().trim();
      list = list.where((s) {
        final opRoom = (s.operatingRoom ?? '').toLowerCase();
        if (opRoom == room) return true;
        final matchedOT = operationTheaters.firstWhereOrNull((ot) => ot.id == s.operatingRoom);
        if (matchedOT != null && (matchedOT.name.toLowerCase() == room || matchedOT.code.toLowerCase() == room)) {
          return true;
        }
        return opRoom.contains(room);
      }).toList();
    }

    // 3. Filter by Surgeon
    if (filterSurgeon.value.isNotEmpty) {
      final surgeon = filterSurgeon.value.toLowerCase().trim();
      list = list.where((s) => s.surgeonName.toLowerCase().contains(surgeon)).toList();
    }

    // Sort by priority (ascending 1, 2, 3...) then scheduled time
    list.sort((a, b) {
      final pComp = a.priority.level.compareTo(b.priority.level);
      if (pComp != 0) return pComp;
      return a.scheduledDateTime.compareTo(b.scheduledDateTime);
    });

    filteredSurgeries.assignAll(list);
  }

  // Categorized List Getters
  List<SurgeryActionOrder> get scheduledSurgeries => filteredSurgeries
      .where((s) =>
          SurgeryStatus.fromString(s.status) == SurgeryStatus.pending ||
          SurgeryStatus.fromString(s.status) == SurgeryStatus.scheduled)
      .toList();

  List<SurgeryActionOrder> get calledSurgeries => filteredSurgeries
      .where((s) => SurgeryStatus.fromString(s.status) == SurgeryStatus.called)
      .toList();

  List<SurgeryActionOrder> get preOpSurgeries => filteredSurgeries
      .where((s) =>
          SurgeryStatus.fromString(s.status) == SurgeryStatus.preOpCheckedIn)
      .toList();

  List<SurgeryActionOrder> get inOTSurgeries => filteredSurgeries
      .where((s) =>
          SurgeryStatus.fromString(s.status) == SurgeryStatus.inProgress)
      .toList();

  List<SurgeryActionOrder> get pacuSurgeries => filteredSurgeries
      .where((s) =>
          SurgeryStatus.fromString(s.status) == SurgeryStatus.postOpRecovery)
      .toList();

  List<SurgeryActionOrder> get completedSurgeries => filteredSurgeries
      .where((s) =>
          SurgeryStatus.fromString(s.status) == SurgeryStatus.completed)
      .toList();

  SurgeryActionOrder? getActiveSurgeryForOT(String otId) {
    return inOTSurgeries.firstWhereOrNull((s) {
      if (s.operatingRoom == otId) return true;
      final matchedOT =
          operationTheaters.firstWhereOrNull((ot) => ot.id == s.operatingRoom);
      return matchedOT?.id == otId || matchedOT?.name == otId || matchedOT?.code == otId;
    });
  }

  List<SurgeryActionOrder> getUpcomingForOT(String otId) {
    return filteredSurgeries.where((s) {
      final st = SurgeryStatus.fromString(s.status);
      final isQueued = st == SurgeryStatus.pending ||
          st == SurgeryStatus.scheduled ||
          st == SurgeryStatus.called ||
          st == SurgeryStatus.preOpCheckedIn;
      if (!isQueued) return false;
      if (s.operatingRoom == otId) return true;
      final matchedOT =
          operationTheaters.firstWhereOrNull((ot) => ot.id == s.operatingRoom);
      return matchedOT?.id == otId || matchedOT?.name == otId || matchedOT?.code == otId;
    }).toList();
  }

  void setDateFilter(DateTime? date) {
    filterDate.value = date;
  }

  void setRoomFilter(String room) {
    filterRoom.value = room;
  }

  void setSurgeonFilter(String surgeon) {
    filterSurgeon.value = surgeon;
  }

  void clearFilters() {
    filterDate.value = null;
    filterRoom.value = '';
    filterSurgeon.value = '';
  }

  Future<String?> scheduleSurgery({
    required String patientId,
    required String encounterId,
    required String surgeonName,
    required String operationName,
    required DateTime scheduledDateTime,
    required String operatingRoom,
    required String providerName,
    int priority = 1,
    String? preOpDiagnosis,
    SurgeryStatus status = SurgeryStatus.pending,
    String? assistantSurgeon,
    String? scrubNurse,
    String? circulatingNurse,
    String? anesthesiaDoctor,
    String? anesthesiaTechnician,
    String? anesthesiaType,
    String? postponedFromId,
    String? postponementReason,
    List<String> attachments = const [],
  }) async {
    try {
      isLoading.value = true;
      final newSurgery = SurgeryActionOrder(
        id: '',
        patientId: patientId,
        encounterId: encounterId,
        planId: '',
        requestedBy: providerName,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        priority: ActionPriority.fromLevel(priority),
        status: status.name,
        procedureName: operationName,
        preferredDate: scheduledDateTime,
        operatingSurgeon: surgeonName,
        assistantSurgeon: assistantSurgeon,
        scrubNurse: scrubNurse,
        circulatingNurse: circulatingNurse,
        anesthesiaDoctor: anesthesiaDoctor,
        anesthesiaTechnician: anesthesiaTechnician,
        operatingRoom: operatingRoom,
        anesthesiaType: anesthesiaType,
        preOpDiagnosis: preOpDiagnosis,
        postponementReason: postponementReason,
        attachments: attachments,
      );

      final newId = await _surgeryRepo.scheduleSurgery(newSurgery);
      Get.snackbar(
        'Surgery Scheduled',
        'Procedure: $operationName\nStatus: ${status.displayName}\nDate: ${scheduledDateTime.toLocal()}',
        snackPosition: SnackPosition.BOTTOM,
      );
      return newId;
    } catch (e) {
      Get.snackbar('Scheduling Failed', e.toString(), snackPosition: SnackPosition.BOTTOM);
      return null;
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateAnesthesiaRecord(
    SurgeryActionOrder surgery,
    AnesthesiaRecord anesthesia,
  ) async {
    try {
      isLoading.value = true;
      await _surgeryRepo.updateAnesthesiaRecord(surgery.id, anesthesia);
      Get.snackbar(
        'Anesthesia Record Updated',
        'Provider: ${anesthesia.providerName ?? "Unassigned"} • ${anesthesia.anesthesiaType ?? ""}',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar('Error', 'Failed to update anesthesia: $e', snackPosition: SnackPosition.BOTTOM);
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateNursingRecord(
    SurgeryActionOrder surgery,
    NursingRecord nursing,
  ) async {
    try {
      isLoading.value = true;
      await _surgeryRepo.updateNursingRecord(surgery.id, nursing);
      Get.snackbar(
        'Nursing Record Updated',
        'Scrub: ${nursing.scrubNurse ?? "N/A"} • Circulating: ${nursing.circulatingNurse ?? "N/A"}',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar('Error', 'Failed to update nursing record: $e', snackPosition: SnackPosition.BOTTOM);
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateOperativeReport(
    SurgeryActionOrder surgery,
    OperativeReport opReport, {
    bool markCompleted = false,
  }) async {
    try {
      isLoading.value = true;
      await _surgeryRepo.updateOperativeReport(surgery.id, opReport);
      if (markCompleted) {
        await updateSurgeryStatus(surgery, SurgeryStatus.completed);
      } else {
        Get.snackbar(
          'Operative Report Updated',
          'Primary Surgeon: ${opReport.primarySurgeon ?? "N/A"}',
          snackPosition: SnackPosition.BOTTOM,
        );
      }
    } catch (e) {
      Get.snackbar('Error', 'Failed to update operative report: $e', snackPosition: SnackPosition.BOTTOM);
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateSurgeryStatus(SurgeryActionOrder surgery, SurgeryStatus newStatus) async {
    try {
      isLoading.value = true;
      final updated = surgery.copyWith(
        status: newStatus.name,
        updatedAt: DateTime.now(),
      );
      await _surgeryRepo.updateSurgery(updated);
      Get.snackbar(
        'Status Updated',
        'Surgery set to: ${newStatus.displayName}',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar('Error', 'Failed to update status: $e', snackPosition: SnackPosition.BOTTOM);
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> callPatientToRecovery(SurgeryActionOrder surgery) async {
    try {
      isLoading.value = true;
      final updated = surgery.copyWith(
        status: SurgeryStatus.called.name,
        calledAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      await _surgeryRepo.updateSurgery(updated);
      Get.snackbar(
        'Patient Called',
        '${surgery.procedureName} - Patient requested from ward to Recovery.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar('Error', 'Failed to call patient: $e', snackPosition: SnackPosition.BOTTOM);
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> checkInToPreOp(SurgeryActionOrder surgery, {String? notes}) async {
    try {
      isLoading.value = true;
      final updated = surgery.copyWith(
        status: SurgeryStatus.preOpCheckedIn.name,
        preOpCheckedInAt: DateTime.now(),
        preOpNotes: notes ?? surgery.preOpNotes,
        updatedAt: DateTime.now(),
      );
      await _surgeryRepo.updateSurgery(updated);
      Get.snackbar(
        'Pre-Op Check-In',
        'Patient arrived at Recovery Pre-Op Holding area.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar('Error', 'Failed to check-in patient: $e', snackPosition: SnackPosition.BOTTOM);
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> transferToOT(
    SurgeryActionOrder surgery, {
    String? operatingRoom,
  }) async {
    try {
      isLoading.value = true;
      final effectiveRoom = operatingRoom ?? surgery.operatingRoom;
      final updated = surgery.copyWith(
        status: SurgeryStatus.inProgress.name,
        operatingRoom: effectiveRoom,
        wheelsInAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      await _surgeryRepo.updateSurgery(updated);
      Get.snackbar(
        'Wheels In (OT)',
        'Patient transferred to ${effectiveRoom ?? "Operation Theater"}. Surgery in progress.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar('Error', 'Failed to transfer to OT: $e', snackPosition: SnackPosition.BOTTOM);
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> transferToPACU(SurgeryActionOrder surgery, {String? notes}) async {
    try {
      isLoading.value = true;
      final updated = surgery.copyWith(
        status: SurgeryStatus.postOpRecovery.name,
        pacuArrivedAt: DateTime.now(),
        pacuNotes: notes ?? surgery.pacuNotes,
        updatedAt: DateTime.now(),
      );
      await _surgeryRepo.updateSurgery(updated);
      Get.snackbar(
        'Transferred to Recovery (PACU)',
        'Surgery finished. Patient returned to Recovery Room for post-op monitoring.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar('Error', 'Failed to transfer to PACU: $e', snackPosition: SnackPosition.BOTTOM);
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> dischargeFromPACU(SurgeryActionOrder surgery, {String? notes}) async {
    try {
      isLoading.value = true;
      final updated = surgery.copyWith(
        status: SurgeryStatus.completed.name,
        dischargedAt: DateTime.now(),
        dischargeNotes: notes ?? surgery.dischargeNotes,
        updatedAt: DateTime.now(),
      );
      await _surgeryRepo.updateSurgery(updated);
      Get.snackbar(
        'Surgical Cycle Completed',
        'Patient discharged from PACU & transferred back to Inpatient Ward.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar('Error', 'Failed to discharge from PACU: $e', snackPosition: SnackPosition.BOTTOM);
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> cancelSurgery(SurgeryActionOrder surgery, {required String reason}) async {
    try {
      isLoading.value = true;
      final cancelledSurgery = surgery.copyWith(
        status: SurgeryStatus.cancelled.name,
        cancelReason: reason,
        updatedAt: DateTime.now(),
      );
      await _surgeryRepo.updateSurgery(cancelledSurgery);
      Get.snackbar(
        'Surgery Cancelled',
        'Reason: $reason',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar('Error', 'Failed to cancel surgery: $e', snackPosition: SnackPosition.BOTTOM);
    } finally {
      isLoading.value = false;
    }
  }
  Future<void> postponeSurgery(
    SurgeryActionOrder surgery, {
    required DateTime newDate,
    required String reason,
    required String providerName,
  }) async {
    try {
      isLoading.value = true;

      // 1. Schedule a new surgery record with the new date, referencing the old one
      final newSurgery = surgery.copyWith(
        id: '',
        requestedBy: providerName,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        status: SurgeryStatus.pending.name,
        preferredDate: newDate,
        postponementReason: reason,
      );

      await _surgeryRepo.scheduleSurgery(newSurgery);

      // 2. Mark the existing surgery record as postponed
      final updatedOld = surgery.copyWith(
        status: SurgeryStatus.postponed.name,
        postponementReason: reason,
        updatedAt: DateTime.now(),
      );

      await _surgeryRepo.updateSurgery(updatedOld);

      Get.snackbar(
        'Surgery Postponed',
        'Postponed to: ${newDate.toLocal()}\nNew entry created and linked.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar('Error', 'Failed to postpone surgery: $e', snackPosition: SnackPosition.BOTTOM);
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateSurgeryRecord(
    SurgeryActionOrder surgery, {
    String? operatingRoom,
    int? priority,
    DateTime? scheduledDateTime,
    String? operationName,
    String? preOpDiagnosis,
    String? patientPosition,
    String? anesthesiaType,
    String? surgeonName,
    String? assistantSurgeon,
    String? scrubNurse,
    String? circulatingNurse,
    String? anesthesiaDoctor,
    String? anesthesiologist,
    String? anesthesiaTechnician,
    String? findings,
    String? procedureDescription,
    String? postOpPlan,
    String? postOpDiagnosis,
    String? surgicalNotes,
    List<String>? attachments,
    SurgeryStatus? status,
    String? cancelReason,
    String? postponementReason,
  }) async {
    try {
      isLoading.value = true;
      final effectiveAnesDoc = anesthesiaDoctor ?? anesthesiologist ?? surgery.effectiveAnesthesiaDoctor;

      final currentAnes = surgery.anesthesiaRecord ?? const AnesthesiaRecord();
      final updatedAnes = currentAnes.copyWith(
        providerName: effectiveAnesDoc,
        technicianName: anesthesiaTechnician ?? currentAnes.technicianName,
        anesthesiaType: anesthesiaType ?? currentAnes.anesthesiaType,
      );

      final currentNurse = surgery.nursingRecord ?? const NursingRecord();
      final updatedNurse = currentNurse.copyWith(
        scrubNurse: scrubNurse ?? currentNurse.scrubNurse,
        circulatingNurse: circulatingNurse ?? currentNurse.circulatingNurse,
      );

      final currentOp = surgery.operativeReport ?? const OperativeReport();
      final updatedOp = currentOp.copyWith(
        primarySurgeon: surgeonName ?? currentOp.primarySurgeon,
        assistantSurgeon: assistantSurgeon ?? currentOp.assistantSurgeon,
        patientPosition: patientPosition ?? currentOp.patientPosition,
        preOpDiagnosis: preOpDiagnosis ?? currentOp.preOpDiagnosis,
        postOpDiagnosis: postOpDiagnosis ?? currentOp.postOpDiagnosis,
        procedureDescription: procedureDescription ?? currentOp.procedureDescription,
        findings: findings ?? currentOp.findings,
        postOpPlan: postOpPlan ?? currentOp.postOpPlan,
        surgicalNotes: surgicalNotes ?? currentOp.surgicalNotes,
      );

      final updated = surgery.copyWith(
        priority: priority != null ? ActionPriority.fromLevel(priority) : surgery.priority,
        status: (status?.name) ?? surgery.status,
        procedureName: operationName ?? surgery.procedureName,
        preferredDate: scheduledDateTime ?? surgery.preferredDate,
        operatingRoom: operatingRoom ?? surgery.operatingRoom,
        cancelReason: cancelReason ?? surgery.cancelReason,
        postponementReason: postponementReason ?? surgery.postponementReason,
        attachments: attachments ?? surgery.attachments,
        anesthesiaRecord: updatedAnes,
        nursingRecord: updatedNurse,
        operativeReport: updatedOp,
        updatedAt: DateTime.now(),
      );

      await _surgeryRepo.updateSurgery(updated);
      Get.snackbar(
        'Surgery Updated',
        'Surgical record saved successfully.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar('Error', 'Failed to update surgery: $e', snackPosition: SnackPosition.BOTTOM);
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> completeSurgery(
    SurgeryActionOrder surgery, {
    String? operatingRoom,
    int? priority,
    DateTime? scheduledDateTime,
    String? operationName,
    String? preOpDiagnosis,
    String? patientPosition,
    String? anesthesiaType,
    String? surgeonName,
    String? assistantSurgeon,
    String? scrubNurse,
    String? circulatingNurse,
    String? anesthesiaDoctor,
    String? anesthesiologist,
    String? anesthesiaTechnician,
    String? findings,
    String? procedureDescription,
    String? postOpPlan,
    String? postOpDiagnosis,
    String? surgicalNotes,
    List<String>? attachments,
  }) async {
    await updateSurgeryRecord(
      surgery,
      operatingRoom: operatingRoom,
      priority: priority,
      scheduledDateTime: scheduledDateTime,
      operationName: operationName,
      preOpDiagnosis: preOpDiagnosis,
      patientPosition: patientPosition,
      anesthesiaType: anesthesiaType,
      surgeonName: surgeonName,
      assistantSurgeon: assistantSurgeon,
      scrubNurse: scrubNurse,
      circulatingNurse: circulatingNurse,
      anesthesiaDoctor: anesthesiaDoctor,
      anesthesiologist: anesthesiologist,
      anesthesiaTechnician: anesthesiaTechnician,
      findings: findings,
      procedureDescription: procedureDescription,
      postOpPlan: postOpPlan,
      postOpDiagnosis: postOpDiagnosis,
      surgicalNotes: surgicalNotes,
      attachments: attachments,
      status: SurgeryStatus.completed,
    );
  }

  Future<void> addOT(OperationTheater ot) async {
    try {
      isLoading.value = true;
      final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
      final history = ot.history.isEmpty
          ? [
              MasterDataAuditEvent(
                eventId: 'audit_${DateTime.now().millisecondsSinceEpoch}',
                timestamp: DateTime.now(),
                userId: user?.uid ?? 'system',
                userName: user?.name ?? 'System',
                action: 'create',
                reason: 'Operation theater created',
              )
            ]
          : ot.history;
      final otToSave = ot.copyWith(history: history);
      await _surgeryRepo.addOT(otToSave);
      Get.snackbar('Success', 'Operation Theater "${ot.name}" added successfully', snackPosition: SnackPosition.BOTTOM);
    } catch (e) {
      Get.snackbar('Error', 'Failed to add operation theater: $e', snackPosition: SnackPosition.BOTTOM);
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateOT(OperationTheater ot, {String? reason}) async {
    try {
      isLoading.value = true;
      final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
      final audit = MasterDataAuditEvent(
        eventId: 'audit_${DateTime.now().millisecondsSinceEpoch}',
        timestamp: DateTime.now(),
        userId: user?.uid ?? 'system',
        userName: user?.name ?? 'System',
        action: 'update',
        reason: reason ?? 'Operation theater updated',
      );
      final updatedOT = ot.copyWith(
        history: [...ot.history, audit],
      );
      await _surgeryRepo.updateOT(updatedOT);
      Get.snackbar('Success', 'Operation Theater updated successfully', snackPosition: SnackPosition.BOTTOM);
    } catch (e) {
      Get.snackbar('Error', 'Failed to update operation theater: $e', snackPosition: SnackPosition.BOTTOM);
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> archiveOT(OperationTheater ot, {required String reason}) async {
    try {
      isLoading.value = true;
      final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
      final audit = MasterDataAuditEvent(
        eventId: 'audit_${DateTime.now().millisecondsSinceEpoch}',
        timestamp: DateTime.now(),
        userId: user?.uid ?? 'system',
        userName: user?.name ?? 'System',
        action: 'archive',
        reason: reason,
      );
      final updatedOT = ot.copyWith(
        isActive: false,
        history: [...ot.history, audit],
      );
      await _surgeryRepo.updateOT(updatedOT);
      Get.snackbar('OT Archived', 'Operation Theater "${ot.name}" has been archived', snackPosition: SnackPosition.BOTTOM);
    } catch (e) {
      Get.snackbar('Error', 'Failed to archive operation theater: $e', snackPosition: SnackPosition.BOTTOM);
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> reactivateOT(OperationTheater ot, {String? reason}) async {
    try {
      isLoading.value = true;
      final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
      final audit = MasterDataAuditEvent(
        eventId: 'audit_${DateTime.now().millisecondsSinceEpoch}',
        timestamp: DateTime.now(),
        userId: user?.uid ?? 'system',
        userName: user?.name ?? 'System',
        action: 'reactivate',
        reason: reason ?? 'Operation theater reactivated',
      );
      final updatedOT = ot.copyWith(
        isActive: true,
        history: [...ot.history, audit],
      );
      await _surgeryRepo.updateOT(updatedOT);
      Get.snackbar('OT Reactivated', 'Operation Theater "${ot.name}" is now active', snackPosition: SnackPosition.BOTTOM);
    } catch (e) {
      Get.snackbar('Error', 'Failed to reactivate operation theater: $e', snackPosition: SnackPosition.BOTTOM);
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> deleteOT(String otId) async {
    try {
      isLoading.value = true;
      await _surgeryRepo.deleteOT(otId);
      Get.snackbar('Success', 'Operation Theater archived successfully', snackPosition: SnackPosition.BOTTOM);
    } catch (e) {
      Get.snackbar('Error', 'Failed to delete operation theater: $e', snackPosition: SnackPosition.BOTTOM);
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateSurgeryRoomAndPriority(
    SurgeryActionOrder surgery, {
    required String operatingRoom,
    required int priority,
  }) async {
    try {
      isLoading.value = true;
      final updated = surgery.copyWith(
        operatingRoom: operatingRoom,
        priority: ActionPriority.fromLevel(priority),
        updatedAt: DateTime.now(),
      );
      await _surgeryRepo.updateSurgery(updated);
      final roomName = operationTheaters
              .firstWhereOrNull((ot) => ot.id == operatingRoom)
              ?.name ??
          (operatingRoom.isEmpty ? 'Unassigned' : operatingRoom);
      Get.snackbar(
        'OT & Priority Updated',
        'Assigned to $roomName with Order #$priority',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar('Error', 'Failed to update OT/Priority: $e', snackPosition: SnackPosition.BOTTOM);
    } finally {
      isLoading.value = false;
    }
  }
}

