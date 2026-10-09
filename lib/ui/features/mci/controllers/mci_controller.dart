import 'dart:async';
import 'package:get/get.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/mci_event.dart';
import '../../../../data/models/mci_incident.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/services/auth_service.dart';
import '../../../../data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';
import '../../auth/controllers/auth_controller.dart';

class MciIncidentStats {
  final MciIncident incident;
  final int totalPatients;
  final int unresolvedPatients;
  final int activeEncountersCount;
  final int unidentifiedPatientsCount;
  final Map<ErTriageLevel, int> triageCounts;

  const MciIncidentStats({
    required this.incident,
    required this.totalPatients,
    required this.unresolvedPatients,
    required this.activeEncountersCount,
    required this.unidentifiedPatientsCount,
    required this.triageCounts,
  });
}

class MciController extends GetxController {
  final DatabaseService _db;
  final AuthController? _auth;
  final bool autoStartTimer;

  MciController({
    DatabaseService? db,
    AuthController? auth,
    this.autoStartTimer = true,
  })  : _db = db ?? Get.find<DatabaseService>(),
        _auth = auth ??
            (Get.isRegistered<AuthController>()
                ? Get.find<AuthController>()
                : null);

  final Rx<MciIncident?> liveIncident = Rx<MciIncident?>(null);
  final RxList<MciIncident> allIncidents = <MciIncident>[].obs;
  final RxList<MciEvent> mciEvents = <MciEvent>[].obs;
  final RxList<ClinicalService> incidentEncounters = <ClinicalService>[].obs;
  final Rx<DateTime> boardNow = DateTime.now().obs;

  Timer? _timer;
  StreamSubscription? _authSub;
  StreamSubscription<MciIncident?>? _incidentSub;
  StreamSubscription<List<MciIncident>>? _allIncidentsSub;
  StreamSubscription<List<MciEvent>>? _eventsSub;
  StreamSubscription<List<ClinicalService>>? _encountersSub;
  Worker? _readerWorker;
  String? _boundIncidentId;
  String? _boundEventsIncidentId;

  bool get isMciActive => liveIncident.value != null;
  bool get canDeclareMci => _auth?.can(AppPermissions.declareMci) ?? true;
  List<MciIncident> get pastIncidents =>
      allIncidents.where((i) => !i.isLive).toList();

  int get redCount => incidentEncounters
      .where((e) => e.triageLevel == ErTriageLevel.immediate)
      .length;
  int get yellowCount => incidentEncounters
      .where((e) => e.triageLevel == ErTriageLevel.urgent)
      .length;
  int get greenCount => incidentEncounters
      .where((e) => e.triageLevel == ErTriageLevel.nonUrgent)
      .length;
  int get blackCount => incidentEncounters
      .where((e) => e.triageLevel == ErTriageLevel.deceased)
      .length;
  int get blueCount => incidentEncounters
      .where((e) => e.triageLevel == ErTriageLevel.expectant)
      .length;
  int get totalCasualties => incidentEncounters.length;

  @override
  void onInit() {
    super.onInit();
    if (autoStartTimer) {
      _startTimer();
    }
    final authService =
        Get.isRegistered<AuthService>() ? Get.find<AuthService>() : null;
    if (authService != null) {
      if (authService.currentUser != null) {
        _bindIncidentStream();
      }
      _authSub = authService.onAuthStateChanged.listen((user) {
        if (user != null) {
          if (_incidentSub == null) {
            _bindIncidentStream();
          }
        } else {
          _unbindIncidentStream();
          liveIncident.value = null;
          incidentEncounters.clear();
        }
      });
    } else {
      _bindIncidentStream();
    }

    // Encounters are read on need-to-know (20261029100000), so the incident's
    // casualty list is reopened for each new reader. Kept from a technician,
    // it would show the doctor who badges in after them an empty board in
    // the middle of a mass casualty.
    _readerWorker = _auth?.everReader((_) {
      final incident = liveIncident.value;
      if (incident == null) return;
      _boundIncidentId = null;
      incidentEncounters.clear();
      _bindEncountersStream(incident.id);
    });
  }

