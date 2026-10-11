import '../../app/utils/app_datetime_utils.dart';
import 'drug.dart';
import 'master_data_audit_event.dart';

// The drug formulary (docs/pharmacy-portal-design.md §3.1): the products the
// hospital stocks, offered when prescribing and, in later phases, what the
// pharmacy verifies and dispenses against. Rows of drug_products
// (20260911234000), edited from Settings.

const _keep = Object();

/// How a product is presented. The names are stored in drug_products.form.
enum DrugForm {
  tablet('Tablet', 'tablet'),
  capsule('Capsule', 'capsule'),
  oralLiquid('Oral liquid', 'oral liquid'),
  injection('Injection', 'injection'),
  infusion('Infusion', 'infusion'),
  suppository('Suppository', 'suppository'),
  topical('Topical', 'topical'),
  eyeDrops('Eye drops', 'eye drops'),
  inhaler('Inhaler', 'inhaler'),
  other('Other', '');

  final String displayName;

  /// The word that ends a product's label, e.g. "Paracetamol 500 mg tablet".
  final String noun;

  const DrugForm(this.displayName, this.noun);

  static DrugForm fromString(String? value) =>
      DrugForm.values.firstWhere((f) => f.name == value, orElse: () => DrugForm.other);
}

/// Therapeutic classification for grouped browsing and clinical decision support.
enum TherapeuticClass {
  antibiotic('Antibiotic'),
  analgesic('Analgesic'),
  antipyretic('Antipyretic'),
  antiInflammatory('Anti-inflammatory'),
  anticoagulant('Anticoagulant'),
  antiplatelet('Antiplatelet'),
  antiviral('Antiviral'),
  antifungal('Antifungal'),
  antiparasitic('Antiparasitic'),
  cardiovascular('Cardiovascular'),
  respiratory('Respiratory'),
  gastrointestinal('Gastrointestinal'),
  endocrine('Endocrine'),
  cnsActive('CNS active'),
  anaesthetic('Anaesthetic'),
  fluidElectrolyte('Fluid & electrolyte'),
  other('Other');

  final String displayName;

  const TherapeuticClass(this.displayName);

  static TherapeuticClass fromString(String? value) =>
      TherapeuticClass.values.firstWhere((c) => c.name == value, orElse: () => TherapeuticClass.other);
}

/// Where a product is kept. The names are stored in drug_products.storage.
enum DrugStorage {
  room('Room temperature'),
  fridge('Fridge, 2-8 °C'),
  frozen('Frozen'),
  locked('Locked cupboard');

  final String displayName;

  const DrugStorage(this.displayName);

  static DrugStorage? fromString(String? value) {
    for (final s in DrugStorage.values) {
      if (s.name == value) return s;
    }
    return null;
  }
}

/// Structured result of parsing a [DrugProduct.strength] string into a
/// dose amount, unit, and optional diluent volume. Returned by
/// [DrugProduct.parseStrength] so the prescribing form can pre-fill these
/// fields when a clinician selects a formulary product.
class StrengthParseResult {
  /// The numeric dose amount, e.g. "500" or "80".
  final String dose;

  /// The matched dose unit, e.g. "mg" or "g".
  final String unit;

  /// For infusion concentrations like "500 mg/100 mL", the diluent volume.
  /// Null for all other patterns.
  final double? diluentVolumeMl;

  const StrengthParseResult({
    required this.dose,
    required this.unit,
    this.diluentVolumeMl,
  });
}

/// One product in the drug formulary: a drug in one form and strength. The
/// same drug in a second strength is a second product.
class DrugProduct {
  final String id;
  final String? code; // catalogue or supplier item code

  /// The [Drug] this is a form of. The database links a product saved
  /// without one by its name (20261112100000).
  final String? drugId;

