import '../../app/utils/app_datetime_utils.dart';

// What kind of therapy a medication order is and, for fluids, why and what is
// given. See docs/fluid-therapy-design.md §3.

/// Stored in `medication_orders.therapy_category`. Decides where a dose's
/// volume lands in the fluid balance (see FluidPosting).
enum TherapyCategory {
  medication,
  ivFluid,
  bloodProduct;

  String get displayName {
    switch (this) {
      case TherapyCategory.medication:
        return 'Medication';
      case TherapyCategory.ivFluid:
        return 'IV Fluid';
      case TherapyCategory.bloodProduct:
        return 'Blood Product';
    }
  }

  static TherapyCategory fromString(String? value) {
    for (final c in TherapyCategory.values) {
      if (c.name == value) return c;
    }
    return TherapyCategory.medication;
  }
}

enum FluidPurpose {
  maintenance,
  bolus,
  replacement,
  deficit,
  linePatency,
  volumeExpansion,
  transfusion,
  nutrition;

  String get displayName {
    switch (this) {
      case FluidPurpose.maintenance:
        return 'Maintenance';
      case FluidPurpose.bolus:
        return 'Resuscitation / Bolus';
      case FluidPurpose.replacement:
        return 'Replacement';
      case FluidPurpose.deficit:
        return 'Deficit Correction';
      case FluidPurpose.linePatency:
        return 'Line Patency';
      case FluidPurpose.volumeExpansion:
        return 'Volume Expansion';
      case FluidPurpose.transfusion:
        return 'Transfusion';
      case FluidPurpose.nutrition:
        return 'Parenteral Nutrition';
    }
  }

  static FluidPurpose? fromString(String? value) {
    for (final p in FluidPurpose.values) {
      if (p.name == value) return p;
    }
    return null;
  }
}

enum FluidClass {
  crystalloidIsotonic,
  crystalloidHypotonic,
  crystalloidHypertonic,
  dextrose,
  colloidSynthetic,
  albumin,
  bloodComponent,
  parenteralNutrition;

  String get displayName {
    switch (this) {
      case FluidClass.crystalloidIsotonic:
        return 'Isotonic Crystalloid';
      case FluidClass.crystalloidHypotonic:
        return 'Hypotonic Crystalloid';
      case FluidClass.crystalloidHypertonic:
        return 'Hypertonic Crystalloid';
      case FluidClass.dextrose:
        return 'Dextrose';
      case FluidClass.colloidSynthetic:
        return 'Synthetic Colloid';
      case FluidClass.albumin:
        return 'Albumin';
      case FluidClass.bloodComponent:
        return 'Blood Component';
      case FluidClass.parenteralNutrition:
        return 'Parenteral Nutrition';
    }
  }

  static FluidClass? fromString(String? value) {
    for (final c in FluidClass.values) {
      if (c.name == value) return c;
    }
    return null;
  }
}

/// Why and what a fluid or blood order gives. Stored in
/// `medication_orders.fluid_profile` (jsonb, camelCase keys). Required for
/// [TherapyCategory.ivFluid] and [TherapyCategory.bloodProduct] orders; null
/// for medications.
class FluidProfile {
  final FluidPurpose purpose;
  final FluidClass fluidClass;
  final String? productId;
  final double? totalVolumeMl;
  final int? bolusDurationMinutes; // e.g. 500 mL over 30 min
  final double? doseMlPerKg; // weight-based ordering, e.g. 30 mL/kg
  final double? weightKgUsed; // the weight the dose was calculated against
  final DateTime? weightRecordedAt;
  final bool weightEstimated;
  final int? maxRepeats; // bolus: "may repeat x2"
  final String? reassessCriteria;
  final String? stopCriteria;
  final double? maxTotalVolumeMl;

  const FluidProfile({
    required this.purpose,
    required this.fluidClass,
    this.productId,
    this.totalVolumeMl,
    this.bolusDurationMinutes,
    this.doseMlPerKg,
    this.weightKgUsed,
    this.weightRecordedAt,
    this.weightEstimated = false,
    this.maxRepeats,
    this.reassessCriteria,
    this.stopCriteria,
    this.maxTotalVolumeMl,
  });

  Map<String, dynamic> toMap() {
    return {
      'purpose': purpose.name,
      'fluidClass': fluidClass.name,
      if (productId != null) 'productId': productId,
      if (totalVolumeMl != null) 'totalVolumeMl': totalVolumeMl,
      if (bolusDurationMinutes != null) 'bolusDurationMinutes': bolusDurationMinutes,
      if (doseMlPerKg != null) 'doseMlPerKg': doseMlPerKg,
      if (weightKgUsed != null) 'weightKgUsed': weightKgUsed,
      if (weightRecordedAt != null)
        'weightRecordedAt': AppDateTimeUtils.toUtcIso(weightRecordedAt),
      if (weightEstimated) 'weightEstimated': true,
      if (maxRepeats != null) 'maxRepeats': maxRepeats,
      if (reassessCriteria != null) 'reassessCriteria': reassessCriteria,
      if (stopCriteria != null) 'stopCriteria': stopCriteria,
      if (maxTotalVolumeMl != null) 'maxTotalVolumeMl': maxTotalVolumeMl,
    };
  }

  /// The profile stored in [value], or null when there is none or it names
  /// a purpose or fluid class this build doesn't know.
  static FluidProfile? tryFromMap(Object? value) {
    if (value is! Map) return null;
    final map = Map<String, dynamic>.from(value);
    final purpose = FluidPurpose.fromString(map['purpose']?.toString());
    final fluidClass = FluidClass.fromString(map['fluidClass']?.toString());
    if (purpose == null || fluidClass == null) return null;
    return FluidProfile(
      purpose: purpose,
      fluidClass: fluidClass,
      productId: map['productId']?.toString(),
      totalVolumeMl: (map['totalVolumeMl'] as num?)?.toDouble(),
      bolusDurationMinutes: (map['bolusDurationMinutes'] as num?)?.toInt(),
      doseMlPerKg: (map['doseMlPerKg'] as num?)?.toDouble(),
      weightKgUsed: (map['weightKgUsed'] as num?)?.toDouble(),
      weightRecordedAt: AppDateTimeUtils.parseToLocal(map['weightRecordedAt']),
      weightEstimated: map['weightEstimated'] == true,
      maxRepeats: (map['maxRepeats'] as num?)?.toInt(),
      reassessCriteria: map['reassessCriteria']?.toString(),
      stopCriteria: map['stopCriteria']?.toString(),
      maxTotalVolumeMl: (map['maxTotalVolumeMl'] as num?)?.toDouble(),
    );
  }
}
