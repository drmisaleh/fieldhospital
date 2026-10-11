import '../../app/utils/app_datetime_utils.dart';
import 'labour_record.dart';

// A pregnancy of a female patient. It outlives any one encounter: an ER visit
// in labour and the delivery admission both belong to the same pregnancy.

enum PregnancyStatus {
  active('Active'),
  delivered('Delivered'),
  ended('Ended');

  const PregnancyStatus(this.displayName);
  final String displayName;

  static PregnancyStatus fromString(String? value) => PregnancyStatus.values
      .firstWhere((s) => s.name == value, orElse: () => PregnancyStatus.active);
}

/// Where the expected date of delivery came from. An ultrasound or clinical
/// date is stored; an LMP date is derived.
enum EddSource {
  lmp('LMP'),
  ultrasound('Ultrasound'),
  clinical('Clinical estimate');

  const EddSource(this.displayName);
  final String displayName;

  static EddSource? fromString(String? value) {
    for (final s in EddSource.values) {
      if (s.name == value) return s;
    }
    return null;
  }
}

enum Rhesus {
  positive('Rh +'),
  negative('Rh −');

  const Rhesus(this.displayName);
  final String displayName;

  static Rhesus? fromString(String? value) {
    for (final r in Rhesus.values) {
      if (r.name == value) return r;
    }
    return null;
  }

  /// The RhD of a patient's blood group as the record spells it ("O-",
  /// "AB+"), or null when there is none.
  static Rhesus? ofBloodGroup(String? group) {
    final g = group?.trim() ?? '';
    if (g.endsWith('+')) return Rhesus.positive;
    if (g.endsWith('-')) return Rhesus.negative;
    return null;
  }
}

class Pregnancy {
  final String id;
  final String patientId;
  final PregnancyStatus status;

  /// First day of the last menstrual period (date only).
  final DateTime? lmp;

  /// Expected date of delivery when set from ultrasound or clinically; when
  /// null it is derived from [lmp] (see [effectiveEdd]).
  final DateTime? edd;
  final EddSource? eddSource;
  final int? gravida;
  final int? para;
  final int? abortions;
  final int? livingChildren;
  /// Typed on the antenatal record before 20261230300000. Kept for the
  /// record, never read: the mother's group is the patient's
  /// (Patient.bloodGroup), the one set by a grouping and changed only with a
  /// reason.
  final String? bloodGroup;
  final Rhesus? rhesus;
  final List<String> riskFactors;
  final String? notes;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final DateTime? endedAt;

  const Pregnancy({
    required this.id,
    required this.patientId,
    this.status = PregnancyStatus.active,
    this.lmp,
    this.edd,
    this.eddSource,
    this.gravida,
    this.para,
    this.abortions,
    this.livingChildren,
    this.bloodGroup,
    this.rhesus,
    this.riskFactors = const [],
    this.notes,
    required this.createdAt,
    this.updatedAt,
    this.endedAt,
  });

  /// Risk factors offered as quick picks; any other text may be added.
  static const commonRiskFactors = [
    'Previous caesarean section',
    'Hypertension / pre-eclampsia',
    'Eclampsia',
    'Antepartum haemorrhage',
    'Previous postpartum haemorrhage',
    'Anaemia',
    'Diabetes',
    'Multiple pregnancy',
    'Malpresentation',
    'Preterm labour',
    'Prolonged rupture of membranes',
    'Previous stillbirth',
    'Grand multipara (5 or more)',
    'Maternal age under 18',
    'Maternal age over 35',
    'HIV positive',
  ];

  /// A pregnancy lasts 280 days from the LMP (Naegele's rule).
  static const termDays = 280;

  bool get isActive => status == PregnancyStatus.active;

  static DateTime _day(DateTime d) => DateTime.utc(d.year, d.month, d.day);

  static DateTime eddFromLmp(DateTime lmp) => _day(lmp).add(const Duration(days: termDays));

  /// The stored EDD, else the one derived from the LMP; null when neither is known.
  DateTime? get effectiveEdd => edd != null ? _day(edd!) : (lmp != null ? eddFromLmp(lmp!) : null);

  EddSource? get effectiveEddSource => edd != null ? (eddSource ?? EddSource.clinical) : (lmp != null ? EddSource.lmp : null);

  /// Days of gestation on [date], counted back from the EDD so an ultrasound
  /// date wins over the LMP. Null when neither date is known.
  int? gestationDaysOn(DateTime date) {
    final e = effectiveEdd;
    if (e == null) return null;
    return termDays - e.difference(_day(date)).inDays;
  }

  /// e.g. '32w 4d'; null when unknown or not yet positive.
  String? gestationLabelOn(DateTime date) {
    final days = gestationDaysOn(date);
    if (days == null || days < 0) return null;
    return '${days ~/ 7}w ${days % 7}d';
  }

  /// Gravida and para in the usual short form, e.g. 'G3 P1+1 (1 living)'.
  String get obstetricSummary {
    final parts = <String>[
      'G${gravida ?? '?'}',
      'P${para ?? '?'}+${abortions ?? 0}',
    ];
    final living = livingChildren == null ? '' : ' ($livingChildren living)';
    return '${parts.join(' ')}$living';
  }