  /// The drug's name; the database keeps it equal to the drug's.
  final String genericName;
  final String? brandName;
  final DrugForm form;
  final String strength; // as printed, e.g. '500 mg' or '40 mg/mL (2 mL)'
  final String doseUnit; // the unit a dose is prescribed in; one of DrugFormulary.doseUnits
  final List<String> routes; // allowed routes, the first being the default
  final String dispensingUnit; // what leaves the shelf: tablet, vial, ampoule
  final int? packSize;
  final bool isControlled;
  final bool isHighAlert;
  final DrugStorage? storage;
  final TherapeuticClass therapeuticClass;

  /// A 24-hour ceiling in [doseUnit], prefilled into a PRN order's limit.
  final double? maxDailyDose;

  /// Pharmacy stock (in date) at or below which the product is low
  /// (§3.4). Set with set_reorder_level, never by a formulary edit.
  final double? reorderLevel;

  final bool isActive; // archived products aren't offered, but orders that named them still resolve
  final int sortOrder;
  final DateTime? createdAt;
  final List<MasterDataAuditEvent> history;

  const DrugProduct({
    this.id = '',
    this.code,
    this.drugId,
    required this.genericName,
    this.brandName,
    required this.form,
    required this.strength,
    required this.doseUnit,
    this.routes = const [],
    required this.dispensingUnit,
    this.packSize,
    this.isControlled = false,
    this.isHighAlert = false,
    this.storage,
    this.therapeuticClass = TherapeuticClass.other,
    this.maxDailyDose,
    this.reorderLevel,
    this.isActive = true,
    this.sortOrder = 0,
    this.createdAt,
    this.history = const [],
  });

  /// What the prescriber picks from, e.g. "Gentamicin 40 mg/mL (2 mL)
  /// injection": the generic name and its [formulation].
  String get label => '${genericName.trim()} $formulation'.trim();

  /// The strength and form, e.g. "40 mg/mL (2 mL) injection". An order
  /// records it beside its name, which is the [genericName] alone.
  String get formulation => [strength.trim(), form.noun].where((s) => s.isNotEmpty).join(' ');

  String? get defaultRoute => routes.isEmpty ? null : routes.first;

  /// Which drug the formulary lists it under: its drug's [Drug.key], which
  /// the database keeps equal to the lower-cased generic name.
  String get drugKey => genericName.trim().toLowerCase();

  /// What makes two products the same product: the unique index on
  /// drug_products, lower-cased.
  String get identityKey =>
      '${genericName.trim().toLowerCase()}|${form.name}|${strength.trim().toLowerCase()}';

  /// Formulary order: sort order, then label.
  static int compare(DrugProduct a, DrugProduct b) => a.sortOrder != b.sortOrder
      ? a.sortOrder.compareTo(b.sortOrder)
      : a.label.toLowerCase().compareTo(b.label.toLowerCase());

