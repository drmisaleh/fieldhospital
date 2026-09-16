import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/isbt128.dart';

// A wrong assumption in here matches the wrong bag, so these are deliberately
// fussy about what is and is not a donation number.

void main() {
  group('the donation number', () {
    test('is read out of a scanned DIN barcode', () {
      final scan = Isbt128.parse('=A999922123456');
      expect(scan, isA<Isbt128Din>());
      final din = scan as Isbt128Din;
      expect(din.din, 'A999922123456');
      expect(din.facility, 'A9999');
      expect(din.year, '22');
      expect(din.serial, '123456');
      expect(din.flags, isNull);
      expect(din.readable, 'A9999 22 123456');
    });

    test('keeps the flag characters separate from the number itself', () {
      final din = Isbt128.parse('=A999922123456F1') as Isbt128Din;
      expect(din.din, 'A999922123456',
          reason: 'the flags are not part of what identifies the donation');
      expect(din.flags, 'F1');
    });

    test('is found inside a compound Data Matrix payload', () {
      final din = Isbt128.parse('=<E001234=A999922123456') as Isbt128Din;
      expect(din.din, 'A999922123456');
    });

    test('is accepted typed, with or without the spaces on the label', () {
      for (final typed in [
        'A999922123456',
        'A9999 22 123456',
        'a9999 22 123456',
        '  A9999  22  123456  ',
      ]) {
        expect(Isbt128.canonical(typed), 'A999922123456', reason: typed);
      }
    });

    test('a scanned and a typed label reach the same stored value', () {
      expect(Isbt128.canonical('=A999922123456'),
          Isbt128.canonical('A9999 22 123456'));
    });
  });

  group('the other barcodes on the label', () {
    test('are named rather than guessed at', () {
      for (final entry in {
        '=%6800': 'the ABO/RhD group barcode',
        '=<E0123400': 'the product code barcode',
        '=>20261231': 'the expiry barcode',
      }.entries) {
        final scan = Isbt128.parse(entry.key);
        expect(scan, isA<Isbt128Other>(), reason: entry.key);
        expect((scan as Isbt128Other).description, entry.value);
      }
    });

    test('are refused with an instruction, not a shrug', () {
      final refusal = Isbt128.refusal('=%6800');
      expect(refusal, contains('ABO/RhD group barcode'));
      expect(refusal, contains('Scan the barcode beside the eye-readable'));
    });

    test('never yield a value to store', () {
      expect(Isbt128.canonical('=%6800'), isNull);
      expect(Isbt128.canonical('=<E0123400'), isNull);
    });

    test('an ISBT structure we do not know is still not a donation number',
        () {
      final scan = Isbt128.parse('=zZ12345');
      expect(scan, isA<Isbt128Other>());
      expect(Isbt128.canonical('=zZ12345'), isNull);
    });
  });

  group('facilities that do not use the standard', () {
    test('a plain number still works, folded for stable matching', () {
      expect(Isbt128.canonical('din-4471'), 'DIN-4471');
      expect(Isbt128.canonical('DIN 4471'), 'DIN4471');
      expect(Isbt128.refusal('DIN-4471'), isNull,
          reason: 'not ISBT 128 is not the same as not a donation number');
    });

    test('an empty scan is refused', () {
      expect(Isbt128.canonical('   '), isNull);
      expect(Isbt128.refusal(''), 'Nothing was scanned.');
    });
  });

  group('what it refuses to be clever about', () {
    test('a DIN-shaped run inside a longer code is not pulled out', () {
      // Trailing characters mean this is some other structure, not a DIN with
      // flags; matching it would be a guess.
      expect(Isbt128.parse('=A999922123456XYZQ'), isA<Isbt128Other>());
    });

    test('a short or malformed DIN is not padded into one', () {
      for (final bad in ['=A99992212345', '=A9999221234567', '=A9999X2123456']) {
        expect(Isbt128.parse(bad), isNot(isA<Isbt128Din>()), reason: bad);
      }
    });

    test('a serial that is not all digits is not a DIN', () {
      expect(Isbt128.parse('=A99992212345X'), isNot(isA<Isbt128Din>()));
    });
  });
}
