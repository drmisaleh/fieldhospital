import 'clinical_action_models.dart';
import 'fluid_record.dart';

// Fluid prescribing (docs/fluid-therapy-design.md §4): which form a
// prescription is, the fluids on offer, the calculators, the safety checks,
// and the draft order the fluid panel builds.

/// The prescribing form's top-level toggle. Albumin and synthetic colloids
/// are IV fluids ([TherapyCategory.ivFluid]) but are offered beside blood.
enum PrescribingMode {
  medication,
  ivFluid,
  bloodAndColloids;

  String get label {
    switch (this) {
      case PrescribingMode.medication:
        return 'Medication';
      case PrescribingMode.ivFluid:
        return 'IV Fluid Therapy';
      case PrescribingMode.bloodAndColloids:
        return 'Blood & Colloids';
    }
  }

  List<FluidPurpose> get purposes {
    switch (this) {
      case PrescribingMode.medication:
        return const [];
      case PrescribingMode.ivFluid:
        return const [
          FluidPurpose.maintenance,
          FluidPurpose.bolus,
          FluidPurpose.replacement,
          FluidPurpose.deficit,
          FluidPurpose.linePatency,
        ];
      case PrescribingMode.bloodAndColloids:
        return const [FluidPurpose.transfusion, FluidPurpose.volumeExpansion];
    }
  }

  /// The mode an existing order is edited in.
  static PrescribingMode of(MedicationOrder? order) {
    if (order == null) return PrescribingMode.medication;
    switch (order.therapyCategory) {
      case TherapyCategory.medication:
        return PrescribingMode.medication;
      case TherapyCategory.bloodProduct:
        return PrescribingMode.bloodAndColloids;
      case TherapyCategory.ivFluid:
        final fluidClass = order.fluidProfile?.fluidClass;
        return fluidClass == FluidClass.albumin || fluidClass == FluidClass.colloidSynthetic
            ? PrescribingMode.bloodAndColloids
            : PrescribingMode.ivFluid;
    }
  }
}

/// A fluid the prescriber can pick. Built in until the fluid_products
/// master-data table (Phase 2b) replaces this list.
class FluidProduct {
  final String name;
  final FluidClass fluidClass;
  final List<double> volumesMl; // bag sizes, or the volume of one unit of blood
  final TherapyCategory therapy;
  final BloodComponent? component;
  final double? concentrationPercent; // albumin: 5, 20, 25
  final bool isHes;

  const FluidProduct(
    this.name,
    this.fluidClass,
    this.volumesMl, {
    this.therapy = TherapyCategory.ivFluid,
    this.component,
    this.concentrationPercent,
    this.isHes = false,
  });

  /// Gives free water to a child's maintenance - a hyponatraemia risk.
  bool get isHypotonicInChildren =>
      fluidClass == FluidClass.crystalloidHypotonic || fluidClass == FluidClass.dextrose;
}

class FluidFormulary {
  FluidFormulary._();

  static const List<FluidProduct> products = [
    FluidProduct('0.9% Sodium Chloride', FluidClass.crystalloidIsotonic, [250, 500, 1000]),
    FluidProduct("Ringer's Lactate (Hartmann's)", FluidClass.crystalloidIsotonic, [500, 1000]),
    FluidProduct('Plasma-Lyte 148', FluidClass.crystalloidIsotonic, [500, 1000]),
    FluidProduct('0.45% Sodium Chloride', FluidClass.crystalloidHypotonic, [500, 1000]),
    FluidProduct('0.45% Sodium Chloride + 5% Dextrose', FluidClass.crystalloidHypotonic, [500, 1000]),
    FluidProduct('0.18% Sodium Chloride + 4% Dextrose', FluidClass.crystalloidHypotonic, [500, 1000]),
    FluidProduct('5% Dextrose', FluidClass.dextrose, [250, 500, 1000]),
    FluidProduct('10% Dextrose', FluidClass.dextrose, [250, 500]),
    FluidProduct('3% Sodium Chloride', FluidClass.crystalloidHypertonic, [250, 500]),
    FluidProduct('Albumin 5%', FluidClass.albumin, [250, 500], concentrationPercent: 5),
    FluidProduct('Albumin 20%', FluidClass.albumin, [50, 100], concentrationPercent: 20),
    FluidProduct('Albumin 25%', FluidClass.albumin, [50, 100], concentrationPercent: 25),
    FluidProduct('Gelatin 4% (Gelofusine)', FluidClass.colloidSynthetic, [500]),
    FluidProduct('Hydroxyethyl Starch 6% (HES)', FluidClass.colloidSynthetic, [500], isHes: true),
    FluidProduct('Packed Red Blood Cells', FluidClass.bloodComponent, [280],
        therapy: TherapyCategory.bloodProduct, component: BloodComponent.prbc),
    FluidProduct('Whole Blood', FluidClass.bloodComponent, [480],
        therapy: TherapyCategory.bloodProduct, component: BloodComponent.wholeBlood),
    FluidProduct('Fresh Frozen Plasma', FluidClass.bloodComponent, [250],
        therapy: TherapyCategory.bloodProduct, component: BloodComponent.ffp),
    FluidProduct('Platelet Concentrate', FluidClass.bloodComponent, [250],
        therapy: TherapyCategory.bloodProduct, component: BloodComponent.platelets),
    FluidProduct('Cryoprecipitate', FluidClass.bloodComponent, [15],
        therapy: TherapyCategory.bloodProduct, component: BloodComponent.cryoprecipitate),
  ];

