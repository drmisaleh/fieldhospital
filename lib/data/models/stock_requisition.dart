import '../../app/utils/app_datetime_utils.dart';

// Requisitions (20260915100000): a ward's ask for stock from the pharmacy.
// requested -> approved or rejected (the pharmacy) -> delivered, batch by
// batch, each delivery a pair of transfer movements that name the
// requisition. Pure data, written only by the database functions, so the
// model is read-only shape plus the labels the two portals show.

/// What a requisition is waiting on. [dbValue] is
/// stock_requisitions.status.
enum RequisitionStatus {
  requested('requested', 'Requested'),
  approved('approved', 'Approved'),
  rejected('rejected', 'Rejected'),
  delivered('delivered', 'Delivered'),
  cancelled('cancelled', 'Cancelled');

  final String dbValue;
  final String label;

  const RequisitionStatus(this.dbValue, this.label);

  static RequisitionStatus fromString(String? value) => RequisitionStatus.values
      .firstWhere((s) => s.dbValue == value || s.name == value, orElse: () => RequisitionStatus.requested);

  bool get isOpen => this == requested || this == approved;
}

/// How urgently a ward needs it. [dbValue] is stock_requisitions.priority.
enum RequisitionPriority {
  routine('routine', 'Routine'),
  urgent('urgent', 'Urgent');

  final String dbValue;
  final String label;

  const RequisitionPriority(this.dbValue, this.label);

  static RequisitionPriority fromString(String? value) => RequisitionPriority.values
      .firstWhere((p) => p.dbValue == value || p.name == value, orElse: () => RequisitionPriority.routine);
}

