import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/blood_unit.dart';
import 'package:icrc_fieldhospital/data/models/fluid_therapy.dart';

/// The migration these enums must agree with. The database is the authority:
/// if a value is added there and not here, a unit the server accepts would be
/// read back as something else.
final File migration =
    File('supabase/migrations/20260916400000_blood_unit_registry.sql');

/// The sql with its line breaks collapsed, so a constraint that wraps reads
/// the same as one that does not.
final String sql = migration.readAsStringSync().replaceAll(RegExp(r'\s+'), ' ');

/// The quoted values of `constraint <name> check (<column> in (...))`.
List<String> constraintValues(String name) {
  final match =
      RegExp('constraint $name check \\(\\s*[a-z_]+ in \\(([^)]*)\\)').firstMatch(sql);
  expect(match, isNotNull, reason: '$name is not in ${migration.path}');
  return RegExp(r"'([a-zA-Z]+)'")
      .allMatches(match!.group(1)!)
      .map((m) => m.group(1)!)
      .toList();
}

void main() {
  group('parity with the migration', () {
    test('the migration is where the model says it is', () {
      expect(migration.existsSync(), isTrue);
    });

    test('components match the check constraint', () {
      expect(
        constraintValues('blood_units_component_check'),
        BloodComponent.values.map((c) => c.name),
      );
    });

    test('and match the formulary the prescribing side orders from', () {
      // One vocabulary: a unit can only be a component someone can order.
      final formulary = File(
        'supabase/migrations/20260911180000_fluid_products.sql',
      ).readAsStringSync().replaceAll(RegExp(r'\s+'), ' ');
      final match =
          RegExp(r"component in \(([^)]*)\)").firstMatch(formulary);
      expect(match, isNotNull);
      final values = RegExp(r"'([a-zA-Z]+)'")
          .allMatches(match!.group(1)!)
          .map((m) => m.group(1)!);
      expect(values, constraintValues('blood_units_component_check'));
    });

    test('ABO groups match the check constraint', () {
      expect(constraintValues('blood_units_abo_check'),
          AboGroup.values.map((g) => g.name));
    });

    test('RhD matches the check constraint', () {
      expect(constraintValues('blood_units_rh_check'),
          RhD.values.map((r) => r.name));
    });

    test('statuses match the check constraint', () {
      expect(constraintValues('blood_units_status_check'),
          BloodUnitStatus.values.map((s) => s.name));
    });

    test('the screening panel matches the one the server requires', () {
      final match = RegExp(r"array\[ ?('hiv'[^\]]*)\]").firstMatch(sql);
      expect(match, isNotNull,
          reason: 'the mandatory assay list is not in ${migration.path}');
      final assays = RegExp(r"'([a-z]+)'")
          .allMatches(match!.group(1)!)
          .map((m) => m.group(1)!);
      expect(assays, BloodScreeningAssay.values.map((a) => a.name));
    });
  });

  group('shelf life', () {
    final collected = DateTime(2026, 9, 16, 8);

    test('fresh whole blood from a walking panel lasts 24 hours', () {
      expect(
        BloodUnit.defaultExpiry(BloodComponent.wholeBlood, true, collected),
        collected.add(const Duration(hours: 24)),
      );
    });

    test('each component gets its own default', () {
      DateTime expiry(BloodComponent c) =>
          BloodUnit.defaultExpiry(c, false, collected);
      expect(expiry(BloodComponent.wholeBlood),
          collected.add(const Duration(days: 35)));
      expect(expiry(BloodComponent.prbc),
          collected.add(const Duration(days: 42)));
      expect(expiry(BloodComponent.platelets),
          collected.add(const Duration(days: 5)));
      // 36 months, which the server computes as an interval: 1096 days from
      // this date, because 2028 is a leap year.
      expect(expiry(BloodComponent.ffp),
          collected.add(const Duration(days: 1096)));
    });
  });

  group('use-by', () {
    final frozenUntil = DateTime(2029, 1, 1);
    final thawed = DateTime(2026, 9, 16, 8);

    test('plasma is good for 24 hours after thawing, not its frozen date', () {
      expect(
        BloodUnit.useByFor(
            component: BloodComponent.ffp,
            expiresAt: frozenUntil,
            thawedAt: thawed),
        thawed.add(const Duration(hours: 24)),
      );
    });

    test('cryoprecipitate for 4', () {
      expect(
        BloodUnit.useByFor(
            component: BloodComponent.cryoprecipitate,
            expiresAt: frozenUntil,
            thawedAt: thawed),
        thawed.add(const Duration(hours: 4)),
      );
    });

    test('an unthawed unit uses its own expiry', () {
      expect(
        BloodUnit.useByFor(
            component: BloodComponent.prbc, expiresAt: frozenUntil),
        frozenUntil,
      );
    });

    test('the earlier limit wins: a thaw near the frozen date does not extend it',
        () {
      final nearlyExpired = thawed.add(const Duration(hours: 2));
      expect(
        BloodUnit.useByFor(
            component: BloodComponent.ffp,
            expiresAt: nearlyExpired,
            thawedAt: thawed),
        nearlyExpired,
      );
    });
  });

  group('a unit', () {
    BloodUnit unit({
      BloodComponent component = BloodComponent.prbc,
      AboGroup abo = AboGroup.o,
      RhD rh = RhD.negative,
      BloodUnitStatus status = BloodUnitStatus.available,
      Map<BloodScreeningAssay, BloodScreening> screening = const {},
      DateTime? expiresAt,
    }) =>
        BloodUnit(
          id: 'u1',
          donationNumber: 'D-001',
          component: component,
          abo: abo,
          rh: rh,
          volumeMl: 280,
          collectedAt: DateTime(2026, 9, 1),
          expiresAt: expiresAt ?? DateTime(2026, 10, 13),
          status: status,
          screening: screening,
        );

    Map<BloodScreeningAssay, BloodScreening> panel(ScreeningResult result) => {
          for (final a in BloodScreeningAssay.values)
            a: BloodScreening(result: result),
        };

    test('labels its group with a minus sign, not a hyphen', () {
      expect(unit().groupLabel, 'O−');
      expect(unit(abo: AboGroup.ab, rh: RhD.positive).groupLabel, 'AB+');
      expect(unit().displayName, 'Packed Red Blood Cells O−');
    });

    test('is screened only when every assay is non-reactive', () {
      expect(unit().screeningComplete, isFalse);
      expect(
        unit(screening: panel(ScreeningResult.nonReactive)).screeningComplete,
        isTrue,
      );
      final partial = panel(ScreeningResult.nonReactive)
        ..remove(BloodScreeningAssay.malaria);
      expect(unit(screening: partial).screeningComplete, isFalse);
    });

    test('one reactive assay condemns it', () {
      final mixed = panel(ScreeningResult.nonReactive)
        ..[BloodScreeningAssay.hbsag] =
            const BloodScreening(result: ScreeningResult.reactive);
      expect(unit(screening: mixed).screeningReactive, isTrue);
      expect(unit(screening: mixed).screeningComplete, isFalse);
    });

    test('is given only when crossmatched, in date and screened', () {
      final now = DateTime(2026, 9, 20);
      final screened = panel(ScreeningResult.nonReactive);
      expect(
        unit(status: BloodUnitStatus.crossmatched, screening: screened)
            .issuableAt(now),
        isTrue,
      );
      // Available but not held for anyone.
      expect(
        unit(status: BloodUnitStatus.available, screening: screened)
            .issuableAt(now),
        isFalse,
      );
      // Crossmatched but unscreened.
      expect(
        unit(status: BloodUnitStatus.crossmatched).issuableAt(now),
        isFalse,
      );
      // Crossmatched and screened but out of date.
      expect(
        unit(
          status: BloodUnitStatus.crossmatched,
          screening: screened,
          expiresAt: DateTime(2026, 9, 19),
        ).issuableAt(now),
        isFalse,
      );
    });

    test('knows which statuses hold it for a patient, and which end it', () {
      expect(BloodUnitStatus.crossmatched.isHeld, isTrue);
      expect(BloodUnitStatus.issued.isHeld, isTrue);
      expect(BloodUnitStatus.available.isHeld, isFalse);
      expect(BloodUnitStatus.discarded.isTerminal, isTrue);
      expect(BloodUnitStatus.transfused.isTerminal, isTrue);
      expect(BloodUnitStatus.returned.isTerminal, isFalse);
    });

    test('knows which components are frozen and which carry red cells', () {
      expect(BloodComponent.ffp.isFrozen, isTrue);
      expect(BloodComponent.cryoprecipitate.isFrozen, isTrue);
      expect(BloodComponent.prbc.isFrozen, isFalse);
      expect(BloodComponent.prbc.isCellular, isTrue);
      expect(BloodComponent.ffp.isCellular, isFalse);
    });

    test('survives a round trip through the database shape', () {
      final original = unit(
        component: BloodComponent.ffp,
        abo: AboGroup.ab,
        rh: RhD.positive,
        status: BloodUnitStatus.quarantine,
        screening: panel(ScreeningResult.nonReactive),
      );
      final back = BloodUnit.fromMap(original.toMap());
      expect(back.donationNumber, original.donationNumber);
      expect(back.component, original.component);
      expect(back.abo, original.abo);
      expect(back.rh, original.rh);
      expect(back.status, original.status);
      expect(back.volumeMl, original.volumeMl);
      expect(back.collectedAt, original.collectedAt);
      expect(back.expiresAt, original.expiresAt);
      expect(back.screeningComplete, isTrue);
    });

    test('an unknown status or component reads as a safe default', () {
      final back = BloodUnit.fromMap({
        'id': 'u9',
        'donationNumber': 'D-9',
        'component': 'unheardOf',
        'abo': 'a',
        'rh': 'negative',
        'status': 'inTransit',
        'volumeMl': 280,
        'collectedAt': '2026-09-01T00:00:00Z',
        'expiresAt': '2026-10-01T00:00:00Z',
      });
      // Never silently "available".
      expect(back.status, BloodUnitStatus.quarantine);
      expect(back.component, BloodComponent.prbc);
    });

    test('an unknown blood group is an error, never O negative', () {
      // O negative is the one group a bank must never guess: a corrupt row
      // would read as the universal donor.
      Map<String, dynamic> row(String abo, String rh) => {
        'id': 'u9',
        'donationNumber': 'D-9',
        'component': 'prbc',
        'abo': abo,
        'rh': rh,
        'status': 'available',
        'volumeMl': 280,
        'collectedAt': '2026-09-01T00:00:00Z',
        'expiresAt': '2026-10-01T00:00:00Z',
      };
      expect(() => BloodUnit.fromMap(row('z', 'negative')), throwsFormatException);
      expect(() => BloodUnit.fromMap(row('o', 'maybe')), throwsFormatException);
    });
  });
}
