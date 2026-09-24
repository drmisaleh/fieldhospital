import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/services/allergy_check_service.dart';

void main() {
  group('AllergyCheck', () {
    test('a drug in a documented family is caught', () {
      final matches = AllergyCheck.check(
        allergies: 'Penicillin - anaphylaxis, Latex',
        medicationName: 'Amoxicillin',
      );
      expect(matches, hasLength(1));
      expect(matches.single.allergy, 'Penicillin - anaphylaxis');
      expect(matches.single.documentedAnaphylaxis, isTrue);
    });

    test('the substance itself is caught by name, case-insensitively', () {
      expect(
        AllergyCheck.check(allergies: 'vancomycin', medicationName: 'VANCOMYCIN 1 g'),
        hasLength(1),
      );
    });

    test('a prebuilt entry with a class and an example catches both', () {
      expect(
        AllergyCheck.check(
          allergies: 'Fluoroquinolones (Ciprofloxacin)',
          medicationName: 'Levofloxacin',
        ),
        hasLength(1),
      );
      expect(
        AllergyCheck.check(
          allergies: 'Sulfa / Sulfonamides',
          medicationName: 'Co-trimoxazole',
        ),
        hasLength(1),
      );
      expect(
        AllergyCheck.check(allergies: 'NSAIDs', medicationName: 'Ibuprofen'),
        hasLength(1),
      );
      expect(
        AllergyCheck.check(allergies: 'Morphine / Opioids', medicationName: 'Tramadol'),
        hasLength(1),
      );
    });

    test('the generic name counts when the order names a brand', () {
      expect(
        AllergyCheck.check(
          allergies: 'Paracetamol',
          medicationName: 'Panadol',
          genericName: 'Acetaminophen',
        ),
        hasLength(1),
      );
    });

    test('an unrelated drug, a negative record, and no record all pass', () {
      expect(
        AllergyCheck.check(allergies: 'Penicillin', medicationName: 'Ceftriaxone'),
        isEmpty,
      );
      expect(
        AllergyCheck.check(allergies: 'NKDA (No Known Drug Allergies)', medicationName: 'Amoxicillin'),
        isEmpty,
      );
      expect(AllergyCheck.check(allergies: null, medicationName: 'Amoxicillin'), isEmpty);
      expect(AllergyCheck.check(allergies: '  ', medicationName: 'Amoxicillin'), isEmpty);
    });

    test('reaction words in an entry are not matched against the drug', () {
      // "Severe rash" must not flag a drug called anything with "rash" in it,
      // and a food allergy is not a drug allergy.
      expect(
        AllergyCheck.check(allergies: 'Peanuts - severe rash, Shellfish', medicationName: 'Metronidazole'),
        isEmpty,
      );
    });

    test('every matching entry is reported', () {
      final matches = AllergyCheck.check(
        allergies: 'Aspirin; NSAIDs',
        medicationName: 'Aspirin',
      );
      expect(matches.map((m) => m.allergy), ['Aspirin', 'NSAIDs']);
    });
  });
}
