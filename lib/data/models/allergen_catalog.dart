// The allergen catalog (docs/allergy-design.md): what an allergy on a
// patient's record can be coded as, how those codes nest, which ones are
// known to cross-react, and which formulary products contain which.
//
// The codes are persisted - on patient allergy rows and in each medication
// order's conflict snapshot - so a code, once seeded, is never renamed.
// Changing one is a data migration.

/// What sort of thing an allergen is. The names are stored in
/// allergens.kind.
enum AllergenKind {
  drugClass('Drug class'),
  drugIngredient('Drug'),
  excipient('Excipient'),
  food('Food'),
  material('Material'),
  environmental('Environmental'),
  other('Other');

  final String displayName;

  const AllergenKind(this.displayName);

  /// A drug, a class of drugs, or something drugs are made up with.
  bool get isDrug => this == drugClass || this == drugIngredient || this == excipient;

  static AllergenKind fromString(String? value) =>
      AllergenKind.values.firstWhere((k) => k.name == value, orElse: () => AllergenKind.other);
}

/// How likely a cross-reaction is. The names are stored in
/// allergen_cross_reactivity.risk.
enum CrossReactivityRisk {
  low('Low'),
  moderate('Moderate'),
  high('High');

  final String displayName;

  const CrossReactivityRisk(this.displayName);

  static CrossReactivityRisk fromString(String? value) =>
      CrossReactivityRisk.values.firstWhere((r) => r.name == value, orElse: () => CrossReactivityRisk.low);
}

/// One entry in the catalog: a drug, a drug class, a food, a material.
class Allergen {
  /// Stable snake_case key, persisted wherever the allergen is referred to.
  final String code;
  final String name;
  final AllergenKind kind;

  /// The class this belongs to: amoxicillin's is penicillins, whose is
  /// beta_lactams. Null at the top of the tree.
  final String? parentCode;

  /// An allergy to one member of this class is taken as an allergy to all
  /// of them (penicillins, NSAIDs). Without it, members only match through
  /// a cross-reactivity rule (cephalosporins).
  final bool classEffect;

  /// Other words for it, lower case: brands, spellings, what patients say.
  final List<String> synonyms;

  final String? snomedCode;
  final bool isActive;
  final int sortOrder;
  final List<Map<String, dynamic>> history;

  const Allergen({
    required this.code,
    required this.name,
    required this.kind,
    this.parentCode,
    this.classEffect = false,
    this.synonyms = const [],
    this.snomedCode,
    this.isActive = true,
    this.sortOrder = 0,
    this.history = const [],
  });

  Map<String, dynamic> toMap() => {
        'code': code,
        'name': name,
        'kind': kind.name,
        'parentCode': parentCode,
        'classEffect': classEffect,
        'synonyms': synonyms,
        'snomedCode': snomedCode,
        'isActive': isActive,
        'sortOrder': sortOrder,
        'history': history,
      };

  factory Allergen.fromMap(Map<String, dynamic> map) => Allergen(
        code: map['code'] as String,
        name: (map['name'] as String?) ?? map['code'] as String,
        kind: AllergenKind.fromString(map['kind']?.toString()),
        parentCode: map['parentCode'] as String?,
        classEffect: map['classEffect'] == true,
        synonyms: [
          for (final s in (map['synonyms'] as List?) ?? const []) s.toString().toLowerCase(),
        ],
        snomedCode: map['snomedCode'] as String?,
        isActive: map['isActive'] != false,
        sortOrder: (map['sortOrder'] as num?)?.toInt() ?? 0,
        history: [
          for (final h in (map['history'] as List?) ?? const [])
            if (h is Map) Map<String, dynamic>.from(h),
        ],
      );

  Allergen copyWith({
    String? name,
    AllergenKind? kind,
    String? parentCode,
    bool clearParent = false,
    bool? classEffect,
    List<String>? synonyms,
    String? snomedCode,
    bool? isActive,
    int? sortOrder,
    List<Map<String, dynamic>>? history,
  }) =>
      Allergen(
        code: code,
        name: name ?? this.name,
        kind: kind ?? this.kind,
        parentCode: clearParent ? null : (parentCode ?? this.parentCode),
        classEffect: classEffect ?? this.classEffect,
        synonyms: synonyms ?? this.synonyms,
        snomedCode: snomedCode ?? this.snomedCode,
        isActive: isActive ?? this.isActive,
        sortOrder: sortOrder ?? this.sortOrder,
        history: history ?? this.history,
      );
}

/// A known cross-reaction: an allergy to anything under [fromCode] puts
/// anything under [toCode] at [risk]. Directional; symmetric ones are
/// stored both ways.
class AllergenCrossReactivity {
  final String fromCode;
  final String toCode;
  final CrossReactivityRisk risk;
  final String note;

  const AllergenCrossReactivity({
    required this.fromCode,
    required this.toCode,
    required this.risk,
    required this.note,
  });

  Map<String, dynamic> toMap() => {
        'fromCode': fromCode,
        'toCode': toCode,
        'risk': risk.name,
        'note': note,
      };

  factory AllergenCrossReactivity.fromMap(Map<String, dynamic> map) => AllergenCrossReactivity(
        fromCode: map['fromCode'] as String,
        toCode: map['toCode'] as String,
        risk: CrossReactivityRisk.fromString(map['risk']?.toString()),
        note: (map['note'] as String?) ?? '',
      );
}

/// The catalog as loaded, with the lookups prescribing and recording need.
/// Pure: built from lists, so the same code runs against the database, the
/// mock and the tests.
class AllergyCatalog {
  final Map<String, Allergen> _byCode;
  final List<AllergenCrossReactivity> crossRules;

