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

// What was given, not what is planned: the doses of a drug charted in the
// last 24 hours across every order and encounter of the patient - the ER's
// paracetamol counts on the ward's MAR. Advice, as the ceiling is.

class DrugGivenIn24h {
  /// The unit the amounts read in: the drug's ceiling unit, else the order's.
  final String unit;

  /// The amount given, of doses whose amount reads in [unit].
  final double amount;

  /// The part of [amount] given by other orders, here or in another
  /// encounter.
  final double byOtherOrders;

  /// Doses counted in [amount].
  final int doses;

  /// Doses given whose amount does not read in [unit].
  final int uncounted;

  /// The drug's 24-hour ceiling in [unit]; null when it has none.
  final double? ceiling;

  const DrugGivenIn24h({
    required this.unit,
    required this.amount,
    required this.byOtherOrders,
    required this.doses,
    required this.uncounted,
    this.ceiling,
  });

  bool get isOver => ceiling != null && amount > ceiling! * (1 + 1e-9);

  /// "Given in 24 h: 3 g of 4 g max, 1 g by other orders".
  String get label => [
        'Given in 24 h: ${DrugDailyTotal.format(amount, unit)}'
            '${ceiling == null ? '' : ' of ${DrugDailyTotal.format(ceiling!, unit)} max'}',
        if (byOtherOrders > 0) '${DrugDailyTotal.format(byOtherOrders, unit)} by other orders',
        if (uncounted > 0) '$uncounted ${uncounted == 1 ? 'dose' : 'doses'} not counted',
      ].join(', ');

  /// [order]'s drug given in the 24 hours to [now], over the patient's
  /// [records] and [orders] (every encounter). The drug is the formulary
  /// one of [drugs] when it is known, else the order's name. A continuous
  /// infusion is left out: its rate, not its doses, is what it gives. Null
  /// when nothing was given.
  static DrugGivenIn24h? of(
    MedicationOrder order, {
    required Iterable<MedicationAdministrationRecord> records,
    required Iterable<MedicationOrder> orders,
    Iterable<Drug> drugs = const [],
    Iterable<DrugProduct> products = const [],
    required DateTime now,
  }) {
    if (order.schedule.kind == ScheduleKind.continuous) return null;
    final productById = {for (final p in products) p.id: p};
    final product = order.drugProductId == null ? null : productById[order.drugProductId];
    final names = {
      for (final n in [order.genericName, order.medicationName])
        if (n != null && n.trim().isNotEmpty) n.trim().toLowerCase(),
    };
    final drug = product != null
        ? DrugFormulary.drugOf(product, drugs)
        : drugs.where((d) => names.contains(d.key)).firstOrNull;
    final ceilingUnit = drug?.maxDailyDose == null ? null : drug?.maxDailyDoseUnit;
    final unit = ceilingUnit ?? order.unit;
    final ceiling = ceilingUnit != null
        ? drug!.maxDailyDose
        : (product == null ? null : DrugFormulary.maxDailyFor(product, drug));

    bool sameDrug(MedicationOrder o) {
      if (o.id == order.id) return true;
      if (drug != null) return DrugDailyTotal.isOf(o, drug, productById);
      return [o.genericName, o.medicationName].any((n) => n != null && names.contains(n.trim().toLowerCase()));
    }

    final orderById = {for (final o in orders) o.id: o, order.id: order};
    final since = now.subtract(const Duration(hours: 24));
    var amount = 0.0, others = 0.0;
    var doses = 0, uncounted = 0;
    for (final r in records) {
      if (!r.status.countsAsAdministered) continue;
      final at = r.administeredTime ?? r.createdAt;
      if (!at.isAfter(since) || at.isAfter(now)) continue;
      final source = orderById[r.medicationOrderId];
      if (source != null) {
        if (source.schedule.kind == ScheduleKind.continuous || !sameDrug(source)) continue;
      } else {
        // An order not loaded: its record's name says the drug.
        final name = r.medicationName?.trim().toLowerCase();
        if (r.eventType != null || name == null || !(names.contains(name) || name == drug?.key)) continue;
      }
      final given = double.tryParse(RegExp(r'\d+(?:\.\d+)?').firstMatch(r.doseGiven ?? '')?.group(0) ?? '');
      final doseUnit = r.administeredDoseUnit ?? source?.unit;
      final inUnit = given == null || doseUnit == null ? null : DrugDailyTotal.convert(given, doseUnit, unit);
      if (inUnit == null) {
        uncounted++;
        continue;
      }
      amount += inUnit;
      doses++;
      if (r.medicationOrderId != order.id) others += inUnit;
    }
    if (doses == 0 && uncounted == 0) return null;
    return DrugGivenIn24h(
      unit: unit,
      amount: amount,
      byOtherOrders: others,
      doses: doses,
      uncounted: uncounted,
      ceiling: ceiling,
    );
  }
}
