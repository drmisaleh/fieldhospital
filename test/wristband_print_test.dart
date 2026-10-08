// A patient's wristband: name, record number and its barcode, date of birth
// and sex, and the allergies. The record number is the database's
// (20261223100000), never a cut-down UUID.

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/patient_allergy.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/wristband_print.dart';

Patient _patient({
  String? mrn = '10000011',
  String name = 'Amina Yusuf',
  PatientAllergyStatus status = PatientAllergyStatus.unknown,
  String? allergies,
  bool unidentified = false,
}) =>
    Patient(
      id: '5eed6000-0000-4000-8000-000000000001',
      mrn: mrn,
      name: name,
      dateOfBirth: DateTime(1990, 3, 4),
      nationalId: 'NID-1',
      gender: Gender.female,
      phoneNumbers: const [],
      createdAt: DateTime(2026, 10, 1),
      updatedAt: DateTime(2026, 10, 1),
      allergyStatus: status,
      allergies: allergies,
      isUnidentified: unidentified,
      unidentifiedLabel: unidentified ? 'MCI-2-004' : null,
    );

void main() {
  test('carries the record number, never the UUID', () {
    final band = WristbandContent.of(_patient())!;
    expect(band.mrn, '10000011');
    expect(band.name, 'Amina Yusuf');
    expect(band.identifier, 'DOB 4 Mar 1990 · F');
  });

  test('there is no band until the record number is issued', () {
    expect(WristbandContent.of(_patient(mrn: null)), isNull);
  });

  test('an unidentified casualty keeps their tag on the band', () {
    final band = WristbandContent.of(_patient(name: 'Unknown', unidentified: true))!;
    expect(band.name, 'Unknown (MCI-2-004)');
  });

  group('allergies', () {
    test('every allergy, inverted', () {
      final band = WristbandContent.of(_patient(
        status: PatientAllergyStatus.hasAllergies,
        allergies: 'Penicillin, Sulfonamides, Latex',
      ))!;
      expect(band.allergy, 'ALLERGY: Penicillin, Sulfonamides, Latex');
      expect(band.allergyAlert, isTrue);
    });

    test('NKDA is printed plainly', () {
      final band = WristbandContent.of(_patient(status: PatientAllergyStatus.nkda))!;
      expect(band.allergy, 'NKDA');
      expect(band.allergyAlert, isFalse);
    });

    // Not recorded is not NKDA: a band that said nothing would be read as
    // "no allergies" at three in the morning.
    test('not recorded says so as loudly as an allergy', () {
      final band = WristbandContent.of(_patient())!;
      expect(band.allergy, 'ALLERGIES NOT RECORDED');
      expect(band.allergyAlert, isTrue);
      final empty = WristbandContent.of(_patient(status: PatientAllergyStatus.hasAllergies))!;
      expect(empty.allergy, 'ALLERGIES NOT RECORDED');
    });
  });

  test('renders to a PDF, an Arabic name included', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final bytes = await patientWristbandPdf(
      WristbandContent.of(_patient(name: 'أمينة يوسف', status: PatientAllergyStatus.nkda))!,
    );
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  });
}
