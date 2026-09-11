import '../../app/utils/app_datetime_utils.dart';

/// Clinical fluid balance record — tracks both inputs and outputs.
///
/// Each row of `fluid_records` is a single fluid event (e.g. 500 mL IV NS,
/// 200 mL urine output). Most intake is posted from the MAR — a given dose,
/// an infusion event, the hourly count of a running infusion — and carries
/// the order and MAR record it came from; those rows are corrected on the
/// MAR, not here. See docs/fluid-therapy-design.md §7.
class FluidRecord {
  final String id;
  final String patientId;
  final String encounterId;

  /// Clinical time the fluid event occurred (not the write time).
  final DateTime timestamp;

  final FluidDirection direction;
  final FluidCategory category;

  /// Volume in millilitres.
  final double volume;

  /// Free-text note (e.g. "running wide open", "colour: amber").
  final String? notes;

  final String? recordedBy;
  final String? recordedById;
  final FluidRecordStatus status;

  /// Write timestamp — not the clinical timestamp.
  final DateTime? createdAt;

  /// Where the entry came from: entered by hand, or posted from the MAR.
  final FluidRecordSource source;

  /// The medication order a posted entry's volume belongs to.
  final String? medicationOrderId;

  /// The MAR record that posted it — null for an hourly count of a running
  /// infusion, which no MAR event made.
  final String? medicationAdministrationId;

  /// The order's FluidClass name, e.g. "crystalloidIsotonic".
  final String? fluidClass;

  /// The span of a continuous infusion this entry counts; null otherwise.
  final DateTime? coversFrom;
  final DateTime? coversTo;

  /// The surgical case a theatre entry came from.
  final String? surgeryId;

  FluidRecord({
    required this.id,
    required this.patientId,
    required this.encounterId,
    required this.timestamp,
    required this.direction,
    required this.category,
    required this.volume,
    this.notes,
    this.recordedBy,
    this.recordedById,
    this.status = FluidRecordStatus.active,
    this.createdAt,
    this.source = FluidRecordSource.manual,
    this.medicationOrderId,
    this.medicationAdministrationId,
    this.fluidClass,
    this.coversFrom,
    this.coversTo,
    this.surgeryId,
  });

  /// Posted from the MAR rather than entered by hand.
  bool get isAutomatic => source != FluidRecordSource.manual;

  FluidRecord copyWith({
    String? id,
    String? patientId,
    String? encounterId,
    DateTime? timestamp,
    FluidDirection? direction,
    FluidCategory? category,
    double? volume,
    String? notes,
    String? recordedBy,
    String? recordedById,
    FluidRecordStatus? status,
    DateTime? createdAt,
    FluidRecordSource? source,
    String? medicationOrderId,
    String? medicationAdministrationId,
    String? fluidClass,
    DateTime? coversFrom,
    DateTime? coversTo,
    String? surgeryId,
  }) {
    return FluidRecord(
      id: id ?? this.id,
      patientId: patientId ?? this.patientId,
      encounterId: encounterId ?? this.encounterId,
      timestamp: timestamp ?? this.timestamp,
      direction: direction ?? this.direction,
      category: category ?? this.category,
      volume: volume ?? this.volume,
      notes: notes ?? this.notes,
      recordedBy: recordedBy ?? this.recordedBy,
      recordedById: recordedById ?? this.recordedById,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      source: source ?? this.source,
      medicationOrderId: medicationOrderId ?? this.medicationOrderId,
      medicationAdministrationId:
          medicationAdministrationId ?? this.medicationAdministrationId,
      fluidClass: fluidClass ?? this.fluidClass,
      coversFrom: coversFrom ?? this.coversFrom,
      coversTo: coversTo ?? this.coversTo,
      surgeryId: surgeryId ?? this.surgeryId,
    );
  }

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'timestamp': AppDateTimeUtils.toUtcIsoRequired(timestamp),
      'direction': direction.name,
      'category': category.name,
      'volume': volume,
      'status': status.name,
      'source': source.name,
    };
    if (notes != null) map['notes'] = notes;
    if (recordedBy != null) map['recordedBy'] = recordedBy;
    if (recordedById != null) map['recordedById'] = recordedById;
    if (createdAt != null) map['createdAt'] = AppDateTimeUtils.toUtcIso(createdAt);
    if (medicationOrderId != null) map['medicationOrderId'] = medicationOrderId;
    if (medicationAdministrationId != null) {
      map['medicationAdministrationId'] = medicationAdministrationId;
    }
    if (fluidClass != null) map['fluidClass'] = fluidClass;
    if (coversFrom != null) map['coversFrom'] = AppDateTimeUtils.toUtcIso(coversFrom);
    if (coversTo != null) map['coversTo'] = AppDateTimeUtils.toUtcIso(coversTo);
    if (surgeryId != null) map['surgeryId'] = surgeryId;
    return map;
  }

  factory FluidRecord.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    return FluidRecord(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'] ?? '',
      timestamp: AppDateTimeUtils.parseToLocalRequired(map['timestamp']),
      direction: FluidDirection.values.firstWhere(
        (e) => e.name == map['direction'],
        orElse: () => FluidDirection.input,
      ),
      category: FluidCategory.values.firstWhere(
        (e) => e.name == map['category'],
        orElse: () => FluidCategory.other,
      ),
      volume: (map['volume'] as num?)?.toDouble() ?? 0.0,
      notes: map['notes'],
      recordedBy: map['recordedBy'],
      recordedById: map['recordedById'],
      status: FluidRecordStatus.values.firstWhere(
        (e) => e.name == map['status'],
        orElse: () => FluidRecordStatus.active,
      ),
      createdAt: AppDateTimeUtils.parseToLocal(map['createdAt']),
      source: FluidRecordSource.fromString(map['source']?.toString()),
      medicationOrderId: map['medicationOrderId']?.toString(),
      medicationAdministrationId: map['medicationAdministrationId']?.toString(),
      fluidClass: map['fluidClass']?.toString(),
      coversFrom: AppDateTimeUtils.parseToLocal(map['coversFrom']),
      coversTo: AppDateTimeUtils.parseToLocal(map['coversTo']),
      surgeryId: map['surgeryId']?.toString(),
    );
  }
}

