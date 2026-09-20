import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/body_region.dart';
import 'package:icrc_fieldhospital/data/models/mci_intake.dart';

void main() {
  group('catalogue', () {
    test('codes are unique across coarse and fine', () {
      final codes = BodyRegions.all.map((r) => r.code).toList();
      expect(codes.toSet().length, codes.length);
    });

    test('every fine region rolls up to a coarse zone that exists', () {
      for (final region in BodyRegions.fine) {
        expect(region.parentCode, isNotNull, reason: region.code);
        expect(BodyRegions.byCode(region.parentCode), isNotNull,
            reason: '${region.code} -> ${region.parentCode}');
      }
    });

    test('coarse zones are their own zone', () {
      for (final zone in BodyRegions.coarse) {
        expect(zone.isCoarse, isTrue);
        expect(BodyRegions.zoneOf(zone.code), zone);
      }
    });

    test('a fine region and its zone agree on view and side', () {
      for (final region in BodyRegions.fine) {
        final zone = BodyRegions.zoneOf(region.code)!;
        expect(zone.view, region.view, reason: region.code);
        if (zone.side != BodySide.center) {
          expect(zone.side, region.side, reason: region.code);
        }
      }
    });

    test('the view in the code matches the view on the region', () {
      for (final region in BodyRegions.all) {
        final prefix = region.isCoarse ? 'zone.${region.view.name}' : region.view.name;
        expect(region.code.startsWith(prefix), isTrue, reason: region.code);
        expect(region.isPosterior, region.view == BodyView.posterior);
      }
    });

    test('every fine region maps to a distinct SVG hit region', () {
      final ids = BodyRegions.fine.map((r) => r.svgId).toList();
      expect(ids.every((id) => id != null), isTrue);
      expect(ids.toSet().length, ids.length);
      expect(ids, hasLength(58));
    });

    test('coarse zones have no SVG path of their own', () {
      expect(BodyRegions.coarse.every((r) => r.svgId == null), isTrue);
    });

    test('childrenOf returns the zone members', () {
      final arm = BodyRegions.childrenOf('zone.anterior.upper_limb.right');
      expect(arm.map((r) => r.displayName),
          containsAll(['Right Shoulder', 'Right Elbow', 'Right Hand']));
      expect(arm.every((r) => r.view == BodyView.anterior), isTrue);
      expect(arm.every((r) => r.side == BodySide.right), isTrue);
    });

    test('laterality is recorded as the patient sees it, on both views', () {
      // Both figures name a right shoulder; the SVG mirrors the posterior
      // view so that both refer to the same shoulder.
      expect(BodyRegions.byCode('anterior.shoulder.right')!.side,
          BodySide.right);
      expect(BodyRegions.byCode('posterior.shoulder.right')!.side,
          BodySide.right);
    });
  });

  group('legacy names', () {
    test('every name the old map could write resolves', () {
      const written = [
        'Head', 'Face / Neck', 'Right Arm', 'Left Arm', 'Chest', 'Abdomen',
        'Pelvis', 'Right Leg', 'Left Leg', 'Occiput / Neck', 'Right Post. Arm',
        'Left Post. Arm', 'Upper Back', 'Lower Back', 'Buttocks',
        'Right Post. Leg', 'Left Post. Leg',
      ];
      for (final name in written) {
        expect(BodyRegions.fromLegacyName(name), isNotNull, reason: name);
      }
    });

    test('a legacy name keeps its side and view', () {
      final leg = BodyRegions.fromLegacyName('Right Post. Leg')!;
      expect(leg.side, BodySide.right);
      expect(leg.view, BodyView.posterior);
      expect(leg.isPosterior, isTrue);
    });

    test("'General' never named a region, so it resolves to nothing", () {
      expect(BodyRegions.fromLegacyName('General'), isNull);
      expect(BodyRegions.fromLegacyName('Nonsense'), isNull);
      expect(BodyRegions.fromLegacyName(null), isNull);
    });
  });

  group('migration', () {
    // The backfill repeats the legacy map in SQL. Nothing at runtime would
    // catch the two drifting apart, so check it here.
    test('the SQL backfill map matches the Dart catalogue', () {
      final sql = File('supabase/migrations/20260920500000_injury_region_codes.sql')
          .readAsStringSync();
      final block = RegExp(r'v_map jsonb := jsonb_build_object\((.*?)\n  \);', dotAll: true)
          .firstMatch(sql);
      expect(block, isNotNull, reason: 'legacy map not found in the migration');

      final pairs = RegExp(r"'([^']+)',\s*'([^']+)'")
          .allMatches(block!.group(1)!)
          .map((m) => MapEntry(m.group(1)!, m.group(2)!));
      final fromSql = Map.fromEntries(pairs);

      expect(fromSql, BodyRegions.legacyNames);
    });

    test('every code the backfill writes exists in the catalogue', () {
      for (final code in BodyRegions.legacyNames.values) {
        expect(BodyRegions.byCode(code), isNotNull, reason: code);
      }
    });
  });

  group('AnatomicalInjury', () {
    test('AnatomicalInjury.at keeps code, name and view consistent', () {
      final region = BodyRegions.byCode('posterior.shoulder.left')!;
      final injury =
          AnatomicalInjury.at(region, finding: 'Penetrating Fragment');
      expect(injury.regionCode, 'posterior.shoulder.left');
      expect(injury.bodyRegion, 'Left Shoulder');
      expect(injury.isPosterior, isTrue);
      expect(injury.label, 'Left Shoulder (Back): Penetrating Fragment');
    });

    test('resolves a legacy record without waiting for the backfill', () {
      final injury = AnatomicalInjury.fromMap({
        'bodyRegion': 'Right Post. Leg',
        'isPosterior': true,
        'finding': 'Blast / Burn',
      });
      expect(injury.regionCode, 'zone.posterior.lower_limb.right');
      expect(injury.zone!.code, 'zone.posterior.lower_limb.right');
    });

    test('a stored code wins over the legacy name', () {
      final injury = AnatomicalInjury.fromMap({
        'bodyRegion': 'Chest',
        'regionCode': 'anterior.sternum.center', // not in the catalogue
        'finding': 'Flail segment',
      });
      expect(injury.regionCode, 'anterior.sternum.center');
      expect(injury.region, isNull);
      // An unknown code still reads correctly, falling back to what was
      // written at the time.
      expect(injury.regionLabel, 'Chest');
    });

    test('display follows the catalogue, not the stored label', () {
      final injury = AnatomicalInjury.fromMap({
        'bodyRegion': 'Right Post. Arm', // how the old map worded it
        'regionCode': 'zone.posterior.upper_limb.right',
        'isPosterior': true,
        'finding': 'Amputation',
      });
      expect(injury.regionLabel, 'Right Arm');
    });

    test('a coarse injury rolls up to itself', () {
      final zone = BodyRegions.byCode('zone.anterior.upper_limb.left')!;
      final injury = AnatomicalInjury.at(zone, finding: 'Open Fracture');
      expect(injury.zone, zone);
    });

    test('a fine injury rolls up to its zone', () {
      final wrist = BodyRegions.byCode('anterior.wrist.left')!;
      final injury = AnatomicalInjury.at(wrist, finding: 'Open Fracture');
      expect(injury.zone!.code, 'zone.anterior.upper_limb.left');
    });
  });

  group('point and area', () {
    test('a point round trips through the wire format', () {
      final injury = AnatomicalInjury.at(
        BodyRegions.byCode('anterior.thigh.right')!,
        finding: 'Gunshot (GSW)',
        point: const InjuryPoint(0.42, 0.715),
      );
      final back = AnatomicalInjury.fromMap(
        jsonDecode(jsonEncode(injury.toMap())) as Map<String, dynamic>,
      );
      expect(back.point, const InjuryPoint(0.42, 0.715));
      expect(back, injury);
    });

    test('an area round trips with its per-region coverage', () {
      final injury = AnatomicalInjury.at(
        BodyRegions.byCode('anterior.chest.center')!,
        finding: 'Blast / Burn',
        area: const InjuryArea(
          outline: [
            InjuryPoint(0.40, 0.30),
            InjuryPoint(0.60, 0.30),
            InjuryPoint(0.60, 0.45),
          ],
          coverage: {'anterior.chest.center': 0.35},
        ),
      );
      final back = AnatomicalInjury.fromMap(
        jsonDecode(jsonEncode(injury.toMap())) as Map<String, dynamic>,
      );
      expect(back.area!.outline, hasLength(3));
      expect(back.area!.coverage['anterior.chest.center'], 0.35);
      expect(back, injury);
    });

    test('omits point and area entirely when there are none', () {
      final map = AnatomicalInjury.at(
        BodyRegions.byCode('anterior.chest.center')!,
        finding: 'Gunshot (GSW)',
      ).toMap();
      expect(map.containsKey('point'), isFalse);
      expect(map.containsKey('area'), isFalse);
    });

    test('a record written before points existed still reads', () {
      final injury = AnatomicalInjury.fromMap({
        'bodyRegion': 'Chest',
        'isPosterior': false,
        'finding': 'Gunshot (GSW)',
      });
      expect(injury.point, isNull);
      expect(injury.area, isNull);
    });
  });
}
