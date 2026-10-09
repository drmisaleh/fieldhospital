import 'dart:async';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/consent.dart';
import '../../../../data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';
import '../../patient/widgets/consents/consent_gate.dart';
import '../../../../data/models/surgical_dossier_models.dart';
import '../../../../data/models/operation_theater.dart';
import '../../../../data/models/master_data_audit_event.dart';
import '../../../../data/repositories/surgery_repository.dart';
import '../../../../data/services/auth_service.dart';
import '../../auth/controllers/auth_controller.dart';

/// Thrown before a write that would put two cases in one theatre at the
/// same time. The message names the case already there.
class TheatreConflictException implements Exception {
  final SurgeryActionOrder occupying;
  final String theatreName;
  TheatreConflictException(this.occupying, this.theatreName);

  String get message =>
      '$theatreName already has ${occupying.procedureName} '
      'at ${DateFormat('dd MMM HH:mm').format(occupying.scheduledDateTime)}. '
      'Pick another time or theatre, or move that case first.';

  @override
  String toString() => message;
}

class SurgeryController extends GetxController {
  final SurgeryRepository _surgeryRepo;

  /// Two cases booked closer than this in one theatre are one slot. The
  /// queue is spaced at this cadence when it is reordered, so anything
  /// nearer is not a sequence, it is a collision.
  static const Duration theatreSlot = Duration(minutes: 30);

  final RxList<SurgeryActionOrder> surgeries = <SurgeryActionOrder>[].obs;

  /// The consents of the encounters on the board and of the open dossier,
  /// so each case can show where it stands (consentFor).
  final RxList<ConsentRecord> consents = <ConsentRecord>[].obs;
  StreamSubscription<List<ConsentRecord>>? _consentsSub;
  Set<String> _consentEncounterIds = const {};
  String? _dossierEncounterId;
  final RxList<SurgeryActionOrder> filteredSurgeries =
      <SurgeryActionOrder>[].obs;

  // Filters
  final RxBool isLiveToday = true.obs;
  final Rxn<DateTime> filterDate = Rxn<DateTime>();
  final Rxn<DateTime> filterEndDate = Rxn<DateTime>();
  final RxString filterRoom = ''.obs;
  final RxString filterSurgeon = ''.obs;
  final RxString filterQuery = ''.obs;

  final RxBool isLoading = false.obs;

  /// Whether the surgical queue has produced its first result.
  ///
  /// An empty [surgeries] means "none scheduled" only once this is true;
  /// before that it means "not loaded yet". Callers that resolve a case by id
  /// need to tell those apart, or a deep link renders as "case not found"
  /// during the moment before the stream arrives.
  final RxBool surgeriesLoaded = false.obs;
  final RxList<OperationTheater> operationTheaters = <OperationTheater>[].obs;
  final RxList<SurgicalProcedure> selectedSurgeryProcedures =
      <SurgicalProcedure>[].obs;

  // Perioperative Dossier Reactive State
  final Rxn<WhoSurgicalChecklist> activeWhoChecklist =
      Rxn<WhoSurgicalChecklist>();
  final Rxn<SurgicalAnesthesiaRecord> activeAnesthesiaRecord =
      Rxn<SurgicalAnesthesiaRecord>();
  final Rxn<PerioperativeNurseRecord> activeNurseRecord =
      Rxn<PerioperativeNurseRecord>();
  final Rxn<PacuRecoveryRecord> activePacuRecord =
      Rxn<PacuRecoveryRecord>();

  String? _boundSurgeryId;
  String? _boundDossierSurgeryId;
  bool _streamsBound = false;

  // Held explicitly rather than via Rx.bindStream: bindStream appends a
  // subscription and never cancels the previous one, so every dossier opened
  // would leave a live writer pointed at the same Rxn.
  final List<StreamSubscription<dynamic>> _dossierSubscriptions =
      <StreamSubscription<dynamic>>[];
  StreamSubscription<List<SurgeryActionOrder>>? _queueSubscription;
  Worker? _readerWorker;
  StreamSubscription<List<SurgicalProcedure>>? _proceduresSubscription;

  SurgeryController(this._surgeryRepo);

  /// Returns the start of the 24-hour OT operational day for [anchor] (defaults to `DateTime.now()`).
  /// The OT workflow runs from 08:00 AM on the operational start date to 08:00 AM the next day.
  /// If [anchor] is before 08:00 AM, the operational day started yesterday at 08:00 AM.
  static DateTime getOperationalDayStart([DateTime? anchor]) {
    final now = anchor ?? DateTime.now();
    if (now.hour < 8) {
      final yesterday = now.subtract(const Duration(days: 1));
      return DateTime(yesterday.year, yesterday.month, yesterday.day, 8, 0, 0);
    } else {
      return DateTime(now.year, now.month, now.day, 8, 0, 0);
    }
  }

  /// Returns the end of the 24-hour OT operational day for [anchor] (defaults to `DateTime.now()`).
  static DateTime getOperationalDayEnd([DateTime? anchor]) {
    final start = getOperationalDayStart(anchor);
    return DateTime(start.year, start.month, start.day + 1, 8, 0, 0);
  }

  @override
  void onInit() {
    super.onInit();

    // Set up auto-filtering
    ever(surgeries, (_) => _applyFilters());
    ever(isLiveToday, (_) => _applyFilters());
    ever(filterDate, (_) => _applyFilters());
    ever(filterEndDate, (_) => _applyFilters());
    ever(filterRoom, (_) => _applyFilters());
    ever(filterSurgeon, (_) => _applyFilters());
    ever(filterQuery, (_) => _applyFilters());
    ever(surgeries, (_) => _followConsents());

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
    if (Get.isRegistered<AuthController>()) {
      _readerWorker = Get.find<AuthController>().everReader((_) {
        if (!_streamsBound) return;
        surgeries.clear();
        surgeriesLoaded.value = false;
        _openSurgicalQueue();
      });
    }
    authService.onAuthStateChanged.listen((user) {
      if (user != null && !_streamsBound) {
        _bindDataStreams();
      }
    });
  }

  void _bindDataStreams() {
    _streamsBound = true;
    _openSurgicalQueue();
    operationTheaters.bindStream(_surgeryRepo.getOTsStream());
  }

  /// Surgery orders are read by the chart or the theatre (20261026100000), so
  /// the queue is reopened for each new reader rather than kept from the
  /// last one.
  void _openSurgicalQueue() {
    _queueSubscription?.cancel();
    _queueSubscription = LiveSubscription('Theatre queue', () => _surgeryRepo.getSurgicalQueue(), (value) {
      surgeries.assignAll(value);
      surgeriesLoaded.value = true;
    });
  }

