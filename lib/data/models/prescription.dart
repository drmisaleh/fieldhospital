import 'drug_product.dart';
import 'medication_models.dart';

// Prescriptions: medication orders of kind prescription, for an OPD visit
// or medicines to take home at discharge. They are supplied once rather than
// charted, so the pharmacy needs to know how much a course takes. Pure
// functions, shared by the prescribing form, the portal and their tests.

String _fmtQty(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

/// Prescriptions made from what is given here, and the lines a disposition
/// keeps of them.
class Prescriptions {
  Prescriptions._();

  /// The routes a patient takes a medicine by at home: by mouth, on the
  /// skin or eye, inhaled, rectally, or self-injected under the skin
  /// (insulin, enoxaparin). Never IV or IM: those are given here.
  static const List<String> homeRoutes = ['PO', 'Sublingual', 'Inhalation', 'Topical', 'PR', 'SC'];

  static bool isHomeRoute(String route) =>
      homeRoutes.any((r) => r.toLowerCase() == route.trim().toLowerCase());

  /// Whether [product] can be prescribed to take home: it has a home route
  /// and is not an infusion.
  static bool suitsHome(DrugProduct product) =>
      product.form != DrugForm.infusion && product.routes.any(isHomeRoute);

  /// [product]'s routes that are taken at home, its default first.
  static List<String> homeRoutesOf(DrugProduct product) =>
      [for (final r in product.routes) if (isHomeRoute(r)) r];

  /// Whether [order], given here, can carry on at home: a live medicine on a
  /// schedule or as needed, by a route taken at home; not a one-off dose,
  /// an infusion, a fluid or blood, an IV or IM drug, nor already a
  /// prescription.
  static bool canContinueAtHome(MedicationOrder order) =>
      !order.isPrescription &&
      order.isLive &&
      order.therapyCategory.name == 'medication' &&
      isHomeRoute(order.route) &&
      (order.scheduleType == MedicationScheduleType.scheduled || order.scheduleType == MedicationScheduleType.prn);

  /// A prescription carrying [given] on at home for [days]: the same drug,
  /// dose, route and schedule, starting [now].
  static MedicationOrder continueAtHome(
    MedicationOrder given, {
    required int days,
    required PrescriptionSupply supply,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    return MedicationOrder(
      id: '',
      patientId: given.patientId,
      encounterId: given.encounterId,
      planId: given.planId,
      diagnosisId: given.diagnosisId,
      medicationId: given.medicationId,
      medicationName: given.medicationName,
      genericName: given.genericName,
      drugProductId: given.drugProductId,
      formulation: given.formulation,
      dose: given.dose,
      unit: given.unit,
      route: given.route,
      schedule: given.schedule,
      course: MedicationCourse(kind: CourseKind.duration, durationDays: days),
      startAt: at,
      indication: given.indication,
      instructions: given.instructions,
      createdAt: at,
      updatedAt: at,
      orderKind: MedicationOrderKind.prescription,
      supplySource: supply,
    );
  }

  /// "Amoxicillin 500 mg capsule 500 mg PO Q8H x 7 days": how a disposition
  /// lists a take-home prescription, for the pharmacy's notice and the
  /// discharge record.
  static String takeHomeLine(MedicationOrder o) => [
        o.medicationName.trim(),
        if (o.formulation != null) o.formulation!.trim(),
        '${o.dose} ${o.unit}'.trim(),
        o.route.trim(),
        o.frequency.trim(),
        if (o.duration != null) 'x ${o.duration}',
      ].where((s) => s.isNotEmpty).join(' ');
}

/// How much a prescription's course needs, in whole dispensing units.
class PrescriptionQuantity {
  final double quantity;
  final String unit;

  /// The days the course covers, for the dispense's days supply.
  final int? days;

  const PrescriptionQuantity({required this.quantity, required this.unit, this.days});

  /// "21 capsule for 7 days".
  String get label =>
      '${_fmtQty(quantity)} $unit${days == null ? '' : ' for $days day${days == 1 ? '' : 's'}'}';

  static const _mgPer = {'mcg': 0.001, 'mg': 1.0, 'g': 1000.0};

  /// The doses in [order]'s course: its dose count, or its doses a day over
  /// its length. Null for a course that runs until stopped, or a schedule
  /// that says nothing about how often (PRN without a ceiling).
  static double? totalDoses(MedicationOrder order) {
    final course = order.course;
    if (course.kind == CourseKind.singleDose || order.schedule.kind == ScheduleKind.oneTime) return 1;
    if (course.kind == CourseKind.doseCount) return course.maxDoseCount?.toDouble();
    final perDay = order.schedule.dosesPerDay;
    final hours = _courseHours(order);
    if (perDay == null || hours == null) return null;
    return perDay * hours / 24;
  }

  /// The days [order]'s course covers, rounded up; null when it has no end.
  static int? daysSupply(MedicationOrder order) {
    final course = order.course;
    if (course.kind == CourseKind.singleDose || order.schedule.kind == ScheduleKind.oneTime) return 1;
    if (course.kind == CourseKind.doseCount) {
      final perDay = order.schedule.dosesPerDay;
      final count = course.maxDoseCount;
      if (perDay == null || perDay <= 0 || count == null) return null;
      return (count / perDay - 1e-9).ceil();
    }
    final hours = _courseHours(order);
    return hours == null ? null : (hours / 24 - 1e-9).ceil();
  }

  static double? _courseHours(MedicationOrder order) {
    final course = order.course;
    switch (course.kind) {
      case CourseKind.duration:
        final hours = (course.durationDays ?? 0) * 24 + (course.durationHours ?? 0);
        return hours > 0 ? hours.toDouble() : null;
      case CourseKind.endDate:
        final end = course.endDateTime ?? order.stopAt;
        if (end == null || !end.isAfter(order.startAt)) return null;
        return end.difference(order.startAt).inMinutes / 60;
      case CourseKind.doseCount:
      case CourseKind.singleDose:
      case CourseKind.untilDiscontinued:
        return null;
    }
  }

  /// How many of [product]'s dispensing units one dose of [dose] [unit]
  /// takes. A dose in tablets is its own count. A product dispensed by the
  /// container (a bottle, a tube, an inhaler) can't be counted this way, nor
  /// one whose strength doesn't parse or whose unit doesn't convert.
  static double? unitsPerDose(double dose, String unit, DrugProduct? product) {
    if (unit == 'tablets') return dose;
    if (product == null) return null;
    const countable = {DrugForm.tablet, DrugForm.capsule, DrugForm.suppository, DrugForm.injection, DrugForm.infusion};
    if (!countable.contains(product.form)) return null;
    final parsed = DrugProduct.parseStrength(product.strength, product.doseUnit);
    final perUnit = parsed == null ? null : double.tryParse(parsed.dose);
    if (parsed == null || perUnit == null || perUnit <= 0) return null;
    final from = unit.toLowerCase();
    final to = parsed.unit.toLowerCase();
    if (from == to) return dose / perUnit;
    final fromMg = _mgPer[from];
    final toMg = _mgPer[to];
    if (fromMg == null || toMg == null) return null;
    return dose * fromMg / toMg / perUnit;
  }

  /// What one dose takes of [product], as it can be given: a capsule,
  /// suppository, syringe or bag is not split, so 60 mg from 40 mg syringes
  /// is two of them, not one and a half; a tablet can be halved. Rounding
  /// only the course's total under-supplied: 21 syringes for 14 such doses,
  /// where 28 are used.
  static double wholePerDose(double perDose, DrugProduct? product) {
    const whole = {DrugForm.capsule, DrugForm.suppository, DrugForm.injection, DrugForm.infusion};
    if (product != null && whole.contains(product.form)) return (perDose - 1e-9).ceilToDouble();
    if (product?.form == DrugForm.tablet) return ((perDose * 2) - 1e-9).ceilToDouble() / 2;
    return perDose;
  }

  /// What to dispense for [order], a prescription of [product]: whole
  /// dispensing units for the whole course. Null when it can't be worked
  /// out, and the pharmacist enters the quantity.
  static PrescriptionQuantity? estimate(MedicationOrder order, DrugProduct? product) {
    final doses = totalDoses(order);
    final dose = double.tryParse(order.dose.trim());
    if (doses == null || doses <= 0 || dose == null || dose <= 0) return null;
    final exact = unitsPerDose(dose, order.unit, product);
    if (exact == null) return null;
    final perDose = wholePerDose(exact, product);
    final unit = product != null && product.dispensingUnit.trim().isNotEmpty ? product.dispensingUnit.trim() : order.unit;
    return PrescriptionQuantity(
      // Rounded up, but not past a whole number that floating point missed.
      quantity: (perDose * doses - 1e-9).ceilToDouble(),
      unit: unit,
      days: daysSupply(order),
    );
  }
}
