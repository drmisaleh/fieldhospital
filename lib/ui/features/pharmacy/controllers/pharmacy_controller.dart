import 'dart:async';

import 'package:get/get.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/pharmacy_stock.dart';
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

  /// The pharmacy batch it comes off (or goes back into), if any.
  final String? stockItemId;

  /// Who witnessed it; a controlled drug needs someone.
  final String? witnessId;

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
    this.stockItemId,
    this.witnessId,
  });
}

/// A delivery to receive.
class ReceiveStockRequest {
  final String drugProductId;
  final String batchNumber;
  final DateTime expiryDate;
  final double quantity;
  final String unit;
  final String location;
  final String? reason;
  final String? witnessId;

  const ReceiveStockRequest({
    required this.drugProductId,
    required this.batchNumber,
    required this.expiryDate,
    required this.quantity,
    required this.unit,
    this.location = pharmacyLocation,
    this.reason,
    this.witnessId,
  });
}

/// A count or a write-off of one batch.
class AdjustStockRequest {
  final StockMovementKind kind;
  final double quantity;
  final String reason;
  final String? witnessId;

  const AdjustStockRequest({required this.kind, required this.quantity, required this.reason, this.witnessId});
}

/// A move of part of a batch to another location.
class TransferStockRequest {
  final String toLocation;
  final double quantity;
  final String? reason;
  final String? witnessId;

  const TransferStockRequest({required this.toLocation, required this.quantity, this.reason, this.witnessId});
}

/// Feeds the pharmacy portal (docs/pharmacy-portal-design.md §4): the
/// orders in its queue, one day's dispensing log, and the stock. Patients,
/// encounters and the formulary come from PatientController, which already
/// streams them. Every action returns null when it was saved, else why not.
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

  /// Every batch, in every location.
  final RxList<StockItem> stockItems = <StockItem>[].obs;

  StreamSubscription<List<MedicationOrder>>? _sub;
  StreamSubscription<List<DispenseEvent>>? _eventsSub;
  StreamSubscription<List<StockItem>>? _stockSub;

  static DateTime _dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

  ({String? name, String? uid}) get _user {
    final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
    return (name: user?.name, uid: user?.uid);
  }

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
    _stockSub = _db.getStockItemsStream().listen(stockItems.assignAll, onError: (Object _) {});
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

  /// The ledger for [stockItemIds], oldest first.
  Stream<List<StockMovement>> movementsFor(List<String> stockItemIds) => _db.getStockMovementsStream(stockItemIds);

  /// The staff who can witness a controlled drug; empty if they can't be
  /// loaded.
  Future<List<StaffRef>> witnessCandidates() async {
    try {
      return await _db.getWitnessCandidates();
    } catch (_) {
      return const [];
    }
  }

  Future<String?> _attempt(Future<void> Function() action) async {
    try {
      await action();
      return null;
    } on StateError catch (e) {
      return e.message;
    } catch (e) {
      return '$e';
    }
  }

  /// Records the pharmacist's check of [order]: [VerificationStatus.verified],
  /// or [VerificationStatus.queried] with a [note] for the prescriber.
  Future<String?> verify(MedicationOrder order, VerificationStatus status, {String? note}) => _attempt(
        () => _db.verifyMedicationOrder(
          orderId: order.id,
          status: status,
          note: note,
          performedBy: _user.name,
          performedById: _user.uid,
        ),
      );

  /// Records [request] against [order].
  Future<String?> dispense(MedicationOrder order, DispenseRequest request) => _attempt(
        () => _db.dispenseMedication(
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
          stockItemId: request.stockItemId,
          witnessId: request.witnessId,
          dispensedBy: _user.name,
          dispensedById: _user.uid,
        ),
      );

  Future<String?> receive(ReceiveStockRequest r) => _attempt(
        () => _db.receiveStock(
          drugProductId: r.drugProductId,
          batchNumber: r.batchNumber,
          expiryDate: r.expiryDate,
          quantity: r.quantity,
          unit: r.unit,
          location: r.location,
          reason: r.reason,
          witnessId: r.witnessId,
          performedBy: _user.name,
          performedById: _user.uid,
        ),
      );

  Future<String?> adjust(StockItem item, AdjustStockRequest r) => _attempt(
        () => _db.adjustStock(
          stockItemId: item.id,
          kind: r.kind,
          quantity: r.quantity,
          reason: r.reason,
          witnessId: r.witnessId,
          performedBy: _user.name,
          performedById: _user.uid,
        ),
      );

  Future<String?> transfer(StockItem item, TransferStockRequest r) => _attempt(
        () => _db.transferStock(
          stockItemId: item.id,
          toLocation: r.toLocation,
          quantity: r.quantity,
          reason: r.reason,
          witnessId: r.witnessId,
          performedBy: _user.name,
          performedById: _user.uid,
        ),
      );

  Future<String?> setReorderLevel(String drugProductId, double? level) =>
      _attempt(() => _db.setReorderLevel(drugProductId, level));

  @override
  void onClose() {
    _sub?.cancel();
    _eventsSub?.cancel();
    _stockSub?.cancel();
    super.onClose();
  }
}