// ---------------------------------------------------------------------------
// Supporting enums
// ---------------------------------------------------------------------------

enum FluidDirection {
  input,
  output;

  String get displayName {
    switch (this) {
      case FluidDirection.input:
        return 'Input';
      case FluidDirection.output:
        return 'Output';
    }
  }
}

enum FluidCategory {
  // Inputs
  oral,
  ivFluid,
  bloodProduct,
  enteralFeeding,
  parenteralNutrition,
  medicationFluid,
  // Outputs
  urine,
  nasogastric,
  drain,
  stoma,
  vomitus,
  stool,
  // Shared
  other;

  /// Whether this category is a valid INPUT category.
  bool get isInputCategory => const {
        FluidCategory.oral,
        FluidCategory.ivFluid,
        FluidCategory.bloodProduct,
        FluidCategory.enteralFeeding,
        FluidCategory.parenteralNutrition,
        FluidCategory.medicationFluid,
        FluidCategory.other,
      }.contains(this);

  /// Whether this category is a valid OUTPUT category.
  bool get isOutputCategory => const {
        FluidCategory.urine,
        FluidCategory.nasogastric,
        FluidCategory.drain,
        FluidCategory.stoma,
        FluidCategory.vomitus,
        FluidCategory.stool,
        FluidCategory.other,
      }.contains(this);

  String get displayName {
    switch (this) {
      case FluidCategory.oral:
        return 'Oral';
      case FluidCategory.ivFluid:
        return 'IV Fluid';
      case FluidCategory.bloodProduct:
        return 'Blood Product';
      case FluidCategory.enteralFeeding:
        return 'Enteral Feeding';
      case FluidCategory.parenteralNutrition:
        return 'Parenteral Nutrition';
      case FluidCategory.medicationFluid:
        return 'Medication Fluid';
      case FluidCategory.urine:
        return 'Urine';
      case FluidCategory.nasogastric:
        return 'Nasogastric / OG';
      case FluidCategory.drain:
        return 'Drain';
      case FluidCategory.stoma:
        return 'Stoma';
      case FluidCategory.vomitus:
        return 'Vomitus';
      case FluidCategory.stool:
        return 'Stool';
      case FluidCategory.other:
        return 'Other';
    }
  }
}

enum FluidRecordStatus {
  active,
  cancelled,
  amended;

  String get displayName {
    switch (this) {
      case FluidRecordStatus.active:
        return 'Active';
      case FluidRecordStatus.cancelled:
        return 'Cancelled';
      case FluidRecordStatus.amended:
        return 'Amended';
    }
  }
}

/// Where a fluid entry came from. Stored in `fluid_records.source`.
enum FluidRecordSource {
  manual,
  mar, // a given dose on the MAR
  infusion, // a continuous infusion's events and hourly count
  transfusion, // a blood product
  theatre; // anaesthesia totals (Phase 5)

  /// The badge the balance shows beside a posted entry.
  String get badgeLabel {
    switch (this) {
      case FluidRecordSource.manual:
        return '';
      case FluidRecordSource.mar:
        return 'MAR';
      case FluidRecordSource.infusion:
        return 'Infusion';
      case FluidRecordSource.transfusion:
        return 'Transfusion';
      case FluidRecordSource.theatre:
        return 'Theatre';
    }
  }

  static FluidRecordSource fromString(String? value) {
    for (final s in FluidRecordSource.values) {
      if (s.name == value) return s;
    }
    return FluidRecordSource.manual;
  }
}