  /// Structured result of parsing a [DrugProduct.strength] string into a
  /// dose amount, unit, and optional diluent volume. Returned by
  /// [parseStrength] so the prescribing form can pre-fill these fields
  /// when a clinician selects a formulary product.
  static String _fmtDoseNum(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  /// Parses [strength] into a dose, unit, and optional diluent volume.
  ///
  /// Handles five patterns (tried most-specific first):
  /// 1. Infusion concentration: "500 mg/100 mL" → dose 500, unit mg, diluent 100
  /// 2. Concentration with volume: "40 mg/mL (2 mL)" → dose 80 (40×2), unit mg
  /// 3. Compound: "500 mg + 125 mg" → dose 500 (primary ingredient), unit mg
  /// 4. Dual-unit: "600 mg (1 MU)" → dose 600, unit mg
  /// 5. Simple: "500 mg", "1 g" → dose 500/1, unit mg/g
  ///
  /// Returns null when no pattern matches or the parsed unit does not equal
  /// [doseUnit]. Per-dose formats ("100 mcg/dose") are intentionally not
  /// handled — they require device-specific dosing that a parser cannot infer.
  static StrengthParseResult? parseStrength(String strength, String doseUnit) {
    final s = strength.trim();
    if (s.isEmpty) return null;
    final unitLower = doseUnit.trim().toLowerCase();

    // 1. Infusion concentration: "X mg/100 mL" or "X g/100 mL"
    final infusionRe = RegExp(
      r'^(\d+(?:\.\d+)?)\s*(mg|g|units|mcg)\s*/\s*(\d+(?:\.\d+)?)\s*mL$',
      caseSensitive: false,
    );
    final infusionMatch = infusionRe.firstMatch(s);
    if (infusionMatch != null) {
      final parsedUnit = infusionMatch.group(2)!.toLowerCase();
      if (parsedUnit == unitLower) {
        return StrengthParseResult(
          dose: infusionMatch.group(1)!,
          unit: infusionMatch.group(2)!,
          diluentVolumeMl: double.tryParse(infusionMatch.group(3)!),
        );
      }
      return null;
    }

    // 2. Concentration with volume: "X mg/mL (Y mL)"
    final concVolRe = RegExp(
      r'^(\d+(?:\.\d+)?)\s*(mg|g|units|mcg)\s*/\s*mL\s*\(\s*(\d+(?:\.\d+)?)\s*mL\s*\)$',
      caseSensitive: false,
    );
    final concVolMatch = concVolRe.firstMatch(s);
    if (concVolMatch != null) {
      final parsedUnit = concVolMatch.group(2)!.toLowerCase();
      if (parsedUnit == unitLower) {
        final conc = double.tryParse(concVolMatch.group(1)!) ?? 0;
        final vol = double.tryParse(concVolMatch.group(3)!) ?? 0;
        return StrengthParseResult(
          dose: _fmtDoseNum(conc * vol),
          unit: concVolMatch.group(2)!,
        );
      }
      return null;
    }

    // 3. Compound: "X mg + Y mg"
    final compoundRe = RegExp(
      r'^(\d+(?:\.\d+)?)\s*(mg|g|units|mcg)\s*\+\s*\d+(?:\.\d+)?\s*(mg|g|units|mcg)',
      caseSensitive: false,
    );
    final compoundMatch = compoundRe.firstMatch(s);
    if (compoundMatch != null) {
      final parsedUnit = compoundMatch.group(2)!.toLowerCase();
      if (parsedUnit == unitLower) {
        return StrengthParseResult(
          dose: compoundMatch.group(1)!,
          unit: compoundMatch.group(2)!,
        );
      }
      return null;
    }

    // 4. Dual-unit: "X mg (Y MU)" — number followed by unit then open paren
    final dualRe = RegExp(
      r'^(\d+(?:\.\d+)?)\s*(mg|g|units|mcg)\s*\(',
      caseSensitive: false,
    );
    final dualMatch = dualRe.firstMatch(s);
    if (dualMatch != null) {
      final parsedUnit = dualMatch.group(2)!.toLowerCase();
      if (parsedUnit == unitLower) {
        return StrengthParseResult(
          dose: dualMatch.group(1)!,
          unit: dualMatch.group(2)!,
        );
      }
      return null;
    }

    // 5. Per-dose: "100 mcg/dose", "50 mcg/actuation" — for inhalers and nasal sprays
    final perDoseRe = RegExp(
      r'^(\d+(?:\.\d+)?)\s*(mg|g|units|mcg)\s*/\s*(dose|actuation|puff)s?$',
      caseSensitive: false,
    );
    final perDoseMatch = perDoseRe.firstMatch(s);
    if (perDoseMatch != null) {
      final parsedUnit = perDoseMatch.group(2)!.toLowerCase();
      if (parsedUnit == unitLower || (unitLower == 'puffs' && parsedUnit == 'mcg')) {
        return StrengthParseResult(
          dose: perDoseMatch.group(1)!,
          unit: unitLower == 'puffs' ? 'puffs' : perDoseMatch.group(2)!,
        );
      }
      return null;
    }

    // 6. Simple: "X mg", "1 g", "500 units"
    final simpleRe = RegExp(
      r'^(\d+(?:\.\d+)?)\s*(mg|g|units|mcg|tablets|puffs|drops|mL)$',
      caseSensitive: false,
    );
    final simpleMatch = simpleRe.firstMatch(s);
    if (simpleMatch != null) {
      final parsedUnit = simpleMatch.group(2)!.toLowerCase();
      if (parsedUnit == unitLower) {
        return StrengthParseResult(
          dose: simpleMatch.group(1)!,
          unit: simpleMatch.group(2)!,
        );
      }
      return null;
    }

    return null;
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'code': code,
      'drugId': drugId,
      'genericName': genericName,
      'brandName': brandName,
      'form': form.name,
      'strength': strength,
      'doseUnit': doseUnit,
      'routes': routes,
      'dispensingUnit': dispensingUnit,
      'packSize': packSize,
      'isControlled': isControlled,
      'isHighAlert': isHighAlert,
      'storage': storage?.name,
      'therapeuticClass': therapeuticClass.name,
      'maxDailyDose': maxDailyDose,
      'reorderLevel': reorderLevel,
      'isActive': isActive,
      'sortOrder': sortOrder,
      if (createdAt != null) 'createdAt': AppDateTimeUtils.toUtcIso(createdAt),
      'history': history.map((e) => e.toMap()).toList(),
    };
  }

