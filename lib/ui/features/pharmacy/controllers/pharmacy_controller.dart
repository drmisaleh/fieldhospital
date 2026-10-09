import 'dart:async';

import 'package:get/get.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/pharmacy_stock.dart';
import '../../../../data/models/stock_requisition.dart';
import '../../../../data/services/auth_service.dart';
import '../../../../data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';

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

  /// A return that can be used again goes back into its batch; one that
  /// cannot goes onto no shelf, and [unfitReason] says why.
  final bool reusable;
  final String? unfitReason;

  /// A take-home supply: the patient or carer was told how to take it.
  final bool? counselled;

  /// The witness's badge-and-PIN check (attestWitness, purpose 'pharmacy');
  /// a controlled drug needs one.
  final String? witnessAttestationId;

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
    this.witnessAttestationId,
    this.reusable = true,
    this.unfitReason,
    this.counselled,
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
  final String? witnessAttestationId;

  const ReceiveStockRequest({
    required this.drugProductId,
    required this.batchNumber,
    required this.expiryDate,
    required this.quantity,
    required this.unit,
    this.location = pharmacyLocation,
    this.reason,
    this.witnessAttestationId,
  });
}

/// A count or a write-off of one batch.
class AdjustStockRequest {
  final StockMovementKind kind;
  final double quantity;
  final String reason;

  /// What a count's difference is; a count needs one.
  final CountReason? reasonCode;
  final String? witnessAttestationId;

  const AdjustStockRequest({
    required this.kind,
    required this.quantity,
    required this.reason,
    this.reasonCode,
    this.witnessAttestationId,
  });
}

/// A move of part of a batch to another location.
class TransferStockRequest {
  final String toLocation;
  final double quantity;
  final String? reason;
  final String? witnessAttestationId;

  const TransferStockRequest({required this.toLocation, required this.quantity, this.reason, this.witnessAttestationId});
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

  /// Why the other feeds could not be loaded, if they could not, so a tab
  /// says so rather than looking empty. One per stream, so a feed that
  /// loads never clears another's failure; read inside an Obx.
  final RxnString _stockItemsError = RxnString();
  final RxnString _locationsError = RxnString();
  final RxnString _requisitionsError = RxnString();
  final RxnString _dispositionsError = RxnString();
  final RxnString _recentError = RxnString();

  /// The stock tab's feeds: the batches and the places they can be.
  String? get stockError => _stockItemsError.value ?? _locationsError.value;
  String? get requisitionsError => _requisitionsError.value;

  /// The discharges tab's feeds: who is going home, and what they took.
  String? get dischargesError => _dispositionsError.value ?? _recentError.value;

  /// The dispensing log's day, and the consumption report's period.
  final RxnString logError = RxnString();
  final RxnString reportError = RxnString();

  /// Whether each feed has answered yet: until it has, a tab shows that it
  /// is loading rather than an empty list that reads as "nothing".
  final RxBool logLoaded = false.obs;
  final RxBool reportLoaded = false.obs;
  final RxBool requisitionsLoaded = false.obs;
  final RxBool dispositionsLoaded = false.obs;

  /// The day the dispensing log shows, and what was dispensed on it.
  final Rx<DateTime> logDay = _dayOf(DateTime.now()).obs;
  final RxList<DispenseEvent> dayEvents = <DispenseEvent>[].obs;

  /// Every batch, in every location.
  final RxList<StockItem> stockItems = <StockItem>[].obs;

  /// Whether the batches have arrived: before they do, every product with
  /// a reorder level would read as low.
  final RxBool stockLoaded = false.obs;

  /// Controlled drugs' counts that differ from the record (20261220200006).
  final RxList<StockCountDiscrepancy> discrepancies = <StockCountDiscrepancy>[].obs;

  /// The places stock can be: the pharmacy and each ward's shelf. Stock may
  /// only be received into, or moved to, one of these, so the dialogs offer
  /// them rather than asking for a location to be typed.
  final RxList<StockLocation> locations = <StockLocation>[].obs;

  /// The locations stock can be put somewhere today, the pharmacy first.
  List<StockLocation> get activeLocations => locations.where((l) => l.isActive).toList()
    ..sort((a, b) => a.isPharmacy != b.isPharmacy ? (a.isPharmacy ? -1 : 1) : a.name.compareTo(b.name));

