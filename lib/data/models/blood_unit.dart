import '../../app/utils/app_datetime_utils.dart';

// A physical bag of blood (docs/blood-bank-design.md §3.2). One identity, one
// lifecycle, and the shelf-life rules that decide when it may no longer be
// given.
//
// Every rule here has a counterpart in 20260916400000_blood_unit_registry.sql
// and the database is the authority: the server decides, and this decides the
// same way so the blood bank can see the answer before it asks. The parity
// test reads the migration and fails if the two drift apart.

/// The components a unit can be.
enum BloodComponent {
  wholeBlood('Whole blood'),
  prbc('Packed red cells'),
  ffp('Fresh frozen plasma'),
  platelets('Platelets'),
  cryoprecipitate('Cryoprecipitate');

  final String displayName;

  const BloodComponent(this.displayName);

  /// Whether this component is issued frozen, and so has a life after thawing
  /// that is shorter than its frozen date.
  bool get isFrozen =>
      this == BloodComponent.ffp || this == BloodComponent.cryoprecipitate;

  /// Whether this component carries red cells, and so must match on RhD.
  bool get isCellular =>
      this == BloodComponent.wholeBlood ||
      this == BloodComponent.prbc ||
      this == BloodComponent.platelets;

  static BloodComponent fromName(String? value) =>
      BloodComponent.values.firstWhere(
        (c) => c.name == value,
        orElse: () => BloodComponent.prbc,
      );
}

enum AboGroup {
  o('O'),
  a('A'),
  b('B'),
  ab('AB');

  final String label;

  const AboGroup(this.label);

  static AboGroup fromName(String? value) => AboGroup.values.firstWhere(
        (g) => g.name == value,
        orElse: () => AboGroup.o,
      );
}

enum RhD {
  positive('+', 'RhD positive'),
  negative('−', 'RhD negative');

  /// The sign in a group label: "O−". A minus sign, not a hyphen, so it
  /// cannot be misread at a glance on a label.
  final String sign;
  final String displayName;

  const RhD(this.sign, this.displayName);

  static RhD fromName(String? value) => RhD.values.firstWhere(
        (r) => r.name == value,
        orElse: () => RhD.negative,
      );
}

/// Where a unit is in its life. Phase 1 writes quarantine, available and
/// discarded; the rest arrive with crossmatch, issue and the bedside.
enum BloodUnitStatus {
  quarantine('In quarantine'),
  available('Available'),
  reserved('Reserved'),
  crossmatched('Crossmatched'),
  issued('Issued'),
  transfused('Transfused'),
  returned('Returned'),
  discarded('Discarded');

  final String displayName;

  const BloodUnitStatus(this.displayName);

  /// A unit that is finished with, either way.
  bool get isTerminal =>
      this == BloodUnitStatus.transfused || this == BloodUnitStatus.discarded;

  /// Held for one named patient.
  bool get isHeld =>
      this == BloodUnitStatus.reserved ||
      this == BloodUnitStatus.crossmatched ||
      this == BloodUnitStatus.issued ||
      this == BloodUnitStatus.transfused;

  static BloodUnitStatus fromName(String? value) =>
      BloodUnitStatus.values.firstWhere(
        (s) => s.name == value,
        orElse: () => BloodUnitStatus.quarantine,
      );
}

/// The assays a unit must pass before it leaves quarantine.
enum BloodScreeningAssay {
  hiv('HIV'),
  hbsag('HBsAg'),
  hcv('HCV'),
  syphilis('Syphilis'),
  malaria('Malaria');

  final String displayName;

  const BloodScreeningAssay(this.displayName);
}

enum ScreeningResult { pending, nonReactive, reactive }

/// One assay's result.
class BloodScreening {
  final ScreeningResult result;
  final String? method;
  final DateTime? testedAt;
  final String? testedById;

  const BloodScreening({
    required this.result,
    this.method,
    this.testedAt,
    this.testedById,
  });

  Map<String, dynamic> toMap() => {
        'result': result.name,
        if (method != null) 'method': method,
        if (testedAt != null) 'testedAt': AppDateTimeUtils.toUtcIso(testedAt),
        if (testedById != null) 'testedById': testedById,
      };

  factory BloodScreening.fromMap(Map<String, dynamic> map) => BloodScreening(
        result: ScreeningResult.values.firstWhere(
          (r) => r.name == map['result'],
          orElse: () => ScreeningResult.pending,
        ),
        method: map['method'],
        testedAt: AppDateTimeUtils.parseToLocal(map['testedAt']),
        testedById: map['testedById'],
      );
}

class BloodUnit {
  final String id;
  final String donationNumber;
  final BloodComponent component;
  final AboGroup abo;
  final RhD rh;

  /// Fresh whole blood from a walking panel: 24 hours, not 35 days.
  final bool isFresh;
  final double volumeMl;
  final DateTime collectedAt;
  final DateTime expiresAt;
  final DateTime? thawedAt;
  final BloodUnitStatus status;
  final String locationCode;
  final Map<BloodScreeningAssay, BloodScreening> screening;
  final String? donorId;
  final String? supplierRef;
  final String? reservedForPatientId;
  final DateTime? issuedAt;
  final DateTime? discardedAt;
  final String? discardReason;

  const BloodUnit({
    required this.id,
    required this.donationNumber,
    required this.component,
    required this.abo,
    required this.rh,
    required this.volumeMl,
    required this.collectedAt,
    required this.expiresAt,
    this.isFresh = false,
    this.thawedAt,
    this.status = BloodUnitStatus.quarantine,
    this.locationCode = 'bloodbank',
    this.screening = const {},
    this.donorId,
    this.supplierRef,
    this.reservedForPatientId,
    this.issuedAt,
    this.discardedAt,
    this.discardReason,
  });

