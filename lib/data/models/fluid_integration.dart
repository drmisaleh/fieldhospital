import 'fluid_record.dart';
import 'surgical_dossier_models.dart';

// The fluid balance across the patient's stay (docs/fluid-therapy-design.md
// §7.1, §7.3): what theatre gave and lost reaches the ward's balance, and
// the cumulative balance is judged against the patient's weight.

/// What a closed surgical case puts into the ward's fluid balance: the
/// anaesthesia record's totals - fluids and blood in, blood loss and urine
/// out. The database posts the same (post_theatre_fluid_balance,
/// 20260911230000); MockDatabaseService uses this.
class TheatreFluids {
  TheatreFluids._();

  /// The entries for [record], timed at the end of anaesthesia (or
  /// extubation, or [fallback]); nothing for a total of 0.
  static List<FluidRecord> entries(SurgicalAnesthesiaRecord record, {DateTime? fallback, String? recordedById}) {
    final at = record.anesthesiaEndTime ?? record.extubationTime ?? fallback ?? DateTime.now();
    FluidRecord entry(FluidDirection direction, FluidCategory category, int ml, String what, String? fluidClass) =>
        FluidRecord(
          id: '',
          patientId: record.patientId,
          encounterId: record.encounterId,
          timestamp: at,
          direction: direction,
          category: category,
          volume: ml.toDouble(),
          notes: 'Theatre: $what',
          recordedById: recordedById,
          source: FluidRecordSource.theatre,
          fluidClass: fluidClass,
          surgeryId: record.surgeryId,
          createdAt: DateTime.now(),
        );
    return [
      if (record.crystalloidsMl > 0)
        entry(FluidDirection.input, FluidCategory.ivFluid, record.crystalloidsMl, 'crystalloids',
            'crystalloidIsotonic'),
      if (record.colloidsMl > 0)
        entry(FluidDirection.input, FluidCategory.ivFluid, record.colloidsMl, 'colloids', null),
      if (record.bloodProductsMl > 0)
        entry(FluidDirection.input, FluidCategory.bloodProduct, record.bloodProductsMl, 'blood products',
            'bloodComponent'),
      if (record.estimatedBloodLossMl > 0)
        entry(FluidDirection.output, FluidCategory.other, record.estimatedBloodLossMl, 'estimated blood loss', null),
      if (record.urineOutputMl > 0)
        entry(FluidDirection.output, FluidCategory.urine, record.urineOutputMl, 'urine', null),
    ];
  }
}

enum FluidAlertLevel { warn, severe }

class FluidAlert {
  final FluidAlertLevel level;
  final String message;

  const FluidAlert(this.level, this.message);

  @override
  String toString() => '${level.name}: $message';
}

/// The cumulative balance, judged: fluid overload as a share of body weight,
/// a large positive balance with no weight to judge it by, and low urine
/// output.
class FluidBalanceAlerts {
  FluidBalanceAlerts._();

  static const double overloadWarnPercent = 5;
  static const double overloadSeverePercent = 10;
  static const double unweighedWarnMl = 3000;
  static const double oliguriaMlPerKgPerHr = 0.5;
  static const Duration oliguriaWindow = Duration(hours: 6);

  static Iterable<FluidRecord> _active(Iterable<FluidRecord> records) =>
      records.where((r) => r.status == FluidRecordStatus.active);

  /// Everything in less everything out, in mL.
  static double cumulativeNetMl(Iterable<FluidRecord> records) => _active(records)
      .fold<double>(0, (sum, r) => sum + (r.direction == FluidDirection.input ? r.volume : -r.volume));

  /// Fluid overload %: the cumulative balance in litres over the weight in
  /// kilograms, x 100. Null without a weight.
  static double? overloadPercent(Iterable<FluidRecord> records, double? weightKg) {
    if (weightKg == null || weightKg <= 0) return null;
    return cumulativeNetMl(records) / (weightKg * 10);
  }

  static String _litres(double ml) => '${ml >= 0 ? '+' : ''}${(ml / 1000).toStringAsFixed(1)} L';

