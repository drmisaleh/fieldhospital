import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/mci_incident.dart';

void main() {
  group('MciTag normalisation and formatting', () {
    test('a scanned tag and a typed tag are the same tag (whitespace + case)', () {
      expect(MciTag.normalise('mci-007'), equals('MCI-007'));
      expect(MciTag.normalise('  mci-007  '), equals('MCI-007'));
      expect(MciTag.normalise('red   04'), equals('RED 04'));
      expect(MciTag.normalise(''), equals(''));
    });

    test('format pads sequences to at least 3 digits', () {
      expect(MciTag.format('MCI-19SEP-', 1), equals('MCI-19SEP-001'));
      expect(MciTag.format('MCI-19SEP-', 42), equals('MCI-19SEP-042'));
      expect(MciTag.format('MCI-19SEP-', 105), equals('MCI-19SEP-105'));
    });

    test('looksGenerated identifies prefixed auto sequences vs custom tags', () {
      const prefix = 'MCI-19SEP-';
      expect(MciTag.looksGenerated('MCI-19SEP-001', prefix), isTrue);
      expect(MciTag.looksGenerated('mci-19sep-042', prefix), isTrue);
      expect(MciTag.looksGenerated('RED-04', prefix), isFalse);
      expect(MciTag.looksGenerated('MCI-19SEP-TENT-A', prefix), isFalse);
    });
  });
}
