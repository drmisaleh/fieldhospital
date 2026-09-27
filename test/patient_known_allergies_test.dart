import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';

/// hasKnownAllergies turns a banner red. "NKDA" is a record that there are
/// none; shown red, it reads as the opposite.
void main() {
  Patient withAllergies(String? allergies) => Patient(
        id: 'p1',
        name: 'Test Patient',
        dateOfBirth: DateTime(1990, 1, 1),
        nationalId: '',
        gender: Gender.male,
        phoneNumbers: const [],
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
        allergies: allergies,
      );

  test('a named allergy is a known allergy', () {
    expect(withAllergies('Penicillin').hasKnownAllergies, isTrue);
    expect(withAllergies('NKDA, latex').hasKnownAllergies, isTrue);
  });

  test('a record of none is not', () {
    for (final none in [
      'NKDA',
      'NKDA (No Known Drug Allergies)',
      'No known allergies',
      'nil known',
      'None',
      'nil',
    ]) {
      expect(withAllergies(none).hasKnownAllergies, isFalse, reason: none);
    }
  });

  test('no record is not', () {
    expect(withAllergies(null).hasKnownAllergies, isFalse);
    expect(withAllergies('  ').hasKnownAllergies, isFalse);
  });
}
