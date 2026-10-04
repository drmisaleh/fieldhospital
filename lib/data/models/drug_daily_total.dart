import 'clinical_action_models.dart';
import 'drug.dart';
import 'drug_product.dart';

// A drug's 24-hour ceiling (drugs.max_daily_dose, 20261112100000) is across
// every form: oral and IV paracetamol together may not pass 4 g. Each order
// keeps its own PRN limit, so nothing added them up. This does, over a
// patient's live orders and, while one is being written, the draft.
// Advice, as the ceiling is: the prescribing form and the pharmacy queue
// say so; nothing is refused.

class DrugDailyTotal {
  final Drug drug;

  /// Each order counted, with its planned 24-hour amount in [unit].
  final List<(MedicationOrder, double)> counted;

  /// Orders of the drug whose 24-hour amount cannot be known: a PRN with no
  /// limit, a continuous infusion, a dose in a unit that does not convert.
  final List<MedicationOrder> uncounted;

  const DrugDailyTotal({required this.drug, required this.counted, required this.uncounted});

  double get ceiling => drug.maxDailyDose!;
  String get unit => drug.maxDailyDoseUnit!;
  double get total => counted.fold(0, (sum, c) => sum + c.$2);
  bool get isOver => total > ceiling * (1 + 1e-9);

  /// Every order of the drug, counted or not.
  int get orderCount => counted.length + uncounted.length;

  static const _perMg = {'mcg': 0.001, 'mg': 1.0, 'g': 1000.0};

  /// [amount] in [from] expressed in [to]; null when they do not convert.
  static double? convert(double amount, String from, String to) {
    final f = from.trim(), t = to.trim();
    if (f == t) return amount;
    final a = _perMg[f], b = _perMg[t];
    return a == null || b == null ? null : amount * a / b;
  }

  /// "4 g", or "500 mg": an amount as the totals read.
  static String format(double amount, String unit) {
    final shown = unit == 'mg' && amount >= 1000 && amount % 100 == 0 ? (amount / 1000, 'g') : (amount, unit);
    final v = shown.$1;
    final text = v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
    return '$text ${shown.$2}';
  }

  /// The most of [order] that can be given in 24 hours, in [unit]: a
  /// scheduled dose times its doses a day; a PRN's own amount limit, else
  /// its dose times its dose limit, else its dose as often as its minimum
  /// interval allows; a single dose once. Null when it cannot be known.
  static double? amountIn24h(MedicationOrder order, String unit) {
    final dose = double.tryParse(RegExp(r'\d+(?:\.\d+)?').firstMatch(order.dose)?.group(0) ?? '');
    final s = order.schedule;
    double? inOrderUnit;
    switch (s.kind) {
      case ScheduleKind.prn:
        final limit = s.maxDoseAmountPer24h?.toDouble();
        if (limit != null) {
          return convert(limit, s.maxDoseUnit ?? order.unit, unit);
        }
        if (dose == null) return null;
        if (s.maxDosesPer24h != null) {
          inOrderUnit = dose * s.maxDosesPer24h!;
        } else if ((s.minIntervalMinutes ?? 0) > 0) {
          inOrderUnit = dose * (24 * 60 ~/ s.minIntervalMinutes!);
        }
      case ScheduleKind.oneTime:
        inOrderUnit = dose;
      case ScheduleKind.continuous:
        return null;
      case ScheduleKind.fixedInterval:
      case ScheduleKind.fixedTimes:
      case ScheduleKind.daily:
      case ScheduleKind.weekly:
        final perDay = s.dosesPerDay;
        inOrderUnit = dose == null || perDay == null ? null : dose * perDay;
    }
    return inOrderUnit == null ? null : convert(inOrderUnit, order.unit, unit);
  }

  /// Whether [order] is a form of [drug]: by its formulary product, else by
  /// its generic name or name.
  static bool isOf(MedicationOrder order, Drug drug, Map<String, DrugProduct> productById) {
    final product = order.drugProductId == null ? null : productById[order.drugProductId];
    if (product != null) return product.drugId == drug.id || product.drugKey == drug.key;
    final names = [order.genericName, order.medicationName];
    return names.any((n) => n != null && n.trim().toLowerCase() == drug.key);
  }

  /// [drug]'s total over [orders] that are live and given here (a
  /// take-home prescription is not), plus [draft] when one is being
  /// written, leaving out [replacing] - the order a draft changes. Null
  /// when the drug has no ceiling, or no order of it counts.
  static DrugDailyTotal? of(
    Drug drug,
    Iterable<MedicationOrder> orders, {
    Iterable<DrugProduct> products = const [],
    MedicationOrder? draft,
    String? replacing,
  }) {
    final unit = drug.maxDailyDoseUnit;
    if (drug.maxDailyDose == null || unit == null) return null;
    final productById = {for (final p in products) p.id: p};
    final counted = <(MedicationOrder, double)>[];
    final uncounted = <MedicationOrder>[];
    for (final o in [
      for (final o in orders)
        if (o.isLive && !o.isPrescription && o.id != replacing && (draft == null || o.id != draft.id)) o,
      ?draft,
    ]) {
      if (!isOf(o, drug, productById)) continue;
      final amount = amountIn24h(o, unit);
      amount == null ? uncounted.add(o) : counted.add((o, amount));
    }
    if (counted.isEmpty && uncounted.isEmpty) return null;
    return DrugDailyTotal(drug: drug, counted: counted, uncounted: uncounted);
  }

  /// The drugs over their ceiling across [orders]: one total for each drug
  /// of [drugs] that the orders exceed.
  static List<DrugDailyTotal> overAll(
    Iterable<MedicationOrder> orders, {
    required Iterable<Drug> drugs,
    Iterable<DrugProduct> products = const [],
  }) =>
      [
        for (final d in drugs)
          if (d.maxDailyDose != null)
            if (of(d, orders, products: products) case final t? when t.isOver) t,
      ];
}
