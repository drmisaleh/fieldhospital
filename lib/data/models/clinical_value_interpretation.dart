import 'vital_entry.dart';
import 'anthropometric_measurement.dart';

// ---------------------------------------------------------------------------
// Status enum — replaces scattered magic string comparisons
// ---------------------------------------------------------------------------

/// Clinical interpretation of a single measured value.
enum ClinicalValueStatus {
  normal,
  low,
  high,
  criticalLow,
  criticalHigh,

  /// Returned when no reference range is defined for this measurement type.
  unknown;

  bool get isAbnormal =>
      this == ClinicalValueStatus.low ||
      this == ClinicalValueStatus.high ||
      this == ClinicalValueStatus.criticalLow ||
      this == ClinicalValueStatus.criticalHigh;

  bool get isCritical =>
      this == ClinicalValueStatus.criticalLow ||
      this == ClinicalValueStatus.criticalHigh;

  String get label {
    switch (this) {
      case ClinicalValueStatus.normal:
        return 'Normal';
      case ClinicalValueStatus.low:
        return 'Low';
      case ClinicalValueStatus.high:
        return 'High';
      case ClinicalValueStatus.criticalLow:
        return 'Critical Low';
      case ClinicalValueStatus.criticalHigh:
        return 'Critical High';
      case ClinicalValueStatus.unknown:
        return '—';
    }
  }
}

// ---------------------------------------------------------------------------
// Threshold envelope
// ---------------------------------------------------------------------------

/// Reference range and critical threshold envelope for a measurement.
///
/// All fields are optional — if a threshold is not defined, it is ignored
/// during interpretation. If all thresholds are null, interpretation returns
/// [ClinicalValueStatus.unknown].
class ClinicalThreshold {
  final double? normalLow;
  final double? normalHigh;
  final double? criticalLow;
  final double? criticalHigh;

  const ClinicalThreshold({
    this.normalLow,
    this.normalHigh,
    this.criticalLow,
    this.criticalHigh,
  });

  bool get hasAnyThreshold =>
      normalLow != null ||
      normalHigh != null ||
      criticalLow != null ||
      criticalHigh != null;

  ClinicalValueStatus interpret(double value) {
    if (!hasAnyThreshold) return ClinicalValueStatus.unknown;

    if (criticalLow != null && value <= criticalLow!) {
      return ClinicalValueStatus.criticalLow;
    }
    if (criticalHigh != null && value >= criticalHigh!) {
      return ClinicalValueStatus.criticalHigh;
    }
    if (normalLow != null && value < normalLow!) {
      return ClinicalValueStatus.low;
    }
    if (normalHigh != null && value > normalHigh!) {
      return ClinicalValueStatus.high;
    }
    return ClinicalValueStatus.normal;
  }
}

// ---------------------------------------------------------------------------
// Centralised threshold definitions
// ---------------------------------------------------------------------------

/// Standard adult reference thresholds.
///
/// These are **generic adult** ranges used for visual highlighting only.
/// They are not a substitute for patient-specific clinical judgment.
/// If no threshold applies, use [ClinicalThreshold()] (all null → unknown).
abstract class ClinicalThresholds {
  static const ClinicalThreshold heartRate = ClinicalThreshold(
    criticalLow: 40,
    normalLow: 60,
    normalHigh: 100,
    criticalHigh: 150,
  );

  static const ClinicalThreshold systolicBp = ClinicalThreshold(
    criticalLow: 80,
    normalLow: 90,
    normalHigh: 140,
    criticalHigh: 180,
  );

  static const ClinicalThreshold diastolicBp = ClinicalThreshold(
    criticalLow: 50,
    normalLow: 60,
    normalHigh: 90,
    criticalHigh: 120,
  );

  static const ClinicalThreshold temperatureC = ClinicalThreshold(
    criticalLow: 35.0,
    normalLow: 36.1,
    normalHigh: 37.9,
    criticalHigh: 40.0,
  );

  static const ClinicalThreshold spo2 = ClinicalThreshold(
    criticalLow: 88,
    normalLow: 94,
    normalHigh: 100,
  );

  static const ClinicalThreshold respiratoryRate = ClinicalThreshold(
    criticalLow: 8,
    normalLow: 12,
    normalHigh: 20,
    criticalHigh: 30,
  );

  static const ClinicalThreshold bloodGlucoseMgDl = ClinicalThreshold(
    criticalLow: 54,
    normalLow: 70,
    normalHigh: 140,
    criticalHigh: 400,
  );

  /// No standard threshold — kept for completeness.
  static const ClinicalThreshold painScore = ClinicalThreshold();
}

// ---------------------------------------------------------------------------
// Single interpreted value
// ---------------------------------------------------------------------------

/// A single measurement value enriched with clinical interpretation metadata.
class InterpretedValue {
  final String label;
  final String displayValue;
  final String unit;
  final double? numericValue;
  final DateTime timestamp;
  final String? recordedBy;
  final ClinicalValueStatus status;
  final ClinicalThreshold threshold;

