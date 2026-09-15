import 'labour_record.dart';

// The WHO modified partograph's rules, as pure functions over a labour's
// observations — kept apart from any UI so the chart, the bedside warnings
// and the tests all read the same thresholds.
//
//   - The active phase starts at 4 cm. The first observation at 4 cm or more
//     starts the alert line, which rises 1 cm an hour to full dilatation.
//   - The action line runs parallel, 4 hours to the right.
//   - Fetal heart rate 110–160 is normal; outside it needs review, below 100
//     or above 180 needs action.
//   - Cervix is examined 4-hourly and the fetal heart heard half-hourly in
//     the active phase.

enum FindingSeverity { warning, critical }

class PartographFinding {
  final FindingSeverity severity;
  final String message;
  const PartographFinding(this.severity, this.message);

  @override
  String toString() => '${severity.name}: $message';
}

/// Where the alert line starts: when, and at what dilatation.
class AlertLineStart {
  final DateTime at;
  final double cervixCm;
  const AlertLineStart(this.at, this.cervixCm);
}

class Partograph {
  Partograph._();

  static const activePhaseCm = 4.0;
  static const fullDilatationCm = 10.0;
  static const alertCmPerHour = 1.0;
  static const actionLagHours = 4.0;

  static const fhrNormalLow = 110;
  static const fhrNormalHigh = 160;
  static const fhrCriticalLow = 100;
  static const fhrCriticalHigh = 180;

  static const vaginalExamInterval = Duration(hours: 4);
  static const fetalHeartInterval = Duration(minutes: 30);

  static List<PartographObservation> chronological(Iterable<PartographObservation> obs) =>
      obs.toList()..sort((a, b) => a.observedAt.compareTo(b.observedAt));

  /// The first observation at 4 cm or more; null before the active phase.
  static AlertLineStart? alertStart(Iterable<PartographObservation> obs) {
    for (final o in chronological(obs)) {
      final c = o.cervixCm;
      if (c != null && c >= activePhaseCm) return AlertLineStart(o.observedAt, c);
    }
    return null;
  }

  static double _hoursBetween(DateTime from, DateTime to) =>
      to.difference(from).inSeconds / Duration.secondsPerHour;

  /// When the alert line reaches [cervixCm].
  static DateTime alertTimeFor(AlertLineStart start, double cervixCm) => start.at.add(Duration(
      seconds: ((cervixCm - start.cervixCm) / alertCmPerHour * Duration.secondsPerHour).round()));

  /// When the action line reaches [cervixCm]: 4 hours after the alert line.
  static DateTime actionTimeFor(AlertLineStart start, double cervixCm) =>
      alertTimeFor(start, cervixCm).add(Duration(seconds: (actionLagHours * Duration.secondsPerHour).round()));

  /// The alert line's dilatation at [time], or null before it starts.
  static double? alertLineAt(AlertLineStart start, DateTime time) {
    if (time.isBefore(start.at)) return null;
    final c = start.cervixCm + _hoursBetween(start.at, time) * alertCmPerHour;
    return c > fullDilatationCm ? fullDilatationCm : c;
  }

  /// The action line's dilatation at [time], or null before it starts.
  static double? actionLineAt(AlertLineStart start, DateTime time) =>
      alertLineAt(start, time.subtract(Duration(seconds: (actionLagHours * Duration.secondsPerHour).round())));

