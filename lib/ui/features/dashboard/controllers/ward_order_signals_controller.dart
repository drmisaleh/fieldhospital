import 'dart:async';

import 'package:get/get.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/diagnosis_model.dart';
import '../../../../data/services/medication_scheduler_service.dart';
import '../../../../data/models/order_signals.dart';
import '../../../../data/models/standing_order_schedule.dart';
import '../../../../data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';
import '../../patient/controllers/patient_controller.dart';
import 'dashboard_controller.dart';

/// What waits on each open visit's orders, for the ward list and the ER
/// board: new results, orders nursing has not seen, standing orders overdue.
///
/// Registered by a list while it is on screen, and removed with the last
/// one, so its live queries run only then. It follows the open visits of
/// the kinds those lists show - admissions for the ward, ER visits for the
/// ER board - their orders and standing-order checks, in queries of a
/// hundred, and counts again every minute, since obs fall due with nobody
/// touching a row.
class WardOrderSignalsController extends GetxController {
  final _actions = <ClinicalAction>[].obs;
  final _checks = <StandingOrderCheck>[].obs;
  final _diagnoses = <DiagnosisModel>[].obs;
  final _medOrders = <MedicationOrder>[].obs;
  final _doses = <MedicationAdministrationRecord>[].obs;
  final _occurrences = <DoseOccurrence>[].obs;
  final _tick = 0.obs;

  /// Each open admission's signals; absent when nothing waits.
  final signals = <String, EncounterOrderSignals>{}.obs;

  Set<String> _boundIds = const {};
  StreamSubscription<List<ClinicalAction>>? _actionsSub;
  StreamSubscription<List<StandingOrderCheck>>? _checksSub;
  StreamSubscription<List<DiagnosisModel>>? _diagnosesSub;
  final List<StreamSubscription<Object?>> _medSubs = [];
  final _workers = <Worker>[];
  Timer? _clock;

  DatabaseService get _db => Get.find<DatabaseService>();

  EncounterOrderSignals signalsFor(String encounterId) =>
      signals[encounterId] ?? EncounterOrderSignals.none;

  /// One open admission's orders, for what is in force on its care - its
  /// code status, its isolation - read reactively inside an Obx.
  List<ClinicalAction> actionsFor(String encounterId) =>
      _actions.where((a) => a.encounterId == encounterId).toList();

  /// One open visit's standing-order checks, for when its vitals are owed
  /// (WardBoard.vitalsDue); read reactively inside an Obx.
  List<StandingOrderCheck> checksFor(String encounterId) =>
      _checks.where((c) => c.encounterId == encounterId).toList();

  /// One open visit's scheduled doses due now or overdue and not yet
  /// charted, as its medication chart works them out
  /// (MedicationSchedulerService.projectChart); read inside an Obx, it
  /// follows the minute. The ward's due-dose list.
  List<MedicationChartSlot> dueDoses(String encounterId) {
    _tick.value;
    final orders = _medOrders.where((o) => o.encounterId == encounterId).toList();
    if (orders.isEmpty) return const [];
    final projection = MedicationSchedulerService.projectChart(
      orders: orders,
      marRecords: _doses.where((d) => d.encounterId == encounterId).toList(),
      existingOccurrences: _occurrences.where((o) => o.encounterId == encounterId).toList(),
      referenceTime: DateTime.now(),
    );
    return [
      for (final slot in [...projection.morningSlots, ...projection.afternoonSlots, ...projection.eveningSlots])
        if ((slot.isDueNow || slot.isOverdue) && slot.administrationRecord == null) slot,
    ]..sort((a, b) => a.scheduledTime.compareTo(b.scheduledTime));
  }

  /// One open visit's diagnoses, for its primary one on a ward card
  /// (WardBoard.primaryDiagnosis); read reactively inside an Obx.
  List<DiagnosisModel> diagnosesFor(String encounterId) =>
      _diagnoses.where((d) => d.encounterId == encounterId).toList();

  /// Every open admission's orders, for the ward's draw list. Read inside
  /// an Obx, it also follows the minute, as due times change with it.
  List<ClinicalAction> get wardActions {
    _tick.value;
    return _actions.toList();
  }

  /// Lists on screen, by the kind of visit each shows - more than one when
  /// several workspace tabs hold one. The controller lives while any does,
  /// and follows the kinds held.
  static final Map<ServiceType, int> _holders = {};

