import 'dart:convert';

import 'drug_product.dart';
import 'imaging_models.dart';
import 'preset_dose_guard.dart';

// A clinic's quick orders: the one-tap prescriptions and investigations its
// consultation screen offers, kept on the clinic (outpatient_clinics
// .quick_orders, a jsonb array) so each clinic sets its own. They used to be
// a fixed list in the OPD panel, the same in every clinic and not tied to the
// formulary.

/// What a quick order places.
enum OpdQuickOrderKind {
  medication,
  laboratory,
  radiology;

  String get displayName => switch (this) {
        OpdQuickOrderKind.medication => 'Medication',
        OpdQuickOrderKind.laboratory => 'Laboratory',
        OpdQuickOrderKind.radiology => 'Imaging',
      };

  /// The kind called [name], or null for one this version does not know.
  static OpdQuickOrderKind? fromName(Object? name) {
    final s = name?.toString().trim();
    for (final k in values) {
      if (k.name == s) return k;
    }
    return null;
  }
}

const _keep = Object();

/// One quick order. The JSON keys are camelCase and stored as they are in
/// the clinic's jsonb:
///
/// - all: `id`, `kind`, `group`, `label`, `detail`
/// - medication: `drug`, `drugProductId`, `dose`, `route`, `frequency`,
///   `duration`, `indication`, `cautions` (names of [PresetCaution])
/// - laboratory: `tests`, `nurseProtocol`
/// - radiology: `studyCode`, `laterality`, and `modality`, `bodySite` as
///   the study was named (all a quick order had before the imaging catalog)
class OpdQuickOrder {
  /// Unique within its clinic.
  final String id;
  final OpdQuickOrderKind kind;

  /// The filter chip it is listed under ("Antibiotics", "Labs").
  final String group;

  /// The button's title ("Amoxicillin 500 mg").
  final String label;

  /// How it is taken or why it is done, under the title; a prescription's
  /// instructions.
  final String detail;

  /// A drug's name, as the order records it, and the formulary product it
  /// is, when one was picked.
  final String? drug;
  final String? drugProductId;

  /// The fixed dose ("500 mg"). A drug without one - an as-needed drug whose
  /// interval and daily limit a quick order cannot carry - opens the order
  /// form instead.
  final String? dose;
  final String? route;
  final String? frequency;
  final String? duration;

  /// Why it is given, when the quick order says (an as-needed drug's reason).
  final String? indication;

  /// Who must not have the fixed dose: see [adultPresetRefusal].
  final Set<PresetCaution> cautions;

  /// The laboratory tests, by their catalog names.
  final List<String> tests;

  /// A test the clinic's protocol lets nursing place before the doctor sees
  /// the patient (place_protocol_order). Laboratory only.
  final bool nurseProtocol;

  /// The imaging modality and what is imaged.
  final String? modality;
  final String? bodySite;

  /// The imaging catalog's study (imaging_studies.code), and its side when
  /// it is done on one. Null for a quick order written before the catalog,
  /// which is matched to a study by its modality and site ([imagingStudyIn]).
  final String? studyCode;
  final String? laterality;

  /// The catalog study an imaging quick order is: by [studyCode], else the
  /// study its modality and site name. Null when the study is taken off the
  /// catalog, or nothing matches; the order is then placed as it was named.
  ImagingStudy? imagingStudyIn(Iterable<ImagingStudy> catalog) {
    if (kind != OpdQuickOrderKind.radiology) return null;
    final code = studyCode;
    if (code != null) {
      for (final s in catalog) {
        if (s.code == code) return s.isActive ? s : null;
      }
      return null;
    }
    final legacy = ImagingStudy.matchLegacy(modality, bodySite, catalog);
    return legacy != null && legacy.isActive ? legacy : null;
  }

  const OpdQuickOrder({
    required this.id,
    required this.kind,
    required this.label,
    this.group = '',
    this.detail = '',
    this.drug,
    this.drugProductId,
    this.dose,
    this.route,
    this.frequency,
    this.duration,
    this.indication,
    this.cautions = const {},
    this.tests = const [],
    this.nurseProtocol = false,
    this.modality,
    this.bodySite,
    this.studyCode,
    this.laterality,
  });