  /// What needs attention now, most urgent first.
  static List<PartographFinding> findings(Iterable<PartographObservation> observations, DateTime now) {
    final obs = chronological(observations);
    final out = <PartographFinding>[];
    if (obs.isEmpty) return out;

    // Progress of labour against the alert and action lines.
    final start = alertStart(obs);
    final lastCervix = obs.lastWhere((o) => o.cervixCm != null, orElse: () => obs.last);
    if (start != null && lastCervix.cervixCm != null && lastCervix.cervixCm! < fullDilatationCm) {
      final c = lastCervix.cervixCm!;
      if (!lastCervix.observedAt.isBefore(actionTimeFor(start, c))) {
        out.add(const PartographFinding(FindingSeverity.critical,
            'Cervix at or right of the action line: prolonged labour — decide on intervention.'));
      } else if (lastCervix.observedAt.isAfter(alertTimeFor(start, c))) {
        out.add(const PartographFinding(FindingSeverity.warning,
            'Cervix right of the alert line: slow progress — review, consider referral or augmentation.'));
      }
    }

    // Fetal heart rate, from the latest reading.
    final lastFhr = obs.lastWhere((o) => o.fetalHeartRate != null, orElse: () => obs.last).fetalHeartRate;
    if (lastFhr != null) {
      if (lastFhr < fhrCriticalLow || lastFhr > fhrCriticalHigh) {
        out.add(PartographFinding(FindingSeverity.critical, 'Fetal heart rate $lastFhr/min: fetal distress — act now.'));
      } else if (lastFhr < fhrNormalLow || lastFhr > fhrNormalHigh) {
        out.add(PartographFinding(FindingSeverity.warning, 'Fetal heart rate $lastFhr/min is outside 110–160.'));
      }
    }

    // Liquor, from the latest reading.
    final liquor = obs.lastWhere((o) => o.liquor != null, orElse: () => obs.last).liquor;
    if (liquor == Liquor.meconium) {
      out.add(const PartographFinding(FindingSeverity.warning, 'Meconium-stained liquor: monitor the fetal heart closely.'));
    } else if (liquor == Liquor.blood) {
      out.add(const PartographFinding(FindingSeverity.warning, 'Blood-stained liquor: assess for abruption or ruptured uterus.'));
    }

    // Maternal condition, from the latest readings.
    final bp = obs.lastWhere((o) => o.systolic != null && o.diastolic != null, orElse: () => obs.last);
    if (bp.systolic != null && bp.diastolic != null) {
      if (bp.systolic! >= 160 || bp.diastolic! >= 110) {
        out.add(PartographFinding(FindingSeverity.critical, 'Blood pressure ${bp.bloodPressure}: severe hypertension.'));
      } else if (bp.systolic! >= 140 || bp.diastolic! >= 90) {
        out.add(PartographFinding(FindingSeverity.warning, 'Blood pressure ${bp.bloodPressure}: hypertension.'));
      }
    }
    final pulse = obs.lastWhere((o) => o.maternalPulse != null, orElse: () => obs.last).maternalPulse;
    if (pulse != null && pulse > 120) {
      out.add(PartographFinding(FindingSeverity.critical, 'Maternal pulse $pulse/min.'));
    } else if (pulse != null && pulse > 100) {
      out.add(PartographFinding(FindingSeverity.warning, 'Maternal pulse $pulse/min.'));
    }
    final temp = obs.lastWhere((o) => o.temperature != null, orElse: () => obs.last).temperature;
    if (temp != null && temp >= 38.0) {
      out.add(PartographFinding(FindingSeverity.warning, 'Temperature ${temp.toStringAsFixed(1)} °C: look for infection.'));
    }

    // Observations falling due in the active phase.
    if (start != null && !(lastCervix.cervixCm != null && lastCervix.cervixCm! >= fullDilatationCm)) {
      final lastExam = obs.lastWhere((o) => o.cervixCm != null, orElse: () => obs.first);
      if (lastExam.cervixCm != null && now.difference(lastExam.observedAt) > vaginalExamInterval) {
        out.add(const PartographFinding(FindingSeverity.warning, 'Vaginal examination due (4-hourly in the active phase).'));
      }
      final lastHeart = obs.lastWhere((o) => o.fetalHeartRate != null, orElse: () => obs.first);
      if (lastHeart.fetalHeartRate == null || now.difference(lastHeart.observedAt) > fetalHeartInterval) {
        out.add(const PartographFinding(FindingSeverity.warning, 'Fetal heart rate due (every 30 minutes in the active phase).'));
      }
    }

    out.sort((a, b) => b.severity.index.compareTo(a.severity.index));
    return out;
  }
}