  static List<FluidAlert> of(Iterable<FluidRecord> records, {double? weightKg, required DateTime now}) {
    final active = _active(records).toList();
    if (active.isEmpty) return const [];
    final alerts = <FluidAlert>[];

    final net = cumulativeNetMl(active);
    final percent = overloadPercent(active, weightKg);
    if (percent != null) {
      if (percent >= overloadWarnPercent) {
        alerts.add(FluidAlert(
          percent >= overloadSeverePercent ? FluidAlertLevel.severe : FluidAlertLevel.warn,
          'Fluid overload ${percent.toStringAsFixed(1)}% of body weight (${_litres(net)} this stay). '
          'Review the fluids given and consider restricting or removing fluid.',
        ));
      }
    } else if (net > unweighedWarnMl) {
      alerts.add(FluidAlert(
        FluidAlertLevel.warn,
        'Cumulative balance ${_litres(net)} this stay, with no weight to judge it by. Record a weight.',
      ));
    }

    // Low urine output, once the balance has been charted for the window.
    if (weightKg != null && weightKg > 0) {
      final from = now.subtract(oliguriaWindow);
      // Urine charted since before the window opened: a catheter placed an
      // hour ago with 60 mL in the bag is not six hours of output.
      final charted = active.any((r) =>
          r.direction == FluidDirection.output &&
          r.category == FluidCategory.urine &&
          !r.timestamp.isAfter(from));
      if (charted) {
        final urine = active
            .where((r) =>
                r.direction == FluidDirection.output &&
                r.category == FluidCategory.urine &&
                r.timestamp.isAfter(from) &&
                !r.timestamp.isAfter(now))
            .fold<double>(0, (sum, r) => sum + r.volume);
        final rate = urine / weightKg / oliguriaWindow.inHours;
        if (rate < oliguriaMlPerKgPerHr) {
          alerts.add(FluidAlert(
            FluidAlertLevel.warn,
            'Urine output ${rate.toStringAsFixed(2)} mL/kg/h over the last ${oliguriaWindow.inHours} h '
            '(under $oliguriaMlPerKgPerHr). Check the catheter and the charting, and review the patient.',
          ));
        }
      }
    }
    return alerts;
  }
}

/// The report's input groups (docs/fluid-therapy-design.md §7.3): IV fluid
/// by class, blood, and the rest.
enum FluidInputGroup {
  crystalloid('Crystalloid'),
  colloid('Colloid'),
  albumin('Albumin'),
  ivUnclassified('IV fluid, type not recorded'),
  blood('Blood products'),
  oral('Oral'),
  enteral('Enteral feed'),
  parenteralNutrition('Parenteral nutrition'),
  drugFluid('Drug infusions & diluent'),
  other('Other');

  const FluidInputGroup(this.label);
  final String label;

  static FluidInputGroup of(FluidRecord r) {
    switch (r.category) {
      case FluidCategory.ivFluid:
        return switch (r.fluidClass) {
          'crystalloidIsotonic' || 'crystalloidHypotonic' || 'crystalloidHypertonic' || 'dextrose' => crystalloid,
          'colloidSynthetic' => colloid,
          'albumin' => albumin,
          'parenteralNutrition' => parenteralNutrition,
          _ => ivUnclassified,
        };
      case FluidCategory.bloodProduct:
        return blood;
      case FluidCategory.oral:
        return oral;
      case FluidCategory.enteralFeeding:
        return enteral;
      case FluidCategory.parenteralNutrition:
        return parenteralNutrition;
      case FluidCategory.medicationFluid:
        return drugFluid;
      default:
        return other;
    }
  }
}

/// The hourly chart's input columns.
enum HourlyIn {
  iv('IV'),
  blood('Blood'),
  enteral('Oral/NG'),
  other('Other');

  const HourlyIn(this.label);
  final String label;

  static HourlyIn of(FluidInputGroup g) => switch (g) {
        FluidInputGroup.crystalloid ||
        FluidInputGroup.colloid ||
        FluidInputGroup.albumin ||
        FluidInputGroup.ivUnclassified ||
        FluidInputGroup.parenteralNutrition =>
          iv,
        FluidInputGroup.blood => blood,
        FluidInputGroup.oral || FluidInputGroup.enteral => enteral,
        FluidInputGroup.drugFluid || FluidInputGroup.other => other,
      };
}

/// The hourly chart's output columns.
enum HourlyOut {
  urine('Urine'),
  gi('GI'),
  drain('Drain'),
  other('Other');

  const HourlyOut(this.label);
  final String label;

  static HourlyOut of(FluidCategory c) => switch (c) {
        FluidCategory.urine => urine,
        FluidCategory.nasogastric || FluidCategory.vomitus || FluidCategory.stool || FluidCategory.stoma => gi,
        FluidCategory.drain => drain,
        _ => other,
      };
}

/// One hour of the chart.
class FluidReportHour {
  final DateTime start;
  final Map<HourlyIn, double> input;
  final Map<HourlyOut, double> output;

  /// The day's balance to the end of this hour.
  final double running;

  /// Not yet reached.
  final bool isFuture;

  const FluidReportHour({
    required this.start,
    required this.input,
    required this.output,
    required this.running,
    required this.isFuture,
  });

  double get totalIn => input.values.fold(0, (a, b) => a + b);
  double get totalOut => output.values.fold(0, (a, b) => a + b);
  double get net => totalIn - totalOut;
}

