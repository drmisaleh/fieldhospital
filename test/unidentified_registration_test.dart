import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/mci_intake.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';

// The mock mirrors register_unidentified_patient (20261226100000, tested in
// supabase/tests/10_unidentified_registration.test.sql): one way in, an
// alias that is never issued twice, no made-up national ID.
void main() {
  late MockDatabaseService db;

  setUp(() => db = MockDatabaseService());

  test('an unknown patient is named after a never-reused alias', () async {
    final first = await db.registerUnidentifiedPatient(
      gender: Gender.male,
      ageYears: 35,
      description: 'Tattoo on left arm',
    );
    final second = await db.registerUnidentifiedPatient(gender: Gender.other, ageYears: 0);

    expect(first.name, matches(RegExp(r'^Unknown \d{4,}$')));
    expect(second.name, isNot(first.name));
    expect(first.isUnidentified, isTrue);
    expect(first.dobIsEstimated, isTrue);
    expect(first.nationalId, isEmpty);
    expect(first.unidentifiedLabel, 'Tattoo on left arm');
    expect(first.age, inInclusiveRange(34, 35));
    expect(second.unidentifiedLabel, isNull);
  });

  test('MCI intake registers through the same door', () async {
    await db.declareMciIncident(name: 'Market blast');
    final registered = await db.registerUnidentifiedPatient(gender: Gender.female, ageYears: 60);
    final result = await db.rapidIntake(const MciIntakeDraft(
      gender: Gender.male,
      ageBand: MciAgeBand.adult,
      explicitAge: 40,
    ));
    final patient = (await db.getPatientsOnce()).firstWhere((p) => p.id == result.patientId);

    expect(patient.name, matches(RegExp(r'^Unknown \d{4,}$')));
    expect(patient.name, isNot(registered.name));
    expect(result.alias, patient.name.toUpperCase());
    expect(result.casualtyTag, isNot(result.alias), reason: 'a live MCI numbers its own tags');
  });
}