  /// Formulary product id -> the allergen codes it contains.
  final Map<String, List<String>> productAllergens;

  AllergyCatalog({
    required Iterable<Allergen> allergens,
    this.crossRules = const [],
    this.productAllergens = const {},
  }) : _byCode = {for (final a in allergens) a.code: a};

  /// The catalog as seeded, before (or without) the database.
  static final AllergyCatalog seeded = AllergyCatalog(
    allergens: kAllergenSeed,
    crossRules: kCrossReactivitySeed,
  );

  Iterable<Allergen> get all => _byCode.values;

  Allergen? byCode(String? code) => code == null ? null : _byCode[code];

  /// [code] then each class above it, nearest first:
  /// amoxicillin, penicillins, beta_lactams. Stops at a cycle.
  List<String> lineage(String code) {
    final out = <String>[];
    String? c = code;
    while (c != null && !out.contains(c)) {
      out.add(c);
      c = _byCode[c]?.parentCode;
    }
    return out;
  }

  /// The classes above [code], nearest first.
  List<String> ancestors(String code) => lineage(code).skip(1).toList();

  List<Allergen> children(String code) =>
      [for (final a in _byCode.values) if (a.parentCode == code) a]..sort(_bySort);

  static int _bySort(Allergen a, Allergen b) {
    final s = a.sortOrder.compareTo(b.sortOrder);
    return s != 0 ? s : a.name.compareTo(b.name);
  }

  /// The words that name [a]: its name, its code spelled out, its synonyms.
  static Iterable<String> termsOf(Allergen a) sync* {
    yield a.name.toLowerCase();
    yield a.code.replaceAll('_', ' ');
    yield* a.synonyms;
  }

  List<(RegExp, String)>? _patterns;

  List<(RegExp, String)> get _termPatterns => _patterns ??= [
        for (final a in _byCode.values)
          if (a.isActive)
            for (final t in termsOf(a).toSet())
              if (t.trim().length >= 3)
                (
                  RegExp(
                    r'(?<![a-z0-9])' + RegExp.escape(t.trim()) + r'(?:s|es)?(?![a-z0-9])',
                  ),
                  a.code,
                ),
      ];

  /// Every allergen [text] names, by name or synonym, as whole words:
  /// "Augmentin" is amoxicillin and clavulanic acid; "Sulfa" is the
  /// sulfonamide antibiotics.
  ///
  /// With [collapse], a code whose class is also named is dropped:
  /// "Fluoroquinolones (Ciprofloxacin)" is the class, which is what a
  /// record meant by it.
  Set<String> resolveCodes(String? text, {bool collapse = true}) {
    if (text == null || text.trim().isEmpty) return const {};
    final lower = text.toLowerCase();
    final found = <String>{
      for (final (pattern, code) in _termPatterns)
        if (pattern.hasMatch(lower)) code,
    };
    if (!collapse || found.length < 2) return found;
    return {
      for (final c in found)
        if (!ancestors(c).any(found.contains)) c,
    };
  }

  /// The allergen codes of a drug: the formulary product's tags when it has
  /// any, else whatever its names resolve to.
  Set<String> codesForDrug({String? drugProductId, required Iterable<String?> names}) {
    final tagged = drugProductId == null ? null : productAllergens[drugProductId];
    if (tagged != null && tagged.isNotEmpty) return tagged.toSet();
    return {
      for (final n in names) ...resolveCodes(n, collapse: false),
    };
  }

  /// Catalog entries for a search box: name or synonym starting with, then
  /// containing, [query].
  List<Allergen> search(String query, {int limit = 20}) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final starts = <Allergen>[];
    final contains = <Allergen>[];
    for (final a in _byCode.values) {
      if (!a.isActive) continue;
      final terms = termsOf(a).toList();
      if (terms.any((t) => t.startsWith(q) || t.split(RegExp(r'[\s\-/]')).any((w) => w.startsWith(q)))) {
        starts.add(a);
      } else if (terms.any((t) => t.contains(q))) {
        contains.add(a);
      }
    }
    starts.sort(_bySort);
    contains.sort(_bySort);
    return [...starts, ...contains].take(limit).toList();
  }

  /// A readable path for [code]: "Amoxicillin (Penicillins)".
  String describe(String code) {
    final a = _byCode[code];
    if (a == null) return code;
    final parent = _byCode[a.parentCode];
    return parent == null ? a.name : '${a.name} (${parent.name})';
  }
}

// -----------------------------------------------------------------------------
// The seed. supabase/migrations/20260927200000_allergen_catalog_and_formulary_
// allergens.sql inserts exactly this; test/allergen_catalog_parity_test.dart
// holds the two together. Parents come before their children.
// -----------------------------------------------------------------------------

const _dc = AllergenKind.drugClass;
const _di = AllergenKind.drugIngredient;