  /// A list of [type] visits coming on screen.
  static void retain([ServiceType type = ServiceType.admission]) {
    _holders.update(type, (n) => n + 1, ifAbsent: () => 1);
    if (!Get.isRegistered<WardOrderSignalsController>()) {
      Get.put(WardOrderSignalsController());
    } else {
      Get.find<WardOrderSignalsController>()._refollow();
    }
  }

  /// A list leaving the screen; the last one closes the live queries.
  static void release([ServiceType type = ServiceType.admission]) {
    final held = (_holders[type] ?? 0) - 1;
    if (held > 0) {
      _holders[type] = held;
    } else {
      _holders.remove(type);
    }
    if (!Get.isRegistered<WardOrderSignalsController>()) return;
    if (_holders.isEmpty) {
      Get.delete<WardOrderSignalsController>();
    } else {
      Get.find<WardOrderSignalsController>()._refollow();
    }
  }

  void _refollow() {
    if (Get.isRegistered<DashboardController>()) {
      _follow(Get.find<DashboardController>().allEncounters);
    }
  }

  @override
  void onInit() {
    super.onInit();
    if (Get.isRegistered<DashboardController>()) {
      final encounters = Get.find<DashboardController>().allEncounters;
      _follow(encounters);
      _workers.add(ever(encounters, _follow));
    }
    final vitals = Get.isRegistered<PatientController>()
        ? Get.find<PatientController>().allVitals
        : null;
    _workers.add(everAll([_actions, _checks, _tick, ?vitals], (_) => _count()));
    _clock = Timer.periodic(const Duration(minutes: 1), (_) => _tick.value++);
  }

  /// Binds the live queries to the open visits of the kinds held, when they
  /// change.
  void _follow(List<ClinicalService> encounters) {
    final kinds = _holders.isEmpty ? const {ServiceType.admission} : _holders.keys.toSet();
    final ids = {
      for (final e in encounters)
        if (kinds.contains(e.type) && e.isOpen && _onBoard(e)) e.id,
    };
    if (ids.length == _boundIds.length && ids.containsAll(_boundIds)) return;
    _boundIds = ids;
    _actionsSub?.cancel();
    _checksSub?.cancel();
    _diagnosesSub?.cancel();
    final list = ids.toList();
    _actionsSub = LiveSubscription('Ward orders', () => _db.getActionsForEncountersStream(list), _actions.assignAll);
    _checksSub = LiveSubscription('Standing order checks', () => _db.getStandingOrderChecksForEncountersStream(list), _checks.assignAll);
    _diagnosesSub = LiveSubscription('Diagnoses', () => _db.getDiagnosesForEncountersStream(list), _diagnoses.assignAll);
    for (final sub in _medSubs) {
      sub.cancel();
    }
    _medSubs
      ..clear()
      ..add(LiveSubscription<List<MedicationOrder>>('Medication orders', () => _db.getMedicationOrdersForEncountersStream(list), _medOrders.assignAll))
      ..add(LiveSubscription<List<MedicationAdministrationRecord>>('Doses given', () => _db.getMedicationAdministrationsForEncountersStream(list), _doses.assignAll))
      ..add(LiveSubscription<List<DoseOccurrence>>('Dose schedule', () => _db.getDoseOccurrencesForEncountersStream(list), _occurrences.assignAll));
  }

  /// An outpatient visit is on its board once the patient is here: a
  /// booking for next month has no orders waiting on anyone yet.
  static bool _onBoard(ClinicalService e) =>
      e.type != ServiceType.opd ||
      e.opdState == OpdVisitState.waiting ||
      e.opdState == OpdVisitState.ready ||
      e.opdState == OpdVisitState.inConsultation;

  void _count() {
    final latestVitals = <String, DateTime>{};
    if (Get.isRegistered<PatientController>()) {
      for (final v in Get.find<PatientController>().allVitals) {
        if (!_boundIds.contains(v.encounterId)) continue;
        final held = latestVitals[v.encounterId];
        if (held == null || v.timestamp.isAfter(held)) latestVitals[v.encounterId] = v.timestamp;
      }
    }
    signals.assignAll(orderSignalsByEncounter(
      actions: _actions,
      checks: _checks,
      lastVitalsAt: latestVitals,
      now: DateTime.now(),
    ));
  }

  @override
  void onClose() {
    _clock?.cancel();
    _actionsSub?.cancel();
    _checksSub?.cancel();
    _diagnosesSub?.cancel();
    for (final sub in _medSubs) {
      sub.cancel();
    }
    for (final w in _workers) {
      w.dispose();
    }
    super.onClose();
  }
}
