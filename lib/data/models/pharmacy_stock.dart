import '../../app/utils/app_datetime_utils.dart';
import 'drug_product.dart';

// Pharmacy stock (docs/pharmacy-portal-design.md §3.4): batches with their
// expiry and quantity on hand (stock_items), and the signed movements that
// keep them (stock_movements), whose running balance is the controlled drug
// register. Written only by database functions (20260912300000).

/// A stock quantity as people read it: "12", "2.5", never the float noise
/// of a sum ("0.30000000000000004").
String stockQty(double v) {
  final r = double.parse(v.toStringAsFixed(3));
  return r == r.roundToDouble() ? r.toInt().toString() : r.toString();
}

String _fmtQty(double v) => stockQty(v);

DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

DateTime? _parseDate(Object? v) {
  final s = v?.toString();
  if (s == null || s.isEmpty) return null;
  return DateTime.tryParse(s.length >= 10 ? s.substring(0, 10) : s);
}

/// A date as the database takes it: "2027-03-31".
String stockDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// The pharmacy's own store; every other location is free text.
const String pharmacyLocation = 'pharmacy';

/// Where ward [wardId]'s stock lives. The encounter's ward number is the
/// ward's id, so this is the location a dose on that ward comes off.
String wardLocation(String wardId) => 'ward:${wardId.trim()}';

/// What a stock movement did. [dbValue] is stock_movements.kind.
enum StockMovementKind {
  receipt('receipt', 'Received'),
  dispense('dispense', 'Dispensed'),
  returned('return', 'Returned'),
  transferIn('transferIn', 'Transferred in'),
  transferOut('transferOut', 'Transferred out'),
  adjustment('adjustment', 'Count'),
  expired('expired', 'Written off: expired'),
  damaged('damaged', 'Written off: damaged'),
  administer('administer', 'Given to a patient');

  final String dbValue;
  final String label;

  const StockMovementKind(this.dbValue, this.label);

  static StockMovementKind fromString(String? value) => StockMovementKind.values
      .firstWhere((k) => k.dbValue == value || k.name == value, orElse: () => StockMovementKind.adjustment);
}

/// One batch of one product in one place.
class StockItem {
  final String id;
  final String drugProductId;
  final String location;
  final String batchNumber;
  final DateTime expiryDate;
  final double quantityOnHand;
  final String unit;
  final DateTime? createdAt;

  const StockItem({
    this.id = '',
    required this.drugProductId,
    this.location = pharmacyLocation,
    required this.batchNumber,
    required this.expiryDate,
    this.quantityOnHand = 0,
    required this.unit,
    this.createdAt,
  });

  bool get isPharmacy => location.trim().toLowerCase() == pharmacyLocation;

  bool isExpiredOn(DateTime today) => expiryDate.isBefore(_dateOnly(today));

  /// In date today, but not after [window] from now.
  bool expiresWithin(DateTime today, Duration window) =>
      !isExpiredOn(today) && !expiryDate.isAfter(_dateOnly(today).add(window));

  /// "100 tablet".
  String get quantityLabel => '${_fmtQty(quantityOnHand)} $unit'.trim();

  /// Earliest expiry first, then batch.
  static int compare(StockItem a, StockItem b) {
    final byExpiry = a.expiryDate.compareTo(b.expiryDate);
    return byExpiry != 0 ? byExpiry : a.batchNumber.compareTo(b.batchNumber);
  }

  StockItem copyWith({String? id, double? quantityOnHand}) => StockItem(
        id: id ?? this.id,
        drugProductId: drugProductId,
        location: location,
        batchNumber: batchNumber,
        expiryDate: expiryDate,
        quantityOnHand: quantityOnHand ?? this.quantityOnHand,
        unit: unit,
        createdAt: createdAt,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'drugProductId': drugProductId,
        'location': location,
        'batchNumber': batchNumber,
        'expiryDate': stockDate(expiryDate),
        'quantityOnHand': quantityOnHand,
        'unit': unit,
        if (createdAt != null) 'createdAt': AppDateTimeUtils.toUtcIso(createdAt),
      };

  factory StockItem.fromMap(Map<String, dynamic> map, {String? docId}) => StockItem(
        id: docId ?? map['id']?.toString() ?? '',
        drugProductId: map['drugProductId']?.toString() ?? '',
        location: map['location']?.toString() ?? pharmacyLocation,
        batchNumber: map['batchNumber']?.toString() ?? '',
        expiryDate: _parseDate(map['expiryDate']) ?? DateTime(1970),
        quantityOnHand: (map['quantityOnHand'] as num?)?.toDouble() ?? 0,
        unit: map['unit']?.toString() ?? '',
        createdAt: AppDateTimeUtils.parseToLocal(map['createdAt']),
      );
}