  factory DrugProduct.fromMap(Map<String, dynamic> map, {String? docId}) {
    String? text(Object? v) {
      final s = v?.toString().trim();
      return s == null || s.isEmpty ? null : s;
    }

    final rawHistory = map['history'];
    return DrugProduct(
      id: docId ?? map['id']?.toString() ?? '',
      code: text(map['code']),
      drugId: text(map['drugId']),
      genericName: map['genericName']?.toString() ?? '',
      brandName: text(map['brandName']),
      form: DrugForm.fromString(map['form']?.toString()),
      strength: map['strength']?.toString() ?? '',
      doseUnit: map['doseUnit']?.toString() ?? 'mg',
      routes: [for (final r in (map['routes'] as List?) ?? const []) r.toString()],
      dispensingUnit: map['dispensingUnit']?.toString() ?? '',
      packSize: (map['packSize'] as num?)?.toInt(),
      isControlled: map['isControlled'] == true,
      isHighAlert: map['isHighAlert'] == true,
      storage: DrugStorage.fromString(map['storage']?.toString()),
      therapeuticClass: TherapeuticClass.fromString(map['therapeuticClass']?.toString()),
      maxDailyDose: (map['maxDailyDose'] as num?)?.toDouble(),
      reorderLevel: (map['reorderLevel'] as num?)?.toDouble(),
      isActive: map['isActive'] != false,
      sortOrder: (map['sortOrder'] as num?)?.toInt() ?? 0,
      createdAt: AppDateTimeUtils.parseToLocal(map['createdAt']),
      history: rawHistory is List
          ? [
              for (final e in rawHistory.whereType<Map>())
                MasterDataAuditEvent.fromMap(Map<String, dynamic>.from(e)),
            ]
          : const [],
    );
  }

  DrugProduct copyWith({
    String? id,
    String? drugId,
    String? genericName,
    TherapeuticClass? therapeuticClass,
    bool? isActive,
    bool? isControlled,
    int? sortOrder,
    DateTime? createdAt,
    List<MasterDataAuditEvent>? history,
    Object? reorderLevel = _keep,
  }) {
    return DrugProduct(
      id: id ?? this.id,
      code: code,
      drugId: drugId ?? this.drugId,
      genericName: genericName ?? this.genericName,
      brandName: brandName,
      form: form,
      strength: strength,
      doseUnit: doseUnit,
      routes: routes,
      dispensingUnit: dispensingUnit,
      packSize: packSize,
      isControlled: isControlled ?? this.isControlled,
      isHighAlert: isHighAlert,
      storage: storage,
      therapeuticClass: therapeuticClass ?? this.therapeuticClass,
      maxDailyDose: maxDailyDose,
      reorderLevel: identical(reorderLevel, _keep) ? this.reorderLevel : (reorderLevel as num?)?.toDouble(),
      isActive: isActive ?? this.isActive,
      sortOrder: sortOrder ?? this.sortOrder,
      createdAt: createdAt ?? this.createdAt,
      history: history ?? this.history,
    );
  }

