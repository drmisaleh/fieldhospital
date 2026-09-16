import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/blood_unit.dart';
import 'package:icrc_fieldhospital/data/models/fluid_therapy.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';

// Emergency release is the one path in the blood bank that must not refuse.
// A patient bleeding out cannot wait 45 minutes for a crossmatch, so this
// gives what it can and says what it could not. The single door it keeps shut
// is RhD positive to someone who could be sensitised by it - every case here
// is really about that line holding under pressure.

late MockDatabaseService db;
late String man;
late String youngWoman;
late String olderWoman;

Map<BloodScreeningAssay, BloodScreening> get cleanPanel => {
      for (final a in BloodScreeningAssay.values)
        a: const BloodScreening(result: ScreeningResult.nonReactive),
    };

Patient person(String seed, Gender gender, int birthYear) => Patient(
      id: seed,
      name: seed,
      dateOfBirth: DateTime(birthYear, 1, 1),
      nationalId: seed,
      gender: gender,
      phoneNumbers: const [],
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

Future<String> screened(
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

Future<List<String>> numbersOf(Iterable<String> ids) async {
  final units = await db.getBloodUnitsStream().first;
  return [
    for (final id in ids) units.firstWhere((u) => u.id == id).donationNumber,
  ];
}

void main() {
  setUp(() async {
    db = MockDatabaseService();
    man = await db.addPatient(person('man', Gender.male, 1970));
    youngWoman = await db.addPatient(person('young', Gender.female, 1998));
    olderWoman = await db.addPatient(person('older', Gender.female, 1950));
  });

  group('what goes out', () {
    test('O negative first, then O positive, for someone who can take it',
        () async {
      await screened('OPOS', rh: RhD.positive);
      await screened('ONEG');
      final ids = await db.emergencyRelease(
        patientId: man,
        component: BloodComponent.prbc,
        count: 2,
        reason: 'Haemorrhage',
      );
      expect(await numbersOf(ids), ['ONEG', 'OPOS'],
          reason: 'spend the negative stock last only when it must');
    });

    test('never anything but group O red cells', () async {
      await screened('APOS', abo: AboGroup.a, rh: RhD.positive);
      await screened('ABNEG', abo: AboGroup.ab);
      final ids = await db.emergencyRelease(
        patientId: man,
        component: BloodComponent.prbc,
        count: 2,
        reason: 'Haemorrhage',
      );
      expect(ids, isEmpty);
    });

    test('AB plasma is the universal option for plasma', () async {
      await screened('ABFFP', abo: AboGroup.ab, component: BloodComponent.ffp);
      await screened('OFFP', abo: AboGroup.o, component: BloodComponent.ffp);
      final ids = await db.emergencyRelease(
        patientId: man,
        component: BloodComponent.ffp,
        count: 2,
        reason: 'Haemorrhage',
      );
      expect(await numbersOf(ids), ['ABFFP']);
    });

    test('platelets have no universal group, so none go out blind', () async {
      await screened('PLT', component: BloodComponent.platelets);
      expect(
        await db.emergencyRelease(
          patientId: man,
          component: BloodComponent.platelets,
          count: 2,
          reason: 'Haemorrhage',
        ),
        isEmpty,
      );
    });

    test('an unscreened unit is never released, hurry or not', () async {
      await db.receiveBloodUnit(
        donationNumber: 'DIRTY',
        component: BloodComponent.prbc,
        abo: AboGroup.o,
        rh: RhD.negative,
        volumeMl: 280,
      );
      expect(
        await db.emergencyRelease(
          patientId: man,
          component: BloodComponent.prbc,
          count: 1,
          reason: 'Haemorrhage',
        ),
        isEmpty,
      );
    });
  });

  group('the door that stays shut', () {
    test('a woman of childbearing potential is never given RhD positive, '
        'even when that is all there is', () async {
      await screened('OPOS1', rh: RhD.positive);
      await screened('OPOS2', rh: RhD.positive);
      final ids = await db.emergencyRelease(
        patientId: youngWoman,
        component: BloodComponent.prbc,
        count: 2,
        reason: 'Haemorrhage, no O negative left',
      );
      expect(ids, isEmpty,
          reason: 'sensitising her is a future newborn, not an inconvenience');
    });

    test('she takes the O negative that exists, and stops there', () async {
      await screened('ONEG');
      await screened('OPOS', rh: RhD.positive);
      final ids = await db.emergencyRelease(
        patientId: youngWoman,
        component: BloodComponent.prbc,
        count: 2,
        reason: 'Haemorrhage',
      );
      expect(await numbersOf(ids), ['ONEG']);
    });

    test('a woman past childbearing age may have the O positive', () async {
      await screened('OPOS', rh: RhD.positive);
      final ids = await db.emergencyRelease(
        patientId: olderWoman,
        component: BloodComponent.prbc,
        count: 1,
        reason: 'Haemorrhage',
      );
      expect(await numbersOf(ids), ['OPOS']);
    });
  });

  group('it does not block', () {
    test('short stock returns what there was, rather than refusing', () async {
      await screened('ONEG');
      final ids = await db.emergencyRelease(
        patientId: man,
        component: BloodComponent.prbc,
        count: 6,
        reason: 'Haemorrhage',
      );
      expect(ids, hasLength(1), reason: 'some blood now beats none');
    });

    test('no stock at all is an empty answer, not an exception', () async {
      expect(
        await db.emergencyRelease(
          patientId: man,
          component: BloodComponent.prbc,
          count: 2,
          reason: 'Haemorrhage',
        ),
        isEmpty,
      );
    });

    test('but it still insists on a reason and a real patient', () async {
      expect(
        db.emergencyRelease(
            patientId: man,
            component: BloodComponent.prbc,
            count: 1,
            reason: '  '),
        throwsA(isA<StateError>()),
      );
      expect(
        db.emergencyRelease(
            patientId: 'ghost',
            component: BloodComponent.prbc,
            count: 1,
            reason: 'Haemorrhage'),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('the released unit', () {
    test('is marked as having gone out uncrossmatched', () async {
      final unitId = await screened('ONEG');
      await db.emergencyRelease(
        patientId: man,
        component: BloodComponent.prbc,
        count: 1,
        reason: 'Haemorrhage',
      );
      final unit =
          (await db.getBloodUnitsStream().first).firstWhere((u) => u.id == unitId);
      expect(unit.status, BloodUnitStatus.issued);
      expect(unit.releasedUncrossmatched, isTrue);
      expect(unit.reservedForPatientId, man);
    });

    test('passes the bedside interlock for its patient, and no one else',
        () async {
      final unitId = await screened('ONEG');
      await db.emergencyRelease(
        patientId: man,
        component: BloodComponent.prbc,
        count: 1,
        reason: 'Haemorrhage',
      );
      expect(
        await db.transfusionStartRefusal(bloodUnitId: unitId, patientId: man),
        isNull,
      );
      expect(
        await db.transfusionStartRefusal(
            bloodUnitId: unitId, patientId: youngWoman),
        contains('issued for another patient'),
      );
    });
  });

  group('the massive transfusion protocol', () {
    test('releases a pack and reports each shortfall rather than hiding it',
        () async {
      await screened('R1');
      await screened('R2');
      await screened('F1', abo: AboGroup.ab, component: BloodComponent.ffp);

      final pack = await db.activateMtp(patientId: man, reason: 'Class IV shock');
      expect(pack[BloodComponent.prbc], (released: 2, wanted: 4));
      expect(pack[BloodComponent.ffp], (released: 1, wanted: 4));
      expect(pack[BloodComponent.platelets], (released: 0, wanted: 4),
          reason: 'platelets have no universal group to fall back on');
    });

    test('needs a reason, like every other uncrossmatched release', () async {
      expect(db.activateMtp(patientId: man, reason: ''),
          throwsA(isA<StateError>()));
    });
  });
}