/// What a count that differs from the record says the difference is
/// (adjust_stock's p_reason_code, 20261220200006).
enum CountReason {
  countingError('countingError', 'Counting error'),
  documentationError('documentationError', 'Paperwork error'),
  breakage('breakage', 'Breakage'),
  expired('expired', 'Expired'),
  suspectedLoss('suspectedLoss', 'Suspected loss or theft'),
  found('found', 'Stock found'),
  other('other', 'Something else');

  final String dbValue;
  final String label;

  const CountReason(this.dbValue, this.label);

  static CountReason? fromString(String? value) =>
      CountReason.values.where((r) => r.dbValue == value || r.name == value).firstOrNull;
}

/// A controlled drug's count that differs from the record, waiting for a
/// second person (stock_count_discrepancies, 20261220200006).
class StockCountDiscrepancy {
  final String id;
  final String stockItemId;
  final double onRecord;
  final double counted;
  final CountReason? reasonCode;
  final String reason;
  final String countedBy;
  final String? countedById;
  final DateTime countedAt;
  final String? witnessName;
  final String status;
  final String? decidedBy;
  final DateTime? decidedAt;
  final String? decisionNote;

  const StockCountDiscrepancy({
    required this.id,
    required this.stockItemId,
    required this.onRecord,
    required this.counted,
    this.reasonCode,
    required this.reason,
    required this.countedBy,
    this.countedById,
    required this.countedAt,
    this.witnessName,
    this.status = 'pending',
    this.decidedBy,
    this.decidedAt,
    this.decisionNote,
  });

  bool get isPending => status == 'pending';

  /// The count less the record: what the balance would change by.
  double get difference => counted - onRecord;

  StockCountDiscrepancy decided({required bool approve, required String by, String? note}) => StockCountDiscrepancy(
        id: id,
        stockItemId: stockItemId,
        onRecord: onRecord,
        counted: counted,
        reasonCode: reasonCode,
        reason: reason,
        countedBy: countedBy,
        countedById: countedById,
        countedAt: countedAt,
        witnessName: witnessName,
        status: approve ? 'approved' : 'rejected',
        decidedBy: by,
        decidedAt: DateTime.now(),
        decisionNote: note,
      );

  factory StockCountDiscrepancy.fromMap(Map<String, dynamic> map, {String? docId}) => StockCountDiscrepancy(
        id: docId ?? map['id']?.toString() ?? '',
        stockItemId: map['stockItemId']?.toString() ?? '',
        onRecord: (map['onRecord'] as num?)?.toDouble() ?? 0,
        counted: (map['counted'] as num?)?.toDouble() ?? 0,
        reasonCode: CountReason.fromString(map['reasonCode']?.toString()),
        reason: map['reason']?.toString() ?? '',
        countedBy: map['countedBy']?.toString() ?? '',
        countedById: map['countedById']?.toString(),
        countedAt: AppDateTimeUtils.parseToLocal(map['countedAt']) ?? DateTime.now(),
        witnessName: map['witnessName']?.toString(),
        status: map['status']?.toString() ?? 'pending',
        decidedBy: map['decidedBy']?.toString(),
        decidedAt: AppDateTimeUtils.parseToLocal(map['decidedAt']),
        decisionNote: map['decisionNote']?.toString(),
      );
}

/// One line of the ledger: a signed change to a batch and the balance it left.
class StockMovement {
  final String id;
  final String stockItemId;
  final StockMovementKind kind;
  final double quantity;
  final double balanceAfter;
  final String? referenceId;
  final String performedBy;
  final String? performedById;
  final DateTime performedAt;
  final String? reason;
  final String? witnessId;
  final String? witnessName;

  const StockMovement({
    required this.id,
    required this.stockItemId,
    required this.kind,
    required this.quantity,
    required this.balanceAfter,
    this.referenceId,
    required this.performedBy,
    this.performedById,
    required this.performedAt,
    this.reason,
    this.witnessId,
    this.witnessName,
  });

  /// "+100" or "-20".
  String get signedQuantity => '${quantity > 0 ? '+' : ''}${_fmtQty(quantity)}';

  String get balanceLabel => _fmtQty(balanceAfter);

  factory StockMovement.fromMap(Map<String, dynamic> map, {String? docId}) => StockMovement(
        id: docId ?? map['id']?.toString() ?? '',
        stockItemId: map['stockItemId']?.toString() ?? '',
        kind: StockMovementKind.fromString(map['kind']?.toString()),
        quantity: (map['quantity'] as num?)?.toDouble() ?? 0,
        balanceAfter: (map['balanceAfter'] as num?)?.toDouble() ?? 0,
        referenceId: map['referenceId']?.toString(),
        performedBy: map['performedBy']?.toString() ?? '',
        performedById: map['performedById']?.toString(),
        performedAt: AppDateTimeUtils.parseToLocal(map['performedAt']) ?? DateTime.now(),
        reason: map['reason']?.toString(),
        witnessId: map['witnessId']?.toString(),
        witnessName: map['witnessName']?.toString(),
      );
}

