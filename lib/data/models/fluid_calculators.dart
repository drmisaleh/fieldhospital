import '../../app/utils/app_datetime_utils.dart';
import 'clinical_action_models.dart';
import 'fluid_record.dart';
import 'fluid_integration.dart';
import 'master_data_audit_event.dart';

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
          FluidPurpose.burnResuscitation,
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

/// A fluid the prescriber can pick: a row of the fluid_products master-data
/// table (docs/fluid-therapy-design.md §3.6), edited from Settings.
/// [FluidFormulary.builtIn] is the list the table is seeded with, and what
/// is offered until it has loaded.
class FluidProduct {
  final String id;
  final String name;
  final FluidClass fluidClass;
  final List<double> volumesMl; // bag sizes, or the volume of one unit of blood
  final BloodComponent? component;
  final double? concentrationPercent; // albumin: 5, 20, 25
  final bool isHes;
  final double? sodiumMmolPerL;
  final double? potassiumMmolPerL;
  final double? chlorideMmolPerL;
  final double? glucoseGPerL;
  final double? osmolarity; // mOsm/L
  final bool isActive; // archived fluids aren't offered, but orders that named them still resolve
  final int sortOrder;
  final DateTime? createdAt;
  final List<MasterDataAuditEvent> history;

  const FluidProduct(
    this.name,
    this.fluidClass,
    this.volumesMl, {
    this.id = '',
    this.component,
    this.concentrationPercent,
    this.isHes = false,
    this.sodiumMmolPerL,
    this.potassiumMmolPerL,
    this.chlorideMmolPerL,
    this.glucoseGPerL,
    this.osmolarity,
    this.isActive = true,
    this.sortOrder = 0,
    this.createdAt,
    this.history = const [],
  });

  TherapyCategory get therapy => fluidClass == FluidClass.bloodComponent
      ? TherapyCategory.bloodProduct
      : TherapyCategory.ivFluid;

  /// Gives free water to a child's maintenance - a hyponatraemia risk.
  bool get isHypotonicInChildren =>
      fluidClass == FluidClass.crystalloidHypotonic || fluidClass == FluidClass.dextrose;