  /// Whether nursing may place it, per the clinic's protocol.
  bool get isNurseProtocol => nurseProtocol && kind == OpdQuickOrderKind.laboratory;

  bool get isMedication => kind == OpdQuickOrderKind.medication;

  /// A medication with no fixed dose opens the order form rather than being
  /// placed as it stands.
  bool get opensForm => isMedication && (dose == null || dose!.trim().isEmpty);

  /// The drug's name as an order takes it: [drug], else the [label].
  String get drugName {
    final d = drug?.trim();
    return d == null || d.isEmpty ? label : d;
  }

  /// Whether this medication's drug is in the active formulary, and the
  /// product it names: by [drugProductId] when it names one (that product,
  /// if it is active), else by the drug's name against the active products'
  /// [DrugProduct.drugKey] (listed, but no one product). Not a medication:
  /// listed, with no product.
  ({bool listed, DrugProduct? product}) formularyMatch(Iterable<DrugProduct> products) {
    if (!isMedication) return (listed: true, product: null);
    final id = drugProductId;
    if (id != null && id.isNotEmpty) {
      final product = DrugFormulary.byId(id, products);
      return product != null && product.isActive
          ? (listed: true, product: product)
          : (listed: false, product: null);
    }
    final key = drugName.trim().toLowerCase();
    final listed = products.any((p) => p.isActive && p.drugKey == key);
    return (listed: listed, product: null);
  }

  /// [label] as an id: "Amoxicillin 500 mg" -> "amoxicillin-500-mg", made
  /// unique against [taken] with a number ("-2").
  static String newId(String label, [Iterable<String> taken = const []]) {
    var base = label
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    if (base.isEmpty) base = 'quick-order';
    final used = taken.toSet();
    if (!used.contains(base)) return base;
    var n = 2;
    while (used.contains('$base-$n')) {
      n++;
    }
    return '$base-$n';
  }

  OpdQuickOrder copyWith({
    String? id,
    OpdQuickOrderKind? kind,
    String? group,
    String? label,
    String? detail,
    Object? drug = _keep,
    Object? drugProductId = _keep,
    Object? dose = _keep,
    Object? route = _keep,
    Object? frequency = _keep,
    Object? duration = _keep,
    Object? indication = _keep,
    Set<PresetCaution>? cautions,
    List<String>? tests,
    bool? nurseProtocol,
    Object? modality = _keep,
    Object? bodySite = _keep,
    Object? studyCode = _keep,
    Object? laterality = _keep,
  }) =>
      OpdQuickOrder(
        id: id ?? this.id,
        kind: kind ?? this.kind,
        group: group ?? this.group,
        label: label ?? this.label,
        detail: detail ?? this.detail,
        drug: identical(drug, _keep) ? this.drug : drug as String?,
        drugProductId:
            identical(drugProductId, _keep) ? this.drugProductId : drugProductId as String?,
        dose: identical(dose, _keep) ? this.dose : dose as String?,
        route: identical(route, _keep) ? this.route : route as String?,
        frequency: identical(frequency, _keep) ? this.frequency : frequency as String?,
        duration: identical(duration, _keep) ? this.duration : duration as String?,
        indication: identical(indication, _keep) ? this.indication : indication as String?,
        cautions: cautions ?? this.cautions,
        tests: tests ?? this.tests,
        nurseProtocol: nurseProtocol ?? this.nurseProtocol,
        modality: identical(modality, _keep) ? this.modality : modality as String?,
        bodySite: identical(bodySite, _keep) ? this.bodySite : bodySite as String?,
        studyCode: identical(studyCode, _keep) ? this.studyCode : studyCode as String?,
        laterality: identical(laterality, _keep) ? this.laterality : laterality as String?,
      );

