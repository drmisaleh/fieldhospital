import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_value_interpretation.dart';
import 'package:icrc_fieldhospital/data/models/vital_entry.dart';

/// These assertions are the contract behind `vitals.is_critical`. The database
/// trusts whatever the client writes there and fans a blocking alert out from
/// it, so a change that quietly stopped classifying a breach as critical would
/// silence the alert rather than break anything visible.
VitalEntry _vitals({
  int? spo2,
  int? heartRate,
  double? temperature,
  String? bloodPressure,
  int? respiratoryRate,
}) {
  return VitalEntry(
    id: 'v1',
    patientId: 'p1',
    encounterId: 'e1',
    timestamp: DateTime(2026, 9, 8, 10),
    spo2: spo2,
    heartRate: heartRate,
    temperature: temperature,
    bloodPressure: bloodPressure,
    respiratoryRate: respiratoryRate,
  );
}

void main() {
  group('VitalCriticality', () {
    test('a reading within range is not critical', () {
      final entry = _vitals(
        spo2: 98,
        heartRate: 72,
        temperature: 36.8,
        bloodPressure: '120/80',
      );

      expect(VitalCriticality.isCritical(entry), isFalse);
      expect(VitalCriticality.summarise(entry), isNull);
    });

    test('merely abnormal is not critical', () {
      // 55 bpm is below the normal floor of 60 but above the critical floor of
      // 40. Escalating this would be the fastest way to teach staff to dismiss
      // the dialog.
      final entry = _vitals(heartRate: 55, spo2: 92);

      expect(VitalCriticality.isCritical(entry), isFalse);
    });

    test('a critical SpO2 is caught and named', () {
      final entry = _vitals(spo2: 82);

      expect(VitalCriticality.isCritical(entry), isTrue);
      expect(
        VitalCriticality.summarise(entry),
        equals('SpO₂ 82% - Critical Low'),
      );
    });

    test('every breach in one reading is listed', () {
      final entry = _vitals(spo2: 84, heartRate: 38, temperature: 41.0);
      final summary = VitalCriticality.summarise(entry)!;

      expect(summary, contains('SpO₂ 84% - Critical Low'));
      expect(summary, contains('Heart Rate 38 bpm - Critical Low'));
      expect(summary, contains('Temperature 41.0°C - Critical High'));
    });

    test('blood pressure is split and each half judged', () {
      // 75 systolic is below the critical floor of 80; 45 diastolic below 50.
      final entry = _vitals(bloodPressure: '75/45');
      final summary = VitalCriticality.summarise(entry)!;

      expect(summary, contains('Systolic BP 75 mmHg - Critical Low'));
      expect(summary, contains('Diastolic BP 45 mmHg - Critical Low'));
    });

    test('an empty reading is not critical', () {
      // Nothing measured is not the same as nothing wrong, but it is certainly
      // not grounds to interrupt anyone.
      expect(VitalCriticality.isCritical(_vitals()), isFalse);
    });
  });
}
