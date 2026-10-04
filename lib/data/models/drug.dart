import '../../app/utils/app_datetime_utils.dart';
import 'drug_product.dart';
import 'master_data_audit_event.dart';

// A drug in the formulary (20261112100000): what is true of a medicine
// whatever its form - its name, class, 24-hour ceiling across every form,
// and the reference text a pharmacist keeps for it. Its products, the forms
// and strengths the hospital stocks, are DrugProducts with its id. Rows of
// drugs, edited from the formulary.

const _keep = Object();

class Drug {
  final String id;
  final String name;
  final TherapeuticClass therapeuticClass;

  /// The 24-hour ceiling across every form, in [maxDailyDoseUnit] (one of
  /// DrugFormulary.doseUnits); advice, not enforcement.
  final double? maxDailyDose;
  final String? maxDailyDoseUnit;

  /// Reference text: what it is for, how it is usually dosed, when not to
  /// give it, what to watch for (renal, hepatic, pregnancy), and what it
  /// interacts with.
  final String? indications;
  final String? dosing;
  final String? contraindications;
  final String? cautions;
  final String? interactions;

  final DateTime? createdAt;
  final List<MasterDataAuditEvent> history;

  const Drug({
    this.id = '',
    required this.name,
    this.therapeuticClass = TherapeuticClass.other,
    this.maxDailyDose,
    this.maxDailyDoseUnit,
    this.indications,
    this.dosing,
    this.contraindications,
    this.cautions,
    this.interactions,
    this.createdAt,
    this.history = const [],
  });

  /// What makes two drugs the same drug: drugs_name_uidx, lower-cased. A
  /// product's [DrugProduct.drugKey] is its drug's.
  String get key => name.trim().toLowerCase();

  /// The reference text, by heading, leaving out what has not been written.
  List<(String, String)> get info => [
        for (final (heading, text) in [
          ('Indications', indications),
          ('Dosing', dosing),
          ('Contraindications', contraindications),
          ('Cautions', cautions),
          ('Interactions', interactions),
        ])
          if (text != null && text.trim().isNotEmpty) (heading, text.trim()),
      ];

  bool get hasInfo => info.isNotEmpty;

  /// "4 g in 24 h", or null without a ceiling.
  String? get maxDailyLabel {
    final max = maxDailyDose;
    final unit = maxDailyDoseUnit;
    if (max == null || unit == null) return null;
    final shown = unit == 'mg' && max >= 1000 && max % 100 == 0 ? (max / 1000, 'g') : (max, unit);
    return '${_fmt(shown.$1)} ${shown.$2} in 24 h';
  }

  static String _fmt(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'therapeuticClass': therapeuticClass.name,
        'maxDailyDose': maxDailyDose,
        'maxDailyDoseUnit': maxDailyDose == null ? null : maxDailyDoseUnit,
        'indications': indications,
        'dosing': dosing,
        'contraindications': contraindications,
        'cautions': cautions,
        'interactions': interactions,
        if (createdAt != null) 'createdAt': AppDateTimeUtils.toUtcIso(createdAt),
        'history': history.map((e) => e.toMap()).toList(),
      };

  factory Drug.fromMap(Map<String, dynamic> map, {String? docId}) {
    String? text(Object? v) {
      final s = v?.toString().trim();
      return s == null || s.isEmpty ? null : s;
    }

    final rawHistory = map['history'];
    return Drug(
      id: docId ?? map['id']?.toString() ?? '',
      name: map['name']?.toString() ?? '',
      therapeuticClass: TherapeuticClass.fromString(map['therapeuticClass']?.toString()),
      maxDailyDose: (map['maxDailyDose'] as num?)?.toDouble(),
      maxDailyDoseUnit: text(map['maxDailyDoseUnit']),
      indications: text(map['indications']),
      dosing: text(map['dosing']),
      contraindications: text(map['contraindications']),
      cautions: text(map['cautions']),
      interactions: text(map['interactions']),
      createdAt: AppDateTimeUtils.parseToLocal(map['createdAt']),
      history: rawHistory is List
          ? [
              for (final e in rawHistory.whereType<Map>())
                MasterDataAuditEvent.fromMap(Map<String, dynamic>.from(e)),
            ]
          : const [],
    );
  }

  Drug copyWith({
    String? id,
    String? name,
    TherapeuticClass? therapeuticClass,
    Object? maxDailyDose = _keep,
    Object? maxDailyDoseUnit = _keep,
    DateTime? createdAt,
    List<MasterDataAuditEvent>? history,
  }) =>
      Drug(
        id: id ?? this.id,
        name: name ?? this.name,
        therapeuticClass: therapeuticClass ?? this.therapeuticClass,
        maxDailyDose: identical(maxDailyDose, _keep) ? this.maxDailyDose : (maxDailyDose as num?)?.toDouble(),
        maxDailyDoseUnit: identical(maxDailyDoseUnit, _keep) ? this.maxDailyDoseUnit : maxDailyDoseUnit as String?,
        indications: indications,
        dosing: dosing,
        contraindications: contraindications,
        cautions: cautions,
        interactions: interactions,
        createdAt: createdAt ?? this.createdAt,
        history: history ?? this.history,
      );

  /// What an edit from [before] changed, for the audit trail.
  Map<String, dynamic> changesFrom(Drug before) {
    final changes = <String, dynamic>{};
    void compare(String field, Object? from, Object? to) {
      if ('$from' != '$to') changes[field] = {'from': from, 'to': to};
    }

    compare('name', before.name, name);
    compare('therapeuticClass', before.therapeuticClass.name, therapeuticClass.name);
    compare('maxDailyDose', before.maxDailyDose, maxDailyDose);
    compare('maxDailyDoseUnit', before.maxDailyDoseUnit, maxDailyDoseUnit);
    compare('indications', before.indications, indications);
    compare('dosing', before.dosing, dosing);
    compare('contraindications', before.contraindications, contraindications);
    compare('cautions', before.cautions, cautions);
    compare('interactions', before.interactions, interactions);
    return changes;
  }
}

/// A drug and its products, as the formulary lists them. [drug] is null
/// while the drugs have not loaded, or for products whose drug is missing:
/// the products still group by name.
class DrugGroup {
  final String name;
  final Drug? drug;
  final List<DrugProduct> products;

  const DrugGroup({required this.name, this.drug, required this.products});

  bool get isActive => products.any((p) => p.isActive);
  bool get isControlled => products.any((p) => p.isControlled);
  bool get isHighAlert => products.any((p) => p.isHighAlert);
  TherapeuticClass get therapeuticClass =>
      drug?.therapeuticClass ?? (products.isEmpty ? TherapeuticClass.other : products.first.therapeuticClass);
}