  /// The fluids offered for [purpose].
  static List<FluidProduct> forPurpose(FluidPurpose purpose) {
    switch (purpose) {
      case FluidPurpose.transfusion:
        return products.where((p) => p.component != null).toList();
      case FluidPurpose.volumeExpansion:
        return products
            .where((p) =>
                p.fluidClass == FluidClass.albumin ||
                p.fluidClass == FluidClass.colloidSynthetic)
            .toList();
      case FluidPurpose.nutrition:
        return const [];
      case FluidPurpose.maintenance:
      case FluidPurpose.bolus:
      case FluidPurpose.replacement:
      case FluidPurpose.deficit:
      case FluidPurpose.linePatency:
        return products
            .where((p) =>
                p.fluidClass == FluidClass.crystalloidIsotonic ||
                p.fluidClass == FluidClass.crystalloidHypotonic ||
                p.fluidClass == FluidClass.crystalloidHypertonic ||
                p.fluidClass == FluidClass.dextrose)
            .toList();
    }
  }

  static FluidProduct? byName(String? name) {
    for (final p in products) {
      if (p.name == name) return p;
    }
    return null;
  }

  static FluidProduct forComponent(BloodComponent component) =>
      products.firstWhere((p) => p.component == component);
}

/// The fluid calculators (docs/fluid-therapy-design.md §4.2).
class FluidCalc {
  FluidCalc._();

  /// Holliday–Segar 4-2-1: 4 mL/kg/h for the first 10 kg, 2 for the next 10,
  /// 1 for each kg above 20.
  static double hollidaySegarMlPerHr(double weightKg) {
    if (weightKg <= 10) return 4 * weightKg;
    if (weightKg <= 20) return 40 + 2 * (weightKg - 10);
    return 60 + (weightKg - 20);
  }

  /// Adult maintenance: [mlPerKgPerDay] (25–30) spread over 24 hours.
  static double adultMaintenanceMlPerHr(double weightKg, {double mlPerKgPerDay = 25}) =>
      weightKg * mlPerKgPerDay / 24;

  /// The pump rate that gives [volumeMl] over [minutes].
  static double rateMlPerHr(double volumeMl, int minutes) => volumeMl * 60 / minutes;

  static double weightBasedVolumeMl(double mlPerKg, double weightKg) => mlPerKg * weightKg;

  /// A [percent] dehydration deficit: percent x kg x 10 mL.
  static double deficitVolumeMl(double percent, double weightKg) => percent * weightKg * 10;

  /// The [output] losses charted in the [hours] before [until], times [ratio].
  static double replacementVolumeMl(
    List<FluidRecord> records, {
    required FluidCategory output,
    required int hours,
    required DateTime until,
    double ratio = 1,
  }) {
    final from = until.subtract(Duration(hours: hours));
    final lost = records
        .where((r) =>
            r.status == FluidRecordStatus.active &&
            r.direction == FluidDirection.output &&
            r.category == output &&
            r.timestamp.isAfter(from) &&
            !r.timestamp.isAfter(until))
        .fold<double>(0, (sum, r) => sum + r.volume);
    return lost * ratio;
  }

