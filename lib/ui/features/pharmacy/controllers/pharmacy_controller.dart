import 'dart:async';

import 'package:get/get.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/pharmacy_stock.dart';
import '../../../../data/models/stock_requisition.dart';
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
/// orders in its queue, the patients going home, the stock, the
/// consumption report and one day's dispensing log. Patients, encounters
/// and the formulary come from PatientController, which already streams
/// them. Every action returns null when it was saved, else why not.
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

  /// The places stock can be: the pharmacy and each ward's shelf. Stock may
  /// only be received into, or moved to, one of these, so the dialogs offer
  /// them rather than asking for a location to be typed.
  final RxList<StockLocation> locations = <StockLocation>[].obs;

  /// The locations stock can be put somewhere today, the pharmacy first.
  List<StockLocation> get activeLocations => locations.where((l) => l.isActive).toList()
    ..sort((a, b) => a.isPharmacy != b.isPharmacy ? (a.isPharmacy ? -1 : 1) : a.name.compareTo(b.name));

  /// What to call [code] in the portals; the code itself when it is not a
  /// registered location.
  String locationName(String code) {
    final match = code.trim().toLowerCase();
    for (final l in locations) {
      if (l.code.trim().toLowerCase() == match) return l.name;
    }
    return code;
  }

  /// Requisitions with their lines, newest first: the wards' asks.
  final RxList<StockRequisition> requisitions = <StockRequisition>[].obs;

  /// Every disposition order: who is going home.
  final RxList<DispositionActionOrder> dispositions = <DispositionActionOrder>[].obs;

  /// Dispense events of the last [recentWindow]: the take-home supplies
  /// already given to the patients going home.
  final RxList<DispenseEvent> recentEvents = <DispenseEvent>[].obs;
  static const recentWindow = Duration(days: 14);

  /// The consumption report's period (the last [reportDays] days, ending
  /// today) and what happened in it.
  final RxInt reportDays = 30.obs;
  final Rx<DateTime> reportFrom = _dayOf(DateTime.now()).obs;
  final Rx<DateTime> reportTo = _dayOf(DateTime.now()).obs;
  final RxList<DispenseEvent> reportEvents = <DispenseEvent>[].obs;
  final RxList<StockMovement> reportMovements = <StockMovement>[].obs;

  StreamSubscription<List<MedicationOrder>>? _sub;
  StreamSubscription<List<DispenseEvent>>? _eventsSub;
  StreamSubscription<List<StockItem>>? _stockSub;
  StreamSubscription<List<StockLocation>>? _locationSub;
  StreamSubscription<List<StockRequisition>>? _requisitionSub;
  StreamSubscription<List<DispositionActionOrder>>? _dispositionSub;
  StreamSubscription<List<DispenseEvent>>? _recentSub;
  StreamSubscription<List<DispenseEvent>>? _reportEventsSub;
  StreamSubscription<List<StockMovement>>? _reportMovementsSub;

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
    _locationSub = _db.getStockLocationsStream().listen(locations.assignAll, onError: (Object _) {});
    _requisitionSub = _db.getStockRequisitionsStream().listen(requisitions.assignAll, onError: (Object _) {});
    _dispositionSub = _db.getDispositionOrdersStream().listen(dispositions.assignAll, onError: (Object _) {});
    _recentSub = _db
        .getDispenseEventsSinceStream(DateTime.now().subtract(recentWindow))
        .listen(recentEvents.assignAll, onError: (Object _) {});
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

  /// Points the consumption report at the last [days] days, ending today.
  void setReportPeriod(int days) {
    final to = _dayOf(DateTime.now()).add(const Duration(days: 1));
    final from = to.subtract(Duration(days: days));
    reportDays.value = days;
    reportFrom.value = from;
    reportTo.value = to;
    reportEvents.clear();
    reportMovements.clear();
    _reportEventsSub?.cancel();
    _reportMovementsSub?.cancel();
    _reportEventsSub = _db.getDispenseEventsSinceStream(from).listen(
          (events) => reportEvents.assignAll(events.where((e) => e.dispensedAt.isBefore(to))),
          onError: (Object _) {},
        );
    _reportMovementsSub = _db.getStockMovementsSinceStream(from).listen(
          (moves) => reportMovements.assignAll(moves.where((m) => m.performedAt.isBefore(to))),
          onError: (Object _) {},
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

  /// The pharmacy's decision on a requisition: approved, or rejected with a
  /// [note] for the ward.
  Future<String?> decide(StockRequisition r, {required bool approve, String? note}) => _attempt(
        () => _db.decideStockRequisition(id: r.id, approve: approve, note: note),
      );

  /// Delivers [deliveries] of a requisition's lines to its ward, each from a
  /// named batch or the pharmacy's in-date stock first to expire.
  Future<String?> deliver(StockRequisition r, List<StockRequisitionDelivery> deliveries,
          {String? witnessId}) =>
      _attempt(
        () => _db.deliverStockRequisition(id: r.id, deliveries: deliveries, witnessId: witnessId),
      );

  @override
  void onClose() {
    _sub?.cancel();
    _eventsSub?.cancel();
    _stockSub?.cancel();
    _locationSub?.cancel();
    _requisitionSub?.cancel();
    _dispositionSub?.cancel();
    _recentSub?.cancel();
    _reportEventsSub?.cancel();
    _reportMovementsSub?.cancel();
    super.onClose();
  }
}