  /// What to call [code] in the portals; the code itself when it is not a
  /// registered location.
  String locationName(String code) => StockLocation.nameOf(locations, code);

  /// Requisitions with their lines, newest first: the wards' asks.
  final RxList<StockRequisition> requisitions = <StockRequisition>[].obs;

  /// Every disposition order: who is going home.
  final RxList<DispositionActionOrder> dispositions = <DispositionActionOrder>[].obs;

  /// Dispense events of the last [recentWindow]: the take-home supplies
  /// already given to the patients going home.
  final RxList<DispenseEvent> recentEvents = <DispenseEvent>[].obs;

  /// Orders supplied to take home that the live queue no longer holds: a
  /// patient who has left keeps their lines (stopped orders without stock
  /// on a ward are not live).
  final RxList<MedicationOrder> pastOrders = <MedicationOrder>[].obs;

  /// Every order a take-home list needs: the live ones and [pastOrders].
  List<MedicationOrder> get takeHomeOrders => [...activeOrders, ...pastOrders];
  Worker? _pastOrdersWorker;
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
  StreamSubscription<List<StockCountDiscrepancy>>? _discrepancySub;
  StreamSubscription<List<StockLocation>>? _locationSub;
  StreamSubscription<List<StockRequisition>>? _requisitionSub;
  StreamSubscription<List<DispositionActionOrder>>? _dispositionSub;
  StreamSubscription<List<DispenseEvent>>? _recentSub;
  StreamSubscription<List<DispenseEvent>>? _reportEventsSub;
  StreamSubscription<List<StockMovement>>? _reportMovementsSub;

  static DateTime _dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