  /// Albumin after large-volume paracentesis: 8 g per litre drained.
  static double albuminGramsForParacentesis(double litresDrained) => litresDrained * 8;

  /// The volume of a [concentrationPercent] albumin solution holding [grams].
  static double albuminVolumeMl(double grams, double concentrationPercent) =>
      grams * 100 / concentrationPercent;
}

enum FluidWarningLevel { block, warn, info }

class FluidWarning {
  final FluidWarningLevel level;
  final String message;

  const FluidWarning(this.level, this.message);

  bool get blocks => level == FluidWarningLevel.block;

  @override
  String toString() => '${level.name}: $message';
}

/// A fluid or blood prescription as the fluid panel holds it, before it
/// becomes a [MedicationOrder].
class FluidOrderDraft {
  final FluidPurpose purpose;
  final FluidProduct? product;
  final double? volumeMl; // bag, course or bolus volume
  final double? rateMlPerHr; // continuous fluids
  final int? durationMinutes; // bolus, albumin/colloid, or one unit of blood
  final double? doseMlPerKg;
  final double? weightKg;
  final DateTime? weightRecordedAt;
  final bool weightEstimated;
  final double? potassiumMmolPerL;
  final FluidCategory? replaceOutput;
  final double? replacementRatio;
  final int? replacementWindowHours;
  final double? deficitPercent;
  final int? deficitHours;
  final String? justification;
  final String? reassessCriteria;
  final int? maxRepeats;
  final BloodProductDetails? blood;

  const FluidOrderDraft({
    required this.purpose,
    this.product,
    this.volumeMl,
    this.rateMlPerHr,
    this.durationMinutes,
    this.doseMlPerKg,
    this.weightKg,
    this.weightRecordedAt,
    this.weightEstimated = false,
    this.potassiumMmolPerL,
    this.replaceOutput,
    this.replacementRatio,
    this.replacementWindowHours,
    this.deficitPercent,
    this.deficitHours,
    this.justification,
    this.reassessCriteria,
    this.maxRepeats,
    this.blood,
  });

  TherapyCategory get therapy => purpose == FluidPurpose.transfusion
      ? TherapyCategory.bloodProduct
      : TherapyCategory.ivFluid;

  bool get isContinuous =>
      purpose == FluidPurpose.maintenance ||
      purpose == FluidPurpose.deficit ||
      purpose == FluidPurpose.linePatency ||
      purpose == FluidPurpose.nutrition;

  /// The volume the order gives: mL/kg x weight when dosed by weight, the
  /// deficit for a deficit correction, units x volume per unit for blood.
  double? get effectiveVolumeMl {
    if (purpose == FluidPurpose.transfusion) {
      final b = blood;
      final perUnit = b?.volumeMlPerUnit;
      if (b == null || perUnit == null || b.units <= 0) return null;
      return b.units * perUnit;
    }
    if (purpose == FluidPurpose.deficit) {
      final pct = deficitPercent;
      final kg = weightKg;
      return pct != null && kg != null ? FluidCalc.deficitVolumeMl(pct, kg) : null;
    }
    final perKg = doseMlPerKg;
    if (perKg != null) {
      final kg = weightKg;
      return kg != null ? FluidCalc.weightBasedVolumeMl(perKg, kg) : null;
    }
    return volumeMl;
  }

  /// The pump rate: as set for a continuous fluid, the deficit over its
  /// hours, else the volume over the duration (one unit, for blood).
  double? get effectiveRateMlPerHr {
    if (purpose == FluidPurpose.deficit) {
      final volume = effectiveVolumeMl;
      final hours = deficitHours;
      return volume != null && hours != null && hours > 0 ? volume / hours : null;
    }
    if (isContinuous) return rateMlPerHr;
    if (purpose == FluidPurpose.replacement) return null;
    final minutes = durationMinutes;
    if (minutes == null || minutes <= 0) return null;
    final volume = purpose == FluidPurpose.transfusion ? blood?.volumeMlPerUnit : effectiveVolumeMl;
    return volume != null ? FluidCalc.rateMlPerHr(volume, minutes) : null;
  }