  /// The keys of its kind only: a medication has no `tests`, a test no
  /// `dose`.
  Map<String, dynamic> toMap() => {
        'id': id,
        'kind': kind.name,
        'group': group,
        'label': label,
        'detail': detail,
        if (kind == OpdQuickOrderKind.medication) ...{
          'drug': drug,
          'drugProductId': drugProductId,
          'dose': dose,
          'route': route,
          'frequency': frequency,
          'duration': duration,
          'indication': indication,
          'cautions': [for (final c in PresetCaution.values) if (cautions.contains(c)) c.name],
        },
        if (kind == OpdQuickOrderKind.laboratory) ...{
          'tests': tests,
          if (nurseProtocol) 'nurseProtocol': true,
        },
        if (kind == OpdQuickOrderKind.radiology) ...{
          'modality': modality,
          'bodySite': bodySite,
          'studyCode': ?studyCode,
          'laterality': ?laterality,
        },
      };

  /// Leniently: a missing or mistyped key is empty, an unknown caution is
  /// ignored, and an unknown kind is taken as a medication without a dose,
  /// which opens the order form. [listFrom] leaves those out instead.
  factory OpdQuickOrder.fromMap(Map<String, dynamic> map) {
    String? text(String key) {
      final v = map[key];
      if (v == null) return null;
      final s = v.toString().trim();
      return s.isEmpty ? null : s;
    }

    List<String> strings(Object? raw) => raw is List
        ? [
            for (final e in raw)
              if (e != null && e.toString().trim().isNotEmpty) e.toString().trim(),
          ]
        : const [];

    final cautionNames = strings(map['cautions']).toSet();
    final kind = OpdQuickOrderKind.fromName(map['kind']) ?? OpdQuickOrderKind.medication;
    final label = text('label') ?? text('drug') ?? '';
    return OpdQuickOrder(
      id: text('id') ?? newId(label),
      kind: kind,
      group: text('group') ?? '',
      label: label,
      detail: text('detail') ?? '',
      drug: text('drug'),
      drugProductId: text('drugProductId') ?? text('drug_product_id'),
      dose: text('dose'),
      route: text('route'),
      frequency: text('frequency'),
      duration: text('duration'),
      indication: text('indication'),
      cautions: {
        for (final c in PresetCaution.values)
          if (cautionNames.contains(c.name)) c,
      },
      tests: strings(map['tests']),
      nurseProtocol: map['nurseProtocol'] == true,
      modality: text('modality'),
      bodySite: text('bodySite') ?? text('body_site'),
      studyCode: text('studyCode'),
      laterality: text('laterality'),
    );
  }