  void _applyFilters() {
    var list = surgeries.toList();

    // 1. Filter by Date or Date Range (inclusive)
    if (isLiveToday.value) {
      final start = getOperationalDayStart();
      final end = getOperationalDayEnd();
      list = list.where((s) {
        final status = SurgeryStatus.fromString(s.status);
        final isActivelyInPipeline = status == SurgeryStatus.called ||
            status == SurgeryStatus.preOpCheckedIn ||
            status == SurgeryStatus.inProgress ||
            status == SurgeryStatus.postOpRecovery;

        // Carry-Over Rule: Patients currently receiving active care in OT/PACU/Holding
        // must never disappear from the live screen during shift transitions.
        if (isActivelyInPipeline) {
          return true;
        }

        // Standard Operational Shift Window (08:00 AM to 08:00 AM next day)
        final sched = s.scheduledDateTime;
        final inOperationalWindow =
            (sched.isAfter(start) || sched.isAtSameMomentAs(start)) &&
                sched.isBefore(end);
        if (inOperationalWindow) {
          return true;
        }

        // Early Morning Safety Fallback:
        // Include pending/scheduled cases from the same calendar day morning (00:00 - 08:00 AM)
        final isPendingOrScheduled =
            status == SurgeryStatus.pending || status == SurgeryStatus.scheduled;
        if (isPendingOrScheduled) {
          final calDayMidnight = DateTime(start.year, start.month, start.day, 0, 0, 0);
          if ((sched.isAfter(calDayMidnight) || sched.isAtSameMomentAs(calDayMidnight)) &&
              sched.isBefore(start)) {
            return true;
          }
        }

        return false;
      }).toList();
    } else if (filterDate.value != null) {
      final start = DateTime(
        filterDate.value!.year,
        filterDate.value!.month,
        filterDate.value!.day,
        0,
        0,
        0,
      );
      final end = filterEndDate.value != null
          ? DateTime(
              filterEndDate.value!.year,
              filterEndDate.value!.month,
              filterEndDate.value!.day,
              23,
              59,
              59,
              999,
            )
          : DateTime(
              filterDate.value!.year,
              filterDate.value!.month,
              filterDate.value!.day,
              23,
              59,
              59,
              999,
            );

      list = list.where((s) {
        final sched = s.scheduledDateTime;
        return (sched.isAfter(start) || sched.isAtSameMomentAs(start)) &&
            (sched.isBefore(end) || sched.isAtSameMomentAs(end));
      }).toList();
    }

    // 2. Filter by Room / Operation Theater
    if (filterRoom.value.isNotEmpty) {
      final room = filterRoom.value.toLowerCase().trim();
      list = list.where((s) {
        final opRoom = (s.operatingRoom ?? '').toLowerCase();
        if (opRoom == room) return true;
        final matchedOT = operationTheaters.firstWhereOrNull(
          (ot) => ot.id == s.operatingRoom,
        );
        if (matchedOT != null &&
            (matchedOT.name.toLowerCase() == room ||
                matchedOT.code.toLowerCase() == room)) {
          return true;
        }
        return opRoom.contains(room);
      }).toList();
    }

    // 3. Filter by Surgeon
    if (filterSurgeon.value.isNotEmpty) {
      final surgeon = filterSurgeon.value.toLowerCase().trim();
      list = list
          .where((s) => s.surgeonName.toLowerCase().contains(surgeon))
          .toList();
    }

    // 4. Free-Text Search Query (Patient ID, Procedure Name, Surgeon, Notes)
    if (filterQuery.value.trim().isNotEmpty) {
      final query = filterQuery.value.toLowerCase().trim();
      list = list.where((s) {
        if (s.patientId.toLowerCase().contains(query)) return true;
        if (s.procedureName.toLowerCase().contains(query)) return true;
        if (s.displayProcedureNames.toLowerCase().contains(query)) return true;
        if (s.surgeonName.toLowerCase().contains(query)) return true;
        if ((s.operatingRoom ?? '').toLowerCase().contains(query)) return true;
        return false;
      }).toList();
    }

    // Sort by sequence (ascending 1, 2, 3...; 0 unsequenced placed after sequenced) then scheduled time
    list.sort((a, b) {
      if (a.sequence > 0 && b.sequence > 0) {
        final sComp = a.sequence.compareTo(b.sequence);
        if (sComp != 0) return sComp;
      } else if (a.sequence > 0) {
        return -1;
      } else if (b.sequence > 0) {
        return 1;
      }
      return a.scheduledDateTime.compareTo(b.scheduledDateTime);
    });

    filteredSurgeries.assignAll(list);
  }

  // Categorized List Getters
  /// The queue in the order the coordinator set: by sequence, then by time
  /// for cases that were never sequenced. Reordering changes the sequence
  /// and nothing else, so a case keeps the time it was actually booked for.
  List<SurgeryActionOrder> get scheduledSurgeries => filteredSurgeries
      .where(
        (s) =>
            SurgeryStatus.fromString(s.status) == SurgeryStatus.pending ||
            SurgeryStatus.fromString(s.status) == SurgeryStatus.scheduled,
      )
      .toList()
    ..sort(compareQueueOrder);

  /// Sequenced cases first in sequence order, then the rest by time.
  static int compareQueueOrder(SurgeryActionOrder a, SurgeryActionOrder b) {
    final aSeq = a.sequence > 0;
    final bSeq = b.sequence > 0;
    if (aSeq && bSeq && a.sequence != b.sequence) return a.sequence.compareTo(b.sequence);
    if (aSeq != bSeq) return aSeq ? -1 : 1;
    return a.scheduledDateTime.compareTo(b.scheduledDateTime);
  }

  List<SurgeryActionOrder> get calledSurgeries => filteredSurgeries
      .where((s) => SurgeryStatus.fromString(s.status) == SurgeryStatus.called)
      .toList();

  List<SurgeryActionOrder> get preOpSurgeries => filteredSurgeries
      .where(
        (s) =>
            SurgeryStatus.fromString(s.status) == SurgeryStatus.preOpCheckedIn,
      )
      .toList();

  List<SurgeryActionOrder> get inOTSurgeries => filteredSurgeries
      .where(
        (s) => SurgeryStatus.fromString(s.status) == SurgeryStatus.inProgress,
      )
      .toList();

  List<SurgeryActionOrder> get pacuSurgeries => filteredSurgeries
      .where(
        (s) =>
            SurgeryStatus.fromString(s.status) == SurgeryStatus.postOpRecovery,
      )
      .toList();

  List<SurgeryActionOrder> get completedSurgeries => filteredSurgeries
      .where(
        (s) => SurgeryStatus.fromString(s.status) == SurgeryStatus.completed,
      )
      .toList();