  /// The volume run in over a day, for the 24-hour intake check.
  double? get dayVolumeMl {
    if (isContinuous) {
      final rate = effectiveRateMlPerHr;
      if (rate == null) return null;
      final hours = purpose == FluidPurpose.deficit ? (deficitHours ?? 24).clamp(0, 24) : 24;
      return rate * hours;
    }
    if (purpose == FluidPurpose.replacement) {
      final window = replacementWindowHours;
      final volume = volumeMl;
      return window != null && window > 0 && volume != null ? volume * (24 / window) : null;
    }
    return effectiveVolumeMl;
  }

  String get displayName =>
      product?.name ?? blood?.component.displayName ?? purpose.displayName;

  /// The draft an existing fluid or blood order was prescribed as.
  factory FluidOrderDraft.fromOrder(MedicationOrder order) {
    final profile = order.fluidProfile;
    final purpose = profile?.purpose ??
        (order.schedule.kind == ScheduleKind.continuous
            ? FluidPurpose.maintenance
            : FluidPurpose.bolus);
    final product = FluidFormulary.byName(order.medicationName) ??
        FluidFormulary.byName(profile?.productId) ??
        (profile != null ? FluidProduct(order.medicationName, profile.fluidClass, const []) : null);
    final volume = order.unit.trim().toLowerCase() == 'ml' ? double.tryParse(order.dose) : null;
    return FluidOrderDraft(
      purpose: purpose,
      product: product,
      volumeMl: profile?.doseMlPerKg != null ? null : volume,
      rateMlPerHr: order.infusionState?.rateMlPerHr ??
          MedicationInfusionState.mlPerHour(order.currentInfusionRate ?? order.infusionRate),
      durationMinutes: purpose == FluidPurpose.transfusion
          ? profile?.blood?.maxDurationMinutes
          : profile?.bolusDurationMinutes,
      doseMlPerKg: profile?.doseMlPerKg,
      weightKg: profile?.weightKgUsed,
      weightRecordedAt: profile?.weightRecordedAt,
      weightEstimated: profile?.weightEstimated ?? false,
      potassiumMmolPerL: profile?.potassiumMmolPerL,
      replaceOutput: _category(profile?.replaceOutput),
      replacementRatio: profile?.replacementRatio,
      replacementWindowHours: profile?.replacementWindowHours ?? order.schedule.intervalHours,
      deficitPercent: profile?.deficitPercent,
      deficitHours: profile?.deficitHours,
      justification: profile?.justification,
      reassessCriteria: profile?.reassessCriteria,
      maxRepeats: profile?.maxRepeats,
      blood: profile?.blood,
    );
  }

  static FluidCategory? _category(String? name) {
    for (final c in FluidCategory.values) {
      if (c.name == name) return c;
    }
    return null;
  }