/// One product's stock, for the portal's Stock view.
class ProductStock {
  final DrugProduct product;

  /// Every batch of the product that holds stock, anywhere: the pharmacy's
  /// first, then earliest expiry first.
  final List<StockItem> batches;

  /// In the pharmacy and in date: what can be dispensed.
  final double usable;

  /// In any location, past its expiry.
  final double expiredQuantity;

  /// The pharmacy batch to use first (earliest expiry, in date).
  final StockItem? nextToExpire;

  /// Batches the record says are empty: counted when stock of one turns up.
  final List<StockItem> emptyBatches;

  /// A batch with stock expires within [expiryWarning].
  final bool expiringSoon;

  /// How far ahead a batch counts as expiring.
  static const expiryWarning = Duration(days: 90);

  const ProductStock({
    required this.product,
    this.batches = const [],
    this.usable = 0,
    this.expiredQuantity = 0,
    this.nextToExpire,
    this.expiringSoon = false,
    this.emptyBatches = const [],
  });

  bool get belowReorder => product.reorderLevel != null && usable <= product.reorderLevel!;
  bool get hasExpired => expiredQuantity > 0;

  String get unit => batches.isNotEmpty ? batches.first.unit : product.dispensingUnit;

  /// "80 tablet".
  String get usableLabel => '${_fmtQty(usable)} $unit'.trim();

  /// The stock of each of [products] that is active or still holds stock,
  /// in formulary order.
  static List<ProductStock> build({
    required Iterable<DrugProduct> products,
    required Iterable<StockItem> items,
    required DateTime today,
  }) {
    final byProduct = <String, List<StockItem>>{};
    final emptyByProduct = <String, List<StockItem>>{};
    for (final i in items) {
      (i.quantityOnHand > 0 ? byProduct : emptyByProduct).putIfAbsent(i.drugProductId, () => []).add(i);
    }
    final result = <ProductStock>[];
    for (final p in [...products]..sort(DrugProduct.compare)) {
      final batches = [...?byProduct[p.id]]
        ..sort((a, b) => a.isPharmacy != b.isPharmacy ? (a.isPharmacy ? -1 : 1) : StockItem.compare(a, b));
      if (!p.isActive && batches.isEmpty) continue;
      final usableBatches = batches.where((b) => b.isPharmacy && !b.isExpiredOn(today)).toList();
      result.add(ProductStock(
        product: p,
        batches: batches,
        usable: usableBatches.fold(0.0, (sum, b) => sum + b.quantityOnHand),
        expiredQuantity: batches.where((b) => b.isExpiredOn(today)).fold(0.0, (sum, b) => sum + b.quantityOnHand),
        nextToExpire: usableBatches.isEmpty ? null : usableBatches.first,
        expiringSoon: batches.any((b) => b.expiresWithin(today, expiryWarning)),
        emptyBatches: [...?emptyByProduct[p.id]]..sort(StockItem.compare),
      ));
    }
    return result;
  }

  /// The pharmacy batches of [productId] a dispense can take from: in stock
  /// and in date, the first to expire first.
  static List<StockItem> dispensable(Iterable<StockItem> items, String? productId, DateTime today) {
    if (productId == null) return const [];
    return items
        .where((i) => i.drugProductId == productId && i.isPharmacy && i.quantityOnHand > 0 && !i.isExpiredOn(today))
        .toList()
      ..sort(StockItem.compare);
  }

  /// The batches of [productId] on [wardId]'s shelf a dose can come off: in
  /// stock and in date, the first to expire first.
  static List<StockItem> wardBatches(
    Iterable<StockItem> items,
    String? productId,
    String? wardId,
    DateTime today,
  ) {
    if (productId == null || wardId == null || wardId.trim().isEmpty) return const [];
    final loc = wardLocation(wardId).toLowerCase();
    return items
        .where((i) =>
            i.drugProductId == productId &&
            i.location.trim().toLowerCase() == loc &&
            i.quantityOnHand > 0 &&
            !i.isExpiredOn(today))
        .toList()
      ..sort(StockItem.compare);
  }

  /// What [wardId]'s shelf holds of [productId], in date: whole dispensing
  /// units, summed across batches.
  static double wardOnHand(
    Iterable<StockItem> items,
    String? productId,
    String? wardId,
    DateTime today,
  ) =>
      wardBatches(items, productId, wardId, today).fold(0.0, (sum, b) => sum + b.quantityOnHand);
}
