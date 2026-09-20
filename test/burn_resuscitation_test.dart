import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/body_region.dart';
import 'package:icrc_fieldhospital/data/models/burn_tbsa.dart';
import 'package:icrc_fieldhospital/data/models/fluid_calculators.dart';
import 'package:icrc_fieldhospital/data/models/mci_intake.dart';

void main() {
  final burnTime = DateTime.utc(2026, 9, 20, 8);
  BurnResuscitation calc({
    double weightKg = 70,
    double tbsa = 30,
    Duration since = const Duration(hours: 1),
    double givenMl = 0,
    bool paediatric = false,
  }) =>
      FluidCalc.parkland(
        weightKg: weightKg,
        tbsaPercent: tbsa,
        burnTime: burnTime,
        asOf: burnTime.add(since),
        givenMl: givenMl,
        paediatric: paediatric,
      );

  group('Parkland volumes', () {
    test('is four times weight times TBSA', () {
      final r = calc();
      expect(r.totalFirst24hMl, closeTo(4 * 70 * 30, 0.0001)); // 8400
      expect(r.firstHalfMl, closeTo(4200, 0.0001));
      expect(r.secondHalfMl, closeTo(4200, 0.0001));
    });

    test('scales with TBSA', () {
      expect(calc(tbsa: 15).totalFirst24hMl, closeTo(4200, 0.0001));
      expect(calc(tbsa: 60).totalFirst24hMl, closeTo(16800, 0.0001));
    });

    test('a TBSA over 100 is clamped', () {
      expect(calc(tbsa: 140).tbsaPercent, 100);
    });
  });

  group('the first eight hours run from the burn', () {
    test('at the moment of the burn, the first half runs over eight hours', () {
      final r = calc(since: Duration.zero);
      expect(r.currentRateMlPerHr, closeTo(4200 / 8, 0.01)); // 525
      expect(r.phase, 'First phase (0-8h)');
    });

    test('arriving four hours late doubles the rate', () {
      // The first half is still due by the eight-hour mark, so it goes in
      // over the four hours that remain — this is the thing a naive
      // implementation gets wrong.
      final r = calc(since: const Duration(hours: 4));
      expect(r.currentRateMlPerHr, closeTo(4200 / 4, 0.01)); // 1050
      expect(r.warnings.any((w) => w.message.contains('that remain')), isTrue);
    });

    test('fluid already given is deducted', () {
      final r = calc(since: const Duration(hours: 4), givenMl: 2200);
      expect(r.currentRateMlPerHr, closeTo((4200 - 2200) / 4, 0.01));
    });

    test('being ahead of the schedule does not ask for a negative rate', () {
      final r = calc(since: const Duration(hours: 4), givenMl: 9000);
      expect(r.currentRateMlPerHr, 0);
    });
  });

  group('the second phase', () {
    test('runs the remainder over what is left of the 24 hours', () {
      final r = calc(since: const Duration(hours: 8));
      expect(r.phase, 'Second phase (8-24h)');
      expect(r.currentRateMlPerHr, closeTo(8400 / 16, 0.01)); // 525
    });

    test('accounts for what the first phase actually delivered', () {
      final r = calc(since: const Duration(hours: 12), givenMl: 4200);
      expect(r.currentRateMlPerHr, closeTo((8400 - 4200) / 12, 0.01));
    });
  });

  group('warnings', () {
    test('past 24 hours the formula stops applying', () {
      final r = calc(since: const Duration(hours: 25));
      expect(r.currentRateMlPerHr, isNull);
      expect(r.phase, 'Past 24 hours');
      expect(r.warnings.any((w) => w.message.contains('window has closed')),
          isTrue);
    });

    test('a small burn says so rather than prescribing', () {
      expect(
        calc(tbsa: 8).warnings.any((w) => w.message.contains('below the 15%')),
        isTrue,
      );
    });

    test('a child has a lower threshold and needs maintenance too', () {
      final r = calc(tbsa: 12, weightKg: 20, paediatric: true);
      expect(r.warnings.any((w) => w.message.contains('below the 10%')), isFalse);
      expect(r.warnings.any((w) => w.message.contains('maintenance fluid')),
          isTrue);
      expect(r.warnings.any((w) => w.message.contains('Lund-Browder')), isTrue);
    });

    test('no weight blocks the calculation', () {
      final r = calc(weightKg: 0);
      expect(r.blocked, isTrue);
      expect(r.currentRateMlPerHr, isNull);
    });

    test('a burn time in the future blocks it', () {
      final r = calc(since: const Duration(hours: -2));
      expect(r.blocked, isTrue);
      expect(r.currentRateMlPerHr, isNull);
    });

    test('always says the number is a starting point', () {
      expect(
        calc().warnings.any((w) => w.message.contains('Titrate to urine')),
        isTrue,
      );
    });
  });

  group('Rule of Tens', () {
    test('is TBSA times ten for a mid-range adult', () {
      expect(FluidCalc.ruleOfTensMlPerHr(30), 300);
      expect(FluidCalc.ruleOfTensMlPerHr(45, weightKg: 70), 450);
    });

    test('gains 100 mL/h for each 10 kg over eighty', () {
      expect(FluidCalc.ruleOfTensMlPerHr(30, weightKg: 95), 300 + 100);
      expect(FluidCalc.ruleOfTensMlPerHr(30, weightKg: 105), 300 + 200);
    });

    test('needs no weight, which is the point of it', () {
      expect(FluidCalc.ruleOfTensMlPerHr(20), 200);
    });
  });

  group('end to end from the body map', () {
    test('a shaded burn drives a Parkland volume', () {
      // Whole anterior chest and half the abdomen: 9 + 4.5 = 13.5% TBSA.
      final injuries = [
        AnatomicalInjury.at(
          BodyRegions.byCode('anterior.chest.center')!,
          finding: 'Blast / Burn',
          area: const InjuryArea(
            outline: [
              InjuryPoint(0.3, 0.2),
              InjuryPoint(0.6, 0.2),
              InjuryPoint(0.6, 0.4),
            ],
            coverage: {
              'anterior.chest.center': 1.0,
              'anterior.abdomen.center': 0.5,
            },
          ),
        ),
      ];
      final tbsa = BurnTbsa.percentOf(injuries);
      expect(tbsa, closeTo(13.5, 0.0001));

      final r = FluidCalc.parkland(
        weightKg: 60,
        tbsaPercent: tbsa,
        burnTime: burnTime,
        asOf: burnTime.add(const Duration(hours: 2)),
      );
      expect(r.totalFirst24hMl, closeTo(4 * 60 * 13.5, 0.0001)); // 3240
      expect(r.currentRateMlPerHr, closeTo(1620 / 6, 0.01));
    });
  });
}