  static String _fmt(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

  /// What the nurse is told to do, in words.
  String get instructions {
    final volume = effectiveVolumeMl;
    final rate = effectiveRateMlPerHr;
    final parts = <String>[];
    switch (purpose) {
      case FluidPurpose.bolus:
      case FluidPurpose.volumeExpansion:
        if (volume != null && durationMinutes != null) {
          parts.add('Give ${_fmt(volume)} mL over $durationMinutes min'
              '${rate != null ? ' (${_fmt(rate)} mL/hr)' : ''}.');
        }
        if (doseMlPerKg != null && weightKg != null) {
          parts.add('${_fmt(doseMlPerKg!)} mL/kg for ${_fmt(weightKg!)} kg'
              '${weightEstimated ? ' (estimated weight)' : ''}.');
        }
        if (maxRepeats != null && maxRepeats! > 0) {
          parts.add('May repeat up to $maxRepeats time${maxRepeats == 1 ? '' : 's'} after reassessment.');
        }
      case FluidPurpose.replacement:
        final output = replaceOutput?.displayName.toLowerCase() ?? 'measured';
        final window = replacementWindowHours ?? 4;
        parts.add('Replace $output losses ${_fmt(replacementRatio ?? 1)}:1 every $window h - '
            'give the volume charted in the previous $window h.');
      case FluidPurpose.deficit:
        if (volume != null && deficitPercent != null && deficitHours != null) {
          parts.add('Correct a ${_fmt(deficitPercent!)}% deficit (${_fmt(volume)} mL) over '
              '$deficitHours h, on top of maintenance.');
        }
      case FluidPurpose.transfusion:
        final b = blood;
        if (b != null) {
          parts.add('${b.units} unit${b.units == 1 ? '' : 's'} of ${b.component.displayName}, '
              'each over no more than ${b.maxDurationMinutes} min'
              '${rate != null ? ' (${_fmt(rate)} mL/hr)' : ''}.');
          parts.add('${b.crossmatchStatus.displayName}'
              '${b.crossmatchId != null ? ' (${b.crossmatchId})' : ''}'
              '${b.aboRhRequirement != null ? ', ${b.aboRhRequirement}' : ''}.');
          if (b.filterRequired) parts.add('Blood-giving set with filter.');
          if (b.emergencyReason != null) parts.add('Emergency release: ${b.emergencyReason}.');
        }
      case FluidPurpose.maintenance:
      case FluidPurpose.linePatency:
      case FluidPurpose.nutrition:
        break;
    }
    if (potassiumMmolPerL != null && potassiumMmolPerL! > 0) {
      parts.add('Add potassium chloride ${_fmt(potassiumMmolPerL!)} mmol/L.');
    }
    if (reassessCriteria != null) parts.add('Reassess: $reassessCriteria.');
    if (justification != null) parts.add('Justification: $justification.');
    return parts.join(' ');
  }

  /// The order this draft prescribes. [status] and [infusionState] carry an
  /// adjusted order's live state; a new continuous fluid waits on hold,
  /// paused at its rate, until a nurse starts it.
  MedicationOrder toOrder({
    required String id,
    required String patientId,
    required String encounterId,
    required String planId,
    String? diagnosisId,
    required DateTime startAt,
    ActionPriority priority = ActionPriority.routine,
    String? indication,
    MedicationOrderStatus? status,
    MedicationInfusionState? infusionState,
    String? parentOrderId,
    int version = 1,
  }) {
    final volume = effectiveVolumeMl;
    final rate = effectiveRateMlPerHr;
    final rateText = rate != null ? '${_fmt(rate)} mL/hr' : null;
    final fluidClass = product?.fluidClass ??
        (purpose == FluidPurpose.transfusion
            ? FluidClass.bloodComponent
            : FluidClass.crystalloidIsotonic);

    final MedicationSchedule schedule;
    final MedicationCourse course;
    if (isContinuous) {
      schedule = MedicationSchedule(
        kind: ScheduleKind.continuous,
        infusionRate: rateText,
        dosingUnit: 'mL/hr',
        carrierFluid: 'None / Neat',
      );
      course = purpose == FluidPurpose.deficit && deficitHours != null
          ? MedicationCourse(kind: CourseKind.duration, durationHours: deficitHours)
          : const MedicationCourse(kind: CourseKind.untilDiscontinued);
    } else if (purpose == FluidPurpose.replacement) {
      schedule = MedicationSchedule(
        kind: ScheduleKind.fixedInterval,
        intervalHours: replacementWindowHours ?? 4,
      );
      course = const MedicationCourse(kind: CourseKind.untilDiscontinued);
    } else {
      schedule = const MedicationSchedule(kind: ScheduleKind.oneTime);
      course = const MedicationCourse(kind: CourseKind.singleDose);
    }

    final now = DateTime.now();
    final text = instructions;
    return MedicationOrder(
      id: id,
      patientId: patientId,
      encounterId: encounterId,
      planId: planId,
      diagnosisId: diagnosisId,
      medicationId: displayName,
      medicationName: displayName,
      dose: volume != null ? _fmt(volume) : '',
      unit: 'mL',
      route: 'IV',
      schedule: schedule,
      course: course,
      startAt: startAt,
      indication: indication ?? blood?.indication,
      priority: priority,
      instructions: text.isNotEmpty ? text : null,
      createdAt: now,
      updatedAt: now,
      status: status ??
          (isContinuous ? MedicationOrderStatus.onHold : MedicationOrderStatus.active),
      infusionState: isContinuous
          ? (infusionState ?? MedicationInfusionState(status: 'paused', pausedAtRate: rateText))
          : null,
      therapyCategory: therapy,
      fluidProfile: FluidProfile(
        purpose: purpose,
        fluidClass: fluidClass,
        productId: product?.name,
        totalVolumeMl: volume,
        bolusDurationMinutes: purpose == FluidPurpose.bolus ||
                purpose == FluidPurpose.volumeExpansion
            ? durationMinutes
            : null,
        doseMlPerKg: doseMlPerKg,
        weightKgUsed: doseMlPerKg != null || purpose == FluidPurpose.deficit ? weightKg : null,
        weightRecordedAt: doseMlPerKg != null || purpose == FluidPurpose.deficit
            ? weightRecordedAt
            : null,
        weightEstimated: weightEstimated,
        maxRepeats: maxRepeats,
        reassessCriteria: reassessCriteria,
        potassiumMmolPerL: potassiumMmolPerL,
        replaceOutput: replaceOutput?.name,
        replacementRatio: replacementRatio,
        replacementWindowHours: purpose == FluidPurpose.replacement ? replacementWindowHours : null,
        deficitPercent: deficitPercent,
        deficitHours: deficitHours,
        justification: justification,
        blood: blood,
      ),
      parentOrderId: parentOrderId,
      version: version,
    );
  }
}

/// The inline safety checks (docs/fluid-therapy-design.md §4.5). A [block]
/// stops the order being saved; a warning is shown beside it.
class FluidSafety {
  FluidSafety._();

