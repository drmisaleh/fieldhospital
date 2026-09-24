/// Matches a drug about to be prescribed or given against the free-text
/// allergy record on the patient.
///
/// The record is what the allergy selector writes: entries separated by
/// commas or semicolons, drawn from its prebuilt list ("Penicillin",
/// "Sulfa / Sulfonamides", "NSAIDs", "Morphine / Opioids") or typed by hand,
/// sometimes with a reaction after it ("Penicillin - anaphylaxis"). Nothing
/// here is a substitute for a coded allergy list; it is the check that stops
/// amoxicillin reaching a patient whose chart says penicillin, which until
/// now nothing did.
///
/// Matching errs towards asking: a documented allergy that is a false alarm
/// costs the prescriber one typed reason, a missed one costs the patient.
abstract final class AllergyCheck {
  /// Drug names that belong to a documented class. An entry mentioning the
  /// key matches any drug whose name contains one of the fragments.
  static const Map<String, List<String>> _families = {
    'penicillin': [
      'penicillin', 'amoxicillin', 'amoxycillin', 'ampicillin', 'amoxiclav',
      'clavulan', 'augmentin', 'piperacillin', 'tazobactam', 'flucloxacillin',
      'cloxacillin', 'dicloxacillin', 'benzathine', 'benzylpenicillin',
      'phenoxymethyl', 'ticarcillin',
    ],
    'cephalosporin': ['cef', 'ceph'],
    'sulfa': [
      'sulfa', 'sulpha', 'cotrimoxazole', 'co-trimoxazole', 'trimoxazole',
      'trimethoprim', 'sulfamethoxazole', 'sulfadiazine', 'silver sulf',
    ],
    'sulphonamide': ['sulfa', 'sulpha', 'trimoxazole', 'trimethoprim'],
    'sulfonamide': ['sulfa', 'sulpha', 'trimoxazole', 'trimethoprim'],
    'fluoroquinolone': ['floxacin'],
    'quinolone': ['floxacin'],
    'tetracycline': ['cycline'],
    'macrolide': ['erythromycin', 'azithromycin', 'clarithromycin'],
    'erythromycin': ['erythromycin', 'azithromycin', 'clarithromycin'],
    'nsaid': [
      'ibuprofen', 'diclofenac', 'ketorolac', 'naproxen', 'indomethacin',
      'indometacin', 'meloxicam', 'piroxicam', 'mefenamic', 'celecoxib',
      'aspirin', 'acetylsalicylic', 'ketoprofen', 'etoricoxib',
    ],
    'aspirin': ['aspirin', 'acetylsalicylic'],
    'opioid': [
      'morphine', 'fentanyl', 'tramadol', 'codeine', 'pethidine', 'meperidine',
      'oxycodone', 'methadone', 'hydromorphone', 'buprenorphine', 'diamorphine',
      'nalbuphine', 'alfentanil', 'remifentanil', 'sufentanil',
    ],
    'opiate': [
      'morphine', 'fentanyl', 'tramadol', 'codeine', 'pethidine', 'meperidine',
      'oxycodone', 'methadone', 'hydromorphone', 'buprenorphine', 'diamorphine',
    ],
    'local anesthetic': [
      'lidocaine', 'lignocaine', 'bupivacaine', 'levobupivacaine', 'ropivacaine',
      'prilocaine', 'mepivacaine',
    ],
    'local anaesthetic': [
      'lidocaine', 'lignocaine', 'bupivacaine', 'levobupivacaine', 'ropivacaine',
      'prilocaine', 'mepivacaine',
    ],
    'lidocaine': ['lidocaine', 'lignocaine'],
    'lignocaine': ['lidocaine', 'lignocaine'],
    'neuromuscular': [
      'rocuronium', 'vecuronium', 'suxamethonium', 'succinylcholine',
      'atracurium', 'cisatracurium', 'pancuronium',
    ],
    'paracetamol': ['paracetamol', 'acetaminophen'],
    'acetaminophen': ['paracetamol', 'acetaminophen'],
    'iodine': ['iodine', 'povidone', 'betadine', 'iohexol', 'iopamidol', 'iodixanol'],
    'betadine': ['iodine', 'povidone', 'betadine'],
    'contrast': ['contrast', 'iohexol', 'iopamidol', 'iodixanol', 'gadolinium'],
    'chlorhexidine': ['chlorhexidine'],
  };

