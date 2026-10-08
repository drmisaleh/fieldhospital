import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:intl/intl.dart';

import 'clinical_action_models.dart';
import 'clinical_service.dart';
import 'drug_product.dart';
import 'pharmacy_queue.dart';
import 'pharmacy_stock.dart';
import 'stock_requisition.dart';

// The pharmacy's consumption report (docs/pharmacy-portal-design.md §7,
// phase 5): over a period, what each product took in and gave out, how fast
// it is used, and how long the pharmacy's stock lasts at that rate; and how
// much each ward drew. Built from dispense events (everything given or
// taken back, from stock or not) and stock movements (receipts, write-offs,
// counts, and stock moved between the pharmacy and a ward's shelf - the
// way most of it reaches a ward, which the report used to leave out). A
// pure function, shared by the portal and its tests.

String _fmtQty(double v) => stockQty(v);

/// One product's (or one unlisted medicine's) movement over the period.
class ConsumptionRow {
  final String label;
  final String unit;

  /// Null for a medicine prescribed by name, which the pharmacy does not
  /// stock.
  final DrugProduct? product;

  final double received;
  final double issued;
  final double returned;
  final double takeHome;
  final double writtenOff;

  /// Net change from counts: negative when stock was found missing.
  final double adjusted;

  /// In the pharmacy and in date now.
  final double onHand;

  /// Days in the period.
  final int days;

  const ConsumptionRow({
    required this.label,
    required this.unit,
    this.product,
    this.received = 0,
    this.issued = 0,
    this.returned = 0,
    this.takeHome = 0,
    this.writtenOff = 0,
    this.adjusted = 0,
    this.onHand = 0,
    required this.days,
  });

  /// Sent to the wards, less what came back.
  double get netToWards => issued - returned;

  /// Everything used: net to the wards, and sent home.
  double get used => netToWards + takeHome;

  double get dailyUse => days <= 0 ? 0 : used / days;

  /// How many days the pharmacy's stock lasts at [dailyUse]; null when
  /// nothing is used or the medicine is not stocked.
  double? get daysLeft => product == null || dailyUse <= 0 ? null : onHand / dailyUse;
}

/// How much one ward drew from the pharmacy over the period.
class WardUse {
  final String ward;
  final int issues;
  final int returns;
  final int takeHomes;

  /// Stock moved onto the ward's own shelf (requisitions and transfers).
  final int deliveries;

  const WardUse({required this.ward, this.issues = 0, this.returns = 0, this.takeHomes = 0, this.deliveries = 0});
}

class _Tally {
  final String label;
  String unit;
  final DrugProduct? product;
  double received = 0, issued = 0, returned = 0, takeHome = 0, writtenOff = 0, adjusted = 0, onHand = 0;

  _Tally(this.label, this.unit, this.product);

  bool get isEmpty =>
      received == 0 && issued == 0 && returned == 0 && takeHome == 0 && writtenOff == 0 && adjusted == 0 && onHand == 0;
}

class ConsumptionReport {
  /// The period: from the start of [from] up to, not including, [to].
  final DateTime from;
  final DateTime to;
  final List<ConsumptionRow> rows;
  final List<WardUse> wards;

  const ConsumptionReport({required this.from, required this.to, this.rows = const [], this.wards = const []});

  int get days => math.max(1, to.difference(from).inDays);

