import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/mci_intake.dart';

void main() {
  // Codes included because reading a record resolves one, so a fixture
  // without them would never compare equal to what comes back.
  const gsw = AnatomicalInjury(
    bodyRegion: 'Upper Back',
    regionCode: 'posterior.upper_back.center',
    isPosterior: true,
    finding: 'Gunshot (GSW)',
  );
  const tourniquet = AnatomicalInjury(
    bodyRegion: 'Right Leg',
    regionCode: 'zone.anterior.lower_limb.right',
    finding: 'Tourniquet Applied',
  );

  group('wire format', () {
    test('survives a round trip through the jsonb column', () {
      final wire = AnatomicalInjury.toWire([tourniquet, gsw]);
      final back = AnatomicalInjury.parseNullableList(jsonDecode(jsonEncode(wire)));
      expect(back, [tourniquet, gsw]);
    });

    test('survives findings containing the old delimiters', () {
      // The text format split on ';' and ':', so either character corrupted
      // the record. Both must now round trip untouched.
      const awkward = AnatomicalInjury(
        bodyRegion: 'Chest',
        regionCode: 'anterior.chest.center',
        finding: 'Penetrating fragment; entry 2cm: no exit wound',
      );
      final back = AnatomicalInjury.parseNullableList(
        jsonDecode(jsonEncode(AnatomicalInjury.toWire([awkward]))),
      );
      expect(back, [awkward]);
      expect(back!.single.finding, contains(';'));
      expect(back.single.finding, contains(':'));
    });

    test('distinguishes never-recorded from recorded-as-none', () {
      expect(AnatomicalInjury.parseNullableList(null), isNull);
      expect(AnatomicalInjury.parseNullableList(const []), isEmpty);
    });

    test('accepts a raw JSON string from the driver', () {
      final back = AnatomicalInjury.parseNullableList(
        '[{"bodyRegion":"Chest","isPosterior":false,"finding":"Blast / Burn"}]',
      );
      expect(back, [
        const AnatomicalInjury(
          bodyRegion: 'Chest',
          regionCode: 'anterior.chest.center',
          finding: 'Blast / Burn',
        ),
      ]);
    });
  });

  group('legacy referral_source', () {
    test('reads the labelled bracket form', () {
      final parsed = AnatomicalInjury.parseLegacyReferralSource(
        'Blast injury [Injuries: Right Leg: Tourniquet Applied; '
        'Upper Back (Back): Gunshot (GSW)]',
      );
      expect(parsed, [tourniquet, gsw]);
    });

    test('leaves a referral that merely contains brackets alone', () {
      // 'Clinic [North]' is a referral value, not an injury blob. Treating
      // it as one would invent a finding and then strip the bracket.
      const referral = 'Other Hospital: Clinic [North]';
      expect(AnatomicalInjury.parseLegacyReferralSource(referral), isEmpty);
      expect(AnatomicalInjury.stripLegacyInjuries(referral), referral);
    });

    test('strips the bracket and keeps the chief complaint', () {
      expect(
        AnatomicalInjury.stripLegacyInjuries(
          'Blast injury [Injuries: Chest: Penetrating Fragment]',
        ),
        'Blast injury',
      );
    });

    test('returns null when the bracket was the whole value', () {
      expect(
        AnatomicalInjury.stripLegacyInjuries(
          '[Injuries: Chest: Penetrating Fragment]',
        ),
        isNull,
      );
    });
  });

  group('ClinicalService', () {
    ClinicalService encounter({List<AnatomicalInjury>? injuries}) =>
        ClinicalService(
          id: 'e1',
          patientId: 'p1',
          type: ServiceType.er,
          timestamp: DateTime.utc(2026, 9, 19),
          anatomicalInjuries: injuries,
        );

    test('carries injuries through toMap and fromMap', () {
      final map = encounter(injuries: [tourniquet, gsw]).toMap();
      expect(ClinicalService.fromMap(map).anatomicalInjuries, [tourniquet, gsw]);
    });

    test('omits the column entirely when nothing was recorded', () {
      // toMap strips nulls, so a whole-row update must not carry the key at
      // all — otherwise it would wipe injuries it was never given.
      expect(encounter().toMap().containsKey('anatomicalInjuries'), isFalse);
    });

    test('sends an empty list when none were found', () {
      final map = encounter(injuries: const []).toMap();
      expect(map['anatomicalInjuries'], isEmpty);
      expect(ClinicalService.fromMap(map).anatomicalInjuries, isEmpty);
    });

    test('reads the snake_case key a Postgres row would carry', () {
      final row = {
        'id': 'e1',
        'patientId': 'p1',
        'type': 'er',
        'timestamp': '2026-09-19T00:00:00Z',
        'anatomical_injuries': AnatomicalInjury.toWire([gsw]),
      };
      expect(ClinicalService.fromMap(row).anatomicalInjuries, [gsw]);
    });
  });
}
