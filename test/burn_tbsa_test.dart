import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/body_region.dart';
import 'package:icrc_fieldhospital/data/models/burn_tbsa.dart';
import 'package:icrc_fieldhospital/data/models/mci_intake.dart';

AnatomicalInjury _burn(Map<String, double> coverage) => AnatomicalInjury.at(
      BodyRegions.byCode(coverage.keys.first)!,
      finding: 'Blast / Burn',
      area: InjuryArea(
        outline: const [
          InjuryPoint(0, 0),
          InjuryPoint(0.1, 0),
          InjuryPoint(0.1, 0.1),
        ],
        coverage: coverage,
      ),
    );

void main() {
  group('weights', () {
    test('the whole body sums to 100 percent', () {
      final total =
          BurnTbsa.zoneWeights.values.fold(0.0, (a, b) => a + b);
      expect(total, closeTo(100.0, 0.0001));
    });

    test('front and back each account for about half', () {
      double sideTotal(bool posterior) => BurnTbsa.zoneWeights.entries
          .where((e) => BodyRegions.byCode(e.key)!.isPosterior == posterior)
          .fold(0.0, (a, e) => a + e.value);
      expect(sideTotal(false), closeTo(50.5, 0.0001));
      expect(sideTotal(true), closeTo(49.5, 0.0001));
    });

    test('every coarse zone carries a weight, and only coarse zones do', () {
      final zones = BodyRegions.coarse.map((z) => z.code).toSet();
      expect(BurnTbsa.zoneWeights.keys.toSet(), zones);
    });

    test('the Rule of Nines regions come out at their standard values', () {
      double sum(List<String> codes) =>
          codes.fold(0.0, (a, c) => a + BurnTbsa.zoneWeights[c]!);

      // Head and neck, 9.
      expect(
          sum(['zone.anterior.head_neck.center',
               'zone.posterior.head_neck.center']),
          closeTo(9, 0.0001));
      // Each arm, 9.
      expect(
          sum(['zone.anterior.upper_limb.right',
               'zone.posterior.upper_limb.right']),
          closeTo(9, 0.0001));
      // Each leg, 18.
      expect(
          sum(['zone.anterior.lower_limb.left',
               'zone.posterior.lower_limb.left']),
          closeTo(18, 0.0001));
      // Anterior trunk, 18 — the perineum's 1 is counted separately.
      expect(sum(['zone.anterior.chest.center',
                  'zone.anterior.abdomen.center']),
          closeTo(18, 0.0001));
      // Posterior trunk, 18, buttocks included.
      expect(
          sum(['zone.posterior.upper_back.center',
               'zone.posterior.lower_back.center',
               'zone.posterior.gluteal.center']),
          closeTo(18, 0.0001));
      // Perineum, 1.
      expect(BurnTbsa.zoneWeights['zone.anterior.pelvis.center'],
          closeTo(1, 0.0001));
    });
  });

  group('area shares', () {
    test('the regions of a zone share it out completely', () {
      for (final zone in BodyRegions.coarse) {
        final children = BodyRegions.childrenOf(zone.code);
        expect(children, isNotEmpty, reason: zone.code);
        final total = children.fold(0.0, (a, r) => a + r.areaShare);
        expect(total, closeTo(1.0, 0.0001), reason: zone.code);
      }
    });

    test('a coarse zone is its own whole share', () {
      for (final zone in BodyRegions.coarse) {
        expect(zone.areaShare, 1.0, reason: zone.code);
      }
    });

    test('the fine weights of a zone add back up to the zone', () {
      for (final entry in BurnTbsa.zoneWeights.entries) {
        final fine = BodyRegions.childrenOf(entry.key)
            .fold(0.0, (a, r) => a + BurnTbsa.weightOf(r.code));
        expect(fine, closeTo(entry.value, 0.0001), reason: entry.key);
      }
    });

    test('a hand is a small part of its arm', () {
      final hand = BurnTbsa.weightOf('anterior.hand.left');
      final arm = BurnTbsa.zoneWeights['zone.anterior.upper_limb.left']!;
      expect(hand, greaterThan(0));
      expect(hand, lessThan(arm / 3));
    });
  });

  group('percentOf', () {
    test('a whole anterior chest burn is its Rule of Nines value', () {
      expect(
        BurnTbsa.percentOf([_burn({'anterior.chest.center': 1.0})]),
        closeTo(9.0, 0.0001),
      );
    });

    test('half a chest is half its value', () {
      expect(
        BurnTbsa.percentOf([_burn({'anterior.chest.center': 0.5})]),
        closeTo(4.5, 0.0001),
      );
    });

    test('a burn across two regions adds their contributions', () {
      final total = BurnTbsa.percentOf([
        _burn({'anterior.chest.center': 1.0, 'anterior.abdomen.center': 0.5}),
      ]);
      expect(total, closeTo(9.0 + 4.5, 0.0001));
    });

    test('an injury with no shaded area contributes nothing', () {
      // 'Chest: Blast / Burn' says nothing about how much of the chest.
      final zoneOnly = AnatomicalInjury.at(
        BodyRegions.byCode('zone.anterior.chest.center')!,
        finding: 'Blast / Burn',
      );
      expect(BurnTbsa.percentOf([zoneOnly]), 0);
      expect(BurnTbsa.hasShadedArea([zoneOnly]), isFalse);
      expect(BurnTbsa.hasShadedArea([_burn({'anterior.chest.center': 0.2})]),
          isTrue);
    });

    test('burning every region comes to 100 percent', () {
      final injuries = [
        for (final region in BodyRegions.fine) _burn({region.code: 1.0}),
      ];
      expect(BurnTbsa.percentOf(injuries), closeTo(100.0, 0.001));
    });

    test('never exceeds 100, even with overlapping areas', () {
      final injuries = [
        for (var i = 0; i < 3; i++)
          for (final region in BodyRegions.fine) _burn({region.code: 1.0}),
      ];
      expect(BurnTbsa.percentOf(injuries), 100.0);
    });

    test('nothing burned is nothing', () {
      expect(BurnTbsa.percentOf(const []), 0);
    });
  });

  group('age', () {
    test('adult proportions do not apply to small children', () {
      // A child's head is a much larger share and the legs much smaller, so
      // these weights would under-resuscitate. Paediatric needs Lund-Browder.
      expect(BurnTbsa.appliesTo(MciAgeBand.infant), isFalse);
      expect(BurnTbsa.appliesTo(MciAgeBand.child), isFalse);
    });

    test('adolescents and up are close enough to adult', () {
      expect(BurnTbsa.appliesTo(MciAgeBand.adolescent), isTrue);
      expect(BurnTbsa.appliesTo(MciAgeBand.adult), isTrue);
      expect(BurnTbsa.appliesTo(MciAgeBand.elderly), isTrue);
    });
  });
}