  /// What an edit from [before] changed, for the audit trail.
  Map<String, dynamic> changesFrom(DrugProduct before) {
    final changes = <String, dynamic>{};
    void compare(String field, Object? from, Object? to) {
      if ('$from' != '$to') changes[field] = {'from': from, 'to': to};
    }

    compare('code', before.code, code);
    compare('drugId', before.drugId, drugId);
    compare('genericName', before.genericName, genericName);
    compare('brandName', before.brandName, brandName);
    compare('form', before.form.name, form.name);
    compare('strength', before.strength, strength);
    compare('doseUnit', before.doseUnit, doseUnit);
    compare('routes', before.routes.join(', '), routes.join(', '));
    compare('dispensingUnit', before.dispensingUnit, dispensingUnit);
    compare('packSize', before.packSize, packSize);
    compare('isControlled', before.isControlled, isControlled);
    compare('isHighAlert', before.isHighAlert, isHighAlert);
    compare('storage', before.storage?.name, storage?.name);
    compare('therapeuticClass', before.therapeuticClass.name, therapeuticClass.name);
    compare('maxDailyDose', before.maxDailyDose, maxDailyDose);
    return changes;
  }
}

class DrugFormulary {
  DrugFormulary._();

  /// The prescribing form's routes. drug_products_routes_check holds the
  /// same list, so a product can only name a route the form offers.
  static const List<String> routes = [
    'IV', 'PO', 'IM', 'SC', 'Sublingual', 'Inhalation', 'Topical', 'PR',
  ];

  /// The prescribing form's dose units, mirrored by
  /// drug_products_dose_unit_check.
  static const List<String> doseUnits = [
    'mg', 'g', 'mcg', 'mL', 'units', 'tablets', 'puffs', 'drops',
  ];

  /// The products to offer: the active ones, in formulary order.
  static List<DrugProduct> offered(Iterable<DrugProduct> products) =>
      products.where((p) => p.isActive).toList()..sort(DrugProduct.compare);

  /// The product with [id], archived or not.
  static DrugProduct? byId(String? id, Iterable<DrugProduct> products) {
    if (id == null || id.isEmpty) return null;
    for (final p in products) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// The active products matching what the prescriber has typed, a drug's
  /// forms together, best drug first: generic names that start with it,
  /// then brand names or an exact item code, then a word inside the generic
  /// name ("acid" finds tranexamic acid), then anything else in the label
  /// (a strength). A drug found by its name offers all its forms; one found
  /// by a brand, code or strength offers the forms that matched. Nothing for
  /// an empty query; at most [limit] products.
  /// When [preferredRoute] is given, a drug's forms by that route come
  /// first, and so does a drug that has one among equally good matches - so
  /// typing "morph" with IV already selected puts Morphine IV above Morphine
  /// tablet.
  static List<DrugProduct> search(String query, Iterable<DrugProduct> products,
      {int limit = 8, String? preferredRoute}) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final wordStart = RegExp('(^|[^a-z0-9])${RegExp.escape(q)}');
    int? nameRank(DrugProduct p) {
      final generic = p.genericName.toLowerCase();
      if (generic.startsWith(q)) return 0;
      if (wordStart.hasMatch(generic)) return 2;
      return null;
    }

    int? productRank(DrugProduct p) {
      if ((p.brandName?.toLowerCase().startsWith(q) ?? false) || p.code?.toLowerCase() == q) return 1;
      if (p.label.toLowerCase().contains(q) || (p.brandName?.toLowerCase().contains(q) ?? false)) return 3;
      return null;
    }

    final route = preferredRoute?.toUpperCase();
    int byRoute(DrugProduct a, DrugProduct b) {
      if (route != null) {
        final aMatch = a.routes.contains(route) ? 0 : 1;
        final bMatch = b.routes.contains(route) ? 0 : 1;
        if (aMatch != bMatch) return aMatch.compareTo(bMatch);
      }
      return DrugProduct.compare(a, b);
    }

    final byDrug = <String, List<DrugProduct>>{};
    for (final p in products) {
      if (p.isActive) (byDrug[p.drugKey] ??= []).add(p);
    }
    final found = <(int, List<DrugProduct>)>[];
    for (final forms in byDrug.values) {
      final byName = nameRank(forms.first);
      if (byName != null) {
        found.add((byName, forms..sort(byRoute)));
        continue;
      }
      final matched = [for (final p in forms) if (productRank(p) != null) p]..sort(byRoute);
      if (matched.isEmpty) continue;
      found.add((matched.map((p) => productRank(p)!).reduce((a, b) => a < b ? a : b), matched));
    }
    found.sort((a, b) {
      if (a.$1 != b.$1) return a.$1.compareTo(b.$1);
      return byRoute(a.$2.first, b.$2.first);
    });
    return [for (final (_, forms) in found) ...forms].take(limit).toList();
  }