const List<Allergen> kAllergenSeed = [
  // Beta-lactams
  Allergen(code: 'beta_lactams', name: 'Beta-lactam antibiotics', kind: _dc, synonyms: ['beta-lactam', 'beta lactam', 'betalactam'], sortOrder: 100),
  Allergen(code: 'penicillins', name: 'Penicillins', kind: _dc, parentCode: 'beta_lactams', classEffect: true, synonyms: ['penicillin', 'pcn'], sortOrder: 110),
  Allergen(code: 'benzylpenicillin', name: 'Benzylpenicillin', kind: _di, parentCode: 'penicillins', synonyms: ['penicillin g', 'pen g', 'crystapen'], sortOrder: 111),
  Allergen(code: 'phenoxymethylpenicillin', name: 'Phenoxymethylpenicillin', kind: _di, parentCode: 'penicillins', synonyms: ['penicillin v', 'pen v'], sortOrder: 112),
  Allergen(code: 'benzathine_benzylpenicillin', name: 'Benzathine benzylpenicillin', kind: _di, parentCode: 'penicillins', synonyms: ['benzathine penicillin', 'bicillin', 'extencilline'], sortOrder: 113),
  Allergen(code: 'ampicillin', name: 'Ampicillin', kind: _di, parentCode: 'penicillins', sortOrder: 114),
  Allergen(code: 'amoxicillin', name: 'Amoxicillin', kind: _di, parentCode: 'penicillins', synonyms: ['amoxycillin', 'amoxil', 'augmentin', 'co-amoxiclav', 'coamoxiclav', 'amoxiclav'], sortOrder: 115),
  Allergen(code: 'cloxacillin', name: 'Cloxacillin', kind: _di, parentCode: 'penicillins', sortOrder: 116),
  Allergen(code: 'flucloxacillin', name: 'Flucloxacillin', kind: _di, parentCode: 'penicillins', synonyms: ['floxapen'], sortOrder: 117),
  Allergen(code: 'piperacillin', name: 'Piperacillin', kind: _di, parentCode: 'penicillins', synonyms: ['piperacillin-tazobactam', 'pip-tazo', 'tazocin'], sortOrder: 118),
  Allergen(code: 'cephalosporins', name: 'Cephalosporins', kind: _dc, parentCode: 'beta_lactams', synonyms: ['cephalosporin'], sortOrder: 130),
  Allergen(code: 'cefazolin', name: 'Cefazolin', kind: _di, parentCode: 'cephalosporins', synonyms: ['cephazolin', 'ancef'], sortOrder: 131),
  Allergen(code: 'cefalexin', name: 'Cefalexin', kind: _di, parentCode: 'cephalosporins', synonyms: ['cephalexin', 'keflex'], sortOrder: 132),
  Allergen(code: 'cefuroxime', name: 'Cefuroxime', kind: _di, parentCode: 'cephalosporins', synonyms: ['zinnat'], sortOrder: 133),
  Allergen(code: 'ceftriaxone', name: 'Ceftriaxone', kind: _di, parentCode: 'cephalosporins', synonyms: ['rocephin'], sortOrder: 134),
  Allergen(code: 'ceftazidime', name: 'Ceftazidime', kind: _di, parentCode: 'cephalosporins', synonyms: ['fortum'], sortOrder: 135),
  Allergen(code: 'cefixime', name: 'Cefixime', kind: _di, parentCode: 'cephalosporins', sortOrder: 136),
  Allergen(code: 'carbapenems', name: 'Carbapenems', kind: _dc, parentCode: 'beta_lactams', synonyms: ['carbapenem'], sortOrder: 140),
  Allergen(code: 'meropenem', name: 'Meropenem', kind: _di, parentCode: 'carbapenems', sortOrder: 141),
  Allergen(code: 'imipenem', name: 'Imipenem', kind: _di, parentCode: 'carbapenems', synonyms: ['imipenem-cilastatin'], sortOrder: 142),
  Allergen(code: 'monobactams', name: 'Monobactams', kind: _dc, parentCode: 'beta_lactams', synonyms: ['monobactam'], sortOrder: 145),
  Allergen(code: 'aztreonam', name: 'Aztreonam', kind: _di, parentCode: 'monobactams', sortOrder: 146),
  Allergen(code: 'clavulanic_acid', name: 'Clavulanic acid', kind: _di, parentCode: 'beta_lactams', synonyms: ['clavulanate', 'augmentin', 'co-amoxiclav', 'coamoxiclav', 'amoxiclav'], sortOrder: 150),
  // Other antibiotics
  Allergen(code: 'aminoglycosides', name: 'Aminoglycosides', kind: _dc, classEffect: true, synonyms: ['aminoglycoside'], sortOrder: 200),
  Allergen(code: 'gentamicin', name: 'Gentamicin', kind: _di, parentCode: 'aminoglycosides', synonyms: ['garamycin'], sortOrder: 201),
  Allergen(code: 'amikacin', name: 'Amikacin', kind: _di, parentCode: 'aminoglycosides', sortOrder: 202),
  Allergen(code: 'nitroimidazoles', name: 'Nitroimidazoles', kind: _dc, classEffect: true, synonyms: ['nitroimidazole'], sortOrder: 210),
  Allergen(code: 'metronidazole', name: 'Metronidazole', kind: _di, parentCode: 'nitroimidazoles', synonyms: ['flagyl'], sortOrder: 211),
  Allergen(code: 'tinidazole', name: 'Tinidazole', kind: _di, parentCode: 'nitroimidazoles', sortOrder: 212),
  Allergen(code: 'fluoroquinolones', name: 'Fluoroquinolones', kind: _dc, classEffect: true, synonyms: ['fluoroquinolone', 'quinolone'], sortOrder: 220),
  Allergen(code: 'ciprofloxacin', name: 'Ciprofloxacin', kind: _di, parentCode: 'fluoroquinolones', synonyms: ['cipro', 'ciproxin'], sortOrder: 221),
  Allergen(code: 'levofloxacin', name: 'Levofloxacin', kind: _di, parentCode: 'fluoroquinolones', sortOrder: 222),
  Allergen(code: 'moxifloxacin', name: 'Moxifloxacin', kind: _di, parentCode: 'fluoroquinolones', sortOrder: 223),
  Allergen(code: 'tetracyclines', name: 'Tetracyclines', kind: _dc, classEffect: true, sortOrder: 230),
  Allergen(code: 'doxycycline', name: 'Doxycycline', kind: _di, parentCode: 'tetracyclines', sortOrder: 231),
  Allergen(code: 'tetracycline', name: 'Tetracycline', kind: _di, parentCode: 'tetracyclines', sortOrder: 232),
  Allergen(code: 'macrolides', name: 'Macrolides', kind: _dc, classEffect: true, synonyms: ['macrolide'], sortOrder: 240),
  Allergen(code: 'erythromycin', name: 'Erythromycin', kind: _di, parentCode: 'macrolides', sortOrder: 241),
  Allergen(code: 'azithromycin', name: 'Azithromycin', kind: _di, parentCode: 'macrolides', synonyms: ['zithromax'], sortOrder: 242),
  Allergen(code: 'clarithromycin', name: 'Clarithromycin', kind: _di, parentCode: 'macrolides', sortOrder: 243),
  Allergen(code: 'sulfonamide_antibiotics', name: 'Sulfonamide antibiotics', kind: _dc, classEffect: true, synonyms: ['sulfa', 'sulpha', 'sulfonamide', 'sulphonamide', 'sulfa drug', 'sulpha drug'], sortOrder: 250),
  Allergen(code: 'sulfamethoxazole', name: 'Sulfamethoxazole', kind: _di, parentCode: 'sulfonamide_antibiotics', synonyms: ['sulphamethoxazole', 'co-trimoxazole', 'cotrimoxazole', 'bactrim', 'septrin'], sortOrder: 251),
  Allergen(code: 'sulfadiazine', name: 'Sulfadiazine', kind: _di, parentCode: 'sulfonamide_antibiotics', synonyms: ['sulphadiazine'], sortOrder: 252),
  Allergen(code: 'silver_sulfadiazine', name: 'Silver sulfadiazine', kind: _di, parentCode: 'sulfonamide_antibiotics', synonyms: ['silver sulphadiazine', 'flamazine', 'silvadene'], sortOrder: 253),
  Allergen(code: 'trimethoprim', name: 'Trimethoprim', kind: _di, synonyms: ['co-trimoxazole', 'cotrimoxazole', 'bactrim', 'septrin'], sortOrder: 260),
  Allergen(code: 'vancomycin', name: 'Vancomycin', kind: _di, sortOrder: 270),
  Allergen(code: 'clindamycin', name: 'Clindamycin', kind: _di, synonyms: ['dalacin'], sortOrder: 275),
  // Analgesics and anti-inflammatories
  Allergen(code: 'nsaids', name: 'NSAIDs', kind: _dc, classEffect: true, synonyms: ['nsaid', 'non-steroidal anti-inflammatory', 'anti-inflammatory', 'anti-inflammatories'], sortOrder: 300),
  Allergen(code: 'ibuprofen', name: 'Ibuprofen', kind: _di, parentCode: 'nsaids', synonyms: ['brufen', 'advil', 'nurofen'], sortOrder: 301),
  Allergen(code: 'diclofenac', name: 'Diclofenac', kind: _di, parentCode: 'nsaids', synonyms: ['voltaren', 'voltarol'], sortOrder: 302),
  Allergen(code: 'ketorolac', name: 'Ketorolac', kind: _di, parentCode: 'nsaids', synonyms: ['toradol'], sortOrder: 303),
  Allergen(code: 'naproxen', name: 'Naproxen', kind: _di, parentCode: 'nsaids', sortOrder: 304),
  Allergen(code: 'indometacin', name: 'Indometacin', kind: _di, parentCode: 'nsaids', synonyms: ['indomethacin'], sortOrder: 305),
  Allergen(code: 'mefenamic_acid', name: 'Mefenamic acid', kind: _di, parentCode: 'nsaids', synonyms: ['ponstan'], sortOrder: 306),
  Allergen(code: 'acetylsalicylic_acid', name: 'Acetylsalicylic acid (aspirin)', kind: _di, parentCode: 'nsaids', synonyms: ['aspirin', 'asa'], sortOrder: 307),
  Allergen(code: 'coxibs', name: 'COX-2 inhibitors', kind: _dc, synonyms: ['coxib', 'cox-2 inhibitor', 'cox2 inhibitor'], sortOrder: 320),
  Allergen(code: 'celecoxib', name: 'Celecoxib', kind: _di, parentCode: 'coxibs', synonyms: ['celebrex'], sortOrder: 321),
  Allergen(code: 'etoricoxib', name: 'Etoricoxib', kind: _di, parentCode: 'coxibs', sortOrder: 322),
  Allergen(code: 'pyrazolones', name: 'Pyrazolones', kind: _dc, sortOrder: 330),
  Allergen(code: 'metamizole', name: 'Metamizole', kind: _di, parentCode: 'pyrazolones', synonyms: ['dipyrone', 'novalgin', 'analgin'], sortOrder: 331),
  Allergen(code: 'paracetamol', name: 'Paracetamol', kind: _di, synonyms: ['acetaminophen', 'panadol', 'tylenol', 'apap'], sortOrder: 340),
  // Opioids
  Allergen(code: 'opioids', name: 'Opioids', kind: _dc, synonyms: ['opioid', 'opiate', 'narcotic'], sortOrder: 400),
  Allergen(code: 'opioids_morphinan', name: 'Morphine-type opioids', kind: _dc, parentCode: 'opioids', classEffect: true, sortOrder: 410),
  Allergen(code: 'morphine', name: 'Morphine', kind: _di, parentCode: 'opioids_morphinan', sortOrder: 411),
  Allergen(code: 'codeine', name: 'Codeine', kind: _di, parentCode: 'opioids_morphinan', sortOrder: 412),
  Allergen(code: 'hydromorphone', name: 'Hydromorphone', kind: _di, parentCode: 'opioids_morphinan', sortOrder: 413),
  Allergen(code: 'oxycodone', name: 'Oxycodone', kind: _di, parentCode: 'opioids_morphinan', sortOrder: 414),
  Allergen(code: 'diamorphine', name: 'Diamorphine', kind: _di, parentCode: 'opioids_morphinan', sortOrder: 415),
  Allergen(code: 'opioids_phenylpiperidine', name: 'Fentanyl and pethidine-type opioids', kind: _dc, parentCode: 'opioids', sortOrder: 420),
  Allergen(code: 'fentanyl', name: 'Fentanyl', kind: _di, parentCode: 'opioids_phenylpiperidine', sortOrder: 421),
  Allergen(code: 'pethidine', name: 'Pethidine', kind: _di, parentCode: 'opioids_phenylpiperidine', synonyms: ['meperidine', 'demerol'], sortOrder: 422),
  Allergen(code: 'remifentanil', name: 'Remifentanil', kind: _di, parentCode: 'opioids_phenylpiperidine', sortOrder: 423),
  Allergen(code: 'tramadol', name: 'Tramadol', kind: _di, parentCode: 'opioids', synonyms: ['tramal'], sortOrder: 430),
  Allergen(code: 'methadone', name: 'Methadone', kind: _di, parentCode: 'opioids', sortOrder: 431),
  Allergen(code: 'buprenorphine', name: 'Buprenorphine', kind: _di, parentCode: 'opioids', sortOrder: 432),
  Allergen(code: 'nalbuphine', name: 'Nalbuphine', kind: _di, parentCode: 'opioids', sortOrder: 433),
  // Anaesthesia
  Allergen(code: 'local_anaesthetics', name: 'Local anaesthetics', kind: _dc, synonyms: ['local anaesthetic', 'local anesthetic'], sortOrder: 500),
  Allergen(code: 'local_anaesthetics_amide', name: 'Amide local anaesthetics', kind: _dc, parentCode: 'local_anaesthetics', synonyms: ['amide local anaesthetic', 'amide local anesthetic'], sortOrder: 510),
  Allergen(code: 'lidocaine', name: 'Lidocaine', kind: _di, parentCode: 'local_anaesthetics_amide', synonyms: ['lignocaine', 'xylocaine'], sortOrder: 511),
  Allergen(code: 'bupivacaine', name: 'Bupivacaine', kind: _di, parentCode: 'local_anaesthetics_amide', synonyms: ['marcaine'], sortOrder: 512),
  Allergen(code: 'levobupivacaine', name: 'Levobupivacaine', kind: _di, parentCode: 'local_anaesthetics_amide', synonyms: ['chirocaine'], sortOrder: 513),
  Allergen(code: 'ropivacaine', name: 'Ropivacaine', kind: _di, parentCode: 'local_anaesthetics_amide', synonyms: ['naropin'], sortOrder: 514),
  Allergen(code: 'prilocaine', name: 'Prilocaine', kind: _di, parentCode: 'local_anaesthetics_amide', sortOrder: 515),
  Allergen(code: 'local_anaesthetics_ester', name: 'Ester local anaesthetics', kind: _dc, parentCode: 'local_anaesthetics', classEffect: true, synonyms: ['ester local anaesthetic', 'ester local anesthetic'], sortOrder: 520),
  Allergen(code: 'procaine', name: 'Procaine', kind: _di, parentCode: 'local_anaesthetics_ester', sortOrder: 521),
  Allergen(code: 'tetracaine', name: 'Tetracaine', kind: _di, parentCode: 'local_anaesthetics_ester', synonyms: ['amethocaine'], sortOrder: 522),
  Allergen(code: 'benzocaine', name: 'Benzocaine', kind: _di, parentCode: 'local_anaesthetics_ester', sortOrder: 523),
  Allergen(code: 'neuromuscular_blockers', name: 'Neuromuscular blockers', kind: _dc, classEffect: true, synonyms: ['neuromuscular blocker', 'neuromuscular blocking', 'muscle relaxant', 'nmba', 'paralytic'], sortOrder: 600),
  Allergen(code: 'suxamethonium', name: 'Suxamethonium', kind: _di, parentCode: 'neuromuscular_blockers', synonyms: ['succinylcholine', 'scoline', 'sux'], sortOrder: 601),
  Allergen(code: 'rocuronium', name: 'Rocuronium', kind: _di, parentCode: 'neuromuscular_blockers', synonyms: ['esmeron'], sortOrder: 602),
  Allergen(code: 'vecuronium', name: 'Vecuronium', kind: _di, parentCode: 'neuromuscular_blockers', sortOrder: 603),
  Allergen(code: 'atracurium', name: 'Atracurium', kind: _di, parentCode: 'neuromuscular_blockers', sortOrder: 604),
  Allergen(code: 'cisatracurium', name: 'Cisatracurium', kind: _di, parentCode: 'neuromuscular_blockers', synonyms: ['nimbex'], sortOrder: 605),
  Allergen(code: 'general_anaesthetics', name: 'IV anaesthetic agents', kind: _dc, sortOrder: 620),
  Allergen(code: 'propofol', name: 'Propofol', kind: _di, parentCode: 'general_anaesthetics', synonyms: ['diprivan'], sortOrder: 621),
  Allergen(code: 'ketamine', name: 'Ketamine', kind: _di, parentCode: 'general_anaesthetics', synonyms: ['ketalar'], sortOrder: 622),
  Allergen(code: 'thiopental', name: 'Thiopental', kind: _di, parentCode: 'general_anaesthetics', synonyms: ['thiopentone', 'pentothal'], sortOrder: 623),
  Allergen(code: 'etomidate', name: 'Etomidate', kind: _di, parentCode: 'general_anaesthetics', sortOrder: 624),
  // Other drugs
  Allergen(code: 'benzodiazepines', name: 'Benzodiazepines', kind: _dc, classEffect: true, synonyms: ['benzodiazepine', 'benzo'], sortOrder: 700),
  Allergen(code: 'diazepam', name: 'Diazepam', kind: _di, parentCode: 'benzodiazepines', synonyms: ['valium'], sortOrder: 701),
  Allergen(code: 'midazolam', name: 'Midazolam', kind: _di, parentCode: 'benzodiazepines', synonyms: ['hypnovel', 'dormicum'], sortOrder: 702),
  Allergen(code: 'lorazepam', name: 'Lorazepam', kind: _di, parentCode: 'benzodiazepines', synonyms: ['ativan'], sortOrder: 703),
  Allergen(code: 'proton_pump_inhibitors', name: 'Proton pump inhibitors', kind: _dc, classEffect: true, synonyms: ['proton pump inhibitor', 'ppi'], sortOrder: 720),
  Allergen(code: 'omeprazole', name: 'Omeprazole', kind: _di, parentCode: 'proton_pump_inhibitors', synonyms: ['losec'], sortOrder: 721),
  Allergen(code: 'pantoprazole', name: 'Pantoprazole', kind: _di, parentCode: 'proton_pump_inhibitors', sortOrder: 722),
  Allergen(code: 'esomeprazole', name: 'Esomeprazole', kind: _di, parentCode: 'proton_pump_inhibitors', synonyms: ['nexium'], sortOrder: 723),
  Allergen(code: 'ondansetron', name: 'Ondansetron', kind: _di, synonyms: ['zofran'], sortOrder: 730),
  Allergen(code: 'metoclopramide', name: 'Metoclopramide', kind: _di, synonyms: ['maxolon', 'plasil', 'reglan'], sortOrder: 735),
  Allergen(code: 'heparins', name: 'Heparins', kind: _dc, classEffect: true, synonyms: ['low molecular weight heparin', 'lmwh'], sortOrder: 800),
  Allergen(code: 'heparin', name: 'Heparin (unfractionated)', kind: _di, parentCode: 'heparins', synonyms: ['unfractionated heparin', 'ufh'], sortOrder: 801),
  Allergen(code: 'enoxaparin', name: 'Enoxaparin', kind: _di, parentCode: 'heparins', synonyms: ['clexane', 'lovenox'], sortOrder: 802),
  Allergen(code: 'tranexamic_acid', name: 'Tranexamic acid', kind: _di, synonyms: ['txa', 'cyklokapron', 'exacyl'], sortOrder: 810),
  Allergen(code: 'corticosteroids', name: 'Corticosteroids', kind: _dc, synonyms: ['corticosteroid', 'steroid'], sortOrder: 820),
  Allergen(code: 'dexamethasone', name: 'Dexamethasone', kind: _di, parentCode: 'corticosteroids', synonyms: ['decadron'], sortOrder: 821),
  Allergen(code: 'hydrocortisone', name: 'Hydrocortisone', kind: _di, parentCode: 'corticosteroids', synonyms: ['solu-cortef'], sortOrder: 822),
  Allergen(code: 'prednisolone', name: 'Prednisolone', kind: _di, parentCode: 'corticosteroids', sortOrder: 823),
  Allergen(code: 'methylprednisolone', name: 'Methylprednisolone', kind: _di, parentCode: 'corticosteroids', synonyms: ['solu-medrol'], sortOrder: 824),
  Allergen(code: 'sulfonamide_non_antibiotics', name: 'Non-antibiotic sulfonamides', kind: _dc, sortOrder: 830),
  Allergen(code: 'furosemide', name: 'Furosemide', kind: _di, parentCode: 'sulfonamide_non_antibiotics', synonyms: ['frusemide', 'lasix'], sortOrder: 831),
  Allergen(code: 'insulins', name: 'Insulins', kind: _dc, synonyms: ['insulin'], sortOrder: 840),
  Allergen(code: 'insulin_human', name: 'Insulin (human soluble)', kind: _di, parentCode: 'insulins', synonyms: ['soluble insulin', 'actrapid', 'regular insulin'], sortOrder: 841),
  Allergen(code: 'oxytocin', name: 'Oxytocin', kind: _di, synonyms: ['syntocinon', 'pitocin'], sortOrder: 850),
  Allergen(code: 'atropine', name: 'Atropine', kind: _di, sortOrder: 860),
  Allergen(code: 'adrenaline', name: 'Adrenaline', kind: _di, synonyms: ['epinephrine', 'epipen'], sortOrder: 861),
  Allergen(code: 'noradrenaline', name: 'Noradrenaline', kind: _di, synonyms: ['norepinephrine', 'levophed'], sortOrder: 862),
  Allergen(code: 'salbutamol', name: 'Salbutamol', kind: _di, synonyms: ['albuterol', 'ventolin'], sortOrder: 870),
  Allergen(code: 'potassium_chloride', name: 'Potassium chloride', kind: _di, synonyms: ['kcl'], sortOrder: 880),
  Allergen(code: 'magnesium_sulfate', name: 'Magnesium sulfate', kind: _di, synonyms: ['magnesium sulphate', 'mgso4'], sortOrder: 881),
  Allergen(code: 'calcium_gluconate', name: 'Calcium gluconate', kind: _di, sortOrder: 882),
  Allergen(code: 'tetanus_immunoglobulin', name: 'Tetanus immunoglobulin', kind: _di, synonyms: ['anti-tetanus immunoglobulin', 'tig'], sortOrder: 890),
  Allergen(code: 'vaccines', name: 'Vaccines', kind: _dc, synonyms: ['vaccine'], sortOrder: 895),
  Allergen(code: 'tetanus_toxoid', name: 'Tetanus toxoid vaccine', kind: _di, parentCode: 'vaccines', synonyms: ['tetanus toxoid', 'tetanus vaccine', 'td vaccine', 'tt vaccine'], sortOrder: 896),
  Allergen(code: 'iodinated_contrast', name: 'Iodinated contrast media', kind: _dc, synonyms: ['contrast', 'iv contrast', 'contrast media', 'contrast dye', 'radiocontrast', 'iodinated contrast'], sortOrder: 900),
  Allergen(code: 'gadolinium', name: 'Gadolinium contrast', kind: _di, synonyms: ['gadolinium'], sortOrder: 901),
  Allergen(code: 'antiseptics', name: 'Antiseptics', kind: _dc, sortOrder: 910),
  Allergen(code: 'chlorhexidine', name: 'Chlorhexidine', kind: _di, parentCode: 'antiseptics', synonyms: ['hibiscrub', 'hibitane', 'chg'], sortOrder: 911),
  Allergen(code: 'povidone_iodine', name: 'Povidone-iodine', kind: _di, parentCode: 'antiseptics', synonyms: ['betadine', 'iodine', 'povidone'], sortOrder: 912),
  // Excipients
  Allergen(code: 'sulfites', name: 'Sulfites', kind: AllergenKind.excipient, synonyms: ['sulphites', 'sulfite', 'sulphite', 'metabisulfite', 'metabisulphite'], sortOrder: 1000),
  Allergen(code: 'polyethylene_glycol', name: 'Polyethylene glycol (PEG)', kind: AllergenKind.excipient, synonyms: ['peg', 'macrogol'], sortOrder: 1001),
  Allergen(code: 'gelatin', name: 'Gelatin', kind: AllergenKind.excipient, synonyms: ['gelatine', 'gelofusine', 'haemaccel'], sortOrder: 1002),
  // Foods
  Allergen(code: 'peanut', name: 'Peanut', kind: AllergenKind.food, synonyms: ['groundnut'], sortOrder: 1100),
  Allergen(code: 'tree_nuts', name: 'Tree nuts', kind: AllergenKind.food, synonyms: ['nut', 'almond', 'cashew', 'walnut', 'hazelnut', 'pistachio'], sortOrder: 1101),
  Allergen(code: 'crustacean_shellfish', name: 'Shellfish (crustacean)', kind: AllergenKind.food, synonyms: ['shellfish', 'shrimp', 'prawn', 'crab', 'lobster'], sortOrder: 1102),
  Allergen(code: 'fish', name: 'Fish', kind: AllergenKind.food, sortOrder: 1103),
  Allergen(code: 'egg', name: 'Egg', kind: AllergenKind.food, sortOrder: 1104),
  Allergen(code: 'milk', name: 'Milk', kind: AllergenKind.food, synonyms: ['dairy', 'cow milk'], sortOrder: 1105),
  Allergen(code: 'soy', name: 'Soy', kind: AllergenKind.food, synonyms: ['soya', 'soybean'], sortOrder: 1106),
  Allergen(code: 'wheat', name: 'Wheat', kind: AllergenKind.food, synonyms: ['gluten'], sortOrder: 1107),
  Allergen(code: 'sesame', name: 'Sesame', kind: AllergenKind.food, sortOrder: 1108),
  // Materials
  Allergen(code: 'latex', name: 'Latex (natural rubber)', kind: AllergenKind.material, synonyms: ['natural rubber', 'rubber'], sortOrder: 1200),
  Allergen(code: 'adhesive_tape', name: 'Adhesive tape and plasters', kind: AllergenKind.material, synonyms: ['adhesive', 'tape', 'plaster', 'elastoplast', 'micropore'], sortOrder: 1201),
  Allergen(code: 'nickel', name: 'Nickel', kind: AllergenKind.material, sortOrder: 1202),
  // Environmental
  Allergen(code: 'pollen', name: 'Pollen', kind: AllergenKind.environmental, synonyms: ['hay fever', 'hayfever', 'grass pollen'], sortOrder: 1300),
  Allergen(code: 'dust_mite', name: 'House dust mite', kind: AllergenKind.environmental, synonyms: ['dust mite', 'house dust', 'dust'], sortOrder: 1301),
  Allergen(code: 'insect_venom', name: 'Insect stings (bee, wasp)', kind: AllergenKind.environmental, synonyms: ['bee', 'wasp', 'bee sting', 'wasp sting', 'insect sting', 'hymenoptera'], sortOrder: 1302),
  Allergen(code: 'animal_dander', name: 'Animal dander', kind: AllergenKind.environmental, synonyms: ['dander', 'cat', 'dog'], sortOrder: 1303),
  Allergen(code: 'mould', name: 'Mould', kind: AllergenKind.environmental, synonyms: ['mold', 'mildew'], sortOrder: 1304),
];