  /// Optional contextual note displayed below the value (e.g. "on 2 L/min O2").
  final String? contextNote;

  const InterpretedValue({
    required this.label,
    required this.displayValue,
    required this.unit,
    this.numericValue,
    required this.timestamp,
    this.recordedBy,
    required this.status,
    this.threshold = const ClinicalThreshold(),
    this.contextNote,
  });
}

// ---------------------------------------------------------------------------
// Interpreter: VitalEntry → List<InterpretedValue>
// ---------------------------------------------------------------------------

/// Extracts and interprets all available measurements from a [VitalEntry].
///
/// Only fields that are non-null are returned.
abstract class VitalEntryInterpreter {
  static List<InterpretedValue> interpret(VitalEntry entry) {
    final results = <InterpretedValue>[];

    // Heart Rate
    if (entry.heartRate != null) {
      final v = entry.heartRate!.toDouble();
      results.add(InterpretedValue(
        label: 'Heart Rate',
        displayValue: '${entry.heartRate}',
        unit: 'bpm',
        numericValue: v,
        timestamp: entry.timestamp,
        recordedBy: entry.createdBy,
        status: ClinicalThresholds.heartRate.interpret(v),
        threshold: ClinicalThresholds.heartRate,
      ));
    }

    // Blood Pressure (systolic / diastolic)
    if (entry.bloodPressure != null && entry.bloodPressure!.contains('/')) {
      final parts = entry.bloodPressure!.split('/');
      final sys = double.tryParse(parts[0].trim());
      final dia = parts.length > 1 ? double.tryParse(parts[1].trim()) : null;

      if (sys != null) {
        results.add(InterpretedValue(
          label: 'Systolic BP',
          displayValue: '${sys.toInt()}',
          unit: 'mmHg',
          numericValue: sys,
          timestamp: entry.timestamp,
          recordedBy: entry.createdBy,
          status: ClinicalThresholds.systolicBp.interpret(sys),
          threshold: ClinicalThresholds.systolicBp,
        ));
      }
      if (dia != null) {
        results.add(InterpretedValue(
          label: 'Diastolic BP',
          displayValue: '${dia.toInt()}',
          unit: 'mmHg',
          numericValue: dia,
          timestamp: entry.timestamp,
          recordedBy: entry.createdBy,
          status: ClinicalThresholds.diastolicBp.interpret(dia),
          threshold: ClinicalThresholds.diastolicBp,
        ));
      }
    }

    // Temperature
    if (entry.temperature != null) {
      final v = entry.temperature!;
      results.add(InterpretedValue(
        label: 'Temperature',
        displayValue: v.toStringAsFixed(1),
        unit: '°C',
        numericValue: v,
        timestamp: entry.timestamp,
        recordedBy: entry.createdBy,
        status: ClinicalThresholds.temperatureC.interpret(v),
        threshold: ClinicalThresholds.temperatureC,
      ));
    }

    // SpO2
    if (entry.spo2 != null) {
      final v = entry.spo2!.toDouble();
      String? note;
      if (entry.oxygenSource != null && entry.oxygenSource!.isNotEmpty) {
        note = entry.oxygenFlowRate != null
            ? '${entry.oxygenSource} · ${entry.oxygenFlowRate!.toStringAsFixed(0)} L/min'
            : entry.oxygenSource;
      }
      results.add(InterpretedValue(
        label: 'SpO₂',
        displayValue: '${entry.spo2}',
        unit: '%',
        numericValue: v,
        timestamp: entry.timestamp,
        recordedBy: entry.createdBy,
        status: ClinicalThresholds.spo2.interpret(v),
        threshold: ClinicalThresholds.spo2,
        contextNote: note,
      ));
    }

    // Respiratory Rate
    if (entry.respiratoryRate != null) {
      final v = entry.respiratoryRate!.toDouble();
      results.add(InterpretedValue(
        label: 'Resp. Rate',
        displayValue: '${entry.respiratoryRate}',
        unit: '/min',
        numericValue: v,
        timestamp: entry.timestamp,
        recordedBy: entry.createdBy,
        status: ClinicalThresholds.respiratoryRate.interpret(v),
        threshold: ClinicalThresholds.respiratoryRate,
      ));
    }

    // Blood Glucose
    if (entry.bloodGlucoseLevel != null) {
      final v = entry.bloodGlucoseLevel!;
      String? note;
      if (entry.bloodGlucoseContext != null) {
        note = entry.bloodGlucoseContext!.displayName;
      }
      results.add(InterpretedValue(
        label: 'Blood Glucose',
        displayValue: v.toStringAsFixed(0),
        unit: 'mg/dL',
        numericValue: v,
        timestamp: entry.timestamp,
        recordedBy: entry.createdBy,
        status: ClinicalThresholds.bloodGlucoseMgDl.interpret(v),
        threshold: ClinicalThresholds.bloodGlucoseMgDl,
        contextNote: note,
      ));
    }

    // Pain Score
    if (entry.painLevel != null) {
      results.add(InterpretedValue(
        label: 'Pain Score',
        displayValue: '${entry.painLevel}/10',
        unit: '/10',
        numericValue: entry.painLevel!.toDouble(),
        timestamp: entry.timestamp,
        recordedBy: entry.createdBy,
        status: ClinicalValueStatus.unknown,
        threshold: ClinicalThresholds.painScore,
      ));
    }

    return results;
  }

