// Phase 4: labs and vitals reach the narrative from the systems that hold
// them, not from somebody retyping them into a grid.
//
// ClinicalNoteCopyForward.neverCopied refuses to carry vitals, labs,
// labResults and investigations forward, because a value that was true at a
// moment reads as a statement about today for as long as the note exists. A
// hand-typed table is that same harm, typed instead of copied. §15's answer is
// to insert today's values from the source systems — which is what these
// tokens do.

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/lab_models.dart';
import 'package:icrc_fieldhospital/data/models/vital_entry.dart';
import 'package:icrc_fieldhospital/data/services/smart_tools/smart_link_resolver.dart';
import 'package:icrc_fieldhospital/data/services/smart_tools/smart_link_tables.dart';

final _now = DateTime(2026, 9, 24, 14, 20);

VitalEntry vital({
  required DateTime at,
  String? bp,
  int? hr,
  int? spo2,
  double? temp,
}) => VitalEntry(
  id: 'v${at.millisecondsSinceEpoch}',
  patientId: 'p1',
  encounterId: 'e1',
  timestamp: at,
  bloodPressure: bp,
  heartRate: hr,
  spo2: spo2,
  temperature: temp,
);

LabResult lab({
  required String name,
  double? value,
  String text = '',
  String? unit,
  double? low,
  double? high,
  LabResultFlag flag = LabResultFlag.normal,
  DateTime? at,
}) => LabResult(
  id: 'l$name',
  actionId: 'a1',
  patientId: 'p1',
  encounterId: 'e1',
  componentCode: name.toUpperCase(),
  componentName: name,
  unit: unit,
  numericValue: value,
  textValue: text,
  refRangeLow: low,
  refRangeHigh: high,
  flag: flag,
  reportedAt: at ?? _now,
  createdAt: at ?? _now,
);

String resolveVitals(List<VitalEntry> vitals) => SmartLinkResolver.resolve(
  '@VITALS_TABLE@',
  SmartLinkContext(recentVitals: vitals, now: _now),
);

String resolveLabs(List<LabResult> labs) => SmartLinkResolver.resolve(
  '@LABS_TABLE@',
  SmartLinkContext(recentLabs: labs, now: _now),
);