/// Cross-reactions worth a warning. Deliberately absent, because the
/// evidence is against them and a warning that is always wrong teaches
/// people to override warnings: sulfonamide antibiotics to non-antibiotic
/// sulfonamides (furosemide), shellfish to iodinated contrast, and egg or
/// soy to propofol.
const List<AllergenCrossReactivity> kCrossReactivitySeed = [
  AllergenCrossReactivity(fromCode: 'penicillins', toCode: 'cephalosporins', risk: CrossReactivityRisk.low, note: 'Cross-reactivity is about 1 to 2 percent, mostly through shared side chains.'),
  AllergenCrossReactivity(fromCode: 'cephalosporins', toCode: 'penicillins', risk: CrossReactivityRisk.low, note: 'Cross-reactivity is about 1 to 2 percent, mostly through shared side chains.'),
  AllergenCrossReactivity(fromCode: 'amoxicillin', toCode: 'cefalexin', risk: CrossReactivityRisk.moderate, note: 'Amoxicillin and cefalexin share an identical R1 side chain.'),
  AllergenCrossReactivity(fromCode: 'ampicillin', toCode: 'cefalexin', risk: CrossReactivityRisk.moderate, note: 'Ampicillin and cefalexin share an identical R1 side chain.'),
  AllergenCrossReactivity(fromCode: 'penicillins', toCode: 'carbapenems', risk: CrossReactivityRisk.low, note: 'Cross-reactivity with carbapenems is under 1 percent.'),
  AllergenCrossReactivity(fromCode: 'cephalosporins', toCode: 'carbapenems', risk: CrossReactivityRisk.low, note: 'Cross-reactivity with carbapenems is under 1 percent.'),
  AllergenCrossReactivity(fromCode: 'cephalosporins', toCode: 'cephalosporins', risk: CrossReactivityRisk.low, note: 'Cephalosporins cross-react mainly when they share a side chain.'),
  AllergenCrossReactivity(fromCode: 'ceftazidime', toCode: 'aztreonam', risk: CrossReactivityRisk.moderate, note: 'Ceftazidime and aztreonam share an identical R1 side chain.'),
  AllergenCrossReactivity(fromCode: 'aztreonam', toCode: 'ceftazidime', risk: CrossReactivityRisk.moderate, note: 'Ceftazidime and aztreonam share an identical R1 side chain.'),
  AllergenCrossReactivity(fromCode: 'nsaids', toCode: 'coxibs', risk: CrossReactivityRisk.low, note: 'COX-2 inhibitors are usually tolerated in NSAID hypersensitivity, but not always.'),
  AllergenCrossReactivity(fromCode: 'nsaids', toCode: 'pyrazolones', risk: CrossReactivityRisk.moderate, note: 'Metamizole commonly cross-reacts in NSAID hypersensitivity.'),
  AllergenCrossReactivity(fromCode: 'opioids', toCode: 'opioids', risk: CrossReactivityRisk.low, note: 'True allergy across opioid groups is uncommon; many reactions are histamine release.'),
  AllergenCrossReactivity(fromCode: 'local_anaesthetics_amide', toCode: 'local_anaesthetics_amide', risk: CrossReactivityRisk.low, note: 'Cross-reactivity between amide local anaesthetics is rare.'),
  AllergenCrossReactivity(fromCode: 'corticosteroids', toCode: 'corticosteroids', risk: CrossReactivityRisk.low, note: 'Cross-reactivity between corticosteroids is uncommon.'),
];

