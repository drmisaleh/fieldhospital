// The mock database keeps an allergy record the way 20260928100000's
// triggers keep the real one, so every test above the data layer sees the
// same rules: the status follows the rows, NKDA is refused beside a drug
// allergy, a removal needs a reason, entered-in-error is final, text a
// client writes is imported, and a merge folds the same allergy together.

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/patient_allergy.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_controller.dart';

void main() {
  late MockDatabaseService db;

  setUp(() {
    Get.reset();
    db = MockDatabaseService();
    Get.put<DatabaseService>(db);
  });

  tearDown(Get.reset);

  Future<String> patient({String? allergies}) => db.addPatient(Patient.create(
        name: 'Test Patient',
        dateOfBirth: DateTime(1990, 1, 1),
        nationalId: 'N-${DateTime.now().microsecondsSinceEpoch}',
        gender: Gender.female,
        phoneNumbers: const [],
        allergies: allergies,
      ));

  Future<Patient> reload(String id) async => (await db.getPatientsOnce()).firstWhere((p) => p.id == id);

  PatientAllergy penicillin(String patientId, {bool severe = true}) => PatientAllergy(
        patientId: patientId,
        allergenCode: 'penicillins',
        substance: '',
        reactions: severe ? const [AllergyReaction.anaphylaxis] : const [AllergyReaction.rash],
        criticality: severe ? AllergyCriticality.high : AllergyCriticality.unableToAssess,
        recordedAt: DateTime.now(),
      );

  test('a new patient starts unknown, whatever the insert said', () async {
    final id = await patient();
    final p = await reload(id);
    expect(p.allergyStatus, PatientAllergyStatus.unknown);
    expect(p.allergies, isNull);
  });

  test('recording an allergy codes it, and the status and summary follow', () async {
    final id = await patient();
    await db.addPatientAllergy(penicillin(id));
    final rows = await db.getPatientAllergiesOnce(id);
    expect(rows.single.substance, 'Penicillins');
    expect(rows.single.category, AllergyCategory.drug);
    final p = await reload(id);
    expect(p.allergyStatus, PatientAllergyStatus.hasAllergies);
    expect(p.allergyHighRisk, isTrue);
    expect(p.allergies, 'Penicillins (anaphylaxis) [unverified]');
  });

  test('the same allergy twice is refused', () async {
    final id = await patient();
    await db.addPatientAllergy(penicillin(id));
    await expectLater(db.addPatientAllergy(penicillin(id, severe: false)), throwsStateError);
  });

  test('NKDA is refused beside a drug allergy, and allowed once it is gone', () async {
    final id = await patient();
    final aId = await db.addPatientAllergy(penicillin(id));
    await expectLater(db.setPatientAllergyStatus(id, PatientAllergyStatus.nkda), throwsStateError);

    final row = (await db.getPatientAllergiesOnce(id)).single;
    await expectLater(
      db.updatePatientAllergy(row.copyWith(verificationStatus: AllergyVerificationStatus.refuted)),
      throwsStateError,
      reason: 'a refutation needs a reason',
    );
    await db.updatePatientAllergy(row.copyWith(
      verificationStatus: AllergyVerificationStatus.refuted,
      statusReason: 'Tolerated amoxicillin in 2025',
    ));
    expect((await reload(id)).allergyStatus, PatientAllergyStatus.unknown,
        reason: 'the last drug allergy gone is unknown, not NKDA');

    await db.setPatientAllergyStatus(id, PatientAllergyStatus.nkda);
    final p = await reload(id);
    expect(p.allergyStatus, PatientAllergyStatus.nkda);
    expect(p.allergyReviewedAt, isNotNull);
    expect(p.allergies, 'NKDA');
    final refuted = (await db.getPatientAllergiesOnce(id)).firstWhere((a) => a.id == aId);
    expect(refuted.history.last['changes'], contains('verificationStatus'));
  });

  test('entered in error is final', () async {
    final id = await patient();
    await db.addPatientAllergy(penicillin(id));
    final row = (await db.getPatientAllergiesOnce(id)).single;
    await db.updatePatientAllergy(row.copyWith(
      verificationStatus: AllergyVerificationStatus.enteredInError,
      statusReason: 'Wrong patient',
    ));
    final struck = (await db.getPatientAllergiesOnce(id)).single;
    await expectLater(db.updatePatientAllergy(struck.copyWith(note: 'x')), throwsStateError);
    expect((await reload(id)).allergies, isNull);
  });

  test('the status fields are the database\'s, not the client\'s', () async {
    final id = await patient();
    final p = await reload(id);
    await db.updatePatient(p.copyWith(allergyStatus: PatientAllergyStatus.nkda, allergyHighRisk: true));
    final after = await reload(id);
    expect(after.allergyStatus, PatientAllergyStatus.unknown);
    expect(after.allergyHighRisk, isFalse);
  });

  test('allergy text a client writes is imported as unverified rows, once', () async {
    final id = await patient(allergies: 'Penicillin - anaphylaxis, latex');
    var rows = await db.getPatientAllergiesOnce(id);
    expect(rows.map((r) => r.allergenCode), unorderedEquals(['penicillins', 'latex']));
    expect(rows.every((r) => r.source == AllergySource.legacyImport), isTrue);
    expect(rows.every((r) => r.verificationStatus == AllergyVerificationStatus.unverified), isTrue);

    // A stale client writes the old text back: nothing new.
    await db.updatePatient((await reload(id)).copyWith(allergies: 'Penicillin, Latex'));
    rows = await db.getPatientAllergiesOnce(id);
    expect(rows, hasLength(2));
  });

  test('"NKDA" text on a new patient is NKDA, unreviewed', () async {
    final id = await patient(allergies: 'NKDA (No Known Drug Allergies)');
    final p = await reload(id);
    expect(p.allergyStatus, PatientAllergyStatus.nkda);
    expect(p.allergyReviewedAt, isNull);
    expect(await db.getPatientAllergiesOnce(id), isEmpty);
  });

  test('a merge moves allergies and folds the one both records have', () async {
    final target = await patient();
    final source = await patient();
    await db.addPatientAllergy(penicillin(target));
    await db.addPatientAllergy(penicillin(source, severe: false));
    await db.addPatientAllergy(PatientAllergy(
      patientId: source,
      allergenCode: 'latex',
      substance: '',
      recordedAt: DateTime.now(),
    ));

    await db.mergePatients(sourcePatientId: source, targetPatientId: target, reason: 'Same person');

    final rows = await db.getPatientAllergiesOnce(target);
    expect(rows, hasLength(3));
    final live = rows.where((r) => r.countsForChecking).toList();
    expect(live.map((r) => r.allergenCode), unorderedEquals(['penicillins', 'latex']));
    final pen = live.firstWhere((r) => r.allergenCode == 'penicillins');
    expect(pen.reactions, unorderedEquals([AllergyReaction.anaphylaxis, AllergyReaction.rash]));
    expect(pen.criticality, AllergyCriticality.high);
    final folded = rows.firstWhere((r) => !r.countsForChecking);
    expect(folded.statusReason, contains('Folded'));
    expect(await db.getPatientAllergiesOnce(source), isEmpty);
  });

  test('a chart\'s session follows its patient\'s allergy record', () async {
    final id = await patient();
    final session = PatientSessionController(patientId: id, repo: PatientRepository(db));
    session.onInit();
    addTearDown(session.onClose);
    await Future<void>.delayed(Duration.zero);
    expect(session.allergiesLoaded.value, isTrue);
    expect(session.allergies, isEmpty);

    await db.addPatientAllergy(penicillin(id));
    await Future<void>.delayed(Duration.zero);
    expect(session.allergies.single.allergenCode, 'penicillins');
    expect(session.allergyProfile.active, hasLength(1));
  });
}
