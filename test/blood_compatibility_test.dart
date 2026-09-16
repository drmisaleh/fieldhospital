import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/blood_compatibility.dart';
import 'package:icrc_fieldhospital/data/models/blood_unit.dart';
import 'package:icrc_fieldhospital/data/models/fluid_therapy.dart';

final DateTime now = DateTime(2026, 9, 16, 12);

final String migrationSql =
    File('supabase/migrations/20260916500000_blood_compatibility.sql')
        .readAsStringSync()
        .replaceAll(RegExp(r'\s+'), ' ');

BloodGroupResult result(
  String specimen, {
  AboGroup abo = AboGroup.a,
  RhD rh = RhD.positive,
  bool antibody = false,
}) =>
    BloodGroupResult(
      id: 'r_$specimen',
      patientId: 'p1',
      abo: abo,
      rh: rh,
      specimenId: specimen,
      determinedAt: now,
      antibodyScreenPositive: antibody,
      antibodySpecificity: antibody ? 'anti-K' : null,
    );

CompatibilityDecision decide(
  BloodComponent component,
  AboGroup rAbo,
  RhD rRh,
  AboGroup dAbo,
  RhD dRh, {
  bool childbearing = false,
}) =>
    BloodCompatibility.check(
      component: component,
      recipientAbo: rAbo,
      recipientRh: rRh,
      donorAbo: dAbo,
      donorRh: dRh,
      recipientChildbearing: childbearing,
    );

