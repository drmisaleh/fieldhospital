import 'package:flutter_test/flutter_test.dart';
import 'package:fieldhospital/data/models/er_vital_signals.dart';

/// The signs that prompt RED at triage and warn before an opioid in shock.
/// The walkthrough's casualty (HR 118, BP 98/62) was compensating: a
/// systolic above 90, a shock index of 1.2.
void main() {
  test('a compensating casualty is in shock by the shock index', () {
    expect(ErVitalSignals.systolic('98/62'), 98);
    expect(ErVitalSignals.shockIndex(heartRate: 118, systolic: 98), closeTo(1.2, 0.01));
    expect(ErVitalSignals.inShock(heartRate: 118, systolic: 98), isTrue);
    expect(ErVitalSignals.redFlags(heartRate: 118, bloodPressure: '98/62'),
        ['Shock index 1.2 (HR 118, systolic 98)']);
  });

  test('a low pressure is said once, as the pressure', () {
    expect(ErVitalSignals.redFlags(heartRate: 120, bloodPressure: '80/50'), ['Systolic 80']);
  });

  test('normal vitals raise nothing', () {
    expect(ErVitalSignals.inShock(heartRate: 80, systolic: 120), isFalse);
    expect(
      ErVitalSignals.redFlags(heartRate: 80, bloodPressure: '120/80', spo2: 98, respiratoryRate: 16, avpu: 'A'),
      isEmpty,
    );
  });

  test('breathing, oxygen and consciousness each count', () {
    expect(
      ErVitalSignals.redFlags(spo2: 88, respiratoryRate: 34, avpu: 'P'),
      ['SpO2 88%', 'Respiratory rate 34', 'Responds to pain only'],
    );
    expect(ErVitalSignals.redFlags(avpu: 'U'), ['Unresponsive']);
  });

  test('nothing to go on is not shock', () {
    expect(ErVitalSignals.systolic(''), isNull);
    expect(ErVitalSignals.inShock(), isFalse);
    expect(ErVitalSignals.redFlags(), isEmpty);
  });
}