  /// Words in an allergy entry that describe the reaction or the record,
  /// not the substance. Never matched against a drug name.
  static const Set<String> _noise = {
    'allergy', 'allergies', 'allergic', 'reaction', 'rash', 'mild', 'moderate',
    'severe', 'anaphylaxis', 'anaphylactic', 'known', 'unknown', 'drug',
    'drugs', 'nkda', 'none', 'other', 'others', 'tablet', 'tablets',
    'injection', 'oral', 'based', 'vaccine', 'vaccines', 'media', 'material',
    'materials', 'sting', 'stings', 'tape', 'adhesive', 'food', 'foods',
    'with', 'from', 'causes', 'caused', 'gives', 'swelling', 'itching',
    'hives', 'urticaria', 'angioedema', 'nausea', 'vomiting', 'intolerance',
    'sensitivity', 'reported', 'suspected', 'possible', 'childhood',
  };

  /// Entries that say there is nothing to check.
  static bool _isNegative(String entry) {
    final e = entry.toLowerCase();
    return e.contains('nkda') ||
        e.contains('no known') ||
        e.contains('nil known') ||
        e == 'none' ||
        e == 'nil';
  }

  /// The allergy record split into its entries, trimmed, negatives dropped.
  static List<String> entries(String? allergies) {
    if (allergies == null) return const [];
    return allergies
        .split(RegExp(r'[,;\n]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty && !_isNegative(e))
        .toList();
  }

  /// Every allergy entry the drug matches. Empty means nothing on the record
  /// names this drug or a family it belongs to.
  static List<AllergyMatch> check({
    required String? allergies,
    required String medicationName,
    String? genericName,
  }) {
    final names = <String>{
      medicationName.trim().toLowerCase(),
      if (genericName != null && genericName.trim().isNotEmpty)
        genericName.trim().toLowerCase(),
    }..removeWhere((n) => n.isEmpty);
    if (names.isEmpty) return const [];

    final matches = <AllergyMatch>[];
    for (final entry in entries(allergies)) {
      final matchedOn = _matchEntry(entry, names);
      if (matchedOn == null) continue;
      matches.add(AllergyMatch(
        allergy: entry,
        matchedOn: matchedOn,
        documentedAnaphylaxis: entry.toLowerCase().contains('anaphyla'),
      ));
    }
    return matches;
  }

  /// What in [entry] the drug matched, or null.
  static String? _matchEntry(String entry, Set<String> names) {
    final lower = entry.toLowerCase();

    // A family the entry names: "Sulfa / Sulfonamides" catches co-trimoxazole.
    for (final family in _families.entries) {
      if (!lower.contains(family.key)) continue;
      for (final fragment in family.value) {
        if (names.any((n) => n.contains(fragment))) return family.key;
      }
    }

    // The substance itself, by any word of the entry that is not noise:
    // "Amoxicillin", "Vancomycin", "Fluoroquinolones (Ciprofloxacin)".
    final words = lower
        .split(RegExp(r'[^a-z0-9]+'))
        .where((w) => w.length >= 4 && !_noise.contains(w));
    for (final word in words) {
      final stem = _stem(word);
      if (names.any((n) => n.contains(stem))) return word;
    }
    return null;
  }

  /// "cephalosporins" -> "cephalosporin", "opioids" -> "opioid", so a
  /// plural entry still finds the singular in a drug name.
  static String _stem(String word) {
    if (word.endsWith('s') && word.length > 4) return word.substring(0, word.length - 1);
    return word;
  }
}

class AllergyMatch {
  /// The entry on the patient's record, as written.
  final String allergy;

  /// The family or word in that entry the drug matched.
  final String matchedOn;

  /// The entry itself says anaphylaxis.
  final bool documentedAnaphylaxis;

  const AllergyMatch({
    required this.allergy,
    required this.matchedOn,
    required this.documentedAnaphylaxis,
  });

  @override
  String toString() => documentedAnaphylaxis ? '$allergy (ANAPHYLAXIS documented)' : allergy;
}
