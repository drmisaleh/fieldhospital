// A fishbone travels in a note as a fenced code block whose info string names
// it. The fence must survive the round trip through the markdown parser, and
// anything that is not a fishbone, or a fishbone nothing can be read from,
// must come back null so the renderers show the text instead.

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/smart_tools/fishbone.dart';
import 'package:icrc_fieldhospital/data/services/smart_tools/clinical_markdown_parser.dart';
import 'package:markdown/markdown.dart' as md;

md.Element firstPre(String source) =>
    parseClinicalMarkdown(source).whereType<md.Element>().first;

void main() {
  group('the fence', () {
    test('lists every slot in order, with a dash where nothing was reported', () {
      final f = Fishbone(FishboneKind.bmp, {
        'Na': const FishboneValue('138'),
        'K': const FishboneValue('5.9', FishboneFlag.abnormal),
        'Glu': const FishboneValue('2.1', FishboneFlag.critical),
      });
      expect(f.toFence(), '''
```fishbone bmp
Na: 138
K: 5.9*
Cl: -
HCO3: -
BUN: -
Cr: -
Glu: 2.1!!
```''');
    });

    test('round-trips through the shared parser', () {
      final f = Fishbone(FishboneKind.cbc, {
        'WBC': const FishboneValue('14.2', FishboneFlag.abnormal),
        'Hb': const FishboneValue('7.1', FishboneFlag.critical),
        'Plt': const FishboneValue('210'),
      });
      final back = Fishbone.fromCodeBlock(firstPre(f.toFence()));
      expect(back, isNotNull);
      expect(back!.kind, FishboneKind.cbc);
      expect(back['WBC'], const FishboneValue('14.2', FishboneFlag.abnormal));
      expect(back['Hb'], const FishboneValue('7.1', FishboneFlag.critical));
      expect(back['Hct'], isNull);
      expect(back['Plt'], const FishboneValue('210'));
    });

    test('reads slots in any case and ignores ones it does not know', () {
      final f = Fishbone.parse(
        language: 'fishbone',
        metadata: 'BMP',
        body: 'na: 140\nMg: 0.8\nhco3: 22*\n',
      );
      expect(f, isNotNull);
      expect(f!['Na'], const FishboneValue('140'));
      expect(f['HCO3'], const FishboneValue('22', FishboneFlag.abnormal));
    });
  });

  group('what is not a fishbone stays text', () {
    test('an ordinary code fence', () {
      expect(Fishbone.fromCodeBlock(firstPre('```text\nNa: 138\n```')), isNull);
      expect(Fishbone.fromCodeBlock(firstPre('```\nNa: 138\n```')), isNull);
    });

    test('a fishbone of a kind nobody drew', () {
      expect(
        Fishbone.fromCodeBlock(firstPre('```fishbone lft\nALT: 40\n```')),
        isNull,
      );
    });

    test('a fishbone body with no slot it knows', () {
      expect(
        Fishbone.fromCodeBlock(firstPre('```fishbone bmp\nhello\n```')),
        isNull,
      );
    });
  });

  test('the spoken description names values and flags', () {
    final f = Fishbone(FishboneKind.cbc, {
      'Hb': const FishboneValue('7.1', FishboneFlag.critical),
      'Plt': const FishboneValue('210'),
    });
    expect(f.describe(), 'CBC fishbone: Hb 7.1 critical, Plt 210');
  });
}