  /// Returns the surgery currently holding the specified Operating Theater,
  /// excluding an optional [excludeSurgeryId]. Checks all raw surgeries in progress.
  SurgeryActionOrder? getOccupyingSurgeryForOT(
    String otId, {
    String? excludeSurgeryId,
  }) {
    if (otId.trim().isEmpty ||
        otId.toLowerCase() == 'tbd' ||
        otId.toLowerCase() == 'unassigned') {
      return null;
    }
    return surgeries.firstWhereOrNull((s) {
      if (excludeSurgeryId != null && s.id == excludeSurgeryId) return false;
      final st = SurgeryStatus.fromString(s.status);
      if (st != SurgeryStatus.inProgress) return false;
      final room = s.operatingRoom?.trim();
      if (room == null ||
          room.isEmpty ||
          room.toLowerCase() == 'tbd' ||
          room.toLowerCase() == 'unassigned') {
        return false;
      }
      if (room.toLowerCase() == otId.toLowerCase()) return true;
      final matchedOT = operationTheaters.firstWhereOrNull(
        (ot) =>
            ot.id == room ||
            ot.name.toLowerCase() == room.toLowerCase() ||
            ot.code.toLowerCase() == room.toLowerCase(),
      );
      final targetOT = operationTheaters.firstWhereOrNull(
        (ot) =>
            ot.id == otId ||
            ot.name.toLowerCase() == otId.toLowerCase() ||
            ot.code.toLowerCase() == otId.toLowerCase(),
      );
      if (matchedOT != null && targetOT != null && matchedOT.id == targetOT.id) {
        return true;
      }
      return matchedOT?.id == otId ||
          matchedOT?.name.toLowerCase() == otId.toLowerCase() ||
          matchedOT?.code.toLowerCase() == otId.toLowerCase();
    });
  }

  /// True when [room] and [otId] name the same theatre, by id, name or code.
  bool _sameTheatre(String? room, String otId) {
    final r = room?.trim();
    if (r == null || r.isEmpty || _isUnassigned(r) || _isUnassigned(otId)) {
      return false;
    }
    if (r.toLowerCase() == otId.toLowerCase()) return true;
    OperationTheater? resolve(String key) => operationTheaters.firstWhereOrNull(
      (ot) =>
          ot.id == key ||
          ot.name.toLowerCase() == key.toLowerCase() ||
          ot.code.toLowerCase() == key.toLowerCase(),
    );
    final a = resolve(r);
    final b = resolve(otId);
    return a != null && b != null && a.id == b.id;
  }

  static bool _isUnassigned(String room) {
    final r = room.trim().toLowerCase();
    return r.isEmpty || r == 'tbd' || r == 'unassigned';
  }

  static bool _holdsASlot(SurgeryActionOrder s) {
    final st = SurgeryStatus.fromString(s.status);
    return st == SurgeryStatus.pending ||
        st == SurgeryStatus.scheduled ||
        st == SurgeryStatus.called ||
        st == SurgeryStatus.preOpCheckedIn ||
        st == SurgeryStatus.inProgress;
  }

  /// The case already booked in [operatingRoom] within [theatreSlot] of
  /// [scheduledAt], or null when the slot is free. A case whose time is
  /// still to be decided holds no slot; neither does an unassigned room.
  SurgeryActionOrder? findTheatreConflict({
    required String? operatingRoom,
    required DateTime? scheduledAt,
    bool isTimeTBD = false,
    String? excludeSurgeryId,
  }) {
    if (operatingRoom == null || _isUnassigned(operatingRoom)) return null;
    if (scheduledAt == null || isTimeTBD) return null;
    return surgeries.firstWhereOrNull((s) {
      if (excludeSurgeryId != null && s.id == excludeSurgeryId) return false;
      if (!_holdsASlot(s) || s.isTimeTBD) return false;
      if (!_sameTheatre(s.operatingRoom, operatingRoom)) return false;
      return s.scheduledDateTime.difference(scheduledAt).abs() < theatreSlot;
    });
  }

  /// Refuses a booking that collides with one already in the theatre.
  void _refuseTheatreConflict({
    required String? operatingRoom,
    required DateTime? scheduledAt,
    bool isTimeTBD = false,
    String? excludeSurgeryId,
  }) {
    final clash = findTheatreConflict(
      operatingRoom: operatingRoom,
      scheduledAt: scheduledAt,
      isTimeTBD: isTimeTBD,
      excludeSurgeryId: excludeSurgeryId,
    );
    if (clash != null) {
      throw TheatreConflictException(clash, getRoomDisplayName(operatingRoom));
    }
  }

  /// Checks if an Operating Theater is currently holding a patient.
  bool isOTHoldingPatient(String otId, {String? excludeSurgeryId}) {
    return getOccupyingSurgeryForOT(otId, excludeSurgeryId: excludeSurgeryId) != null;
  }

  /// Resolves the human-readable display name for an Operating Theater room ID or string.
  String getRoomDisplayName(String? room) {
    if (room == null ||
        room.trim().isEmpty ||
        room.toLowerCase() == 'tbd' ||
        room.toLowerCase() == 'unassigned') {
      return 'Unassigned';
    }
    final ot = operationTheaters.firstWhereOrNull(
      (o) =>
          o.id == room ||
          o.name.toLowerCase() == room.toLowerCase() ||
          o.code.toLowerCase() == room.toLowerCase(),
    );
    return ot != null ? ot.name : room;
  }

  SurgeryActionOrder? getActiveSurgeryForOT(String otId) {
    return getOccupyingSurgeryForOT(otId);
  }

  List<SurgeryActionOrder> getUpcomingForOT(String otId) {
    return filteredSurgeries.where((s) {
      final st = SurgeryStatus.fromString(s.status);
      final isQueued =
          st == SurgeryStatus.pending ||
          st == SurgeryStatus.scheduled ||
          st == SurgeryStatus.called ||
          st == SurgeryStatus.preOpCheckedIn;
      if (!isQueued) return false;
      if (s.operatingRoom == otId) return true;
      final matchedOT = operationTheaters.firstWhereOrNull(
        (ot) => ot.id == s.operatingRoom,
      );
      return matchedOT?.id == otId ||
          matchedOT?.name == otId ||
          matchedOT?.code == otId;
    }).toList();
  }

  /// Returns true if the surgery is actively in the pipeline (in Pre-Op, OT, or PACU)
  /// but originated prior to the current operational 24-hour shift start.
  bool isShiftCarryover(SurgeryActionOrder surgery) {
    if (!isLiveToday.value) return false;
    final opStart = getOperationalDayStart();
    final status = SurgeryStatus.fromString(surgery.status);
    final isActivelyInPipeline = status == SurgeryStatus.called ||
        status == SurgeryStatus.preOpCheckedIn ||
        status == SurgeryStatus.inProgress ||
        status == SurgeryStatus.postOpRecovery;

    return isActivelyInPipeline && surgery.scheduledDateTime.isBefore(opStart);
  }