  static const Duration staleWeight = Duration(days: 7);
  static const double maxPeripheralPotassiumMmolPerL = 40;
  static const double maxPotassiumMmolPerHr = 10;

  static List<FluidWarning> check(
    FluidOrderDraft d, {
    required DateTime now,
    bool? isPaediatric,
    List<FluidRecord> recentRecords = const [],
    List<MedicationOrder> activeOrders = const [],
    String? editingOrderId,
  }) {
    final w = <FluidWarning>[];
    void block(String m) => w.add(FluidWarning(FluidWarningLevel.block, m));
    void warn(String m) => w.add(FluidWarning(FluidWarningLevel.warn, m));
    void info(String m) => w.add(FluidWarning(FluidWarningLevel.info, m));

    // Completeness.
    if (d.product == null && d.purpose != FluidPurpose.transfusion) {
      block('Choose a fluid.');
    }
    final needsWeight = d.doseMlPerKg != null || d.purpose == FluidPurpose.deficit;
    if (needsWeight && d.weightKg == null) {
      block('A weight is needed for a weight-based order. Enter a measured or estimated weight.');
    }
    if (d.isContinuous && d.purpose != FluidPurpose.deficit &&
        (d.rateMlPerHr == null || d.rateMlPerHr! <= 0)) {
      block('Enter a rate in mL/hr.');
    }
    if (d.purpose == FluidPurpose.deficit) {
      if (d.deficitPercent == null || d.deficitPercent! <= 0) block('Enter the % dehydration.');
      if (d.deficitHours == null || d.deficitHours! <= 0) block('Enter the hours to correct over.');
    }
    if (d.purpose == FluidPurpose.bolus || d.purpose == FluidPurpose.volumeExpansion) {
      if (d.effectiveVolumeMl == null || d.effectiveVolumeMl! <= 0) block('Enter the volume.');
      if (d.durationMinutes == null || d.durationMinutes! <= 0) block('Enter how long to give it over.');
    }
    if (d.purpose == FluidPurpose.replacement) {
      if (d.replaceOutput == null) block('Choose which losses to replace.');
      if (d.replacementWindowHours == null || d.replacementWindowHours! <= 0) {
        block('Enter how often to replace, in hours.');
      }
    }

    // Weight.
    if (needsWeight && d.weightKg != null) {
      final at = d.weightRecordedAt;
      if (d.weightEstimated) {
        info('Dosed on an estimated weight of ${d.weightKg!.toStringAsFixed(1)} kg.');
      } else if (at != null && now.difference(at) > staleWeight) {
        warn('The weight was recorded ${now.difference(at).inDays} days ago - reweigh or '
            'mark it as estimated.');
      }
    }

    // Blood.
    if (d.purpose == FluidPurpose.transfusion) {
      final b = d.blood;
      if (b == null || b.units <= 0) block('Enter the number of units.');
      if (b != null) {
        if (b.maxDurationMinutes <= 0) block('Enter how long each unit runs over.');
        if (b.maxDurationMinutes > BloodProductDetails.maxAllowedDurationMinutes) {
          block('Each unit must be completed within '
              '${BloodProductDetails.maxAllowedDurationMinutes} minutes of leaving storage.');
        }
        if (!b.consentRecorded) block('Record that consent for transfusion was obtained.');
        if (b.crossmatchStatus == CrossmatchStatus.emergencyUncrossmatchedONeg &&
            (b.emergencyReason == null || b.emergencyReason!.trim().isEmpty)) {
          block('Give the reason for emergency uncrossmatched blood. Send a sample for '
              'crossmatch as soon as possible.');
        }
        if (b.indication == null || b.indication!.trim().isEmpty) {
          block('Give the indication (e.g. Hb threshold, active bleeding).');
        }
      }
    }

    // Synthetic colloids.
    final product = d.product;
    if (product != null && product.isHes) {
      if (d.justification == null || d.justification!.trim().isEmpty) {
        block('HES is contraindicated in sepsis, AKI and critical illness and withdrawn in '
            'many markets. Give a written justification to prescribe it.');
      } else {
        warn('HES: associated with kidney injury and death in critical illness.');
      }
    } else if (product != null && product.fluidClass == FluidClass.colloidSynthetic) {
      info('Synthetic colloid: no survival benefit over crystalloid; watch for allergy.');
    }

    // Hypotonic maintenance in children.
    if (isPaediatric == true &&
        d.purpose == FluidPurpose.maintenance &&
        product != null &&
        product.isHypotonicInChildren) {
      warn('Hypotonic maintenance fluid in a child risks hyponatraemia - prefer an isotonic '
          'fluid with dextrose, and check sodium.');
    }

    // Potassium.
    final k = d.potassiumMmolPerL;
    if (k != null && k > 0) {
      if (k > maxPeripheralPotassiumMmolPerL) {
        warn('Potassium over ${maxPeripheralPotassiumMmolPerL.toInt()} mmol/L needs a central '
            'line and cardiac monitoring.');
      }
      final rate = d.effectiveRateMlPerHr;
      if (rate != null && k * rate / 1000 > maxPotassiumMmolPerHr) {
        warn('Potassium would run at ${(k * rate / 1000).toStringAsFixed(1)} mmol/hr - over '
            '${maxPotassiumMmolPerHr.toInt()} mmol/hr needs cardiac monitoring.');
      }
    }

    // Ceiling and intake.
    final day = d.dayVolumeMl;
    if (day != null && day > 0) {
      final since = now.subtract(const Duration(hours: 24));
      final recent = recentRecords.where(
          (r) => r.status == FluidRecordStatus.active && r.timestamp.isAfter(since));
      final inSoFar = recent
          .where((r) => r.direction == FluidDirection.input)
          .fold<double>(0, (s, r) => s + r.volume);
      final outSoFar = recent
          .where((r) => r.direction == FluidDirection.output)
          .fold<double>(0, (s, r) => s + r.volume);
      final projected = inSoFar + day;
      final limit = d.weightKg != null ? 50 * d.weightKg! : 4000;
      if (projected > limit) {
        warn('Projected intake over 24 h is about ${projected.round()} mL'
            '${d.weightKg != null ? ' (${(projected / d.weightKg!).round()} mL/kg)' : ''}. '
            'Check for fluid overload.');
      }
      if (inSoFar - outSoFar > 2000) {
        info('The balance is already +${(inSoFar - outSoFar).round()} mL over the last 24 h.');
      }
    }

    // A second maintenance fluid.
    if (d.purpose == FluidPurpose.maintenance) {
      final others = activeOrders.where((o) =>
          o.id != editingOrderId &&
          o.therapyCategory == TherapyCategory.ivFluid &&
          o.fluidProfile?.purpose == FluidPurpose.maintenance &&
          (o.status == MedicationOrderStatus.active || o.status == MedicationOrderStatus.onHold));
      if (others.isNotEmpty) {
        warn('${others.first.medicationName} is already ordered as maintenance fluid.');
      }
    }

    return w;
  }
}