  /// Returns the worst (most critical) interpretation status from a list.
  static ClinicalValueStatus worstStatus(List<InterpretedValue> values) {
    if (values.isEmpty) return ClinicalValueStatus.unknown;
    ClinicalValueStatus worst = ClinicalValueStatus.normal;
    for (final v in values) {
      if (v.status == ClinicalValueStatus.criticalHigh ||
          v.status == ClinicalValueStatus.criticalLow) {
        return v.status;
      }
      if (v.status == ClinicalValueStatus.high ||
          v.status == ClinicalValueStatus.low) {
        worst = v.status;
      }
    }
    return worst;
  }
}

// ---------------------------------------------------------------------------
// Interpreter: AnthropometricMeasurement → List<InterpretedValue>
// ---------------------------------------------------------------------------

abstract class AnthroInterpreter {
  static List<InterpretedValue> interpret(AnthropometricMeasurement m) {
    final results = <InterpretedValue>[];

    if (m.weight != null) {
      results.add(InterpretedValue(
        label: 'Weight',
        displayValue: m.weight!.toStringAsFixed(1),
        unit: 'kg',
        numericValue: m.weight,
        timestamp: m.timestamp,
        recordedBy: m.recordedById,
        status: ClinicalValueStatus.unknown,
      ));
    }

    if (m.height != null) {
      results.add(InterpretedValue(
        label: 'Height',
        displayValue: m.height!.toStringAsFixed(0),
        unit: 'cm',
        numericValue: m.height,
        timestamp: m.timestamp,
        recordedBy: m.recordedById,
        status: ClinicalValueStatus.unknown,
      ));
    }

    if (m.bmi != null) {
      results.add(InterpretedValue(
        label: 'BMI',
        displayValue: m.bmi!.toStringAsFixed(1),
        unit: 'kg/m²',
        numericValue: m.bmi,
        timestamp: m.timestamp,
        recordedBy: m.recordedById,
        status: ClinicalValueStatus.unknown,
        contextNote: m.bmiCategory,
      ));
    }

    if (m.muac != null) {
      results.add(InterpretedValue(
        label: 'MUAC',
        displayValue: m.muac!.toStringAsFixed(1),
        unit: 'cm',
        numericValue: m.muac,
        timestamp: m.timestamp,
        recordedBy: m.recordedById,
        status: ClinicalValueStatus.unknown,
        contextNote: m.muacCategory,
      ));
    }

    if (m.headCircumference != null) {
      results.add(InterpretedValue(
        label: 'Head Circ.',
        displayValue: m.headCircumference!.toStringAsFixed(1),
        unit: 'cm',
        numericValue: m.headCircumference,
        timestamp: m.timestamp,
        recordedBy: m.recordedById,
        status: ClinicalValueStatus.unknown,
      ));
    }

    return results;
  }
}

// ---------------------------------------------------------------------------
// Criticality — what gets escalated, and how it reads
// ---------------------------------------------------------------------------

/// Which measurements in a reading breached a critical threshold, and how to
/// say so in one line.
///
/// Lives beside [ClinicalThresholds] rather than in the persistence layer, so
/// that the definition of "critical" and its wording stay in one place. The
/// database stores the result on `vitals.is_critical` / `critical_summary`
/// and fans the alert out from there; see
/// supabase/migrations/20260908170000_notifications_phase2.sql for why the
/// thresholds are not restated in SQL.
abstract class VitalCriticality {
  static List<InterpretedValue> breaches(VitalEntry entry) =>
      VitalEntryInterpreter.interpret(entry)
          .where((v) => v.status.isCritical)
          .toList();

  static bool isCritical(VitalEntry entry) => breaches(entry).isNotEmpty;

  /// One line naming every breach, or null when there are none.
  static String? summarise(VitalEntry entry) {
    final list = breaches(entry);
    if (list.isEmpty) return null;
    return list.map(describe).join(', ');
  }

  /// "SpO₂ 82% - Critical Low".
  ///
  /// Symbol units butt against the number the way they are written on a
  /// chart; worded units take a space.
  static String describe(InterpretedValue value) {
    final unit = value.unit;
    final spacer =
        unit.isEmpty || unit.startsWith('%') || unit.startsWith('°') ? '' : ' ';
    return '${value.label} ${value.displayValue}$spacer$unit'
        ' - ${value.status.label}';
  }
}