  Pregnancy copyWith({
    String? id,
    PregnancyStatus? status,
    DateTime? lmp,
    DateTime? edd,
    EddSource? eddSource,
    int? gravida,
    int? para,
    int? abortions,
    int? livingChildren,
    String? bloodGroup,
    Rhesus? rhesus,
    List<String>? riskFactors,
    String? notes,
    DateTime? updatedAt,
    DateTime? endedAt,
    bool clearLmp = false,
    bool clearEdd = false,
  }) {
    return Pregnancy(
      id: id ?? this.id,
      patientId: patientId,
      status: status ?? this.status,
      lmp: clearLmp ? null : (lmp ?? this.lmp),
      edd: clearEdd ? null : (edd ?? this.edd),
      eddSource: clearEdd ? null : (eddSource ?? this.eddSource),
      gravida: gravida ?? this.gravida,
      para: para ?? this.para,
      abortions: abortions ?? this.abortions,
      livingChildren: livingChildren ?? this.livingChildren,
      bloodGroup: bloodGroup ?? this.bloodGroup,
      rhesus: rhesus ?? this.rhesus,
      riskFactors: riskFactors ?? this.riskFactors,
      notes: notes ?? this.notes,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      endedAt: endedAt ?? this.endedAt,
    );
  }

  static String? _dateOnly(DateTime? d) => d == null
      ? null
      : '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static DateTime? _parseDateOnly(dynamic v) {
    if (v == null) return null;
    final parsed = DateTime.tryParse(v.toString());
    return parsed == null ? null : DateTime(parsed.year, parsed.month, parsed.day);
  }

  /// The row to write: what the app owns. created_at, updated_at, ended_at
  /// and created_by are the database's.
  Map<String, dynamic> toMap() => {
        'id': id,
        'patientId': patientId,
        'status': status.name,
        'lmp': _dateOnly(lmp),
        'edd': _dateOnly(edd),
        'eddSource': edd == null ? null : (eddSource ?? EddSource.clinical).name,
        'gravida': gravida,
        'para': para,
        'abortions': abortions,
        'livingChildren': livingChildren,
        'bloodGroup': bloodGroup,
        'rhesus': rhesus?.name,
        'riskFactors': riskFactors,
        'notes': notes,
      };

  factory Pregnancy.fromMap(Map<String, dynamic> map, {String? docId}) {
    int? asInt(dynamic v) => (v as num?)?.toInt();
    final rawRisks = map['riskFactors'] ?? map['risk_factors'];
    return Pregnancy(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? map['patient_id'] ?? '',
      status: PregnancyStatus.fromString(map['status']),
      lmp: _parseDateOnly(map['lmp']),
      edd: _parseDateOnly(map['edd']),
      eddSource: EddSource.fromString(map['eddSource'] ?? map['edd_source']),
      gravida: asInt(map['gravida']),
      para: asInt(map['para']),
      abortions: asInt(map['abortions']),
      livingChildren: asInt(map['livingChildren'] ?? map['living_children']),
      bloodGroup: map['bloodGroup'] ?? map['blood_group'],
      rhesus: Rhesus.fromString(map['rhesus']),
      riskFactors: rawRisks is List ? rawRisks.map((e) => e.toString()).toList() : const [],
      notes: map['notes'],
      createdAt: AppDateTimeUtils.parseToLocal(map['createdAt'] ?? map['created_at']) ?? DateTime.now(),
      updatedAt: AppDateTimeUtils.parseToLocal(map['updatedAt'] ?? map['updated_at']),
      endedAt: AppDateTimeUtils.parseToLocal(map['endedAt'] ?? map['ended_at']),
    );
  }
}

enum MaternityStatusKind { inLabour, pregnant, postnatal }

/// Where a patient stands in her maternity care, for the portals' cards and
/// boards: in labour, pregnant, or within the postnatal period.
class MaternityStatus {
  final MaternityStatusKind kind;
  final String label;
  final Pregnancy pregnancy;

  const MaternityStatus(this.kind, this.label, this.pregnancy);

  /// A delivered mother stays in view for the postnatal period.
  static const postnatalDays = 42;

  /// [patientId]'s status on [now], or null when none applies. An open labour
  /// outranks the pregnancy it belongs to.
  static MaternityStatus? of(
    String patientId,
    Iterable<Pregnancy> pregnancies,
    Iterable<LabourRecord> openLabours,
    DateTime now,
  ) {
    Pregnancy? active;
    Pregnancy? delivered;
    for (final p in pregnancies) {
      if (p.patientId != patientId) continue;
      if (p.isActive) {
        active = p;
      } else if (p.status == PregnancyStatus.delivered && p.endedAt != null &&
          (delivered == null || p.endedAt!.isAfter(delivered.endedAt!))) {
        delivered = p;
      }
    }
    if (active != null) {
      final ga = active.gestationLabelOn(now);
      final inLabour = openLabours.any((l) => l.isOpen && l.pregnancyId == active!.id);
      return inLabour
          ? MaternityStatus(MaternityStatusKind.inLabour, ga == null ? 'In labour' : 'In labour · $ga', active)
          : MaternityStatus(MaternityStatusKind.pregnant, ga == null ? 'Pregnant' : 'Pregnant · $ga', active);
    }
    if (delivered != null) {
      final ended = delivered.endedAt!;
      final day = DateTime(now.year, now.month, now.day)
          .difference(DateTime(ended.year, ended.month, ended.day))
          .inDays;
      if (day >= 0 && day <= postnatalDays) {
        return MaternityStatus(MaternityStatusKind.postnatal, 'Postnatal day $day', delivered);
      }
    }
    return null;
  }
}