  void setLiveTodayFilter() {
    isLiveToday.value = true;
    filterDate.value = getOperationalDayStart();
    filterEndDate.value = null;
    _applyFilters();
  }

  void setDateFilter(DateTime? date) {
    isLiveToday.value = false;
    if (filterDate.value == date && filterEndDate.value == null) {
      _applyFilters();
      return;
    }
    filterDate.value = date;
    filterEndDate.value = null;
  }

  void setDateRangeFilter(DateTime? start, DateTime? end) {
    isLiveToday.value = false;
    if (filterDate.value == start && filterEndDate.value == end) {
      _applyFilters();
      return;
    }
    filterDate.value = start;
    filterEndDate.value = end;
  }

  void setRoomFilter(String room) {
    filterRoom.value = room;
  }

  void setSurgeonFilter(String surgeon) {
    filterSurgeon.value = surgeon;
  }

  void setSearchQuery(String query) {
    filterQuery.value = query;
  }

  void clearFilters() {
    isLiveToday.value = false;
    filterDate.value = null;
    filterEndDate.value = null;
    filterRoom.value = '';
    filterSurgeon.value = '';
    filterQuery.value = '';
  }

  Future<String?> scheduleSurgery({
    required String patientId,
    required String encounterId,
    required String surgeonName,
    required String operationName,
    required DateTime scheduledDateTime,
    required String operatingRoom,
    required String providerName,
    int sequence = 0,
    String urgency = 'urgent',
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
      _refuseTheatreConflict(
        operatingRoom: operatingRoom,
        scheduledAt: scheduledDateTime,
      );
      final newSurgery = SurgeryActionOrder(
        id: '',
        patientId: patientId,
        encounterId: encounterId,
        planId: '',
        requestedBy: providerName,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        sequence: sequence,
        urgency: urgency,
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
      AppToast.snackbar(
        'Surgery Scheduled',
        'Procedure: $operationName\nStatus: ${status.displayName}\nDate: ${scheduledDateTime.toLocal()}',
        snackPosition: SnackPosition.BOTTOM,
      );
      return newId;
    } catch (e) {
      AppToast.snackbar(
        'Scheduling Failed',
        e.toString(),
        snackPosition: SnackPosition.BOTTOM,
      );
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
      AppToast.snackbar(
        'Anesthesia Record Updated',
        'Provider: ${anesthesia.providerName ?? "Unassigned"} • ${anesthesia.anesthesiaType ?? ""}',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      AppToast.snackbar(
        'Error',
        'Failed to update anesthesia: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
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
      AppToast.snackbar(
        'Nursing Record Updated',
        'Scrub: ${nursing.scrubNurse ?? "N/A"} • Circulating: ${nursing.circulatingNurse ?? "N/A"}',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      AppToast.snackbar(
        'Error',
        'Failed to update nursing record: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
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
        AppToast.snackbar(
          'Operative Report Updated',
          'Primary Surgeon: ${opReport.primarySurgeon ?? "N/A"}',
          snackPosition: SnackPosition.BOTTOM,
        );
      }
    } catch (e) {
      AppToast.snackbar(
        'Error',
        'Failed to update operative report: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  void bindProceduresForSurgery(String surgeryId) {
    if (_boundSurgeryId == surgeryId) return;
    _boundSurgeryId = surgeryId;
    _proceduresSubscription?.cancel();
    selectedSurgeryProcedures.clear();
    _proceduresSubscription = LiveSubscription('Operations', () => _surgeryRepo
        .getSurgeryProcedures(surgeryId), selectedSurgeryProcedures.assignAll);
  }

  void bindSurgicalDossier(String surgeryId) {
    if (surgeryId.isEmpty) return;
    if (_boundDossierSurgeryId == surgeryId) return;
    _boundDossierSurgeryId = surgeryId;
    _dossierEncounterId = surgeries
        .firstWhereOrNull((s) => s.id == surgeryId)
        ?.encounterId;
    _followConsents();

    // Drop the previous case's subscriptions *and* its values before the new
    // streams emit. Otherwise the dossier renders the last case's checklist,
    // anesthesia record and Aldrete score under this patient's banner for as
    // long as the first emission takes.
    _cancelDossierSubscriptions();
    activeWhoChecklist.value = null;
    activeAnesthesiaRecord.value = null;
    activeNurseRecord.value = null;
    activePacuRecord.value = null;

    _dossierSubscriptions.addAll([
      LiveSubscription('WHO checklist', () => _surgeryRepo
          .getWhoChecklist(surgeryId), (v) => activeWhoChecklist.value = v),
      LiveSubscription('Anaesthesia record', () => _surgeryRepo
          .getSurgicalAnesthesiaRecord(surgeryId), (v) => activeAnesthesiaRecord.value = v),
      LiveSubscription('Theatre nursing', () => _surgeryRepo
          .getPerioperativeNurseRecord(surgeryId), (v) => activeNurseRecord.value = v),
      LiveSubscription('Recovery record', () => _surgeryRepo
          .getPacuRecoveryRecord(surgeryId), (v) => activePacuRecord.value = v),
    ]);
    bindProceduresForSurgery(surgeryId);
  }

  void _cancelDossierSubscriptions() {
    for (final subscription in _dossierSubscriptions) {
      subscription.cancel();
    }
    _dossierSubscriptions.clear();
  }

  /// The case the dossier streams are currently pointed at, or null if none.
  String? get boundDossierSurgeryId => _boundDossierSurgeryId;

  // --- Case-scoped dossier accessors ---
  //
  // Dossier state lives on this controller, which is a singleton, so a value
  // can belong to a case other than the one being rendered. Read module state
  // through these accessors and never off the Rxn directly: they return null
  // rather than another patient's record.

  WhoSurgicalChecklist? whoChecklistFor(String surgeryId) =>
      _forSurgery(activeWhoChecklist.value, surgeryId, (r) => r.surgeryId);

  SurgicalAnesthesiaRecord? anesthesiaRecordFor(String surgeryId) =>
      _forSurgery(activeAnesthesiaRecord.value, surgeryId, (r) => r.surgeryId);

  PerioperativeNurseRecord? nurseRecordFor(String surgeryId) =>
      _forSurgery(activeNurseRecord.value, surgeryId, (r) => r.surgeryId);

  PacuRecoveryRecord? pacuRecordFor(String surgeryId) =>
      _forSurgery(activePacuRecord.value, surgeryId, (r) => r.surgeryId);

  List<SurgicalProcedure> proceduresFor(String surgeryId) {
    if (surgeryId.isEmpty) return const [];
    return selectedSurgeryProcedures
        .where((p) => p.surgeryId == surgeryId)
        .toList();
  }

  T? _forSurgery<T>(T? record, String surgeryId, String Function(T) surgeryIdOf) {
    if (record == null || surgeryId.isEmpty) return null;
    return surgeryIdOf(record) == surgeryId ? record : null;
  }

  /// The clinician a dossier write is attributed to.
  ///
  /// Attribution is applied here rather than in each dialog: every record
  /// carried `createdBy: 'System'` because no call site remembered to set it,
  /// and a clinical record that cannot say who wrote it is not much of a
  /// record. A new write path gets attribution for free.
  ({String name, String? id}) get _actor {
    final user = Get.isRegistered<AuthService>()
        ? Get.find<AuthService>().currentUser
        : null;
    return (name: user?.name ?? 'Clinician', id: user?.uid);
  }

  /// Records written before attribution existed say 'System'; treat those as
  /// unattributed so the first real save adopts them.
  static bool _isUnattributed(String createdBy) =>
      createdBy.isEmpty || createdBy == 'System';

  /// Whether a case is closed to further documentation.
  ///
  /// Once a case is completed or cancelled its modules are the record of what
  /// happened, and overwriting them after the fact is not editing, it is
  /// rewriting history. Correcting a closed case needs an addendum that
  /// appends rather than overwrites; until that exists, writes are refused.
  bool isCaseLocked(String surgeryId) {
    final surgery = surgeries.firstWhereOrNull((s) => s.id == surgeryId);
    if (surgery == null) return false;
    final status = SurgeryStatus.fromString(surgery.status);
    return status == SurgeryStatus.completed ||
        status == SurgeryStatus.cancelled;
  }

  /// Runs one dossier write with the rules every module shares: a closed case
  /// is refused, a stale version is reported as a conflict rather than
  /// silently overwriting, and failures never leave the spinner up.
  ///
  /// Returns whether the record was actually written. Callers must not report
  /// success on their own: this used to swallow every failure and return
  /// normally, so a dialog would close saying "Saved" while the write had been
  /// refused or rejected, and the entry never appeared in the dossier.
  Future<bool> _writeDossierModule({
    required String surgeryId,
    required String module,
    required String permission,
    required String successTitle,
    required String successMessage,
    required Future<void> Function() write,
  }) async {
    if (surgeryId.isEmpty) {
      // No case resolved: writing here would orphan the record against an
      // empty surgery id.
      _notify('No Case Selected', 'Cannot save a $module without a case.');
      return false;
    }
    // Backstop for the disabled controls in the view. The authoritative check
    // is the database's own has_permission(); this only stops a programmatic
    // write from slipping past the UI.
    if (Get.isRegistered<AuthController>() &&
        !Get.find<AuthController>().can(permission)) {
      _notify(
        'Not Permitted',
        'Your role cannot edit the $module for this case.',
      );
      return false;
    }
    if (isCaseLocked(surgeryId)) {
      _notify(
        'Case Closed',
        'This case is completed or cancelled. Its $module is read-only.',
      );
      return false;
    }
    try {
      isLoading.value = true;
      await write();
      _notify(successTitle, successMessage);
      return true;
    } on StaleDossierRecordException catch (e) {
      _notify('Save Rejected', e.toString());
      return false;
    } catch (e) {
      _notify('Save Failed', 'Could not save $module: $e');
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  /// Follows the consents of every encounter on the board, and the open
  /// dossier's, re-subscribing only when that set changes.
  void _followConsents() {
    final ids = {
      for (final s in surgeries) s.encounterId,
      ?_dossierEncounterId,
    }..removeWhere((id) => id.isEmpty);
    if (setEquals(ids, _consentEncounterIds)) return;
    _consentEncounterIds = ids;
    _consentsSub?.cancel();
    if (ids.isEmpty || !Get.isRegistered<DatabaseService>()) {
      consents.clear();
      return;
    }
    _consentsSub = LiveSubscription('Consents', () => Get.find<DatabaseService>()
        .getConsentsForEncountersStream(ids.toList()), consents.assignAll);
  }

  /// Where [surgery] stands for consent, as the database will hold it.
  ConsentStanding consentFor(SurgeryActionOrder surgery) => ConsentStanding.of(
    actionId: surgery.id,
    encounterId: surgery.encounterId,
    category: ActionCategory.surgery.name,
    consents: consents,
  );

  @override
  void onClose() {
    _consentsSub?.cancel();
    _cancelDossierSubscriptions();
    _proceduresSubscription?.cancel();
    _queueSubscription?.cancel();
    _readerWorker?.dispose();
    super.onClose();
  }

  Future<bool> saveWhoChecklist(WhoSurgicalChecklist checklist) {
    return _writeDossierModule(
      surgeryId: checklist.surgeryId,
      module: 'WHO checklist',
      permission: AppPermissions.editSurgicalChecklist,
      successTitle: 'Checklist Saved',
      successMessage: 'WHO Surgical Safety Checklist updated.',
      write: () {
        final actor = _actor;
        return _surgeryRepo.saveWhoChecklist(
          checklist.withPhaseAttribution(
            previous: whoChecklistFor(checklist.surgeryId),
            actorName: actor.name,
            actorId: actor.id,
            at: DateTime.now(),
          ),
        );
      },
    );
  }

  Future<bool> saveAnesthesiaRecord(SurgicalAnesthesiaRecord record) {
    return _writeDossierModule(
      surgeryId: record.surgeryId,
      module: 'anesthesia record',
      permission: AppPermissions.editAnesthesiaRecord,
      successTitle: 'Anesthesia Saved',
      successMessage: 'Anesthesia record updated.',
      write: () {
        final actor = _actor;
        final isFirstWrite = _isUnattributed(record.createdBy);
        return _surgeryRepo.saveSurgicalAnesthesiaRecord(
          record.copyWith(
            createdBy: isFirstWrite ? actor.name : record.createdBy,
            createdById: isFirstWrite ? actor.id : record.createdById,
            updatedBy: actor.name,
            updatedById: actor.id,
            updatedAt: DateTime.now(),
          ),
        );
      },
    );
  }

  Future<bool> saveNurseRecord(PerioperativeNurseRecord record) {
    return _writeDossierModule(
      surgeryId: record.surgeryId,
      module: 'nursing record',
      permission: AppPermissions.editPerioperativeNursing,
      successTitle: 'Nursing Record Saved',
      successMessage: 'Intra-op nursing & counts updated.',
      write: () {
        final actor = _actor;
        final isFirstWrite = _isUnattributed(record.createdBy);
        return _surgeryRepo.savePerioperativeNurseRecord(
          record.copyWith(
            createdBy: isFirstWrite ? actor.name : record.createdBy,
            createdById: isFirstWrite ? actor.id : record.createdById,
            updatedBy: actor.name,
            updatedById: actor.id,
            updatedAt: DateTime.now(),
          ),
        );
      },
    );
  }

  Future<bool> savePacuRecord(PacuRecoveryRecord record) {
    return _writeDossierModule(
      surgeryId: record.surgeryId,
      module: 'PACU record',
      permission: AppPermissions.managePacu,
      successTitle: 'PACU Record Saved',
      successMessage: 'PACU recovery record updated.',
      write: () {
        final actor = _actor;
        final isFirstWrite = _isUnattributed(record.createdBy);
        return _surgeryRepo.savePacuRecoveryRecord(
          record.copyWith(
            createdBy: isFirstWrite ? actor.name : record.createdBy,
            createdById: isFirstWrite ? actor.id : record.createdById,
            updatedBy: actor.name,
            updatedById: actor.id,
            updatedAt: DateTime.now(),
          ),
        );
      },
    );
  }

  Stream<List<SurgicalProcedure>> getProceduresStream(String surgeryId) {
    return _surgeryRepo.getSurgeryProcedures(surgeryId);
  }

  Future<String> addProcedure({
    required String surgeryId,
    required String patientId,
    required String encounterId,
    required String procedureName,
    AnatomicalRegion anatomicalRegion = AnatomicalRegion.abdomen,
    Laterality laterality = Laterality.na,
    String? specialty,
    String? surgeonName,
    String? surgeonId,
    String? assistantName,
    String? assistantId,
    bool isPrimary = false,
    DateTime? startTime,
    DateTime? endTime,
    String? findings,
    String? procedureDescription,
    String? surgicalTechnique,
    String? implantsOrHardware,
    String? preOpDiagnosis,
    String? postOpDiagnosis,
    String? patientPosition,
    String? surgicalNotes,
    String? postOpPlan,
    int? estimatedBloodLossMl,
  }) async {
    try {
      isLoading.value = true;
      final auth = Get.find<AuthService>();
      final now = DateTime.now();
      final procedure = SurgicalProcedure(
        id: '',
        surgeryId: surgeryId,
        patientId: patientId,
        encounterId: encounterId,
        procedureName: procedureName.trim(),
        anatomicalRegion: anatomicalRegion,
        laterality: laterality,
        specialty: specialty,
        isPrimary: isPrimary,
        surgeonName: surgeonName,
        surgeonId: surgeonId,
        assistantName: assistantName,
        assistantId: assistantId,
        startTime: startTime,
        endTime: endTime,
        findings: findings,
        procedureDescription: procedureDescription,
        surgicalTechnique: surgicalTechnique,
        implantsOrHardware: implantsOrHardware,
        preOpDiagnosis: preOpDiagnosis,
        postOpDiagnosis: postOpDiagnosis,
        patientPosition: patientPosition,
        surgicalNotes: surgicalNotes,
        postOpPlan: postOpPlan,
        estimatedBloodLossMl: estimatedBloodLossMl,
        createdBy: auth.currentUser?.name ?? 'Clinician',
        createdById: auth.currentUser?.uid,
        createdAt: now,
        updatedAt: now,
      );

      final id = await _surgeryRepo.addProcedure(procedure);
      AppToast.snackbar(
        'Procedure Added',
        '$procedureName recorded successfully.',
        snackPosition: SnackPosition.BOTTOM,
      );
      return id;
    } catch (e) {
      AppToast.snackbar(
        'Error',
        'Failed to add procedure: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
      rethrow;
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateProcedure(SurgicalProcedure procedure) async {
    try {
      isLoading.value = true;
      final updated = procedure.copyWith(updatedAt: DateTime.now());
      await _surgeryRepo.updateProcedure(updated);
      AppToast.snackbar(
        'Procedure Updated',
        '${procedure.procedureName} saved.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      AppToast.snackbar(
        'Error',
        'Failed to update procedure: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> deleteProcedure(String procedureId) async {
    try {
      isLoading.value = true;
      await _surgeryRepo.deleteProcedure(procedureId);
      AppToast.snackbar(
        'Procedure Deleted',
        'Procedure removed from operation.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      AppToast.snackbar(
        'Error',
        'Failed to delete procedure: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateSurgeryStatus(
    SurgeryActionOrder surgery,
    SurgeryStatus newStatus,
  ) async {
    if (!await ConsentGate.ensure(surgery, newStatus.name)) return;
    try {
      isLoading.value = true;
      final updated = surgery.copyWith(
        status: newStatus.name,
        updatedAt: DateTime.now(),
      );
      await _surgeryRepo.updateSurgery(updated);
      AppToast.snackbar(
        'Status Updated',
        'Surgery set to: ${newStatus.displayName}',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      AppToast.snackbar(
        'Error',
        'Failed to update status: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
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
      AppToast.snackbar(
        'Patient Called',
        '${surgery.procedureName} - Patient requested from ward to Recovery.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      AppToast.snackbar(
        'Error',
        'Failed to call patient: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> checkInToPreOp(
    SurgeryActionOrder surgery, {
    String? notes,
  }) async {
    if (!await ConsentGate.ensure(surgery, SurgeryStatus.preOpCheckedIn.name)) {
      return;
    }
    try {
      isLoading.value = true;
      final updated = surgery.copyWith(
        status: SurgeryStatus.preOpCheckedIn.name,
        preOpCheckedInAt: DateTime.now(),
        preOpNotes: notes ?? surgery.preOpNotes,
        updatedAt: DateTime.now(),
      );
      await _surgeryRepo.updateSurgery(updated);
      AppToast.snackbar(
        'Pre-Op Check-In',
        'Patient arrived at Recovery Pre-Op Holding area.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      AppToast.snackbar(
        'Error',
        'Failed to check-in patient: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<bool> transferToOT(
    SurgeryActionOrder surgery, {
    String? operatingRoom,
  }) async {
    if (!await ConsentGate.ensure(surgery, SurgeryStatus.inProgress.name)) {
      return false;
    }
    try {
      isLoading.value = true;
      final effectiveRoom = (operatingRoom ?? surgery.operatingRoom)?.trim();
      if (effectiveRoom == null ||
          effectiveRoom.isEmpty ||
          effectiveRoom.toLowerCase() == 'tbd' ||
          effectiveRoom.toLowerCase() == 'unassigned') {
        if (Get.context != null) {
          AppToast.snackbar(
            'Operating Theater Required',
            'Please assign an Operating Theater before transferring the patient.',
            snackPosition: SnackPosition.BOTTOM,
            backgroundColor: const Color(0xFFEF4444).withValues(alpha: 0.95),
            colorText: Colors.white,
            duration: const Duration(seconds: 4),
          );
        }
        return false;
      }

      final occupying = getOccupyingSurgeryForOT(
        effectiveRoom,
        excludeSurgeryId: surgery.id,
      );
      if (occupying != null) {
        if (Get.context != null) {
          final roomName = getRoomDisplayName(effectiveRoom);
          final procName = occupying.procedureName.isNotEmpty
              ? occupying.procedureName
              : 'Active Procedure';
          AppToast.snackbar(
            'Operating Theater Occupied',
            '$roomName is currently holding another patient with surgery in progress ($procName). Cannot transfer.',
            snackPosition: SnackPosition.BOTTOM,
            backgroundColor: const Color(0xFFD97706).withValues(alpha: 0.95),
            colorText: Colors.white,
            duration: const Duration(seconds: 4),
          );
        }
        return false;
      }

      final updated = surgery.copyWith(
        status: SurgeryStatus.inProgress.name,
        operatingRoom: effectiveRoom,
        wheelsInAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      await _surgeryRepo.updateSurgery(updated);
      if (Get.context != null) {
        final roomName = getRoomDisplayName(effectiveRoom);
        AppToast.snackbar(
          'Wheels In (OT)',
          'Patient transferred to $roomName. Surgery in progress.',
          snackPosition: SnackPosition.BOTTOM,
        );
      }
      return true;
    } catch (e) {
      if (Get.context != null) {
        AppToast.snackbar(
          'Error',
          'Failed to transfer to OT: $e',
          snackPosition: SnackPosition.BOTTOM,
        );
      }
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> transferToPACU(
    SurgeryActionOrder surgery, {
    String? notes,
  }) async {
    try {
      isLoading.value = true;
      final updated = surgery.copyWith(
        status: SurgeryStatus.postOpRecovery.name,
        pacuArrivedAt: DateTime.now(),
        pacuNotes: notes ?? surgery.pacuNotes,
        updatedAt: DateTime.now(),
      );
      await _surgeryRepo.updateSurgery(updated);
      AppToast.snackbar(
        'Transferred to Recovery (PACU)',
        'Surgery finished. Patient returned to Recovery Room for post-op monitoring.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      AppToast.snackbar(
        'Error',
        'Failed to transfer to PACU: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> dischargeFromPACU(
    SurgeryActionOrder surgery, {
    String? notes,
  }) async {
    try {
      isLoading.value = true;
      final updated = surgery.copyWith(
        status: SurgeryStatus.completed.name,
        dischargedAt: DateTime.now(),
        dischargeNotes: notes ?? surgery.dischargeNotes,
        updatedAt: DateTime.now(),
      );
      await _surgeryRepo.updateSurgery(updated);
      AppToast.snackbar(
        'Surgical Cycle Completed',
        'Patient discharged from PACU & transferred back to Inpatient Ward.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      AppToast.snackbar(
        'Error',
        'Failed to discharge from PACU: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  void _notify(String title, String message, {SnackPosition snackPosition = SnackPosition.BOTTOM}) {
    if (Get.context != null) {
      AppToast.snackbar(title, message, snackPosition: snackPosition);
    }
  }

  Future<void> revertSurgeryStage(SurgeryActionOrder surgery) async {
    final status = SurgeryStatus.fromString(surgery.status);
    SurgeryActionOrder updated;
    String revertMessage;

    switch (status) {
      case SurgeryStatus.called:
        updated = surgery.copyWith(
          status: SurgeryStatus.scheduled.name,
          clearCalledAt: true,
          updatedAt: DateTime.now(),
        );
        revertMessage = 'Reverted to Scheduled & Queue';
        break;
      case SurgeryStatus.preOpCheckedIn:
        updated = surgery.copyWith(
          status: SurgeryStatus.called.name,
          clearPreOpCheckedInAt: true,
          updatedAt: DateTime.now(),
        );
        revertMessage = 'Reverted to Called (En Route)';
        break;
      case SurgeryStatus.inProgress:
        updated = surgery.copyWith(
          status: SurgeryStatus.preOpCheckedIn.name,
          clearWheelsInAt: true,
          updatedAt: DateTime.now(),
        );
        revertMessage = 'Reverted to Pre-Op Holding';
        break;
      case SurgeryStatus.postOpRecovery:
        updated = surgery.copyWith(
          status: SurgeryStatus.inProgress.name,
          clearPacuArrivedAt: true,
          updatedAt: DateTime.now(),
        );
        revertMessage = 'Reverted to Operation Theater (In Progress)';
        break;
      case SurgeryStatus.completed:
        updated = surgery.copyWith(
          status: SurgeryStatus.postOpRecovery.name,
          clearDischargedAt: true,
          updatedAt: DateTime.now(),
        );
        revertMessage = 'Reverted to Post-Op PACU Recovery';
        break;
      case SurgeryStatus.cancelled:
      case SurgeryStatus.postponed:
        updated = surgery.copyWith(
          status: SurgeryStatus.scheduled.name,
          clearCancelReason: true,
          clearPostponementReason: true,
          updatedAt: DateTime.now(),
        );
        revertMessage = 'Reopened and returned to Scheduled & Queue';
        break;
      case SurgeryStatus.pending:
      case SurgeryStatus.scheduled:
        return;
    }

    try {
      isLoading.value = true;
      await _surgeryRepo.updateSurgery(updated);
      _notify(
        'Stage Reverted',
        '${surgery.procedureName.isNotEmpty ? surgery.procedureName : "Surgery"}: $revertMessage',
      );
    } catch (e) {
      _notify('Error', 'Failed to revert stage: $e');
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> cancelSurgery(
    SurgeryActionOrder surgery, {
    required String reason,
  }) async {
    try {
      isLoading.value = true;
      final cancelledSurgery = surgery.copyWith(
        status: SurgeryStatus.cancelled.name,
        cancelReason: reason,
        updatedAt: DateTime.now(),
      );
      await _surgeryRepo.updateSurgery(cancelledSurgery);
      _notify('Surgery Cancelled', 'Reason: $reason');
    } catch (e) {
      _notify('Error', 'Failed to cancel surgery: $e');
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
      _refuseTheatreConflict(
        operatingRoom: surgery.operatingRoom,
        scheduledAt: newDate,
        excludeSurgeryId: surgery.id,
      );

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

      _notify(
        'Surgery Postponed',
        'Postponed to: ${newDate.toLocal()}\nNew entry created and linked.',
      );
    } catch (e) {
      _notify('Error', 'Failed to postpone surgery: $e');
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateSurgeryRecord(
    SurgeryActionOrder surgery, {
    String? operatingRoom,
    int? sequence,
    String? urgency,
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
    DamageControlRecord? damageControl,
  }) async {
    try {
      isLoading.value = true;
      final resultingStatus = status ?? SurgeryStatus.fromString(surgery.status);
      if (operatingRoom != null || scheduledDateTime != null) {
        if (resultingStatus != SurgeryStatus.cancelled &&
            resultingStatus != SurgeryStatus.postponed &&
            resultingStatus != SurgeryStatus.completed) {
          _refuseTheatreConflict(
            operatingRoom: operatingRoom ?? surgery.operatingRoom,
            scheduledAt: scheduledDateTime ?? surgery.scheduledDateTime,
            isTimeTBD: surgery.isTimeTBD,
            excludeSurgeryId: surgery.id,
          );
        }
      }
      final effectiveAnesDoc =
          anesthesiaDoctor ??
          anesthesiologist ??
          surgery.effectiveAnesthesiaDoctor;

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
        procedureDescription:
            procedureDescription ?? currentOp.procedureDescription,
        findings: findings ?? currentOp.findings,
        postOpPlan: postOpPlan ?? currentOp.postOpPlan,
        surgicalNotes: surgicalNotes ?? currentOp.surgicalNotes,
        damageControl: damageControl ?? currentOp.damageControl,
      );

      final updated = surgery.copyWith(
        sequence: sequence ?? priority ?? surgery.sequence,
        urgency: urgency ?? surgery.urgency,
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
        damageControl: damageControl ?? surgery.damageControl,
        updatedAt: DateTime.now(),
      );

      await _surgeryRepo.updateSurgery(updated);
      AppToast.snackbar(
        'Surgery Updated',
        'Surgical record saved successfully.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      AppToast.snackbar(
        'Error',
        'Failed to update surgery: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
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
      final user = Get.isRegistered<AuthService>()
          ? Get.find<AuthService>().currentUser
          : null;
      final history = ot.history.isEmpty
          ? [
              MasterDataAuditEvent(
                eventId: 'audit_${DateTime.now().millisecondsSinceEpoch}',
                timestamp: DateTime.now(),
                userId: user?.uid ?? 'system',
                userName: user?.name ?? 'System',
                action: 'create',
                reason: 'Operation theater created',
              ),
            ]
          : ot.history;
      final otToSave = ot.copyWith(history: history);
      await _surgeryRepo.addOT(otToSave);
      AppToast.snackbar(
        'Success',
        'Operation Theater "${ot.name}" added successfully',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      AppToast.snackbar(
        'Error',
        'Failed to add operation theater: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateOT(OperationTheater ot, {String? reason}) async {
    try {
      isLoading.value = true;
      final user = Get.isRegistered<AuthService>()
          ? Get.find<AuthService>().currentUser
          : null;
      final audit = MasterDataAuditEvent(
        eventId: 'audit_${DateTime.now().millisecondsSinceEpoch}',
        timestamp: DateTime.now(),
        userId: user?.uid ?? 'system',
        userName: user?.name ?? 'System',
        action: 'update',
        reason: reason ?? 'Operation theater updated',
      );
      final updatedOT = ot.copyWith(history: [...ot.history, audit]);
      await _surgeryRepo.updateOT(updatedOT);
      AppToast.snackbar(
        'Success',
        'Operation Theater updated successfully',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      AppToast.snackbar(
        'Error',
        'Failed to update operation theater: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> archiveOT(OperationTheater ot, {required String reason}) async {
    try {
      isLoading.value = true;
      final user = Get.isRegistered<AuthService>()
          ? Get.find<AuthService>().currentUser
          : null;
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
      AppToast.snackbar(
        'OT Archived',
        'Operation Theater "${ot.name}" has been archived',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      AppToast.snackbar(
        'Error',
        'Failed to archive operation theater: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> reactivateOT(OperationTheater ot, {String? reason}) async {
    try {
      isLoading.value = true;
      final user = Get.isRegistered<AuthService>()
          ? Get.find<AuthService>().currentUser
          : null;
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
      AppToast.snackbar(
        'OT Reactivated',
        'Operation Theater "${ot.name}" is now active',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      AppToast.snackbar(
        'Error',
        'Failed to reactivate operation theater: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> deleteOT(String otId) async {
    try {
      isLoading.value = true;
      await _surgeryRepo.deleteOT(otId);
      AppToast.snackbar(
        'Success',
        'Operation Theater archived successfully',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      AppToast.snackbar(
        'Error',
        'Failed to delete operation theater: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateSurgeryRoomAndPriority(
    SurgeryActionOrder surgery, {
    required String operatingRoom,
    required int priority,
  }) => updateSurgeryRoomAndSequence(
    surgery,
    operatingRoom: operatingRoom,
    sequence: priority,
  );

  Future<void> updateSurgeryRoomAndSequence(
    SurgeryActionOrder surgery, {
    required String operatingRoom,
    required int sequence,
  }) async {
    try {
      isLoading.value = true;
      _refuseTheatreConflict(
        operatingRoom: operatingRoom,
        scheduledAt: surgery.scheduledDateTime,
        isTimeTBD: surgery.isTimeTBD,
        excludeSurgeryId: surgery.id,
      );
      final updated = surgery.copyWith(
        operatingRoom: operatingRoom,
        sequence: sequence,
        updatedAt: DateTime.now(),
      );
      await _surgeryRepo.updateSurgery(updated);
      final roomName =
          operationTheaters
              .firstWhereOrNull((ot) => ot.id == operatingRoom)
              ?.name ??
          (operatingRoom.isEmpty ? 'Unassigned' : operatingRoom);
      AppToast.snackbar(
        'OT & Queue Order Updated',
        'Assigned to $roomName with Order #$sequence',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      AppToast.snackbar(
        'Error',
        'Failed to update OT/Order: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> reorderOTSurgeries(List<SurgeryActionOrder> reorderedList) async {
    if (reorderedList.isEmpty) return;
    try {
      isLoading.value = true;
      // Only the position changes. This used to rewrite every case's time
      // to a 30-minute cadence from the first one, so dragging a four-hour
      // laparotomy to the top gave the five cases behind it times that were
      // known to be wrong the moment they were saved.
      for (int i = 0; i < reorderedList.length; i++) {
        final s = reorderedList[i];
        final targetSequence = i + 1;
        if (s.sequence == targetSequence) continue;

        final updated = s.copyWith(
          sequence: targetSequence,
          updatedAt: DateTime.now(),
        );
        await _surgeryRepo.updateSurgery(updated);

        // Update local reactive list
        final index = surgeries.indexWhere((item) => item.id == s.id);
        if (index != -1) {
          surgeries[index] = updated;
        }
      }
      _applyFilters();
      AppToast.snackbar(
        'Queue Order Updated',
        'OT queue sequence has been updated.',
        snackPosition: SnackPosition.BOTTOM,
        duration: const Duration(seconds: 2),
      );
    } catch (e) {
      AppToast.snackbar(
        'Error',
        'Failed to reorder OT queue: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }
}
