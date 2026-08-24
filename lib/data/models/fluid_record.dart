import '../../app/utils/app_datetime_utils.dart';

/// Clinical fluid balance record — tracks both inputs and outputs.
///
/// Each document in the `fluidRecords` Firestore collection represents a
/// single fluid event (e.g. 500 mL IV NS, 200 mL urine output).
class FluidRecord {
  final String id;
  final String patientId;
  final String encounterId;

  /// Clinical time the fluid event occurred (not Firestore write time).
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

  /// Firestore write timestamp — not the clinical timestamp.
  final DateTime? createdAt;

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
  });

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
    };
    if (notes != null) map['notes'] = notes;
    if (recordedBy != null) map['recordedBy'] = recordedBy;
    if (recordedById != null) map['recordedById'] = recordedById;
    if (createdAt != null) map['createdAt'] = AppDateTimeUtils.toUtcIso(createdAt);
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
