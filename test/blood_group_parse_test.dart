import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/blood_unit.dart';

/// A blood group that cannot be read is an error, never O negative.
void main() {
  test('valid names parse', () {
    expect(AboGroup.fromName('ab'), AboGroup.ab);
    expect(RhD.fromName('positive'), RhD.positive);
  });

  test('an unknown or missing value throws instead of reading as O negative', () {
    expect(() => AboGroup.fromName('AB+'), throwsFormatException);
    expect(() => AboGroup.fromName(null), throwsFormatException);
    expect(() => RhD.fromName(''), throwsFormatException);
  });
}
