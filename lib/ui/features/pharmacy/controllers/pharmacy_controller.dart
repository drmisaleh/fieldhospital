import 'dart:async';

import 'package:get/get.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/services/auth_service.dart';
import '../../../../data/services/database_service.dart';

/// What the dispense dialog asks [PharmacyController.dispense] to record.
class DispenseRequest {
  final DispenseKind kind;
  final double quantity;
  final String unit;
  final int? daysSupply;
  final String? batchNumber;
  final DateTime? expiryDate;
  final String? receivedBy;
  final String? notes;
  final bool settle;

  const DispenseRequest({
    required this.kind,
    required this.quantity,
    required this.unit,
    this.daysSupply,
    this.batchNumber,
    this.expiryDate,
    this.receivedBy,
    this.notes,
    this.settle = false,
  });
}

/// Feeds the pharmacy portal (docs/pharmacy-portal-design.md §4): the
/// orders in its queue, and one day's dispensing log. Patients, encounters
/// and the formulary come from PatientController, which already streams
/// them.
class PharmacyController extends GetxController {
  final DatabaseService _db;

  PharmacyController({DatabaseService? db}) : _db = db ?? Get.find<DatabaseService>();

  /// Live orders, and stopped ones with stock on the ward; newest first.
  final RxList<MedicationOrder> activeOrders = <MedicationOrder>[].obs;

  /// Whether the first batch of orders has arrived.
  final RxBool loaded = false.obs;

  /// Why the orders could not be loaded, if they could not.
  final RxnString error = RxnString();

  /// The day the dispensing log shows, and what was dispensed on it.
  final Rx<DateTime> logDay = _dayOf(DateTime.now()).obs;
  final RxList<DispenseEvent> dayEvents = <DispenseEvent>[].obs;

  StreamSubscription<List<MedicationOrder>>? _sub;
  StreamSubscription<List<DispenseEvent>>? _eventsSub;

  static DateTime _dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

  @override
  void onInit() {
    super.onInit();
    _sub = _db.getActiveMedicationOrdersStream().listen(
      (orders) {
        activeOrders.assignAll(orders);
        error.value = null;
        loaded.value = true;
      },
      onError: (Object e) {
        error.value = '$e';
        loaded.value = true;
      },
    );
    showLogFor(logDay.value);
  }

  /// Points the dispensing log at [day].
  void showLogFor(DateTime day) {
    final start = _dayOf(day);
    final end = start.add(const Duration(days: 1));
    logDay.value = start;
    dayEvents.clear();
    _eventsSub?.cancel();
    _eventsSub = _db.getDispenseEventsSinceStream(start).listen(
          (events) => dayEvents.assignAll(events.where((e) => e.dispensedAt.isBefore(end))),
          onError: (Object _) => dayEvents.clear(),
        );
  }

  /// Records the pharmacist's check of [order]: [VerificationStatus.verified],
  /// or [VerificationStatus.queried] with a [note] for the prescriber.
  /// Returns null when it was saved, else why it wasn't.
  Future<String?> verify(MedicationOrder order, VerificationStatus status, {String? note}) async {
    final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
    try {
      await _db.verifyMedicationOrder(
        orderId: order.id,
        status: status,
        note: note,
        performedBy: user?.name,
        performedById: user?.uid,
      );
      return null;
    } on StateError catch (e) {
      return e.message;
    } catch (e) {
      return '$e';
    }
  }

  /// Records [request] against [order]. Returns null when it was saved, else
  /// why it wasn't.
  Future<String?> dispense(MedicationOrder order, DispenseRequest request) async {
    final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
    try {
      await _db.dispenseMedication(
        orderId: order.id,
        kind: request.kind,
        quantity: request.quantity,
        unit: request.unit,
        daysSupply: request.daysSupply,
        batchNumber: request.batchNumber,
        expiryDate: request.expiryDate,
        receivedBy: request.receivedBy,
        notes: request.notes,
        settle: request.settle,
        dispensedBy: user?.name,
        dispensedById: user?.uid,
      );
      return null;
    } on StateError catch (e) {
      return e.message;
    } catch (e) {
      return '$e';
    }
  }

  @override
  void onClose() {
    _sub?.cancel();
    _eventsSub?.cancel();
    super.onClose();
  }
}