/// A charting day's fluid balance (docs/fluid-therapy-design.md §7.3): hour
/// by hour, the day's totals by group, what the stay had brought forward,
/// urine output against the weight, and the alerts at the day's end.
class FluidBalanceReport {
  /// Fluid charts here run 07:00 to 07:00.
  static const int defaultStartHour = 7;

  final DateTime dayStart;
  final DateTime dayEnd;
  final double? weightKg;
  final List<FluidReportHour> hours;
  final Map<FluidInputGroup, double> inputTotals;
  final Map<FluidCategory, double> outputTotals;

  /// The stay's balance before the day began.
  final double broughtForward;
  final double? urineMlPerKgPerHr;
  final double? overloadPercent;
  final List<FluidAlert> alerts;

  /// The day's entries.
  final int entries;

  const FluidBalanceReport({
    required this.dayStart,
    required this.dayEnd,
    required this.weightKg,
    required this.hours,
    required this.inputTotals,
    required this.outputTotals,
    required this.broughtForward,
    required this.urineMlPerKgPerHr,
    required this.overloadPercent,
    required this.alerts,
    required this.entries,
  });

  double get totalIn => inputTotals.values.fold(0, (a, b) => a + b);
  double get totalOut => outputTotals.values.fold(0, (a, b) => a + b);
  double get net => totalIn - totalOut;

  /// The stay's balance at the day's end.
  double get carriedForward => broughtForward + net;

  /// The start of the charting day [at] falls in.
  static DateTime chartDayStart(DateTime at, {int startHour = defaultStartHour}) {
    final today = DateTime(at.year, at.month, at.day, startHour);
    return at.isBefore(today) ? DateTime(at.year, at.month, at.day - 1, startHour) : today;
  }

  factory FluidBalanceReport.build(
    Iterable<FluidRecord> records, {
    required DateTime dayStart,
    double? weightKg,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final end = DateTime(dayStart.year, dayStart.month, dayStart.day + 1, dayStart.hour);
    final active = records.where((r) => r.status == FluidRecordStatus.active).toList();
    final day = active.where((r) => !r.timestamp.isBefore(dayStart) && r.timestamp.isBefore(end)).toList();

    final inputTotals = <FluidInputGroup, double>{};
    final outputTotals = <FluidCategory, double>{};
    for (final r in day) {
      if (r.direction == FluidDirection.input) {
        final g = FluidInputGroup.of(r);
        inputTotals[g] = (inputTotals[g] ?? 0) + r.volume;
      } else {
        outputTotals[r.category] = (outputTotals[r.category] ?? 0) + r.volume;
      }
    }

    final hours = <FluidReportHour>[];
    var running = 0.0;
    for (var i = 0; i < 24; i++) {
      final start = DateTime(dayStart.year, dayStart.month, dayStart.day, dayStart.hour + i);
      final next = DateTime(dayStart.year, dayStart.month, dayStart.day, dayStart.hour + i + 1);
      final input = <HourlyIn, double>{};
      final output = <HourlyOut, double>{};
      for (final r in day.where((r) => !r.timestamp.isBefore(start) && r.timestamp.isBefore(next))) {
        if (r.direction == FluidDirection.input) {
          final c = HourlyIn.of(FluidInputGroup.of(r));
          input[c] = (input[c] ?? 0) + r.volume;
        } else {
          final c = HourlyOut.of(r.category);
          output[c] = (output[c] ?? 0) + r.volume;
        }
      }
      final hour = FluidReportHour(
        start: start,
        input: input,
        output: output,
        running: 0,
        isFuture: start.isAfter(at),
      );
      running += hour.net;
      hours.add(FluidReportHour(
        start: start,
        input: input,
        output: output,
        running: running,
        isFuture: hour.isFuture,
      ));
    }

    // Urine over the hours of the day that have passed.
    final until = at.isBefore(end) ? at : end;
    final elapsedHours = until.difference(dayStart).inMinutes / 60;
    final urine = outputTotals[FluidCategory.urine] ?? 0;
    final upToEnd = active.where((r) => r.timestamp.isBefore(end)).toList();

    return FluidBalanceReport(
      dayStart: dayStart,
      dayEnd: end,
      weightKg: weightKg,
      hours: hours,
      inputTotals: inputTotals,
      outputTotals: outputTotals,
      broughtForward: FluidBalanceAlerts.cumulativeNetMl(active.where((r) => r.timestamp.isBefore(dayStart))),
      urineMlPerKgPerHr: weightKg != null && weightKg > 0 && elapsedHours >= 1 ? urine / weightKg / elapsedHours : null,
      overloadPercent: FluidBalanceAlerts.overloadPercent(upToEnd, weightKg),
      alerts: FluidBalanceAlerts.of(upToEnd, weightKg: weightKg, now: until),
      entries: day.length,
    );
  }
}