  void _startTimer() {
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      boardNow.value = DateTime.now();
    });
  }

  void _bindIncidentStream() {
    _unbindIncidentStream();
    _allIncidentsSub = LiveSubscription('MCI incidents', () => _db.getAllMciIncidentsStream(), (list) {
      allIncidents.assignAll(list);
    });
    _incidentSub = LiveSubscription('MCI incident', () => _db.getLiveMciIncidentStream(), (incident) {
      liveIncident.value = incident;
      if (incident != null) {
        _bindEncountersStream(incident.id);
        _bindEventsStream(incident.id);
      } else {
        _boundIncidentId = null;
        _boundEventsIncidentId = null;
        _encountersSub?.cancel();
        _encountersSub = null;
        incidentEncounters.clear();
        _eventsSub?.cancel();
        _eventsSub = null;
        mciEvents.clear();
      }
    });
  }

  void _bindEventsStream(String incidentId) {
    if (_boundEventsIncidentId == incidentId && _eventsSub != null) return;
    _boundEventsIncidentId = incidentId;
    _eventsSub?.cancel();
    _eventsSub = LiveSubscription('MCI events', () => _db.getMciEventsStream(incidentId), (list) {
      mciEvents.assignAll(list);
    });
  }

  /// Adds another incident (event) to the live MCI.
  Future<String> addMciEvent({
    required String name,
    String incidentType = 'other',
    String? notes,
  }) {
    return _db.addMciEvent(
      name: name,
      incidentType: incidentType,
      notes: notes,
    );
  }

  void _unbindIncidentStream() {
    _incidentSub?.cancel();
    _incidentSub = null;
    _allIncidentsSub?.cancel();
    _allIncidentsSub = null;
    _eventsSub?.cancel();
    _eventsSub = null;
    _encountersSub?.cancel();
    _encountersSub = null;
    _boundIncidentId = null;
    _boundEventsIncidentId = null;
  }

  void _bindEncountersStream(String incidentId) {
    if (_boundIncidentId == incidentId) return;
    _boundIncidentId = incidentId;
    _encountersSub?.cancel();
    _encountersSub = LiveSubscription('MCI casualties', () => _db.getIncidentEncountersStream(incidentId), (list) {
      incidentEncounters.assignAll(list);
    });
  }

  MciIncidentStats getIncidentStats(
    MciIncident incident,
    List<ClinicalService> allEncounters,
    Map<String, Patient> patientsById,
  ) {
    final incidentEncs =
        allEncounters.where((e) => e.mciIncidentId == incident.id).toList();
    final triageCounts = <ErTriageLevel, int>{
      for (final l in ErTriageLevel.values) l: 0,
    };

    int activeCount = 0;
    int unidentifiedCount = 0;
    int unresolvedCount = 0;

    for (final enc in incidentEncs) {
      if (enc.triageLevel != null) {
        triageCounts[enc.triageLevel!] =
            (triageCounts[enc.triageLevel!] ?? 0) + 1;
      }
      final pat = patientsById[enc.patientId];
      final isUndischarged = enc.isOpen;
      final isUnidentified = pat?.isUnidentified ?? false;

      if (isUndischarged) activeCount++;
      if (isUnidentified) unidentifiedCount++;
      if (isUndischarged || isUnidentified) unresolvedCount++;
    }

    return MciIncidentStats(
      incident: incident,
      totalPatients: incidentEncs.length,
      unresolvedPatients: unresolvedCount,
      activeEncountersCount: activeCount,
      unidentifiedPatientsCount: unidentifiedCount,
      triageCounts: triageCounts,
    );
  }

  String get defaultNextTagPrefix {
    final now = DateTime.now();
    final todayCount = allIncidents
            .where((i) =>
                i.declaredAt.year == now.year &&
                i.declaredAt.month == now.month &&
                i.declaredAt.day == now.day)
            .length +
        1;
    final monthStr = [
      'JAN',
      'FEB',
      'MAR',
      'APR',
      'MAY',
      'JUN',
      'JUL',
      'AUG',
      'SEP',
      'OCT',
      'NOV',
      'DEC'
    ][now.month - 1];
    return 'MCI-${now.day.toString().padLeft(2, '0')}$monthStr-${todayCount.toString().padLeft(2, '0')}-';
  }

  Future<String> declareMci({
    required String name,
    String incidentType = 'other',
    String? notes,
    String? tagPrefix,
    List<Map<String, dynamic>>? events,
  }) async {
    final id = await _db.declareMciIncident(
      name: name,
      incidentType: incidentType,
      notes: notes,
      tagPrefix: tagPrefix,
      events: events,
    );
    return id;
  }

  Future<void> standDownMci() async {
    final incident = liveIncident.value;
    if (incident == null) return;
    await _db.standDownMciIncident(incident.id);
  }

  Future<String> enrollEncounter({
    required String encounterId,
    String? incidentId,
    String? tag,
  }) async {
    final effectiveIncidentId = incidentId ?? liveIncident.value?.id;
    final res = await _db.enrollEncounterInMci(
      encounterId: encounterId,
      incidentId: effectiveIncidentId,
      tag: tag,
    );
    return res['casualty_tag']?.toString() ?? '';
  }

  @override
  void onClose() {
    _timer?.cancel();
    _authSub?.cancel();
    _readerWorker?.dispose();
    _unbindIncidentStream();
    super.onClose();
  }
}