void main() {
  group('the table says when it was true', () {
    test('a vitals table carries its window and when it was inserted', () {
      final out = resolveVitals([
        vital(at: DateTime(2026, 9, 22, 8), bp: '120/80', hr: 88),
        vital(at: DateTime(2026, 9, 24, 13), bp: '118/76', hr: 84),
      ]);

      // Without this a reader next week sees numbers with nothing on them to
      // say they are a week old.
      expect(out, contains('22 Sep-24 Sep'));
      expect(out, contains('inserted 24 Sep 14:20'));
    });

    test('a single reading names the day rather than a range', () {
      final out = resolveVitals([vital(at: DateTime(2026, 9, 24, 13), hr: 84)]);
      expect(out, contains('(24 Sep,'));
      expect(out, isNot(contains('-24 Sep')));
    });
  });

  group('the grid is well formed', () {
    test('vitals render newest first with a header and delimiter row', () {
      final out = resolveVitals([
        vital(at: DateTime(2026, 9, 24, 8), hr: 88),
        vital(at: DateTime(2026, 9, 24, 13), hr: 84),
      ]);

      final lines = out.split('\n').where((l) => l.startsWith('|')).toList();
      expect(lines.first, contains('Time'));
      expect(lines.first, contains('HR'));
      expect(lines[1], matches(RegExp(r'^\|(-{3}\|)+$')));
      // 13:00 is the more recent reading and must lead.
      expect(lines[2], contains('13:00'));
      expect(lines[3], contains('08:00'));
    });

    test('columns nothing was recorded in are left out', () {
      final out = resolveVitals([vital(at: _now, hr: 84)]);

      expect(out, contains('HR'));
      // A column of dashes would read as "measured and normal", which is not
      // what an unrecorded observation means.
      expect(out, isNot(contains('SpO2')));
      expect(out, isNot(contains('Temp')));
    });

    test('a lab table carries value, units, reference and flag', () {
      final out = resolveLabs([
        lab(
          name: 'Haemoglobin',
          value: 8.4,
          unit: 'g/dL',
          low: 12,
          high: 16,
          flag: LabResultFlag.low,
        ),
      ]);

      expect(out, contains('Haemoglobin'));
      expect(out, contains('8.4 g/dL'));
      expect(out, contains('12-16'));
      expect(out, contains(LabResultFlag.low.label));
    });

    test('a normal result carries no flag noise', () {
      final out = resolveLabs([
        lab(name: 'Sodium', value: 140, unit: 'mmol/L', low: 135, high: 145),
      ]);
      expect(out, contains('140 mmol/L'));
      expect(out, isNot(contains('Flag')));
    });
  });

  group('a value can never corrupt the grid around it', () {
    test('a pipe in a result does not split the row', () {
      final out = resolveLabs([
        lab(name: 'Blood film', text: 'RBC | 3+ | poik'),
      ]);

      final rows = out.split('\n').where((l) => l.startsWith('|')).toList();
      final columns = '|'.allMatches(rows.first).length;
      for (final row in rows) {
        expect(
          '|'.allMatches(row).length,
          columns,
          reason: 'row gained or lost a column: $row',
        );
      }
    });

    test('a newline in a result does not end the table early', () {
      final out = resolveLabs([
        lab(name: 'Culture', text: 'E. coli\nsensitive'),
      ]);
      expect(out, contains('E. coli sensitive'));
      final rows = out.split('\n').where((l) => l.trim().isNotEmpty).toList();
      // Heading, blank-trimmed header, delimiter, one data row.
      expect(rows.length, 4);
    });
  });

  group('nothing to show says so plainly', () {
    test('no vitals is a sentence, not an empty grid', () {
      expect(resolveVitals(const []), 'No vitals recorded');
    });

    test('no labs is a sentence, not an empty grid', () {
      expect(resolveLabs(const []), 'No results reported');
    });
  });

  group('fishbones', () {
    test('a BMP fishbone is a fence of the most recent value per slot', () {
      final ctx = SmartLinkContext(
        now: _now,
        recentLabs: [
          lab(
            name: 'Sodium',
            value: 131,
            flag: LabResultFlag.low,
            at: DateTime(2026, 9, 24, 8),
          ),
          lab(name: 'Sodium', value: 138, at: DateTime(2026, 9, 24, 12)),
          lab(name: 'Potassium', value: 6.4, flag: LabResultFlag.criticalHigh),
          lab(name: 'Creatinine', value: 90),
        ],
      );

      final out = ctx.formatFishboneBmp();
      expect(
        out,
        startsWith('**BMP Fishbone** (24 Sep, inserted 24 Sep 14:20)'),
      );
      expect(out, contains('```fishbone bmp\n'));
      expect(out, contains('Na: 138\n'));
      expect(out, contains('K: 6.4!!\n'));
      expect(out, contains('Cr: 90\n'));
      expect(out, contains('Glu: -\n'));
    });

    test(
      'a CBC fishbone matches by code or name and marks abnormal values',
      () {
        final ctx = SmartLinkContext(
          now: _now,
          recentLabs: [
            lab(name: 'Hgb', value: 9.2, flag: LabResultFlag.low),
            lab(name: 'Platelets', value: 410, flag: LabResultFlag.high),
          ],
        );

        final out = ctx.formatFishboneCbc();
        expect(out, contains('```fishbone cbc\n'));
        expect(out, contains('Hb: 9.2*\n'));
        expect(out, contains('Plt: 410*\n'));
        expect(out, contains('WBC: -\n'));
      },
    );

    test('with nothing to draw it says so instead of drawing blanks', () {
      final ctx = SmartLinkContext(
        now: _now,
        recentLabs: [lab(name: 'CRP', value: 12)],
      );
      expect(ctx.formatFishboneBmp(), 'No results reported');
    });

    test('the tokens resolve to the fence', () {
      final ctx = SmartLinkContext(
        now: _now,
        recentLabs: [lab(name: 'Sodium', value: 138)],
      );
      expect(
        SmartLinkResolver.resolve('@BMP_FISHBONE@', ctx),
        contains('```fishbone bmp'),
      );
    });
  });
}