  /// Formulary order: sort order, then name.
  static int compare(FluidProduct a, FluidProduct b) => a.sortOrder != b.sortOrder
      ? a.sortOrder.compareTo(b.sortOrder)
      : a.name.toLowerCase().compareTo(b.name.toLowerCase());

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'therapyCategory': therapy.name,
      'fluidClass': fluidClass.name,
      'component': component?.name,
      'volumesMl': volumesMl,
      'concentrationPercent': concentrationPercent,
      'isHes': isHes,
      'sodiumMmolPerL': sodiumMmolPerL,
      'potassiumMmolPerL': potassiumMmolPerL,
      'chlorideMmolPerL': chlorideMmolPerL,
      'glucoseGPerL': glucoseGPerL,
      'osmolarity': osmolarity,
      'isActive': isActive,
      'sortOrder': sortOrder,
      if (createdAt != null) 'createdAt': AppDateTimeUtils.toUtcIso(createdAt),
      'history': history.map((e) => e.toMap()).toList(),
    };
  }

  factory FluidProduct.fromMap(Map<String, dynamic> map, {String? docId}) {
    double? n(Object? v) => (v as num?)?.toDouble();
    final rawHistory = map['history'];
    return FluidProduct(
      map['name']?.toString() ?? '',
      FluidClass.fromString(map['fluidClass']?.toString()) ?? FluidClass.crystalloidIsotonic,
      [for (final v in (map['volumesMl'] as List?) ?? const []) (v as num).toDouble()],
      id: docId ?? map['id']?.toString() ?? '',
      component: BloodComponent.fromString(map['component']?.toString()),
      concentrationPercent: n(map['concentrationPercent']),
      isHes: map['isHes'] == true,
      sodiumMmolPerL: n(map['sodiumMmolPerL']),
      potassiumMmolPerL: n(map['potassiumMmolPerL']),
      chlorideMmolPerL: n(map['chlorideMmolPerL']),
      glucoseGPerL: n(map['glucoseGPerL']),
      osmolarity: n(map['osmolarity']),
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

  FluidProduct copyWith({
    String? id,
    String? name,
    bool? isActive,
    int? sortOrder,
    DateTime? createdAt,
    List<MasterDataAuditEvent>? history,
  }) {
    return FluidProduct(
      name ?? this.name,
      fluidClass,
      volumesMl,
      id: id ?? this.id,
      component: component,
      concentrationPercent: concentrationPercent,
      isHes: isHes,
      sodiumMmolPerL: sodiumMmolPerL,
      potassiumMmolPerL: potassiumMmolPerL,
      chlorideMmolPerL: chlorideMmolPerL,
      glucoseGPerL: glucoseGPerL,
      osmolarity: osmolarity,
      isActive: isActive ?? this.isActive,
      sortOrder: sortOrder ?? this.sortOrder,
      createdAt: createdAt ?? this.createdAt,
      history: history ?? this.history,
    );
  }

  /// What an edit from [before] changed, for the audit trail.
  Map<String, dynamic> changesFrom(FluidProduct before) {
    final changes = <String, dynamic>{};
    void compare(String field, Object? from, Object? to) {
      if ('$from' != '$to') changes[field] = {'from': from, 'to': to};
    }

    compare('name', before.name, name);
    compare('fluidClass', before.fluidClass.name, fluidClass.name);
    compare('component', before.component?.name, component?.name);
    compare('volumesMl', before.volumesMl.join(', '), volumesMl.join(', '));
    compare('concentrationPercent', before.concentrationPercent, concentrationPercent);
    compare('isHes', before.isHes, isHes);
    compare('sodiumMmolPerL', before.sodiumMmolPerL, sodiumMmolPerL);
    compare('potassiumMmolPerL', before.potassiumMmolPerL, potassiumMmolPerL);
    compare('chlorideMmolPerL', before.chlorideMmolPerL, chlorideMmolPerL);
    compare('glucoseGPerL', before.glucoseGPerL, glucoseGPerL);
    compare('osmolarity', before.osmolarity, osmolarity);
    return changes;
  }
}

class FluidFormulary {
  FluidFormulary._();

  /// The list fluid_products is seeded with (20260911180000), offered until
  /// the table has loaded.
  static const List<FluidProduct> builtIn = [
    FluidProduct('0.9% Sodium Chloride', FluidClass.crystalloidIsotonic, [250, 500, 1000],
        sodiumMmolPerL: 154, chlorideMmolPerL: 154, osmolarity: 308, sortOrder: 10),
    FluidProduct("Ringer's Lactate (Hartmann's)", FluidClass.crystalloidIsotonic, [500, 1000],
        sodiumMmolPerL: 131, potassiumMmolPerL: 5, chlorideMmolPerL: 111, osmolarity: 278, sortOrder: 20),
    FluidProduct('Plasma-Lyte 148', FluidClass.crystalloidIsotonic, [500, 1000],
        sodiumMmolPerL: 140, potassiumMmolPerL: 5, chlorideMmolPerL: 98, osmolarity: 294, sortOrder: 30),
    FluidProduct('0.45% Sodium Chloride', FluidClass.crystalloidHypotonic, [500, 1000],
        sodiumMmolPerL: 77, chlorideMmolPerL: 77, osmolarity: 154, sortOrder: 40),
    FluidProduct('0.45% Sodium Chloride + 5% Dextrose', FluidClass.crystalloidHypotonic, [500, 1000],
        sodiumMmolPerL: 77, chlorideMmolPerL: 77, glucoseGPerL: 50, osmolarity: 406, sortOrder: 50),
    FluidProduct('0.18% Sodium Chloride + 4% Dextrose', FluidClass.crystalloidHypotonic, [500, 1000],
        sodiumMmolPerL: 31, chlorideMmolPerL: 31, glucoseGPerL: 40, osmolarity: 284, sortOrder: 60),
    FluidProduct('5% Dextrose', FluidClass.dextrose, [250, 500, 1000],
        glucoseGPerL: 50, osmolarity: 278, sortOrder: 70),
    FluidProduct('10% Dextrose', FluidClass.dextrose, [250, 500],
        glucoseGPerL: 100, osmolarity: 555, sortOrder: 80),
    FluidProduct('3% Sodium Chloride', FluidClass.crystalloidHypertonic, [250, 500],
        sodiumMmolPerL: 513, chlorideMmolPerL: 513, osmolarity: 1026, sortOrder: 90),
    FluidProduct('Albumin 5%', FluidClass.albumin, [250, 500], concentrationPercent: 5, sortOrder: 100),
    FluidProduct('Albumin 20%', FluidClass.albumin, [50, 100], concentrationPercent: 20, sortOrder: 110),
    FluidProduct('Albumin 25%', FluidClass.albumin, [50, 100], concentrationPercent: 25, sortOrder: 120),
    FluidProduct('Gelatin 4% (Gelofusine)', FluidClass.colloidSynthetic, [500],
        sodiumMmolPerL: 154, chlorideMmolPerL: 120, osmolarity: 274, sortOrder: 130),
    FluidProduct('Hydroxyethyl Starch 6% (HES)', FluidClass.colloidSynthetic, [500],
        isHes: true, sodiumMmolPerL: 154, chlorideMmolPerL: 154, osmolarity: 308, sortOrder: 140),
    FluidProduct('Packed Red Blood Cells', FluidClass.bloodComponent, [280],
        component: BloodComponent.prbc, sortOrder: 150),
    FluidProduct('Whole Blood', FluidClass.bloodComponent, [480],
        component: BloodComponent.wholeBlood, sortOrder: 160),
    FluidProduct('Fresh Frozen Plasma', FluidClass.bloodComponent, [250],
        component: BloodComponent.ffp, sortOrder: 170),
    FluidProduct('Platelet Concentrate', FluidClass.bloodComponent, [250],
        component: BloodComponent.platelets, sortOrder: 180),
    FluidProduct('Cryoprecipitate', FluidClass.bloodComponent, [15],
        component: BloodComponent.cryoprecipitate, sortOrder: 190),
  ];

  /// The fluids to offer: the formulary table's active ones, or [builtIn]
  /// while it hasn't loaded (or has nothing active).
  static List<FluidProduct> offered(Iterable<FluidProduct> fromTable) {
    final active = fromTable.where((p) => p.isActive).toList();
    return active.isEmpty ? builtIn : active;
  }

  /// The active fluids in [products] offered for [purpose].
  static List<FluidProduct> forPurpose(
    FluidPurpose purpose, [
    List<FluidProduct> products = builtIn,
  ]) {
    final active = products.where((p) => p.isActive);
    switch (purpose) {
      case FluidPurpose.transfusion:
        return active.where((p) => p.component != null).toList();
      case FluidPurpose.volumeExpansion:
        return active
            .where((p) =>
                p.fluidClass == FluidClass.albumin ||
                p.fluidClass == FluidClass.colloidSynthetic)
            .toList();
      case FluidPurpose.nutrition:
        return const [];
      case FluidPurpose.burnResuscitation:
        // Ringer's lactate or equivalent; a hypotonic or dextrose solution
        // has no place in the first 24 hours of a burn.
        return active
            .where((p) => p.fluidClass == FluidClass.crystalloidIsotonic)
            .toList();
      case FluidPurpose.maintenance:
      case FluidPurpose.bolus:
      case FluidPurpose.replacement:
      case FluidPurpose.deficit:
      case FluidPurpose.linePatency:
        return active
            .where((p) =>
                p.fluidClass == FluidClass.crystalloidIsotonic ||
                p.fluidClass == FluidClass.crystalloidHypotonic ||
                p.fluidClass == FluidClass.crystalloidHypertonic ||
                p.fluidClass == FluidClass.dextrose)
            .toList();
    }
  }

  /// The fluid called [name] - archived ones included, so an order that
  /// named one still resolves - in [products], else in [builtIn].
  /// By exact name first, then by a name that begins with [name], ignoring
  /// case: "Ringer's Lactate" finds "Ringer's Lactate (Hartmann's)". The
  /// exact match alone missed it, and the burn preset fell through to saline.
  static FluidProduct? byName(String? name, [List<FluidProduct> products = builtIn]) {
    if (name == null || name.trim().isEmpty) return null;
    final all = [...products, ...builtIn];
    for (final p in all) {
      if (p.name == name) return p;
    }
    final wanted = name.trim().toLowerCase();
    for (final p in all) {
      if (p.name.trim().toLowerCase().startsWith(wanted)) return p;
    }
    return null;
  }

  /// The active [component] in [products], else the built-in one.
  static FluidProduct forComponent(
    BloodComponent component, [
    List<FluidProduct> products = builtIn,
  ]) {
    for (final p in products) {
      if (p.isActive && p.component == component) return p;
    }
    return builtIn.firstWhere((p) => p.component == component);
  }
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

  /// Parkland for burn resuscitation: 4 mL x kg x %TBSA over the first 24
  /// hours, half in the first 8 and half over the following 16.
  ///
  /// [burnTime] is the time of the burn, not of arrival — the first 8 hours
  /// run from the injury, so somebody carried in four hours later needs the
  /// first half over the four that remain, not over another eight. That is
  /// the detail this exists to get right.
  ///
  /// An estimate to start from and then abandon: the rate is titrated to
  /// urine output, which is what [BurnResuscitation.warnings] says.
  static BurnResuscitation parkland({
    required double weightKg,
    required double tbsaPercent,
    required DateTime burnTime,
    required DateTime asOf,
    double givenMl = 0,
    bool paediatric = false,
  }) {
    final tbsa = tbsaPercent.clamp(0.0, 100.0);
    final total = 4 * weightKg * tbsa;
    final firstHalf = total / 2;
    final elapsed = asOf.difference(burnTime);
    final hours = elapsed.inMinutes / 60.0;

    final warnings = <FluidWarning>[];
    if (weightKg <= 0) {
      warnings.add(const FluidWarning(
          FluidWarningLevel.block, 'A weight is needed before Parkland.'));
    }
    final threshold = paediatric ? 10 : 15;
    if (tbsa < threshold) {
      warnings.add(FluidWarning(
        FluidWarningLevel.info,
        'TBSA ${tbsa.toStringAsFixed(1)}% is below the $threshold% at which '
        'formal burn resuscitation is usually started.',
      ));
    }
    if (elapsed.isNegative) {
      warnings.add(const FluidWarning(FluidWarningLevel.block,
          'The burn time is in the future.'));
    }

    double? rate;
    String phase;
    if (elapsed.isNegative || weightKg <= 0) {
      phase = 'Not calculable';
    } else if (hours >= 24) {
      phase = 'Past 24 hours';
      warnings.add(const FluidWarning(
        FluidWarningLevel.warn,
        'More than 24 hours since the burn: the Parkland window has closed. '
        'Continue on urine output and clinical state.',
      ));
    } else if (hours >= 8) {
      phase = 'Second phase (8-24h)';
      final remaining = (24 - hours).clamp(0.0001, 16.0);
      rate = ((total - givenMl).clamp(0.0, total)) / remaining;
    } else {
      phase = 'First phase (0-8h)';
      final remaining = (8 - hours).clamp(0.0001, 8.0);
      rate = ((firstHalf - givenMl).clamp(0.0, firstHalf)) / remaining;
      if (hours >= 1) {
        warnings.add(FluidWarning(
          FluidWarningLevel.warn,
          '${hours.toStringAsFixed(1)} h since the burn: the first half is '
          'due over the ${remaining.toStringAsFixed(1)} h that remain, not '
          'over a fresh 8.',
        ));
      }
    }

    if (paediatric) {
      warnings.add(const FluidWarning(
        FluidWarningLevel.warn,
        'A child needs maintenance fluid in addition to Parkland, and a '
        'Lund-Browder TBSA rather than the Rule of Nines.',
      ));
    }
    warnings.add(const FluidWarning(
      FluidWarningLevel.info,
      'A starting estimate only. Titrate to urine output — 0.5 mL/kg/h in '
      'an adult, 1 mL/kg/h in a child.',
    ));

    return BurnResuscitation(
      tbsaPercent: tbsa,
      weightKg: weightKg,
      totalFirst24hMl: total,
      firstHalfMl: firstHalf,
      secondHalfMl: total - firstHalf,
      currentRateMlPerHr: rate,
      elapsed: elapsed,
      phase: phase,
      warnings: warnings,
    );
  }

  /// The Rule of Tens starting rate: %TBSA x 10 mL/h, for an adult.
  ///
  /// What a field hospital reaches for before anybody has been weighed —
  /// it needs only the burn's extent. Above 80 kg it gains 100 mL/h for each
  /// 10 kg. Valid roughly 40-80 kg; outside that, use Parkland with a weight.
  static double ruleOfTensMlPerHr(double tbsaPercent, {double? weightKg}) {
    final base = tbsaPercent.clamp(0.0, 100.0) * 10;
    if (weightKg == null || weightKg <= 80) return base;
    return base + ((weightKg - 80) / 10).floorToDouble() * 100;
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

/// What Parkland says to give, and what to distrust about it.
class BurnResuscitation {
  final double tbsaPercent;
  final double weightKg;

  /// 4 mL x kg x %TBSA.
  final double totalFirst24hMl;

  /// Half the total, due over the 8 hours from the burn.
  final double firstHalfMl;

  /// The other half, over the following 16.
  final double secondHalfMl;

  /// The rate to run now, or null when it cannot be worked out — no weight,
  /// a burn time in the future, or more than 24 hours gone.
  final double? currentRateMlPerHr;

  final Duration elapsed;

  /// Which part of the 24 hours this falls in, for display.
  final String phase;

  final List<FluidWarning> warnings;

  const BurnResuscitation({
    required this.tbsaPercent,
    required this.weightKg,
    required this.totalFirst24hMl,
    required this.firstHalfMl,
    required this.secondHalfMl,
    required this.currentRateMlPerHr,
    required this.elapsed,
    required this.phase,
    required this.warnings,
  });

  bool get blocked => warnings.any((w) => w.blocks);

  double get elapsedHours => elapsed.inMinutes / 60.0;
}

/// A rate change that has fallen due on a running burn order.
class BurnPhaseChange {
  /// When the phase turned over.
  final DateTime at;

  /// What the phase is now, for display.
  final String phase;

  /// What Parkland indicates from here, or null at the 24-hour mark, where
  /// the formula stops having an answer.
  final double? indicatedRateMlPerHr;

  /// What the pump is still set to.
  final double? runningRateMlPerHr;

  const BurnPhaseChange({
    required this.at,
    required this.phase,
    required this.indicatedRateMlPerHr,
    required this.runningRateMlPerHr,
  });

  /// Whether the formula's window has closed rather than merely moved on.
  bool get windowClosed => indicatedRateMlPerHr == null;
}

/// When a burn order's rate is due to change, and by how much.
///
/// Parkland is a step function: the first half runs over the 8 hours from
/// the burn and the second over the 16 after that, so a running order that
/// was set in the first phase is running too fast once the second begins.
///
/// Nothing here changes a rate. A rate that changed itself would appear on
/// the administration record with nobody's name against it, and the formula
/// is explicitly a starting point to be titrated against urine output — so
/// the deviation that matters is a *scheduled* one, and the answer to it is
/// to tell somebody, not to act.
class BurnSchedule {
  BurnSchedule._();

  /// The end of the first half, 8 hours after the burn.
  static DateTime firstPhaseEnd(DateTime burnTime) =>
      burnTime.add(const Duration(hours: 8));

  /// The end of the formula's reach, 24 hours after the burn.
  static DateTime windowEnd(DateTime burnTime) =>
      burnTime.add(const Duration(hours: 24));

  /// The boundaries a burn order steps through, in order.
  static List<DateTime> boundaries(DateTime burnTime) =>
      [firstPhaseEnd(burnTime), windowEnd(burnTime)];

  /// The change due now, or null if none is.
  ///
  /// [rateSetAt] is when the running rate was last set — any start, resume,
  /// titration or bag change. A boundary that passed before that has already
  /// been acted on, whatever the nurse chose to set; one that passed after it
  /// has not been, and is what this reports. Acknowledgement therefore needs
  /// no state of its own: changing the rate clears it.
  /// The change due on a running order, read from what the order stores.
  ///
  /// Null when the order is not a burn, is not running, or was prescribed
  /// without the inputs the formula needs.
  static BurnPhaseChange? forOrder(MedicationOrder order, DateTime now) {
    final profile = order.fluidProfile;
    if (profile?.purpose != FluidPurpose.burnResuscitation) return null;
    final burnTime = profile?.burnTime;
    final tbsa = profile?.tbsaPercent;
    final weight = profile?.weightKgUsed;
    if (burnTime == null || tbsa == null || weight == null) return null;

    final infusion = order.infusionState;
    if (infusion?.status != 'running') return null;

    return dueChange(
      burnTime: burnTime,
      now: now,
      rateSetAt: infusion?.runningSince,
      runningRateMlPerHr: infusion?.rateMlPerHr,
      burn: FluidCalc.parkland(
        weightKg: weight,
        tbsaPercent: tbsa,
        burnTime: burnTime,
        asOf: now,
        // What the pump has actually delivered, on top of whatever was
        // given before the order started. Using the prescribed figure alone
        // would ask for the whole formula again at hour nine, having
        // forgotten the first half went in through this very infusion.
        givenMl: (profile?.burnFluidGivenMl ?? 0) +
            (infusion?.totalVolumeInfusedMl ?? 0),
      ),
    );
  }

  static BurnPhaseChange? dueChange({
    required DateTime burnTime,
    required DateTime now,
    DateTime? rateSetAt,
    double? runningRateMlPerHr,
    BurnResuscitation? burn,
  }) {
    DateTime? crossed;
    for (final boundary in boundaries(burnTime)) {
      final passed = !boundary.isAfter(now);
      final unacted = rateSetAt == null || boundary.isAfter(rateSetAt);
      if (passed && unacted) crossed = boundary;
    }
    if (crossed == null) return null;

    final closed = !crossed.isBefore(windowEnd(burnTime));
    return BurnPhaseChange(
      at: crossed,
      phase: closed ? 'Past 24 hours' : 'Second phase (8-24h)',
      indicatedRateMlPerHr: closed ? null : burn?.currentRateMlPerHr,
      runningRateMlPerHr: runningRateMlPerHr,
    );
  }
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

  /// Burn resuscitation: the extent, when the burn happened, and how much
  /// has gone in already. See [FluidCalc.parkland].
  final double? tbsaPercent;
  final DateTime? burnTime;
  final double? burnFluidGivenMl;
  final bool burnPaediatric;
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
    this.tbsaPercent,
    this.burnTime,
    this.burnFluidGivenMl,
    this.burnPaediatric = false,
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
      purpose == FluidPurpose.nutrition ||
      purpose == FluidPurpose.burnResuscitation;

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
    if (purpose == FluidPurpose.burnResuscitation) {
      return burnResuscitation?.totalFirst24hMl;
    }
    final perKg = doseMlPerKg;
    if (perKg != null) {
      final kg = weightKg;
      return kg != null ? FluidCalc.weightBasedVolumeMl(perKg, kg) : null;
    }
    return volumeMl;
  }

  /// Whether the order's arithmetic depends on the patient's weight, and so
  /// whether the weight used has to be stored alongside it.
  bool get _usesWeight =>
      doseMlPerKg != null ||
      purpose == FluidPurpose.deficit ||
      purpose == FluidPurpose.burnResuscitation;

  /// Parkland for this draft, or null if it is not a burn order or is
  /// missing what the formula needs.
  ///
  /// Recomputed from [burnTime] rather than stored, because the rate it
  /// gives depends on how long ago the burn was — the answer at 10:00 is not
  /// the answer at 14:00.
  BurnResuscitation? burnResuscitationAt(DateTime asOf) {
    if (purpose != FluidPurpose.burnResuscitation) return null;
    final kg = weightKg;
    final tbsa = tbsaPercent;
    final when = burnTime;
    if (kg == null || tbsa == null || when == null) return null;
    return FluidCalc.parkland(
      weightKg: kg,
      tbsaPercent: tbsa,
      burnTime: when,
      asOf: asOf,
      givenMl: burnFluidGivenMl ?? 0,
      paediatric: burnPaediatric,
    );
  }

  /// Parkland as of now.
  BurnResuscitation? get burnResuscitation =>
      burnResuscitationAt(DateTime.now());

  /// The pump rate: as set for a continuous fluid, the deficit over its
  /// hours, else the volume over the duration (one unit, for blood).
  double? get effectiveRateMlPerHr {
    if (purpose == FluidPurpose.deficit) {
      final volume = effectiveVolumeMl;
      final hours = deficitHours;
      return volume != null && hours != null && hours > 0 ? volume / hours : null;
    }
    if (purpose == FluidPurpose.burnResuscitation) {
      return burnResuscitation?.currentRateMlPerHr;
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
    if (purpose == FluidPurpose.burnResuscitation) {
      return burnResuscitation?.totalFirst24hMl;
    }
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
  factory FluidOrderDraft.fromOrder(
    MedicationOrder order, {
    List<FluidProduct> products = FluidFormulary.builtIn,
  }) {
    final profile = order.fluidProfile;
    final purpose = profile?.purpose ??
        (order.schedule.kind == ScheduleKind.continuous
            ? FluidPurpose.maintenance
            : FluidPurpose.bolus);
    final product = FluidFormulary.byName(order.medicationName, products) ??
        FluidFormulary.byName(profile?.productId, products) ??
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
      tbsaPercent: profile?.tbsaPercent,
      burnTime: profile?.burnTime,
      burnFluidGivenMl: profile?.burnFluidGivenMl,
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
      case FluidPurpose.burnResuscitation:
        final burn = burnResuscitation;
        if (burn != null) {
          parts.add('Parkland for ${_fmt(burn.tbsaPercent)}% TBSA at '
              '${_fmt(burn.weightKg)} kg: ${_fmt(burn.totalFirst24hMl)} mL '
              'over 24 h from the burn — ${_fmt(burn.firstHalfMl)} mL in the '
              'first 8 h, ${_fmt(burn.secondHalfMl)} mL over the next 16 h.');
          final now = burn.currentRateMlPerHr;
          if (now != null) {
            parts.add('${burn.phase}: run ${_fmt(now)} mL/hr now.');
          }
          parts.add('Titrate to urine output '
              '${burn.weightKg > 0 ? '(${_fmt(burn.weightKg * (burnPaediatric ? 1 : 0.5))} mL/hr)' : ''}'
              '; the formula is a starting point, not a prescription to '
              'follow blindly.');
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

  /// The components a massive transfusion pack releases together, 1:1:1.
  static const List<BloodComponent> massiveTransfusionComponents = [
    BloodComponent.prbc,
    BloodComponent.ffp,
    BloodComponent.platelets,
  ];

  /// The orders massive transfusion pack [pack] releases (docs/fluid-therapy-
  /// design.md §4.4): packed red cells, plasma and platelets, this draft's
  /// units of each, with its crossmatch, indication, consent and time per
  /// unit, each at its component's usual volume per unit.
  List<FluidOrderDraft> massiveTransfusionPack(
    int pack, [
    List<FluidProduct> products = FluidFormulary.builtIn,
  ]) {
    final b = blood!;
    return [
      for (final component in massiveTransfusionComponents)
        () {
          final product = FluidFormulary.forComponent(component, products);
          return FluidOrderDraft(
            purpose: FluidPurpose.transfusion,
            product: product,
            durationMinutes: durationMinutes,
            blood: BloodProductDetails(
              component: component,
              units: b.units,
              volumeMlPerUnit: product.volumesMl.isNotEmpty ? product.volumesMl.first : b.volumeMlPerUnit,
              crossmatchStatus: b.crossmatchStatus,
              crossmatchId: b.crossmatchId,
              aboRhRequirement: b.aboRhRequirement,
              filterRequired: b.filterRequired,
              maxDurationMinutes: b.maxDurationMinutes,
              indication: b.indication,
              consentRecorded: b.consentRecorded,
              emergencyReason: b.emergencyReason,
              mtpPack: pack,
            ),
          );
        }(),
    ];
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
        weightKgUsed: _usesWeight ? weightKg : null,
        weightRecordedAt: _usesWeight ? weightRecordedAt : null,
        weightEstimated: weightEstimated,
        maxRepeats: maxRepeats,
        reassessCriteria: reassessCriteria,
        potassiumMmolPerL: potassiumMmolPerL,
        replaceOutput: replaceOutput?.name,
        replacementRatio: replacementRatio,
        replacementWindowHours: purpose == FluidPurpose.replacement ? replacementWindowHours : null,
        deficitPercent: deficitPercent,
        deficitHours: deficitHours,
        tbsaPercent: tbsaPercent,
        burnTime: burnTime,
        burnFluidGivenMl: burnFluidGivenMl,
        justification: justification,
        concentrationPercent: product?.concentrationPercent,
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
    if (d.purpose == FluidPurpose.burnResuscitation) {
      if (d.tbsaPercent == null || d.tbsaPercent! <= 0) {
        block('Enter %TBSA — shade the burn on the detailed injury map, or '
            'type it here.');
      }
      if (d.burnTime == null) {
        block('Enter the time of the burn. The first 8 hours run from then, '
            'not from arrival.');
      }
      w.addAll(d.burnResuscitationAt(now)?.warnings ?? const []);
    }

    final needsWeight = d.doseMlPerKg != null ||
        d.purpose == FluidPurpose.deficit ||
        d.purpose == FluidPurpose.burnResuscitation;
    if (needsWeight && (d.weightKg == null || d.weightKg! <= 0)) {
      block('A weight is needed for a weight-based order. Enter a measured or estimated weight.');
    }
    if (d.isContinuous &&
        d.purpose != FluidPurpose.deficit &&
        d.purpose != FluidPurpose.burnResuscitation &&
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

    // Already overloaded this stay.
    final overload = FluidBalanceAlerts.overloadPercent(recentRecords, d.weightKg);
    if (overload != null && overload >= FluidBalanceAlerts.overloadWarnPercent) {
      warn('The patient is already ${overload.toStringAsFixed(1)}% fluid overloaded this stay. '
          'Check they need more fluid.');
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