  /// Who is signed in: nobody approves their own count.
  String? get currentUserId => _user.uid;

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
    _stockSub = _db.getStockItemsStream().listen(
      (rows) {
        _into(stockItems, _stockItemsError)(rows);
        stockLoaded.value = true;
      },
      onError: _failed(_stockItemsError),
    );
    _discrepancySub = LiveSubscription('Stock discrepancies', () => _db.getStockDiscrepanciesStream(), discrepancies.assignAll);
    _locationSub =
        _db.getStockLocationsStream().listen(_into(locations, _locationsError), onError: _failed(_locationsError));
    _requisitionSub = _db.getStockRequisitionsStream().listen(
      (rows) {
        _into(requisitions, _requisitionsError)(rows);
        requisitionsLoaded.value = true;
      },
      onError: _failed(_requisitionsError),
    );
    _dispositionSub = _db.getDispositionOrdersStream().listen(
      (rows) {
        _into(dispositions, _dispositionsError)(rows);
        dispositionsLoaded.value = true;
      },
      onError: _failed(_dispositionsError),
    );
    _recentSub = _db
        .getDispenseEventsSinceStream(DateTime.now().subtract(recentWindow))
        .listen(_into(recentEvents, _recentError), onError: _failed(_recentError));
    showLogFor(logDay.value);
    _pastOrdersWorker = everAll([recentEvents, activeOrders], (_) => _loadPastOrders());
  }

  /// Loads the orders [recentEvents]' take-home supplies name that are not
  /// live, once each.
  Future<void> _loadPastOrders() async {
    final known = {for (final o in activeOrders) o.id, for (final o in pastOrders) o.id};
    final missing = {
      for (final e in recentEvents)
        if (e.kind == DispenseKind.takeHome && !known.contains(e.medicationOrderId)) e.medicationOrderId,
    };
    if (missing.isEmpty) return;
    try {
      final found = await _db.getMedicationOrdersByIds(missing.toList());
      if (found.isNotEmpty) pastOrders.addAll(found.where((o) => !pastOrders.any((p) => p.id == o.id)));
    } catch (_) {
      // The lines stay as they were; the next change asks again.
    }
  }

  /// A listener that fills [list] and clears [error].
  static void Function(List<T>) _into<T>(RxList<T> list, RxnString error) => (rows) {
        list.assignAll(rows);
        error.value = null;
      };

  /// An error handler that records why a feed failed in [error].
  static void Function(Object) _failed(RxnString error) => (e) => error.value = '$e';

  /// Whether the log shows today, and so moves on to tomorrow at midnight.
  bool _logIsToday = true;

  /// At midnight: a log showing today shows the new day, the report period
  /// ends today again, and the take-home window moves on.
  void rollDay() {
    final today = _dayOf(DateTime.now());
    if (_logIsToday && logDay.value != today) showLogFor(today);
    if (reportTo.value != today.add(const Duration(days: 1)) && _reportEventsSub != null) {
      setReportPeriod(reportDays.value);
    }
    _recentSub?.cancel();
    _recentSub = _db
        .getDispenseEventsSinceStream(DateTime.now().subtract(recentWindow))
        .listen(_into(recentEvents, _recentError), onError: _failed(_recentError));
  }

  /// Points the dispensing log at [day].
  void showLogFor(DateTime day) {
    final start = _dayOf(day);
    _logIsToday = start == _dayOf(DateTime.now());
    final end = start.add(const Duration(days: 1));
    logDay.value = start;
    dayEvents.clear();
    logError.value = null;
    logLoaded.value = false;
    _eventsSub?.cancel();
    _eventsSub = _db.getDispenseEventsSinceStream(start).listen(
          (events) {
            dayEvents.assignAll(events.where((e) => e.dispensedAt.isBefore(end)));
            logError.value = null;
            logLoaded.value = true;
          },
          onError: (Object e) {
            dayEvents.clear();
            logError.value = '$e';
          },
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
    reportError.value = null;
    reportLoaded.value = false;
    var eventsIn = false, movementsIn = false;
    void arrived() => reportLoaded.value = eventsIn && movementsIn;
    _reportEventsSub?.cancel();
    _reportMovementsSub?.cancel();
    _reportEventsSub = _db.getDispenseEventsSinceStream(from).listen(
          (events) {
            reportEvents.assignAll(events.where((e) => e.dispensedAt.isBefore(to)));
            eventsIn = true;
            arrived();
          },
          onError: _failed(reportError),
        );
    _reportMovementsSub = _db.getStockMovementsSinceStream(from).listen(
          (moves) {
            reportMovements.assignAll(moves.where((m) => m.performedAt.isBefore(to)));
            movementsIn = true;
            arrived();
          },
          onError: _failed(reportError),
        );
  }

  /// The ledger for [stockItemIds], oldest first.
  Stream<List<StockMovement>> movementsFor(List<String> stockItemIds) =>
      LiveFeeds.stream('Stock movements', () => _db.getStockMovementsStream(stockItemIds));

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
          witnessAttestationId: request.witnessAttestationId,
          reusable: request.reusable,
          unfitReason: request.unfitReason,
          counselled: request.counselled,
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
          witnessAttestationId: r.witnessAttestationId,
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
          witnessAttestationId: r.witnessAttestationId,
          reasonCode: r.reasonCode,
          performedBy: _user.name,
          performedById: _user.uid,
        ),
      );

  /// A second person's decision on a controlled drug's count.
  Future<String?> resolveDiscrepancy(StockCountDiscrepancy d, {required bool approve, String? note}) =>
      _attempt(() => _db.resolveStockDiscrepancy(d.id, approve: approve, note: note));

  Future<String?> transfer(StockItem item, TransferStockRequest r) => _attempt(
        () => _db.transferStock(
          stockItemId: item.id,
          toLocation: r.toLocation,
          quantity: r.quantity,
          reason: r.reason,
          witnessAttestationId: r.witnessAttestationId,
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

  /// Closes an approved requisition short, with why the rest is not coming.
  Future<String?> closeShort(StockRequisition r, String note) =>
      _attempt(() => _db.closeStockRequisition(id: r.id, note: note));

  /// Delivers [deliveries] of a requisition's lines to its ward, each from a
  /// named batch or the pharmacy's in-date stock first to expire.
  Future<String?> deliver(StockRequisition r, List<StockRequisitionDelivery> deliveries,
          {String? witnessAttestationId}) =>
      _attempt(
        () => _db.deliverStockRequisition(id: r.id, deliveries: deliveries, witnessAttestationId: witnessAttestationId),
      );

  @override
  void onClose() {
    _sub?.cancel();
    _eventsSub?.cancel();
    _stockSub?.cancel();
    _discrepancySub?.cancel();
    _pastOrdersWorker?.dispose();
    _locationSub?.cancel();
    _requisitionSub?.cancel();
    _dispositionSub?.cancel();
    _recentSub?.cancel();
    _reportEventsSub?.cancel();
    _reportMovementsSub?.cancel();
    super.onClose();
  }
}