  /// The quick orders a new clinic starts with: opd_default_quick_orders()
  /// on the server (20261119100000), which seeds every clinic inserted
  /// without any. Carried here for the mock database;
  /// test/opd_quick_order_test.dart keeps the two the same.
  static const String defaultsJson = r'''
[
  {
    "id": "amoxicillin-500",
    "kind": "medication",
    "group": "Antibiotics",
    "label": "Amoxicillin 500 mg",
    "detail": "PO TDS × 5 days (15 caps)",
    "drug": "Amoxicillin",
    "dose": "500 mg",
    "route": "PO",
    "frequency": "TID",
    "duration": "5 days"
  },
  {
    "id": "ciprofloxacin-500",
    "kind": "medication",
    "group": "Antibiotics",
    "label": "Ciprofloxacin 500 mg",
    "detail": "PO BD × 5 days (10 tabs)",
    "drug": "Ciprofloxacin",
    "dose": "500 mg",
    "route": "PO",
    "frequency": "BID",
    "duration": "5 days",
    "cautions": [
      "notInPregnancy"
    ]
  },
  {
    "id": "doxycycline-100",
    "kind": "medication",
    "group": "Antibiotics",
    "label": "Doxycycline 100 mg",
    "detail": "PO BD × 7 days (14 caps)",
    "drug": "Doxycycline",
    "dose": "100 mg",
    "route": "PO",
    "frequency": "BID",
    "duration": "7 days",
    "cautions": [
      "notInPregnancy"
    ]
  },
  {
    "id": "paracetamol-1000",
    "kind": "medication",
    "group": "Analgesics",
    "label": "Paracetamol 1000 mg",
    "detail": "PO QDS PRN × 5 days (20 tabs)",
    "drug": "Paracetamol"
  },
  {
    "id": "ibuprofen-400",
    "kind": "medication",
    "group": "Analgesics",
    "label": "Ibuprofen 400 mg",
    "detail": "PO TDS with food × 5 days (15 tabs)",
    "drug": "Ibuprofen",
    "dose": "400 mg",
    "route": "PO",
    "frequency": "TID",
    "duration": "5 days"
  },
  {
    "id": "omeprazole-20",
    "kind": "medication",
    "group": "GI",
    "label": "Omeprazole 20 mg",
    "detail": "PO OD before breakfast × 14 days",
    "drug": "Omeprazole",
    "dose": "20 mg",
    "route": "PO",
    "frequency": "QD",
    "duration": "14 days"
  },
  {
    "id": "ors",
    "kind": "medication",
    "group": "GI",
    "label": "Oral Rehydration Salts (ORS)",
    "detail": "1 sachet in 1 L water PO PRN (4 pkts)",
    "drug": "Oral rehydration salts",
    "dose": "1 sachet",
    "route": "PO",
    "frequency": "AD LIB",
    "indication": "After each loose stool"
  },
  {
    "id": "ferrous-folic",
    "kind": "medication",
    "group": "Supplements",
    "label": "Ferrous Sulfate + Folic Acid",
    "detail": "200 mg/0.4 mg PO OD × 30 days",
    "drug": "Ferrous sulfate + folic acid",
    "dose": "1 tablet",
    "route": "PO",
    "frequency": "QD",
    "duration": "30 days"
  },
  {
    "id": "multivitamins",
    "kind": "medication",
    "group": "Supplements",
    "label": "Multivitamins Tablet",
    "detail": "PO OD × 30 days (30 tabs)",
    "drug": "Multivitamins",
    "dose": "1 tablet",
    "route": "PO",
    "frequency": "QD",
    "duration": "30 days"
  },
  {
    "id": "cbc",
    "kind": "laboratory",
    "group": "Labs",
    "label": "Complete Blood Count (CBC)",
    "detail": "Haematology routine work-up",
    "tests": [
      "Complete Blood Count (CBC)"
    ]
  },
  {
    "id": "urinalysis",
    "kind": "laboratory",
    "group": "Labs",
    "label": "Urinalysis (Dipstick)",
    "detail": "Routine urine screening",
    "tests": [
      "Urinalysis (Dipstick)"
    ]
  },
  {
    "id": "malaria-rdt",
    "kind": "laboratory",
    "group": "Labs",
    "label": "Malaria RDT",
    "detail": "Rapid antigen test",
    "tests": [
      "Malaria Rapid Diagnostic Test"
    ]
  },
  {
    "id": "cxr-pa",
    "kind": "radiology",
    "group": "Imaging",
    "label": "Chest X-Ray (PA view)",
    "detail": "Outpatient diagnostic radiology",
    "modality": "X-Ray",
    "bodySite": "Chest (PA view)"
  },
  {
    "id": "pelvic-us",
    "kind": "radiology",
    "group": "Imaging",
    "label": "Pelvic / Obstetric US",
    "detail": "Outpatient ultrasound evaluation",
    "modality": "Ultrasound",
    "bodySite": "Pelvis / obstetric"
  }
]
''';

  /// [defaultsJson], parsed.
  static List<OpdQuickOrder> get defaults => listFrom(defaultsJson);

  /// The quick orders in a clinic's jsonb [raw]: entries that are not an
  /// object, or are of a kind this version does not know, or have no label,
  /// are left out.
  static List<OpdQuickOrder> listFrom(Object? raw) {
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        raw = jsonDecode(raw);
      } on FormatException {
        return const [];
      }
    }
    if (raw is! List) return const [];
    return [
      for (final e in raw)
        if (e is Map && OpdQuickOrderKind.fromName(e['kind']) != null)
          OpdQuickOrder.fromMap(Map<String, dynamic>.from(e)),
    ].where((q) => q.label.isNotEmpty).toList();
  }
}
