import '../../app/utils/app_datetime_utils.dart';

// Requisitions (20260915100000): a ward's ask for stock from the pharmacy.
// requested -> approved or rejected (the pharmacy) -> delivered, batch by
// batch, each delivery a pair of transfer movements that name the
// requisition; a line not coming is skipped with a reason, what is left can
// be closed short, the ask withdrawn before anything arrives, and the ward
// confirms what it received (20261220200005). Pure data, written only by the database functions, so the
// model is read-only shape plus the labels the two portals show.

/// What a requisition is waiting on. [dbValue] is
/// stock_requisitions.status.
enum RequisitionStatus {
  requested('requested', 'Requested'),
  approved('approved', 'Approved'),
  rejected('rejected', 'Rejected'),
  delivered('delivered', 'Delivered'),
  closed('closed', 'Closed short'),
  cancelled('cancelled', 'Withdrawn');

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

  /// Why the pharmacy did not deliver it, when it was skipped.
  final String? skipReason;

  const StockRequisitionLine({
    required this.id,
    required this.requisitionId,
    required this.drugProductId,
    required this.quantity,
    this.unit = '',
    this.status = 'pending',
    this.deliveredQuantity = 0,
    this.note,
    this.skipReason,
  });

  double get remaining => quantity - deliveredQuantity;

  bool get isPending => status == 'pending' && remaining > 0;

  bool get isSkipped => status == 'skipped';

  StockRequisitionLine copyWith({String? status, double? deliveredQuantity, String? skipReason}) =>
      StockRequisitionLine(
        id: id,
        requisitionId: requisitionId,
        drugProductId: drugProductId,
        quantity: quantity,
        unit: unit,
        status: status ?? this.status,
        deliveredQuantity: deliveredQuantity ?? this.deliveredQuantity,
        note: note,
        skipReason: skipReason ?? this.skipReason,
      );

  /// "20 tablet, 12 arrived", or "20 tablet, not delivered: none in stock".
  String get label {
    final qty = '${_fmtQty(quantity)} ${unit.trim()}'.trim();
    final arrived = deliveredQuantity <= 0 ? qty : '$qty, ${_fmtQty(deliveredQuantity)} arrived';
    return isSkipped ? '$arrived, not delivered${skipReason == null ? '' : ': $skipReason'}' : arrived;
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
        skipReason: map['skipReason']?.toString(),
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
  final String? deliveredBy;

  /// Why it was closed short, or withdrawn.
  final String? closedNote;
  final String? cancelledBy;
  final DateTime? cancelledAt;

  /// The ward's word that it arrived, and anything that did not.
  final String? receivedBy;
  final DateTime? receivedAt;
  final String? receiptNote;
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
    this.deliveredBy,
    this.closedNote,
    this.cancelledBy,
    this.cancelledAt,
    this.receivedBy,
    this.receivedAt,
    this.receiptNote,
    this.lines = const [],
  });

  bool get isUrgent => priority == RequisitionPriority.urgent;

  bool get hasPendingLines => lines.any((l) => l.isPending);

  /// Something has been delivered since the ward last said it arrived.
  bool get awaitsReceipt =>
      deliveredAt != null && (receivedAt == null || receivedAt!.isBefore(deliveredAt!));

  /// Nothing has arrived yet, so it can still be withdrawn.
  bool get canBeWithdrawn => status.isOpen && lines.every((l) => l.deliveredQuantity <= 0);

  StockRequisition copyWith({
    RequisitionStatus? status,
    String? decidedBy,
    DateTime? decidedAt,
    String? decisionNote,
    DateTime? deliveredAt,
    String? deliveredBy,
    String? closedNote,
    String? cancelledBy,
    DateTime? cancelledAt,
    String? receivedBy,
    DateTime? receivedAt,
    String? receiptNote,
    List<StockRequisitionLine>? lines,
  }) =>
      StockRequisition(
        id: id,
        location: location,
        status: status ?? this.status,
        priority: priority,
        note: note,
        requestedBy: requestedBy,
        requestedById: requestedById,
        requestedAt: requestedAt,
        decidedBy: decidedBy ?? this.decidedBy,
        decidedAt: decidedAt ?? this.decidedAt,
        decisionNote: decisionNote ?? this.decisionNote,
        deliveredAt: deliveredAt ?? this.deliveredAt,
        deliveredBy: deliveredBy ?? this.deliveredBy,
        closedNote: closedNote ?? this.closedNote,
        cancelledBy: cancelledBy ?? this.cancelledBy,
        cancelledAt: cancelledAt ?? this.cancelledAt,
        receivedBy: receivedBy ?? this.receivedBy,
        receivedAt: receivedAt ?? this.receivedAt,
        receiptNote: receiptNote ?? this.receiptNote,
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
        deliveredBy: map['deliveredBy']?.toString(),
        closedNote: map['closedNote']?.toString(),
        cancelledBy: map['cancelledBy']?.toString(),
        cancelledAt: AppDateTimeUtils.parseToLocal(map['cancelledAt']),
        receivedBy: map['receivedBy']?.toString(),
        receivedAt: AppDateTimeUtils.parseToLocal(map['receivedAt']),
        receiptNote: map['receiptNote']?.toString(),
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
/// named, else the pharmacy's in-date stock first to expire; or the line
/// [skip]ped, with [reason].
class StockRequisitionDelivery {
  final String lineId;
  final double? quantity;
  final String? stockItemId;
  final bool skip;
  final String? reason;

  const StockRequisitionDelivery({
    required this.lineId,
    this.quantity,
    this.stockItemId,
    this.skip = false,
    this.reason,
  });

  const StockRequisitionDelivery.skipped({required this.lineId, required String this.reason})
      : quantity = null,
        stockItemId = null,
        skip = true;

  Map<String, dynamic> toMap() => skip
      ? {'lineId': lineId, 'skip': true, 'reason': reason}
      : {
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
