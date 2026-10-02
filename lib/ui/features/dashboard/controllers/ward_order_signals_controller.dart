import 'dart:async';

import 'package:get/get.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/order_signals.dart';
import '../../../../data/models/standing_order_schedule.dart';
import '../../../../data/services/database_service.dart';
import '../../patient/controllers/patient_controller.dart';
import 'dashboard_controller.dart';

/// What waits on each inpatient's orders, for the ward list: new results,
/// orders nursing has not seen, standing orders overdue.
///
/// Registered by the ward list while it is on screen, and removed with it,
/// so its live queries run only then. It follows the admissions still open
/// - their orders and standing-order checks, in queries of a hundred - and
/// counts again every minute, since obs fall due with nobody touching a row.
class WardOrderSignalsController extends GetxController {
  final _actions = <ClinicalAction>[].obs;
  final _checks = <StandingOrderCheck>[].obs;
  final _tick = 0.obs;

  /// Each open admission's signals; absent when nothing waits.
  final signals = <String, EncounterOrderSignals>{}.obs;

  Set<String> _boundIds = const {};
  StreamSubscription<List<ClinicalAction>>? _actionsSub;
  StreamSubscription<List<StandingOrderCheck>>? _checksSub;
  final _workers = <Worker>[];
  Timer? _clock;

  DatabaseService get _db => Get.find<DatabaseService>();

  EncounterOrderSignals signalsFor(String encounterId) =>
      signals[encounterId] ?? EncounterOrderSignals.none;

  /// One open admission's orders, for what is in force on its care - its
  /// code status, its isolation - read reactively inside an Obx.
  List<ClinicalAction> actionsFor(String encounterId) =>
      _actions.where((a) => a.encounterId == encounterId).toList();

  /// Every open admission's orders, for the ward's draw list. Read inside
  /// an Obx, it also follows the minute, as due times change with it.
  List<ClinicalAction> get wardActions {
    _tick.value;
    return _actions.toList();
  }

  /// Ward lists on screen - more than one when several workspace tabs hold
  /// one. The controller lives while any does.
  static int _holders = 0;

  /// A ward list coming on screen.
  static void retain() {
    _holders++;
    if (!Get.isRegistered<WardOrderSignalsController>()) {
      Get.put(WardOrderSignalsController());
    }
  }

  /// A ward list leaving the screen; the last one closes the live queries.
  static void release() {
    if (_holders > 0) _holders--;
    if (_holders == 0 && Get.isRegistered<WardOrderSignalsController>()) {
      Get.delete<WardOrderSignalsController>();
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

  /// Binds the live queries to the admissions still open, when they change.
  void _follow(List<ClinicalService> encounters) {
    final ids = {
      for (final e in encounters)
        if (e.type.name == 'admission' && e.dischargeDateTime == null) e.id,
    };
    if (ids.length == _boundIds.length && ids.containsAll(_boundIds)) return;
    _boundIds = ids;
    _actionsSub?.cancel();
    _checksSub?.cancel();
    final list = ids.toList();
    _actionsSub = _db.getActionsForEncountersStream(list).listen(_actions.assignAll);
    _checksSub = _db.getStandingOrderChecksForEncountersStream(list).listen(_checks.assignAll);
  }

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
    for (final w in _workers) {
      w.dispose();
    }
    super.onClose();
  }
}
