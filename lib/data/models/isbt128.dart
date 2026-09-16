// ISBT 128, the labelling standard the blood bags carry.
//
// Only one part of it matters here: the Donation Identification Number, which
// is what blood_units.donation_number holds. A label carries several
// barcodes - the DIN, the ABO/RhD group, the product code, the expiry - and a
// nurse under pressure will scan whichever one is nearest. Guessing at an
// unrecognised code is how the wrong bag gets matched, so this recognises the
// DIN exactly, names the other barcodes it knows so the scanner can say "that
// is the product code, scan the donation number", and refuses everything else
// rather than falling through to a substring match.
//
// Confidence, stated plainly because a wrong assumption here is a safety
// matter: the DIN structure below (data identifier '=', a 5-character
// facility code, a 2-digit year, a 6-digit serial, and optional flag
// characters) is the part worth relying on. The other data identifiers are
// recognised only well enough to say "that is not the donation number", which
// is a safe thing to be approximately right about. Verify all of it against
// real labels from your supplier before going live.

/// What a scanned barcode turned out to be.
sealed class Isbt128Scan {
  const Isbt128Scan();
}

/// The Donation Identification Number: the one that identifies the bag.
class Isbt128Din extends Isbt128Scan {
  /// The canonical 13-character DIN, without the '=' or any flag characters.
  /// This is what is stored and matched on.
  final String din;

  /// The collecting facility, e.g. 'A9999'.
  final String facility;

  /// Two digits, as printed. Not widened to a full year: the label does not
  /// say which century and neither will this.
  final String year;
  final String serial;

  /// The two optional flag characters, when the label carried them.
  final String? flags;

  const Isbt128Din({
    required this.din,
    required this.facility,
    required this.year,
    required this.serial,
    this.flags,
  });

  /// As printed in the eye-readable line: 'A9999 22 123456'.
  String get readable => '$facility $year $serial';
}

/// An ISBT 128 barcode that is not the DIN. Named where we can name it, so
/// the person scanning is told what they scanned rather than that it failed.
class Isbt128Other extends Isbt128Scan {
  final String dataIdentifier;
  final String description;

  const Isbt128Other(this.dataIdentifier, this.description);
}

/// Not an ISBT 128 structure at all. May still be a plain donation number
/// typed or printed by a facility that does not use the standard.
class Isbt128Unknown extends Isbt128Scan {
  final String value;

  const Isbt128Unknown(this.value);
}

class Isbt128 {
  Isbt128._();

  /// `=` + facility (5) + year (2) + serial (6), then two optional flags.
  /// Anchored on the data identifier so it cannot match part of some other
  /// structure by accident.
  static final RegExp _din =
      RegExp(r'=([A-Z0-9]{5})(\d{2})(\d{6})([A-Z0-9]{2})?(?![A-Z0-9])');

  /// The eye-readable DIN, as typed: the same 13 characters, no identifier,
  /// spaces allowed anywhere.
  static final RegExp _typedDin = RegExp(r'^([A-Z0-9]{5})(\d{2})(\d{6})$');

  /// Data identifiers we can name. Enough to tell someone they scanned the
  /// wrong barcode; not a claim to parse these structures.
  static const Map<String, String> _knownIdentifiers = {
    '=%': 'the ABO/RhD group barcode',
    '=<': 'the product code barcode',
    '=>': 'the expiry barcode',
    '=}': 'a special testing barcode',
  };

  /// What this scan is.
  static Isbt128Scan parse(String raw) {
    final cleaned = raw.trim().toUpperCase();
    if (cleaned.isEmpty) return const Isbt128Unknown('');

    // A compound Data Matrix payload can carry several structures at once, so
    // the DIN is looked for anywhere in it - but only as the whole structure,
    // never as a loose substring.
    final match = _din.firstMatch(cleaned);
    if (match != null) {
      return Isbt128Din(
        din: '${match.group(1)}${match.group(2)}${match.group(3)}',
        facility: match.group(1)!,
        year: match.group(2)!,
        serial: match.group(3)!,
        flags: match.group(4),
      );
    }

    for (final entry in _knownIdentifiers.entries) {
      if (cleaned.startsWith(entry.key)) {
        return Isbt128Other(entry.key, entry.value);
      }
    }
    // Anything else carrying a data identifier is ISBT 128 we do not read.
    if (cleaned.startsWith('=') || cleaned.startsWith('&')) {
      return Isbt128Other(
          cleaned.substring(0, cleaned.length < 2 ? 1 : 2),
          'another barcode on the label');
    }

    // Typed, or a facility that does not use ISBT 128.
    final spaceless = cleaned.replaceAll(RegExp(r'\s+'), '');
    if (_typedDin.hasMatch(spaceless)) {
      final m = _typedDin.firstMatch(spaceless)!;
      return Isbt128Din(
        din: spaceless,
        facility: m.group(1)!,
        year: m.group(2)!,
        serial: m.group(3)!,
      );
    }
    return Isbt128Unknown(spaceless);
  }

  /// The form to store and compare on: the DIN where there is one, otherwise
  /// the input with spaces removed and case folded, so a facility that does
  /// not use ISBT 128 still gets stable matching.
  ///
  /// Returns null when the scan is a barcode that is not a donation number at
  /// all - the caller must say so rather than store it.
  static String? canonical(String raw) => switch (parse(raw)) {
        Isbt128Din(:final din) => din,
        Isbt128Unknown(:final value) => value.isEmpty ? null : value,
        Isbt128Other() => null,
      };

  /// Why this scan is not a donation number, or null when it is one.
  static String? refusal(String raw) => switch (parse(raw)) {
        Isbt128Din() => null,
        Isbt128Other(:final description) =>
          'That is $description, not the donation number. Scan the barcode '
              'beside the eye-readable donation number.',
        Isbt128Unknown(:final value) => value.isEmpty
            ? 'Nothing was scanned.'
            : null, // Not ISBT 128, but may be a plain donation number.
      };

  /// 'A9999 22 123456' for a DIN, else the value as it stands.
  static String readable(String raw) => switch (parse(raw)) {
        Isbt128Din(:final readable) => readable,
        Isbt128Other() => raw.trim(),
        Isbt128Unknown(:final value) => value,
      };
}