String _fmtQty(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

/// One product of a requisition, and how much of it has arrived.
class StockRequisitionLine {
  final String id;
  final String requisitionId;
  final String drugProductId;
  final double quantity;
  final String unit;
  final String status;
  final double deliveredQuantity;
  final String? note;

  const StockRequisitionLine({
    required this.id,
    required this.requisitionId,
    required this.drugProductId,
    required this.quantity,
    this.unit = '',
    this.status = 'pending',
    this.deliveredQuantity = 0,
    this.note,
  });

  double get remaining => quantity - deliveredQuantity;

  bool get isPending => status == 'pending' && remaining > 0;

  /// "20 tablet, 12 arrived".
  String get label {
    final qty = '${_fmtQty(quantity)} ${unit.trim()}'.trim();
    return deliveredQuantity <= 0 ? qty : '$qty, ${_fmtQty(deliveredQuantity)} arrived';
  }

  factory StockRequisitionLine.fromMap(Map<String, dynamic> map, {String? docId}) => StockRequisitionLine(
        id: docId ?? map['id']?.toString() ?? '',
        requisitionId: map['requisitionId']?.toString() ?? '',
        drugProductId: map['drugProductId']?.toString() ?? '',
        quantity: (map['quantity'] as num?)?.toDouble() ?? 0,
        unit: map['unit']?.toString() ?? '',
        status: map['status']?.toString() ?? 'pending',
        deliveredQuantity: (map['deliveredQuantity'] as num?)?.toDouble() ?? 0,
        note: map['note']?.toString(),
      );
}

/// A ward's ask for stock, with its lines.
class StockRequisition {
  final String id;
  final String location;
  final RequisitionStatus status;
  final RequisitionPriority priority;
  final String? note;
  final String requestedBy;
  final String? requestedById;
  final DateTime requestedAt;
  final String? decidedBy;
  final DateTime? decidedAt;
  final String? decisionNote;
  final DateTime? deliveredAt;
  final List<StockRequisitionLine> lines;

  const StockRequisition({
    required this.id,
    required this.location,
    this.status = RequisitionStatus.requested,
    this.priority = RequisitionPriority.routine,
    this.note,
    required this.requestedBy,
    this.requestedById,
    required this.requestedAt,
    this.decidedBy,
    this.decidedAt,
    this.decisionNote,
    this.deliveredAt,
    this.lines = const [],
  });

  bool get isUrgent => priority == RequisitionPriority.urgent;

  bool get hasPendingLines => lines.any((l) => l.isPending);

  StockRequisition copyWith({List<StockRequisitionLine>? lines}) => StockRequisition(
        id: id,
        location: location,
        status: status,
        priority: priority,
        note: note,
        requestedBy: requestedBy,
        requestedById: requestedById,
        requestedAt: requestedAt,
        decidedBy: decidedBy,
        decidedAt: decidedAt,
        decisionNote: decisionNote,
        deliveredAt: deliveredAt,
        lines: lines ?? this.lines,
      );

  /// Attaches [lines] to the requisitions they belong to, newest first.
  static List<StockRequisition> withLines(
    Iterable<StockRequisition> requisitions,
    Iterable<StockRequisitionLine> lines,
  ) {
    final byReq = <String, List<StockRequisitionLine>>{};
    for (final l in lines) {
      byReq.putIfAbsent(l.requisitionId, () => []).add(l);
    }
    final result = requisitions.map((r) => r.copyWith(lines: byReq[r.id] ?? const [])).toList()
      ..sort((a, b) => b.requestedAt.compareTo(a.requestedAt));
    return result;
  }

  factory StockRequisition.fromMap(Map<String, dynamic> map, {String? docId}) => StockRequisition(
        id: docId ?? map['id']?.toString() ?? '',
        location: map['location']?.toString() ?? '',
        status: RequisitionStatus.fromString(map['status']?.toString()),
        priority: RequisitionPriority.fromString(map['priority']?.toString()),
        note: map['note']?.toString(),
        requestedBy: map['requestedBy']?.toString() ?? '',
        requestedById: map['requestedById']?.toString(),
        requestedAt: AppDateTimeUtils.parseToLocal(map['requestedAt']) ?? DateTime.now(),
        decidedBy: map['decidedBy']?.toString(),
        decidedAt: AppDateTimeUtils.parseToLocal(map['decidedAt']),
        decisionNote: map['decisionNote']?.toString(),
        deliveredAt: AppDateTimeUtils.parseToLocal(map['deliveredAt']),
      );
}

/// A line to raise: [quantity] [unit] of the product.
class StockRequisitionLineDraft {
  final String drugProductId;
  final double quantity;
  final String unit;
  final String? note;

  const StockRequisitionLineDraft({
    required this.drugProductId,
    required this.quantity,
    this.unit = '',
    this.note,
  });

  Map<String, dynamic> toMap() => {
        'drugProductId': drugProductId,
        'quantity': quantity,
        'unit': unit,
        'note': note,
      };
}

/// One line of a delivery: [quantity] of the line, from [stockItemId] when
/// named, else the pharmacy's in-date stock first to expire.
class StockRequisitionDelivery {
  final String lineId;
  final double? quantity;
  final String? stockItemId;

  const StockRequisitionDelivery({required this.lineId, this.quantity, this.stockItemId});

  Map<String, dynamic> toMap() => {
        'lineId': lineId,
        'quantity': quantity,
        'stockItemId': stockItemId,
      };
}

/// A place stock can be (stock_locations): the pharmacy, a ward, later the
/// ER, OT and OPD.
class StockLocation {
  final String code;
  final String name;
  final String kind;
  final bool isActive;

  const StockLocation({required this.code, required this.name, this.kind = 'ward', this.isActive = true});

  bool get isPharmacy => kind == 'pharmacy';

  /// What to call [code] in the portals: a stock location code means
  /// nothing to anyone reading it, and a ward's is `ward:<ward id>`. Falls
  /// back to the code itself when nothing in [locations] matches, so a
  /// batch somewhere the registry has forgotten still says where it is.
  static String nameOf(Iterable<StockLocation> locations, String code) {
    final match = code.trim().toLowerCase();
    for (final l in locations) {
      if (l.code.trim().toLowerCase() == match) return l.name;
    }
    return code;
  }

  factory StockLocation.fromMap(Map<String, dynamic> map) => StockLocation(
        code: map['code']?.toString() ?? '',
        name: map['name']?.toString() ?? '',
        kind: map['kind']?.toString() ?? 'ward',
        isActive: map['isActive'] as bool? ?? true,
      );
}