/// The seeded formulary's allergen tags, by lower-case generic name. Every
/// product in 20260911234000's seed is here. Adrenaline and noradrenaline
/// are not tagged with sulfites although ampoules often carry
/// metabisulfite: sulfite sensitivity is no reason to withhold adrenaline in
/// anaphylaxis, and a warning there is one nobody should have to override.
const Map<String, List<String>> kFormularyAllergenSeed = {
  'ceftriaxone': ['ceftriaxone'],
  'cefazolin': ['cefazolin'],
  'ampicillin': ['ampicillin'],
  'benzylpenicillin': ['benzylpenicillin'],
  'cloxacillin': ['cloxacillin'],
  'gentamicin': ['gentamicin'],
  'metronidazole': ['metronidazole'],
  'amoxicillin': ['amoxicillin'],
  'amoxicillin + clavulanic acid': ['amoxicillin', 'clavulanic_acid'],
  'ciprofloxacin': ['ciprofloxacin'],
  'doxycycline': ['doxycycline'],
  'paracetamol': ['paracetamol'],
  'ibuprofen': ['ibuprofen'],
  'diclofenac': ['diclofenac'],
  'tramadol': ['tramadol'],
  'morphine': ['morphine'],
  'ketamine': ['ketamine'],
  'propofol': ['propofol'],
  'suxamethonium': ['suxamethonium'],
  'lidocaine 1%': ['lidocaine'],
  'atropine': ['atropine'],
  'adrenaline': ['adrenaline'],
  'noradrenaline': ['noradrenaline'],
  'diazepam': ['diazepam'],
  'midazolam': ['midazolam'],
  'omeprazole': ['omeprazole'],
  'ondansetron': ['ondansetron'],
  'metoclopramide': ['metoclopramide'],
  'tranexamic acid': ['tranexamic_acid'],
  'enoxaparin': ['enoxaparin'],
  'heparin': ['heparin'],
  'dexamethasone': ['dexamethasone'],
  'hydrocortisone': ['hydrocortisone'],
  'furosemide': ['furosemide'],
  'insulin, soluble': ['insulin_human'],
  'oxytocin': ['oxytocin'],
  'potassium chloride concentrate': ['potassium_chloride'],
  'magnesium sulfate': ['magnesium_sulfate'],
  'calcium gluconate 10%': ['calcium_gluconate'],
  'salbutamol': ['salbutamol'],
  'tetanus immunoglobulin': ['tetanus_immunoglobulin'],
};