  /// [products] under their drugs, in formulary order: a drug by its first
  /// product, and a drug with none yet after those that have some. Archived
  /// products only with [includeArchived]; a drug none of whose products are
  /// shown is left out, unless it has no products at all.
  static List<DrugGroup> groups(
    Iterable<DrugProduct> products, {
    Iterable<Drug> drugs = const [],
    bool includeArchived = false,
  }) {
    final drugByKey = {for (final d in drugs) d.key: d};
    final byKey = <String, List<DrugProduct>>{};
    final allKeys = <String>{};
    for (final p in products) {
      allKeys.add(p.drugKey);
      if (p.isActive || includeArchived) (byKey[p.drugKey] ??= []).add(p);
    }
    final groups = [
      for (final e in byKey.entries)
        DrugGroup(
          name: drugByKey[e.key]?.name ?? e.value.first.genericName.trim(),
          drug: drugByKey[e.key],
          products: e.value..sort(DrugProduct.compare),
        ),
    ]..sort((a, b) => DrugProduct.compare(a.products.first, b.products.first));
    final empty = [
      for (final d in drugByKey.values)
        if (!allKeys.contains(d.key)) DrugGroup(name: d.name, drug: d, products: const []),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return [...groups, ...empty];
  }

  /// The drug of [product], by id or else by name; null while the drugs
  /// have not loaded.
  static Drug? drugOf(DrugProduct product, Iterable<Drug> drugs) {
    Drug? byName;
    for (final d in drugs) {
      if (product.drugId != null && d.id == product.drugId) return d;
      if (d.key == product.drugKey) byName = d;
    }
    return byName;
  }

  /// Each product's allergens as a check sees them (20261113100000): its
  /// drug's, which every form contains, and its own additions, such as an
  /// excipient. A product whose drug has not loaded has its own only.
  static Map<String, List<String>> allergensByProduct(
    Iterable<DrugProduct> products, {
    Map<String, List<String>> drugAllergens = const {},
    Map<String, List<String>> productAllergens = const {},
  }) {
    final result = <String, List<String>>{};
    for (final p in products) {
      final codes = {...?drugAllergens[p.drugId], ...?productAllergens[p.id]};
      if (codes.isNotEmpty) result[p.id] = codes.toList()..sort();
    }
    // Tags on a product that has not loaded still count.
    for (final e in productAllergens.entries) {
      result.putIfAbsent(e.key, () => [...e.value]..sort());
    }
    return result;
  }

  static const _perMg = {'mcg': 0.001, 'mg': 1.0, 'g': 1000.0};

  /// The 24-hour ceiling for an order of [product], in its dose unit: its
  /// drug's ceiling across every form, converted when it is a weight (4 g
  /// for a 500 mg tablet is 4000 mg), else the product's own.
  static double? maxDailyFor(DrugProduct product, Drug? drug) {
    final max = drug?.maxDailyDose;
    final from = drug?.maxDailyDoseUnit;
    if (max != null && from != null) {
      if (from == product.doseUnit) return max;
      final a = _perMg[from], b = _perMg[product.doseUnit];
      if (a != null && b != null) return max * a / b;
    }
    return product.maxDailyDose;
  }
}