  /// "O−", "AB+".
  String get groupLabel => '${abo.label}${rh.sign}';

  /// "Packed red cells O−".
  String get displayName => '${component.displayName} $groupLabel';

  /// The expiry a unit of [component] gets when the blood bank states none.
  /// Mirrors blood_default_expiry.
  static DateTime defaultExpiry(
    BloodComponent component,
    bool isFresh,
    DateTime collectedAt,
  ) {
    if (isFresh) return collectedAt.add(const Duration(hours: 24));
    switch (component) {
      case BloodComponent.wholeBlood:
        return collectedAt.add(const Duration(days: 35));
      case BloodComponent.prbc:
        return collectedAt.add(const Duration(days: 42));
      case BloodComponent.platelets:
        return collectedAt.add(const Duration(days: 5));
      case BloodComponent.ffp:
      case BloodComponent.cryoprecipitate:
        // 36 months frozen.
        return DateTime(
          collectedAt.year + 3,
          collectedAt.month,
          collectedAt.day,
          collectedAt.hour,
          collectedAt.minute,
          collectedAt.second,
        );
    }
  }

  /// The limit a thaw imposes: plasma is good for 24 hours after thawing and
  /// cryoprecipitate for 4, however long the frozen date had left. Mirrors
  /// blood_unit_use_by.
  static DateTime useByFor({
    required BloodComponent component,
    required DateTime expiresAt,
    DateTime? thawedAt,
  }) {
    if (thawedAt == null) return expiresAt;
    switch (component) {
      case BloodComponent.ffp:
        final limit = thawedAt.add(const Duration(hours: 24));
        return limit.isBefore(expiresAt) ? limit : expiresAt;
      case BloodComponent.cryoprecipitate:
        final limit = thawedAt.add(const Duration(hours: 4));
        return limit.isBefore(expiresAt) ? limit : expiresAt;
      case BloodComponent.wholeBlood:
      case BloodComponent.prbc:
      case BloodComponent.platelets:
        return expiresAt;
    }
  }

  /// When this unit must be used by.
  DateTime get useBy =>
      useByFor(component: component, expiresAt: expiresAt, thawedAt: thawedAt);

  bool expiredAt(DateTime now) => !now.isBefore(useBy);

  /// Whether every mandatory assay is recorded non-reactive. Mirrors
  /// blood_screening_complete.
  bool get screeningComplete => BloodScreeningAssay.values.every(
        (a) => screening[a]?.result == ScreeningResult.nonReactive,
      );

  /// Any reactive assay: the unit is discarded and never returns to stock.
  bool get screeningReactive => screening.values
      .any((s) => s.result == ScreeningResult.reactive);

  /// Whether this unit may be given to a patient at [now]: on the shelf for
  /// them, in date, and screened. Compatibility is a separate question, and
  /// the server's (phase 2).
  bool issuableAt(DateTime now) =>
      status == BloodUnitStatus.crossmatched &&
      !expiredAt(now) &&
      screeningComplete;

  Map<String, dynamic> toMap() => {
        'id': id,
        'donation_number': donationNumber,
        'component': component.name,
        'abo': abo.name,
        'rh': rh.name,
        'is_fresh': isFresh,
        'volume_ml': volumeMl,
        'collected_at': AppDateTimeUtils.toUtcIsoRequired(collectedAt),
        'expires_at': AppDateTimeUtils.toUtcIsoRequired(expiresAt),
        'thawed_at': AppDateTimeUtils.toUtcIso(thawedAt),
        'status': status.name,
        'location_code': locationCode,
        'screening': {
          for (final entry in screening.entries)
            entry.key.name: entry.value.toMap(),
        },
        'donor_id': donorId,
        'supplier_ref': supplierRef,
        'reserved_for_patient_id': reservedForPatientId,
        'issued_at': AppDateTimeUtils.toUtcIso(issuedAt),
        'discarded_at': AppDateTimeUtils.toUtcIso(discardedAt),
        'discard_reason': discardReason,
      };

  factory BloodUnit.fromMap(Map<String, dynamic> map) {
    final rawScreening = map['screening'];
    return BloodUnit(
      id: map['id'] ?? '',
      donationNumber: map['donation_number'] ?? '',
      component: BloodComponent.fromName(map['component']),
      abo: AboGroup.fromName(map['abo']),
      rh: RhD.fromName(map['rh']),
      isFresh: map['is_fresh'] ?? false,
      volumeMl: (map['volume_ml'] as num?)?.toDouble() ?? 0,
      collectedAt: AppDateTimeUtils.parseToLocalRequired(map['collected_at']),
      expiresAt: AppDateTimeUtils.parseToLocalRequired(map['expires_at']),
      thawedAt: AppDateTimeUtils.parseToLocal(map['thawed_at']),
      status: BloodUnitStatus.fromName(map['status']),
      locationCode: map['location_code'] ?? 'bloodbank',
      screening: rawScreening is Map
          ? {
              for (final assay in BloodScreeningAssay.values)
                if (rawScreening[assay.name] is Map)
                  assay: BloodScreening.fromMap(
                    Map<String, dynamic>.from(rawScreening[assay.name]),
                  ),
            }
          : const {},
      donorId: map['donor_id'],
      supplierRef: map['supplier_ref'],
      reservedForPatientId: map['reserved_for_patient_id'],
      issuedAt: AppDateTimeUtils.parseToLocal(map['issued_at']),
      discardedAt: AppDateTimeUtils.parseToLocal(map['discarded_at']),
      discardReason: map['discard_reason'],
    );
  }
}
