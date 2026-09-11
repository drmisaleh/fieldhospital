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
      final charted = active.any((r) => !r.timestamp.isAfter(from));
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
