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
  nutrition,
  burnResuscitation;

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
        return 'Albumin / Colloid';
      case FluidPurpose.transfusion:
        return 'Transfusion';
      case FluidPurpose.nutrition:
        return 'Parenteral Nutrition';
      case FluidPurpose.burnResuscitation:
        return 'Burn Resuscitation';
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

enum BloodComponent {
  prbc,
  wholeBlood,
  ffp,
  platelets,
  cryoprecipitate;

  String get displayName {
    switch (this) {
      case BloodComponent.prbc:
        return 'Packed Red Blood Cells';
      case BloodComponent.wholeBlood:
        return 'Whole Blood';
      case BloodComponent.ffp:
        return 'Fresh Frozen Plasma';
      case BloodComponent.platelets:
        return 'Platelet Concentrate';
      case BloodComponent.cryoprecipitate:
        return 'Cryoprecipitate';
    }
  }

  static BloodComponent? fromString(String? value) {
    for (final c in BloodComponent.values) {
      if (c.name == value) return c;
    }
    return null;
  }
}

enum CrossmatchStatus {
  crossmatched,
  typeSpecific,
  emergencyUncrossmatchedONeg;

  String get displayName {
    switch (this) {
      case CrossmatchStatus.crossmatched:
        return 'Crossmatched';
      case CrossmatchStatus.typeSpecific:
        return 'Type-specific';
      case CrossmatchStatus.emergencyUncrossmatchedONeg:
        return 'Emergency uncrossmatched (O neg)';
    }
  }

  static CrossmatchStatus fromString(String? value) {
    for (final c in CrossmatchStatus.values) {
      if (c.name == value) return c;
    }
    return CrossmatchStatus.crossmatched;
  }
}

/// A blood order's transfusion detail (docs/fluid-therapy-design.md §4.4).
/// [maxDurationMinutes] is per unit and may not exceed 240.
class BloodProductDetails {
  static const int maxAllowedDurationMinutes = 240;

  final BloodComponent component;
  final int units;
  final double? volumeMlPerUnit;
  final CrossmatchStatus crossmatchStatus;
  final String? crossmatchId;
  final String? aboRhRequirement;
  final bool filterRequired;
  final int maxDurationMinutes;
  final String? indication;
  final bool consentRecorded;
  final String? emergencyReason;
  final int? mtpPack; // the massive transfusion pack this order belongs to

  const BloodProductDetails({
    required this.component,
    required this.units,
    this.volumeMlPerUnit,
    this.crossmatchStatus = CrossmatchStatus.crossmatched,
    this.crossmatchId,
    this.aboRhRequirement,
    this.filterRequired = true,
    this.maxDurationMinutes = 120,
    this.indication,
    this.consentRecorded = false,
    this.emergencyReason,
    this.mtpPack,
  });

  Map<String, dynamic> toMap() {
    return {
      'component': component.name,
      'units': units,
      if (volumeMlPerUnit != null) 'volumeMlPerUnit': volumeMlPerUnit,
      'crossmatchStatus': crossmatchStatus.name,
      if (crossmatchId != null) 'crossmatchId': crossmatchId,
      if (aboRhRequirement != null) 'aboRhRequirement': aboRhRequirement,
      'filterRequired': filterRequired,
      'maxDurationMinutes': maxDurationMinutes,
      if (indication != null) 'indication': indication,
      'consentRecorded': consentRecorded,
      if (emergencyReason != null) 'emergencyReason': emergencyReason,
      if (mtpPack != null) 'mtpPack': mtpPack,
    };
  }

  static BloodProductDetails? tryFromMap(Object? value) {
    if (value is! Map) return null;
    final map = Map<String, dynamic>.from(value);
    final component = BloodComponent.fromString(map['component']?.toString());
    if (component == null) return null;
    return BloodProductDetails(
      component: component,
      units: (map['units'] as num?)?.toInt() ?? 1,
      volumeMlPerUnit: (map['volumeMlPerUnit'] as num?)?.toDouble(),
      crossmatchStatus: CrossmatchStatus.fromString(map['crossmatchStatus']?.toString()),
      crossmatchId: map['crossmatchId']?.toString(),
      aboRhRequirement: map['aboRhRequirement']?.toString(),
      filterRequired: map['filterRequired'] != false,
      maxDurationMinutes: (map['maxDurationMinutes'] as num?)?.toInt() ?? 120,
      indication: map['indication']?.toString(),
      consentRecorded: map['consentRecorded'] == true,
      emergencyReason: map['emergencyReason']?.toString(),
      mtpPack: (map['mtpPack'] as num?)?.toInt(),
    );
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
  final double? potassiumMmolPerL; // KCl added to the bag
  final String? replaceOutput; // FluidCategory name of the loss replaced, e.g. "nasogastric"
  final double? replacementRatio; // 1.0 = mL for mL
  final int? replacementWindowHours;
  final double? deficitPercent;
  final int? deficitHours;

  /// Burn resuscitation. The burn's time is stored because Parkland's first
  /// 8 hours run from it — without it a reopened order cannot say what rate
  /// to run, only what the total was.
  final double? tbsaPercent;
  final DateTime? burnTime;
  final double? burnFluidGivenMl;

  final String? justification; // required for HES
  final double? concentrationPercent; // albumin: 5, 20, 25
  final BloodProductDetails? blood;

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
    this.potassiumMmolPerL,
    this.replaceOutput,
    this.replacementRatio,
    this.replacementWindowHours,
    this.deficitPercent,
    this.tbsaPercent,
    this.burnTime,
    this.burnFluidGivenMl,
    this.deficitHours,
    this.justification,
    this.concentrationPercent,
    this.blood,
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
      if (potassiumMmolPerL != null) 'potassiumMmolPerL': potassiumMmolPerL,
      if (replaceOutput != null) 'replaceOutput': replaceOutput,
      if (replacementRatio != null) 'replacementRatio': replacementRatio,
      if (replacementWindowHours != null) 'replacementWindowHours': replacementWindowHours,
      if (deficitPercent != null) 'deficitPercent': deficitPercent,
      if (tbsaPercent != null) 'tbsaPercent': tbsaPercent,
      if (burnTime != null) 'burnTime': burnTime!.toUtc().toIso8601String(),
      if (burnFluidGivenMl != null) 'burnFluidGivenMl': burnFluidGivenMl,
      if (deficitHours != null) 'deficitHours': deficitHours,
      if (justification != null) 'justification': justification,
      if (concentrationPercent != null) 'concentrationPercent': concentrationPercent,
      if (blood != null) 'blood': blood!.toMap(),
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
      potassiumMmolPerL: (map['potassiumMmolPerL'] as num?)?.toDouble(),
      replaceOutput: map['replaceOutput']?.toString(),
      replacementRatio: (map['replacementRatio'] as num?)?.toDouble(),
      replacementWindowHours: (map['replacementWindowHours'] as num?)?.toInt(),
      deficitPercent: (map['deficitPercent'] as num?)?.toDouble(),
      tbsaPercent: (map['tbsaPercent'] as num?)?.toDouble(),
      burnTime: map['burnTime'] == null
          ? null
          : DateTime.tryParse(map['burnTime'].toString())?.toLocal(),
      burnFluidGivenMl: (map['burnFluidGivenMl'] as num?)?.toDouble(),
      deficitHours: (map['deficitHours'] as num?)?.toInt(),
      justification: map['justification']?.toString(),
      concentrationPercent: (map['concentrationPercent'] as num?)?.toDouble(),
      blood: BloodProductDetails.tryFromMap(map['blood']),
    );
  }
}
