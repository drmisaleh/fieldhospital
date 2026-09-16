import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/blood_compatibility.dart';
import 'package:icrc_fieldhospital/data/models/blood_unit.dart';
import 'package:icrc_fieldhospital/data/models/fluid_therapy.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';

// The five checks in issue_blood_unit() are the only thing standing between a
// crossmatched unit and a patient's arm. These run them against the offline
// mock, which mirrors the server rule for rule, so a test that passes here
// does not pass on something production would refuse. Each case here was also
// asked of a real Postgres while the migration was written.

late MockDatabaseService db;

// addPatient assigns its own id, so these are captured from it rather than
// invented - a patient the registry has never heard of is refused outright.
late String confirmedAPosMan;
late String ungrouped;
late String youngONegWoman;
late String olderONegWoman;

Patient patient(String id, String name, Gender gender, int birthYear) => Patient(
      id: id,
      name: name,
      dateOfBirth: DateTime(birthYear, 1, 1),
      nationalId: id,
      gender: gender,
      phoneNumbers: const [],
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

Map<BloodScreeningAssay, BloodScreening> get cleanPanel => {
      for (final a in BloodScreeningAssay.values)
        a: const BloodScreening(result: ScreeningResult.nonReactive),
    };

/// A screened unit, on the shelf.
Future<String> stock(
  String number, {
  AboGroup abo = AboGroup.o,
  RhD rh = RhD.negative,
  BloodComponent component = BloodComponent.prbc,
}) async {
  final id = await db.receiveBloodUnit(
    donationNumber: number,
    component: component,
    abo: abo,
    rh: rh,
    volumeMl: 280,
  );
  await db.recordBloodUnitScreening(id, cleanPanel);
  return id;
}

Future<void> confirmGroup(String patientId, AboGroup abo, RhD rh) async {
  await db.recordBloodGroup(
      patientId: patientId, abo: abo, rh: rh, specimenId: '$patientId-1');
  await db.recordBloodGroup(
      patientId: patientId, abo: abo, rh: rh, specimenId: '$patientId-2');
}

Future<BloodUnit> unitOf(String id) async =>
    (await db.getBloodUnitsStream().first).firstWhere((u) => u.id == id);

Matcher refusedWith(String fragment) => throwsA(
      isA<StateError>().having((e) => e.message, 'message', contains(fragment)),
    );

void main() {
  setUp(() async {
    db = MockDatabaseService();
    confirmedAPosMan =
        await db.addPatient(patient('a', 'A Pos Man', Gender.male, 1970));
    ungrouped =
        await db.addPatient(patient('u', 'Ungrouped', Gender.male, 1970));
    youngONegWoman = await db
        .addPatient(patient('y', 'Young O Neg Woman', Gender.female, 1998));
    olderONegWoman = await db
        .addPatient(patient('o', 'Older O Neg Woman', Gender.female, 1950));
    await confirmGroup(confirmedAPosMan, AboGroup.a, RhD.positive);
    await confirmGroup(youngONegWoman, AboGroup.o, RhD.negative);
    await confirmGroup(olderONegWoman, AboGroup.o, RhD.negative);
  });

  group('the happy path', () {
    test('reserve, crossmatch, issue, and the unit is held throughout',
        () async {
      final id = await stock('U-A', abo: AboGroup.a, rh: RhD.positive);

      await db.reserveBloodUnit(id, confirmedAPosMan);
      expect((await unitOf(id)).status, BloodUnitStatus.reserved);
      expect((await unitOf(id)).reservedForPatientId, confirmedAPosMan);

      await db.recordCrossmatch(
        bloodUnitId: id,
        patientId: confirmedAPosMan,
        specimenId: 'XM-1',
        specimenCollectedAt: DateTime.now(),
        compatible: true,
      );
      expect((await unitOf(id)).status, BloodUnitStatus.crossmatched);

      await db.issueBloodUnit(
          bloodUnitId: id, patientId: confirmedAPosMan, destination: 'Ward 3');
      final issued = await unitOf(id);
      expect(issued.status, BloodUnitStatus.issued);
      expect(issued.issuedAt, isNotNull, reason: 'the 30-minute clock starts');
    });
  });

  group('the five checks', () {
    test('1. a unit that was never crossmatched is refused', () async {
      final id = await stock('U-B');
      expect(
        db.issueBloodUnit(bloodUnitId: id, patientId: confirmedAPosMan),
        refusedWith('not crossmatched'),
      );
    });

    test('1b. a unit held for someone else is refused', () async {
      final id = await stock('U-C');
      await db.recordCrossmatch(
        bloodUnitId: id,
        patientId: youngONegWoman,
        specimenId: 'XM-2',
        specimenCollectedAt: DateTime.now(),
        compatible: true,
      );
      expect(
        db.issueBloodUnit(bloodUnitId: id, patientId: confirmedAPosMan),
        refusedWith('held for another patient'),
      );
    });

    test('2. a unit still in quarantine cannot even be crossmatched',
        () async {
      final id = await db.receiveBloodUnit(
        donationNumber: 'U-DIRTY',
        component: BloodComponent.prbc,
        abo: AboGroup.o,
        rh: RhD.negative,
        volumeMl: 280,
      );
      expect(
        db.recordCrossmatch(
          bloodUnitId: id,
          patientId: confirmedAPosMan,
          specimenId: 'XM-3',
          specimenCollectedAt: DateTime.now(),
          compatible: true,
        ),
        refusedWith('cannot be crossmatched'),
      );
    });

    test('3. a specimen older than 72 hours is refused at crossmatch',
        () async {
      final id = await stock('U-D');
      expect(
        db.recordCrossmatch(
          bloodUnitId: id,
          patientId: confirmedAPosMan,
          specimenId: 'XM-OLD',
          specimenCollectedAt:
              DateTime.now().subtract(const Duration(hours: 80)),
          compatible: true,
        ),
        refusedWith('draw a fresh one'),
      );
    });

    test('4. without a confirmed group, only the universal options go out',
        () async {
      final oNeg = await stock('U-ONEG');
      await db.recordCrossmatch(
        bloodUnitId: oNeg,
        patientId: ungrouped,
        specimenId: 'XM-4',
        specimenCollectedAt: DateTime.now(),
        compatible: true,
      );
      await db.issueBloodUnit(bloodUnitId: oNeg, patientId: ungrouped);
      expect((await unitOf(oNeg)).status, BloodUnitStatus.issued);

      final bPos = await stock('U-BPOS', abo: AboGroup.b, rh: RhD.positive);
      await db.recordCrossmatch(
        bloodUnitId: bPos,
        patientId: ungrouped,
        specimenId: 'XM-5',
        specimenCollectedAt: DateTime.now(),
        compatible: true,
      );
      expect(
        db.issueBloodUnit(bloodUnitId: bPos, patientId: ungrouped),
        refusedWith('no confirmed group'),
      );
    });

    test('5. an ABO incompatible unit is refused even when crossmatched',
        () async {
      // A crossmatch can be recorded compatible in error; the group check is
      // the independent second opinion.
      final id = await stock('U-BPOS2', abo: AboGroup.b, rh: RhD.positive);
      await db.recordCrossmatch(
        bloodUnitId: id,
        patientId: confirmedAPosMan,
        specimenId: 'XM-6',
        specimenCollectedAt: DateTime.now(),
        compatible: true,
      );
      expect(
        db.issueBloodUnit(bloodUnitId: id, patientId: confirmedAPosMan),
        refusedWith('ABO incompatible'),
      );
    });

    test('5b. RhD positive is refused for a childbearing RhD negative woman',
        () async {
      final id = await stock('U-OPOS', abo: AboGroup.o, rh: RhD.positive);
      await db.recordCrossmatch(
        bloodUnitId: id,
        patientId: youngONegWoman,
        specimenId: 'XM-7',
        specimenCollectedAt: DateTime.now(),
        compatible: true,
      );
      expect(
        db.issueBloodUnit(bloodUnitId: id, patientId: youngONegWoman),
        refusedWith('childbearing'),
      );
    });

    test('5c. the same unit goes to an older woman, on an override', () async {
      final id = await stock('U-OPOS2', abo: AboGroup.o, rh: RhD.positive);
      await db.recordCrossmatch(
        bloodUnitId: id,
        patientId: olderONegWoman,
        specimenId: 'XM-8',
        specimenCollectedAt: DateTime.now(),
        compatible: true,
      );
      await db.issueBloodUnit(bloodUnitId: id, patientId: olderONegWoman);
      expect((await unitOf(id)).status, BloodUnitStatus.issued);
    });
  });

  group('an unknown patient', () {
    test('is refused rather than defaulting to the permissive branch',
        () async {
      // The server cannot reach this - reserved_for_patient_id is a foreign
      // key - but the mock could, and treating an unknown patient as "not
      // childbearing" would have let an RhD positive unit through.
      final id = await stock('U-GHOST', abo: AboGroup.o, rh: RhD.positive);
      await db.recordCrossmatch(
        bloodUnitId: id,
        patientId: 'no-such-patient',
        specimenId: 'XM-GHOST',
        specimenCollectedAt: DateTime.now(),
        compatible: true,
      );
      expect(
        db.issueBloodUnit(bloodUnitId: id, patientId: 'no-such-patient'),
        refusedWith('was not found'),
      );
    });
  });

  group('crossmatch outcomes', () {
    test('an incompatible crossmatch puts the unit back on the shelf',
        () async {
      final id = await stock('U-E');
      await db.reserveBloodUnit(id, confirmedAPosMan);
      await db.recordCrossmatch(
        bloodUnitId: id,
        patientId: confirmedAPosMan,
        specimenId: 'XM-9',
        specimenCollectedAt: DateTime.now(),
        compatible: false,
      );
      final unit = await unitOf(id);
      expect(unit.status, BloodUnitStatus.available);
      expect(unit.reservedForPatientId, isNull,
          reason: 'it is not this patient\'s unit');
    });

    test('a unit held for one patient cannot be crossmatched for another',
        () async {
      final id = await stock('U-F');
      await db.reserveBloodUnit(id, confirmedAPosMan);
      expect(
        db.recordCrossmatch(
          bloodUnitId: id,
          patientId: ungrouped,
          specimenId: 'XM-10',
          specimenCollectedAt: DateTime.now(),
          compatible: true,
        ),
        refusedWith('already held for another patient'),
      );
    });

    test('releasing a held unit frees it', () async {
      final id = await stock('U-G');
      await db.reserveBloodUnit(id, confirmedAPosMan);
      await db.releaseBloodUnit(id);
      final unit = await unitOf(id);
      expect(unit.status, BloodUnitStatus.available);
      expect(unit.reservedForPatientId, isNull);
    });
  });

  group('returning a unit', () {
    Future<String> issued(String number) async {
      final id = await stock(number, abo: AboGroup.a, rh: RhD.positive);
      await db.recordCrossmatch(
        bloodUnitId: id,
        patientId: confirmedAPosMan,
        specimenId: 'XM-$number',
        specimenCollectedAt: DateTime.now(),
        compatible: true,
      );
      await db.issueBloodUnit(
          bloodUnitId: id, patientId: confirmedAPosMan);
      return id;
    }

    test('inside the window it goes back on the shelf, clock cleared',
        () async {
      final id = await issued('U-H');
      expect(await db.returnBloodUnit(id), BloodUnitStatus.available);
      final unit = await unitOf(id);
      expect(unit.status, BloodUnitStatus.available);
      expect(unit.issuedAt, isNull);
      expect(unit.reservedForPatientId, isNull);
    });

    test('a unit that was never issued cannot be returned', () async {
      final id = await stock('U-I');
      expect(db.returnBloodUnit(id), refusedWith('cannot be returned'));
    });

    test('the window and the specimen clock are the ones the server uses', () {
      expect(bloodIssueWindow, const Duration(minutes: 30));
      expect(bloodSpecimenValidity, const Duration(hours: 72));
    });
  });

  group('the universal options', () {
    test('are O negative red cells and AB plasma, and nothing else', () {
      expect(isUniversalFor(BloodComponent.prbc, AboGroup.o, RhD.negative),
          isTrue);
      expect(
          isUniversalFor(BloodComponent.wholeBlood, AboGroup.o, RhD.negative),
          isTrue);
      expect(isUniversalFor(BloodComponent.prbc, AboGroup.o, RhD.positive),
          isFalse);
      expect(
          isUniversalFor(BloodComponent.prbc, AboGroup.a, RhD.negative), isFalse);
      expect(isUniversalFor(BloodComponent.ffp, AboGroup.ab, RhD.positive),
          isTrue);
      expect(isUniversalFor(BloodComponent.ffp, AboGroup.o, RhD.negative),
          isFalse);
    });

    test('platelets have none, so an ungrouped patient cannot have them', () {
      for (final abo in AboGroup.values) {
        for (final rh in RhD.values) {
          expect(isUniversalFor(BloodComponent.platelets, abo, rh), isFalse);
        }
      }
    });
  });
}
