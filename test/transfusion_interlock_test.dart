import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/blood_unit.dart';
import 'package:icrc_fieldhospital/data/models/fluid_therapy.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/transfusion.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';

// The bedside interlock (docs/blood-bank-design.md phase 4). Before this, two
// nurses read a label aloud and typed what they saw: nothing could tell that
// the bag existed, was unexpired, was screened, or was issued for this
// patient rather than the one in the next bed. These are the five checks that
// now answer that, mirrored from transfusion_start_refusal_reason() so the
// mock refuses exactly what the server refuses.

late MockDatabaseService db;
late String ours;
late String theirs;

Map<BloodScreeningAssay, BloodScreening> get cleanPanel => {
      for (final a in BloodScreeningAssay.values)
        a: const BloodScreening(result: ScreeningResult.nonReactive),
    };

Patient person(String seed, String name, Gender gender, int birthYear) => Patient(
      id: seed,
      name: name,
      dateOfBirth: DateTime(birthYear, 1, 1),
      nationalId: seed,
      gender: gender,
      phoneNumbers: const [],
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

Future<String> screened(String number,
    {AboGroup abo = AboGroup.a, RhD rh = RhD.positive}) async {
  final id = await db.receiveBloodUnit(
    donationNumber: number,
    component: BloodComponent.prbc,
    abo: abo,
    rh: rh,
    volumeMl: 280,
  );
  await db.recordBloodUnitScreening(id, cleanPanel);
  return id;
}

Future<String> issuedTo(String number, String patientId,
    {AboGroup abo = AboGroup.a, RhD rh = RhD.positive}) async {
  final id = await screened(number, abo: abo, rh: rh);
  await db.recordCrossmatch(
    bloodUnitId: id,
    patientId: patientId,
    specimenId: 'S-$number',
    specimenCollectedAt: DateTime.now(),
    compatible: true,
  );
  await db.issueBloodUnit(bloodUnitId: id, patientId: patientId);
  return id;
}

Future<void> confirm(String patientId, AboGroup abo, RhD rh) async {
  await db.recordBloodGroup(
      patientId: patientId, abo: abo, rh: rh, specimenId: '$patientId-a');
  await db.recordBloodGroup(
      patientId: patientId, abo: abo, rh: rh, specimenId: '$patientId-b');
}

void main() {
  setUp(() async {
    db = MockDatabaseService();
    ours = await db.addPatient(person('o', 'Ours', Gender.male, 1970));
    theirs = await db.addPatient(person('t', 'Theirs', Gender.male, 1970));
    await confirm(ours, AboGroup.a, RhD.positive);
    await confirm(theirs, AboGroup.o, RhD.positive);
  });

  group('the interlock', () {
    test('lets through the unit that was issued for this patient', () async {
      final id = await issuedTo('T-GOOD', ours);
      expect(
        await db.transfusionStartRefusal(bloodUnitId: id, patientId: ours),
        isNull,
      );
    });

    test('1. refuses a unit still on the shelf', () async {
      final id = await screened('T-SHELF');
      expect(
        await db.transfusionStartRefusal(bloodUnitId: id, patientId: ours),
        contains('not issued'),
      );
    });

    test('2. refuses the bag meant for the patient in the next bed', () async {
      // The wrong-unit transfusion. This is the case the whole blood bank
      // exists to catch, and the one two people reading a label cannot.
      final id = await issuedTo('T-THEIRS', theirs, abo: AboGroup.o);
      expect(
        await db.transfusionStartRefusal(bloodUnitId: id, patientId: ours),
        contains('issued for another patient'),
      );
    });

    test('3. refuses a unit past its use-by', () async {
      final id = await db.receiveBloodUnit(
        donationNumber: 'T-STALE',
        component: BloodComponent.wholeBlood,
        abo: AboGroup.a,
        rh: RhD.positive,
        volumeMl: 450,
        isFresh: true,
        collectedAt: DateTime.now().subtract(const Duration(hours: 23)),
        expiresAt: DateTime.now().add(const Duration(seconds: 1)),
      );
      await db.recordBloodUnitScreening(id, cleanPanel);
      await db.recordCrossmatch(
        bloodUnitId: id,
        patientId: ours,
        specimenId: 'S-STALE',
        specimenCollectedAt: DateTime.now(),
        compatible: true,
      );
      await db.issueBloodUnit(bloodUnitId: id, patientId: ours);
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      expect(
        await db.transfusionStartRefusal(bloodUnitId: id, patientId: ours),
        contains('past its use-by'),
      );
    });

    test('4. refuses a unit that never completed screening', () async {
      final id = await db.receiveBloodUnit(
        donationNumber: 'T-DIRTY',
        component: BloodComponent.prbc,
        abo: AboGroup.a,
        rh: RhD.positive,
        volumeMl: 280,
      );
      // It cannot even reach issue, so the status check fires first - which
      // is the point: an unscreened unit never gets near a patient.
      expect(
        await db.transfusionStartRefusal(bloodUnitId: id, patientId: ours),
        contains('not issued'),
      );
    });

    test('5. refuses a unit whose compatibility stopped holding after issue',
        () async {
      // An incompatible unit cannot be issued at all - the gate in phase 3
      // stops it - so the only way one reaches the bedside is if something
      // changed after it left the fridge. A third sample that disagrees
      // takes the patient's confirmed group away, and an A positive unit
      // that was fine an hour ago is no longer one of the universal options.
      final id = await issuedTo('T-WAS-FINE', ours);
      expect(
        await db.transfusionStartRefusal(bloodUnitId: id, patientId: ours),
        isNull,
        reason: 'compatible while the group stands',
      );

      await db.recordBloodGroup(
        patientId: ours,
        abo: AboGroup.b,
        rh: RhD.negative,
        specimenId: '$ours-regroup',
      );

      expect(
        await db.transfusionStartRefusal(bloodUnitId: id, patientId: ours),
        contains('no confirmed group'),
        reason: 'a disagreement means no group at all, so the bag waits',
      );
    });

    test('refuses a unit the registry has never heard of', () async {
      expect(
        await db.transfusionStartRefusal(
            bloodUnitId: 'no-such-unit', patientId: ours),
        contains('not in the registry'),
      );
    });
  });

  group('the record carries the key', () {
    test('an observation can name the bag, not just what was typed', () {
      final observation = TransfusionObservation(
        id: 'obs1',
        patientId: 'p1',
        encounterId: 'e1',
        medicationOrderId: 'o1',
        unitNumber: 'T-GOOD',
        bloodUnitId: 'unit-uuid',
        timepoint: TransfusionTimepoint.baseline,
        observedAt: DateTime(2026, 9, 16, 9),
      );
      expect(observation.bloodUnitId, 'unit-uuid');
      expect(observation.unitNumber, 'T-GOOD',
          reason: 'what was typed is kept as well as what it resolved to');
    });

    test('and survives a round trip', () {
      final observation = TransfusionObservation(
        id: 'obs1',
        patientId: 'p1',
        encounterId: 'e1',
        medicationOrderId: 'o1',
        unitNumber: 'T-GOOD',
        bloodUnitId: 'unit-uuid',
        timepoint: TransfusionTimepoint.completion,
        observedAt: DateTime(2026, 9, 16, 10),
      );
      final back = TransfusionObservation.fromMap(observation.toMap());
      expect(back.bloodUnitId, 'unit-uuid');
      expect(back.unitNumber, 'T-GOOD');
      expect(back.timepoint, TransfusionTimepoint.completion);
    });
  });
}