void main() {
  group('red cells', () {
    test('O receives only O; AB receives from everyone', () {
      for (final d in AboGroup.values) {
        expect(BloodCompatibility.redCellsAllowed(AboGroup.o, d), d == AboGroup.o,
            reason: 'O recipient, ${d.label} donor');
        expect(BloodCompatibility.redCellsAllowed(AboGroup.ab, d), isTrue,
            reason: 'AB recipient, ${d.label} donor');
      }
    });

    test('A takes A and O; B takes B and O', () {
      expect(BloodCompatibility.redCellsAllowed(AboGroup.a, AboGroup.a), isTrue);
      expect(BloodCompatibility.redCellsAllowed(AboGroup.a, AboGroup.o), isTrue);
      expect(BloodCompatibility.redCellsAllowed(AboGroup.a, AboGroup.b), isFalse);
      expect(BloodCompatibility.redCellsAllowed(AboGroup.a, AboGroup.ab), isFalse);
      expect(BloodCompatibility.redCellsAllowed(AboGroup.b, AboGroup.b), isTrue);
      expect(BloodCompatibility.redCellsAllowed(AboGroup.b, AboGroup.o), isTrue);
      expect(BloodCompatibility.redCellsAllowed(AboGroup.b, AboGroup.a), isFalse);
    });

    test('O is the universal donor', () {
      for (final r in AboGroup.values) {
        expect(BloodCompatibility.redCellsAllowed(r, AboGroup.o), isTrue);
      }
    });
  });

  group('plasma', () {
    test('is the exact inverse of red cells, for all sixteen pairs', () {
      // The one property that matters most: inverting it is the classic
      // fatal error, and a matrix that got it backwards would still look
      // plausible pair by pair.
      for (final r in AboGroup.values) {
        for (final d in AboGroup.values) {
          expect(
            BloodCompatibility.plasmaAllowed(r, d),
            BloodCompatibility.redCellsAllowed(d, r),
            reason: 'plasma ${d.label} to ${r.label}',
          );
        }
      }
    });

    test('AB is the universal plasma donor; O the universal recipient', () {
      for (final r in AboGroup.values) {
        expect(BloodCompatibility.plasmaAllowed(r, AboGroup.ab), isTrue);
      }
      for (final d in AboGroup.values) {
        expect(BloodCompatibility.plasmaAllowed(AboGroup.o, d), isTrue);
      }
    });

    test('and it really does differ from red cells', () {
      // A guard against both directions being accidentally identical, which
      // would make the inverse test above pass vacuously.
      expect(
        BloodCompatibility.plasmaAllowed(AboGroup.ab, AboGroup.o),
        isFalse,
      );
      expect(
        BloodCompatibility.redCellsAllowed(AboGroup.ab, AboGroup.o),
        isTrue,
      );
    });
  });

  group('RhD', () {
    test('an RhD negative woman of childbearing potential is refused', () {
      final d = decide(BloodComponent.prbc, AboGroup.o, RhD.negative,
          AboGroup.o, RhD.positive, childbearing: true);
      expect(d.allowed, isFalse);
      expect(d.reason, contains('childbearing'));
    });

    test('anyone else gets an override, not a refusal', () {
      final d = decide(BloodComponent.prbc, AboGroup.o, RhD.negative,
          AboGroup.o, RhD.positive);
      expect(d.allowed, isTrue);
      expect(d.requiresOverride, isTrue);
      expect(d.isRoutine, isFalse);
    });

    test('RhD negative into an RhD positive patient is routine', () {
      expect(
        decide(BloodComponent.prbc, AboGroup.o, RhD.positive, AboGroup.o,
                RhD.negative)
            .isRoutine,
        isTrue,
      );
    });

    test('plasma carries no red cells, so RhD does not constrain it', () {
      final d = decide(BloodComponent.ffp, AboGroup.o, RhD.negative,
          AboGroup.ab, RhD.positive, childbearing: true);
      expect(d.isRoutine, isTrue);
    });

    test('platelets are cellular, so the RhD rule still applies to them', () {
      // The bug this pins: platelets take any ABO group, and an early return
      // for "not ABO-identical" would skip the RhD refusal entirely.
      final d = decide(BloodComponent.platelets, AboGroup.o, RhD.negative,
          AboGroup.a, RhD.positive, childbearing: true);
      expect(d.allowed, isFalse,
          reason: 'a non-identical platelet unit must still face RhD');
      expect(d.reason, contains('childbearing'));
    });
  });

  group('platelets', () {
    test('any ABO group is allowed', () {
      for (final r in AboGroup.values) {
        for (final d in AboGroup.values) {
          expect(
            decide(BloodComponent.platelets, r, RhD.positive, d, RhD.positive)
                .allowed,
            isTrue,
          );
        }
      }
    });

    test('but only ABO-identical is routine', () {
      expect(
        decide(BloodComponent.platelets, AboGroup.a, RhD.positive, AboGroup.a,
                RhD.positive)
            .isRoutine,
        isTrue,
      );
      final mixed = decide(BloodComponent.platelets, AboGroup.a, RhD.positive,
          AboGroup.b, RhD.positive);
      expect(mixed.allowed, isTrue);
      expect(mixed.requiresOverride, isTrue);
    });
  });

  group('ABO incompatibility', () {
    test('is a refusal, and says which way round it went', () {
      final d = decide(BloodComponent.prbc, AboGroup.o, RhD.positive,
          AboGroup.a, RhD.positive);
      expect(d.allowed, isFalse);
      expect(d.requiresOverride, isFalse);
      expect(d.reason, contains('ABO incompatible'));
    });

    test('an ABO refusal is not rescued by a matching RhD', () {
      expect(
        decide(BloodComponent.prbc, AboGroup.o, RhD.negative, AboGroup.ab,
                RhD.negative)
            .allowed,
        isFalse,
      );
    });
  });

  group('the two-sample rule', () {
    test('one determination is never enough', () {
      expect(BloodCompatibility.confirm([result('S1')]), isNull);
    });

    test('two agreeing determinations from two specimens confirm', () {
      final confirmed =
          BloodCompatibility.confirm([result('S1'), result('S2')]);
      expect(confirmed, isNotNull);
      expect(confirmed!.abo, AboGroup.a);
      expect(confirmed.groupLabel, 'A+');
      expect(confirmed.determinations, 2);
    });

    test('two determinations from the same tube are one determination', () {
      // The whole point of the rule is a second, independent draw.
      expect(BloodCompatibility.confirm([result('S1'), result('s1')]), isNull);
    });

    test('any disagreement means no group at all, not a majority verdict', () {
      expect(
        BloodCompatibility.confirm([
          result('S1'),
          result('S2'),
          result('S3', abo: AboGroup.b),
        ]),
        isNull,
        reason: 'two against one is still a mislabelled tube',
      );
      expect(
        BloodCompatibility.confirm(
            [result('S1'), result('S2', rh: RhD.negative)]),
        isNull,
        reason: 'RhD must agree too',
      );
    });

    test('a positive antibody screen carries through', () {
      final confirmed = BloodCompatibility.confirm(
          [result('S1'), result('S2', antibody: true)]);
      expect(confirmed!.antibodyScreenPositive, isTrue);
    });
  });

  group('choosing a unit', () {
    BloodUnit unit(
      String number, {
      AboGroup abo = AboGroup.o,
      RhD rh = RhD.negative,
      BloodComponent component = BloodComponent.prbc,
      BloodUnitStatus status = BloodUnitStatus.available,
      DateTime? expiresAt,
    }) =>
        BloodUnit(
          id: number,
          donationNumber: number,
          component: component,
          abo: abo,
          rh: rh,
          volumeMl: 280,
          collectedAt: now.subtract(const Duration(days: 2)),
          expiresAt: expiresAt ?? now.add(const Duration(days: 20)),
          status: status,
        );

    const recipient =
        ConfirmedGroup(abo: AboGroup.a, rh: RhD.negative, determinations: 2);

    test('offers only units that may actually be given, soonest first', () {
      final units = [
        unit('LATE', abo: AboGroup.a, expiresAt: now.add(const Duration(days: 20))),
        unit('SOON', abo: AboGroup.o, expiresAt: now.add(const Duration(days: 2))),
        unit('WRONG_ABO', abo: AboGroup.b),
        unit('QUARANTINE', status: BloodUnitStatus.quarantine),
        unit('PLASMA', component: BloodComponent.ffp),
        unit('EXPIRED', expiresAt: now.subtract(const Duration(days: 1))),
      ];
      final offered = BloodCompatibility.selectableFor(
        units: units,
        recipient: recipient,
        component: BloodComponent.prbc,
        now: now,
      );
      expect([for (final u in offered) u.donationNumber], ['SOON', 'LATE']);
    });

    test('an RhD positive unit is withheld from a childbearing recipient', () {
      final units = [unit('RHPOS', abo: AboGroup.a, rh: RhD.positive)];
      expect(
        BloodCompatibility.selectableFor(
          units: units,
          recipient: recipient,
          component: BloodComponent.prbc,
          recipientChildbearing: true,
          now: now,
        ),
        isEmpty,
      );
      // The same unit is offered, with an override, to anyone else.
      expect(
        BloodCompatibility.selectableFor(
          units: units,
          recipient: recipient,
          component: BloodComponent.prbc,
          now: now,
        ),
        hasLength(1),
      );
    });
  });

  group('parity with the migration', () {
    test('the ABO and RhD vocabularies match the check constraints', () {
      for (final name in [
        'patient_blood_groups_abo_check',
        'blood_compatibility_recipient_check',
        'blood_compatibility_donor_check',
      ]) {
        final match = RegExp('constraint $name check \\(\\s*[a-z_]+ in \\(([^)]*)\\)')
            .firstMatch(migrationSql);
        expect(match, isNotNull, reason: name);
        final values = RegExp(r"'([a-z]+)'")
            .allMatches(match!.group(1)!)
            .map((m) => m.group(1)!);
        expect(values, AboGroup.values.map((g) => g.name), reason: name);
      }
      final rh = RegExp(
              r"constraint patient_blood_groups_rh_check check \(\s*rh in \(([^)]*)\)")
          .firstMatch(migrationSql);
      expect(rh, isNotNull);
      expect(
        RegExp(r"'([a-z]+)'").allMatches(rh!.group(1)!).map((m) => m.group(1)!),
        RhD.values.map((r) => r.name),
      );
    });

    test('the server agrees on how many samples confirm a group', () {
      expect(migrationSql, contains('count(*) >= 2'));
      expect(BloodCompatibility.requiredDeterminations, 2);
    });

    test('the server agrees on the childbearing age bound', () {
      expect(migrationSql,
          contains("current_date - interval '${BloodCompatibility.childbearingUpperAge} years'"));
    });
  });
}