  /// Builds the report for [from]..[to] from what happened in it, with each
  /// product's stock judged at [today]. Rows are the most used first.
  static ConsumptionReport build({
    required DateTime from,
    required DateTime to,
    Iterable<DispenseEvent> events = const [],
    Iterable<StockMovement> movements = const [],
    Iterable<StockItem> items = const [],
    Iterable<DrugProduct> products = const [],
    Iterable<ClinicalService> encounters = const [],
    Iterable<StockLocation> locations = const [],
    required DateTime today,
  }) {
    final days = math.max(1, to.difference(from).inDays);
    final productById = {for (final p in products) p.id: p};
    final itemById = {for (final i in items) i.id: i};
    final encounterById = {for (final e in encounters) e.id: e};
    bool inPeriod(DateTime t) => !t.isBefore(from) && t.isBefore(to);

    final tallies = <String, _Tally>{};
    _Tally forProduct(DrugProduct p) => tallies.putIfAbsent(p.id, () => _Tally(p.label, p.dispensingUnit, p));
    _Tally forEvent(DispenseEvent e) {
      final p = e.drugProductId == null ? null : productById[e.drugProductId];
      if (p != null) return forProduct(p);
      return tallies.putIfAbsent(
          'name:${e.medicationName.trim().toLowerCase()}|${e.unit}', () => _Tally(e.medicationName, e.unit, null));
    }

    final wardCounts = <String, List<int>>{};
    for (final e in events) {
      if (!inPeriod(e.dispensedAt)) continue;
      final t = forEvent(e);
      final ward = PharmacyQueue.wardOf(encounterById[e.encounterId]);
      final counts = wardCounts.putIfAbsent(ward.isEmpty ? 'Unknown location' : ward, () => [0, 0, 0, 0]);
      switch (e.kind) {
        case DispenseKind.initial:
        case DispenseKind.refill:
          t.issued += e.quantity;
          counts[0]++;
        case DispenseKind.returned:
          t.returned += e.quantity;
          counts[1]++;
        case DispenseKind.takeHome:
          t.takeHome += e.quantity;
          counts[2]++;
      }
    }

    // A move between places is a pair of movements naming the same
    // reference: where the other half went says which ward it was.
    final otherHalf = <String, List<StockMovement>>{};
    for (final m in movements) {
      if ((m.kind == StockMovementKind.transferIn || m.kind == StockMovementKind.transferOut) && m.referenceId != null) {
        otherHalf.putIfAbsent(m.referenceId!, () => []).add(m);
      }
    }
    StockItem? partner(StockMovement m, StockMovementKind kind) =>
        itemById[otherHalf[m.referenceId]?.firstWhereOrNull((o) => o.kind == kind && o.stockItemId != m.stockItemId)?.stockItemId];

    for (final m in movements) {
      if (!inPeriod(m.performedAt)) continue;
      final item = itemById[m.stockItemId];
      final p = item == null ? null : productById[item.drugProductId];
      if (p == null) continue;
      final t = forProduct(p);
      // Out of the pharmacy onto a ward's shelf is issued to that ward;
      // back from a ward's shelf into the pharmacy is returned.
      if (item!.isPharmacy && m.kind == StockMovementKind.transferOut) {
        final to = partner(m, StockMovementKind.transferIn);
        if (to != null && !to.isPharmacy) {
          t.issued += -m.quantity;
          wardCounts.putIfAbsent(StockLocation.nameOf(locations, to.location), () => [0, 0, 0, 0])[3]++;
        }
        continue;
      }
      if (item.isPharmacy && m.kind == StockMovementKind.transferIn) {
        final from = partner(m, StockMovementKind.transferOut);
        if (from != null && !from.isPharmacy) t.returned += m.quantity;
        continue;
      }
      switch (m.kind) {
        case StockMovementKind.receipt:
          t.received += m.quantity;
        case StockMovementKind.expired:
        case StockMovementKind.damaged:
          t.writtenOff += -m.quantity;
        case StockMovementKind.adjustment:
          t.adjusted += m.quantity;
        case StockMovementKind.dispense:
        case StockMovementKind.returned:
        case StockMovementKind.transferIn:
        case StockMovementKind.transferOut:
        case StockMovementKind.administer:
          break; // dispensing is counted from its events; a ward's own moves stay on the ward
      }
    }

    for (final i in items) {
      if (!i.isPharmacy || i.quantityOnHand <= 0 || i.isExpiredOn(today)) continue;
      final p = productById[i.drugProductId];
      if (p == null) continue;
      final t = forProduct(p);
      t.onHand += i.quantityOnHand;
      t.unit = i.unit;
    }

    final rows = [
      for (final t in tallies.values)
        if (!t.isEmpty)
          ConsumptionRow(
            label: t.label,
            unit: t.unit,
            product: t.product,
            received: t.received,
            issued: t.issued,
            returned: t.returned,
            takeHome: t.takeHome,
            writtenOff: t.writtenOff,
            adjusted: t.adjusted,
            onHand: t.onHand,
            days: days,
          ),
    ]..sort((a, b) => a.used != b.used ? b.used.compareTo(a.used) : a.label.compareTo(b.label));

    final wards = [
      for (final e in wardCounts.entries)
        WardUse(ward: e.key, issues: e.value[0], returns: e.value[1], takeHomes: e.value[2], deliveries: e.value[3]),
    ]..sort((a, b) => a.ward.compareTo(b.ward));

    return ConsumptionReport(from: from, to: to, rows: rows, wards: wards);
  }

  static String _csvCell(String s) => s.contains(RegExp(r'[",\n]')) ? '"${s.replaceAll('"', '""')}"' : s;

  /// The report as CSV, for a spreadsheet.
  String toCsv() {
    final header = [
      'Product', 'Unit', 'Received', 'Issued to wards', 'Returned', 'Net to wards', 'Take-home',
      'Written off', 'Count adjustments', 'Average a day', 'In pharmacy', 'Days left',
    ];
    return [
      '# Consumption ${DateFormat('yyyy-MM-dd').format(from)} to '
          '${DateFormat('yyyy-MM-dd').format(to.subtract(const Duration(days: 1)))}',
      header.join(','),
      for (final r in rows)
        [
          _csvCell(r.label),
          _csvCell(r.unit),
          _fmtQty(r.received),
          _fmtQty(r.issued),
          _fmtQty(r.returned),
          _fmtQty(r.netToWards),
          _fmtQty(r.takeHome),
          _fmtQty(r.writtenOff),
          _fmtQty(r.adjusted),
          r.dailyUse.toStringAsFixed(1),
          r.product == null ? '' : _fmtQty(r.onHand),
          r.daysLeft == null ? '' : r.daysLeft!.floor().toString(),
        ].join(','),
    ].join('\n');
  }
}
