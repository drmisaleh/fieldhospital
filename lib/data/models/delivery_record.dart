import '../../app/utils/app_datetime_utils.dart';
import 'partograph.dart';
import 'patient.dart';
import 'pregnancy.dart';

// A delivery ends a pregnancy: one per pregnancy, with a row per baby. A
// live-born baby can then be registered as a patient of its own, linked to
// the mother.

T? _byWire<T>(List<T> values, String? wire, String Function(T) wireOf) {
  for (final v in values) {
    if (wireOf(v) == wire) return v;
  }
  return null;
}

enum DeliveryMode {
  spontaneousVaginal('spontaneous_vaginal', 'Spontaneous vaginal'),
  vacuum('vacuum', 'Vacuum-assisted'),
  forceps('forceps', 'Forceps'),
  breechVaginal('breech_vaginal', 'Vaginal breech'),
  caesarean('caesarean', 'Caesarean section');

  const DeliveryMode(this.wire, this.displayName);
  final String wire;
  final String displayName;

  static DeliveryMode fromWire(String? w) =>
      _byWire(DeliveryMode.values, w, (v) => v.wire) ?? DeliveryMode.spontaneousVaginal;
}

enum PlacentaDelivery {
  complete('complete', 'Complete'),
  incomplete('incomplete', 'Incomplete'),
  manualRemoval('manual_removal', 'Manual removal'),
  retained('retained', 'Retained');

  const PlacentaDelivery(this.wire, this.displayName);
  final String wire;
  final String displayName;

  static PlacentaDelivery? fromWire(String? w) => _byWire(PlacentaDelivery.values, w, (v) => v.wire);
}

enum PerineumOutcome {
  intact('intact', 'Intact'),
  firstDegree('first_degree', '1st-degree tear'),
  secondDegree('second_degree', '2nd-degree tear'),
  thirdDegree('third_degree', '3rd-degree tear'),
  fourthDegree('fourth_degree', '4th-degree tear'),
  episiotomy('episiotomy', 'Episiotomy');

  const PerineumOutcome(this.wire, this.displayName);
  final String wire;
  final String displayName;

  bool get isSevere => this == thirdDegree || this == fourthDegree;

  static PerineumOutcome? fromWire(String? w) => _byWire(PerineumOutcome.values, w, (v) => v.wire);
}

enum MotherCondition {
  stable('stable', 'Stable'),
  critical('critical', 'Critical'),
  referred('referred', 'Referred'),
  died('died', 'Died');

  const MotherCondition(this.wire, this.displayName);
  final String wire;
  final String displayName;

  static MotherCondition? fromWire(String? w) => _byWire(MotherCondition.values, w, (v) => v.wire);
}

enum NewbornSex {
  male('male', 'Male'),
  female('female', 'Female'),
  indeterminate('indeterminate', 'Indeterminate');

  const NewbornSex(this.wire, this.displayName);
  final String wire;
  final String displayName;

  /// The patient record's gender once registered.
  Gender get gender => switch (this) {
        NewbornSex.male => Gender.male,
        NewbornSex.female => Gender.female,
        NewbornSex.indeterminate => Gender.other,
      };

  static NewbornSex fromWire(String? w) =>
      _byWire(NewbornSex.values, w, (v) => v.wire) ?? NewbornSex.indeterminate;
}

enum BirthOutcome {
  live('live', 'Live birth'),
  freshStillbirth('fresh_stillbirth', 'Fresh stillbirth'),
  maceratedStillbirth('macerated_stillbirth', 'Macerated stillbirth'),
  earlyNeonatalDeath('early_neonatal_death', 'Early neonatal death');

  const BirthOutcome(this.wire, this.displayName);
  final String wire;
  final String displayName;

  /// Born alive, so a patient of its own (an early neonatal death included).
  bool get isLiveBorn => this == live || this == earlyNeonatalDeath;

  static BirthOutcome fromWire(String? w) => _byWire(BirthOutcome.values, w, (v) => v.wire) ?? BirthOutcome.live;
}

enum Resuscitation {
  none('none', 'None'),
  stimulation('stimulation', 'Drying / stimulation'),
  bagMask('bag_mask', 'Bag and mask'),
  advanced('advanced', 'Advanced');

  const Resuscitation(this.wire, this.displayName);
  final String wire;
  final String displayName;

  static Resuscitation? fromWire(String? w) => _byWire(Resuscitation.values, w, (v) => v.wire);
}

class Delivery {
  final String id;
  final String pregnancyId;
  final String? labourId;
  final String encounterId;
  final String patientId;
  final DateTime deliveredAt;
  final DeliveryMode mode;
  final String? caesareanIndication;
  final PlacentaDelivery? placenta;
  final DateTime? placentaAt;
  final int? bloodLossMl;
  final PerineumOutcome? perineum;
  final bool? perineumRepaired;

  /// What was given for the third stage, e.g. 'Oxytocin 10 IU IM'.
  final String? uterotonic;
  final List<String> complications;
  final MotherCondition? motherCondition;
  final String? attendantName;
  final String? notes;
  final DateTime createdAt;

  const Delivery({
    required this.id,
    required this.pregnancyId,
    this.labourId,
    required this.encounterId,
    required this.patientId,
    required this.deliveredAt,
    required this.mode,
    this.caesareanIndication,
    this.placenta,
    this.placentaAt,
    this.bloodLossMl,
    this.perineum,
    this.perineumRepaired,
    this.uterotonic,
    this.complications = const [],
    this.motherCondition,
    this.attendantName,
    this.notes,
    required this.createdAt,
  });

  static const commonComplications = [
    'Postpartum haemorrhage',
    'Retained placenta',
    'Pre-eclampsia',
    'Eclampsia',
    'Obstructed labour',
    'Shoulder dystocia',
    'Cord prolapse',
    'Ruptured uterus',
    'Maternal sepsis',
  ];

  static const commonUterotonics = [
    'Oxytocin 10 IU IM',
    'Oxytocin 10 IU IV',
    'Misoprostol 600 mcg PO',
    'Ergometrine 0.2 mg IM',
  ];

  Delivery copyWith({
    DateTime? deliveredAt,
    DeliveryMode? mode,
    String? caesareanIndication,
    PlacentaDelivery? placenta,
    DateTime? placentaAt,
    int? bloodLossMl,
    PerineumOutcome? perineum,
    bool? perineumRepaired,
    String? uterotonic,
    List<String>? complications,
    MotherCondition? motherCondition,
    String? attendantName,
    String? notes,
  }) {
    return Delivery(
      id: id,
      pregnancyId: pregnancyId,
      labourId: labourId,
      encounterId: encounterId,
      patientId: patientId,
      deliveredAt: deliveredAt ?? this.deliveredAt,
      mode: mode ?? this.mode,
      caesareanIndication: caesareanIndication ?? this.caesareanIndication,
      placenta: placenta ?? this.placenta,
      placentaAt: placentaAt ?? this.placentaAt,
      bloodLossMl: bloodLossMl ?? this.bloodLossMl,
      perineum: perineum ?? this.perineum,
      perineumRepaired: perineumRepaired ?? this.perineumRepaired,
      uterotonic: uterotonic ?? this.uterotonic,
      complications: complications ?? this.complications,
      motherCondition: motherCondition ?? this.motherCondition,
      attendantName: attendantName ?? this.attendantName,
      notes: notes ?? this.notes,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'pregnancyId': pregnancyId,
        'labourId': labourId,
        'encounterId': encounterId,
        'patientId': patientId,
        'deliveredAt': AppDateTimeUtils.toUtcIsoRequired(deliveredAt),
        'mode': mode.wire,
        'caesareanIndication': caesareanIndication,
        'placenta': placenta?.wire,
        'placentaAt': AppDateTimeUtils.toUtcIso(placentaAt),
        'bloodLossMl': bloodLossMl,
        'perineum': perineum?.wire,
        'perineumRepaired': perineumRepaired,
        'uterotonic': uterotonic,
        'complications': complications,
        'motherCondition': motherCondition?.wire,
        'attendantName': attendantName,
        'notes': notes,
      };

  factory Delivery.fromMap(Map<String, dynamic> map, {String? docId}) {
    dynamic pick(String camel, String snake) => map[camel] ?? map[snake];
    final rawComplications = map['complications'];
    return Delivery(
      id: docId ?? map['id'] ?? '',
      pregnancyId: pick('pregnancyId', 'pregnancy_id') ?? '',
      labourId: pick('labourId', 'labour_id'),
      encounterId: pick('encounterId', 'encounter_id') ?? '',
      patientId: pick('patientId', 'patient_id') ?? '',
      deliveredAt: AppDateTimeUtils.parseToLocalRequired(pick('deliveredAt', 'delivered_at')),
      mode: DeliveryMode.fromWire(map['mode']),
      caesareanIndication: pick('caesareanIndication', 'caesarean_indication'),
      placenta: PlacentaDelivery.fromWire(map['placenta']),
      placentaAt: AppDateTimeUtils.parseToLocal(pick('placentaAt', 'placenta_at')),
      bloodLossMl: (pick('bloodLossMl', 'blood_loss_ml') as num?)?.toInt(),
      perineum: PerineumOutcome.fromWire(map['perineum']),
      perineumRepaired: pick('perineumRepaired', 'perineum_repaired'),
      uterotonic: map['uterotonic'],
      complications: rawComplications is List ? rawComplications.map((e) => e.toString()).toList() : const [],
      motherCondition: MotherCondition.fromWire(pick('motherCondition', 'mother_condition')),
      attendantName: pick('attendantName', 'attendant_name'),
      notes: map['notes'],
      createdAt: AppDateTimeUtils.parseToLocal(pick('createdAt', 'created_at')) ?? DateTime.now(),
    );
  }
}

class Newborn {
  final String id;
  final String deliveryId;
  final String motherPatientId;
  final int birthOrder;
  final DateTime bornAt;
  final NewbornSex sex;
  final BirthOutcome outcome;
  final int? weightG;
  final int? apgarMinuteOne;
  final int? apgarMinuteFive;
  final Resuscitation? resuscitation;
  final bool? breastfedWithinHour;
  final bool? vitaminK;
  final bool? eyeProphylaxis;
  final String? anomalies;
  final String? notes;

  /// The baby's own patient record, once registered.
  final String? patientId;

  const Newborn({
    required this.id,
    required this.deliveryId,
    required this.motherPatientId,
    this.birthOrder = 1,
    required this.bornAt,
    required this.sex,
    this.outcome = BirthOutcome.live,
    this.weightG,
    this.apgarMinuteOne,
    this.apgarMinuteFive,
    this.resuscitation,
    this.breastfedWithinHour,
    this.vitaminK,
    this.eyeProphylaxis,
    this.anomalies,
    this.notes,
    this.patientId,
  });

  bool get isRegistered => patientId != null && patientId!.isNotEmpty;

  Newborn copyWith({String? id, String? deliveryId, String? motherPatientId, int? birthOrder, String? patientId}) {
    return Newborn(
      id: id ?? this.id,
      deliveryId: deliveryId ?? this.deliveryId,
      motherPatientId: motherPatientId ?? this.motherPatientId,
      birthOrder: birthOrder ?? this.birthOrder,
      bornAt: bornAt,
      sex: sex,
      outcome: outcome,
      weightG: weightG,
      apgarMinuteOne: apgarMinuteOne,
      apgarMinuteFive: apgarMinuteFive,
      resuscitation: resuscitation,
      breastfedWithinHour: breastfedWithinHour,
      vitaminK: vitaminK,
      eyeProphylaxis: eyeProphylaxis,
      anomalies: anomalies,
      notes: notes,
      patientId: patientId ?? this.patientId,
    );
  }

  /// The row to write. patient_id is set only by register_newborn.
  Map<String, dynamic> toMap() => {
        'id': id,
        'deliveryId': deliveryId,
        'motherPatientId': motherPatientId,
        'birthOrder': birthOrder,
        'bornAt': AppDateTimeUtils.toUtcIsoRequired(bornAt),
        'sex': sex.wire,
        'outcome': outcome.wire,
        'weightG': weightG,
        'apgarMinuteOne': apgarMinuteOne,
        'apgarMinuteFive': apgarMinuteFive,
        'resuscitation': resuscitation?.wire,
        'breastfedWithinHour': breastfedWithinHour,
        'vitaminK': vitaminK,
        'eyeProphylaxis': eyeProphylaxis,
        'anomalies': anomalies,
        'notes': notes,
      };

  factory Newborn.fromMap(Map<String, dynamic> map, {String? docId}) {
    dynamic pick(String camel, String snake) => map[camel] ?? map[snake];
    int? asInt(dynamic v) => (v as num?)?.toInt();
    return Newborn(
      id: docId ?? map['id'] ?? '',
      deliveryId: pick('deliveryId', 'delivery_id') ?? '',
      motherPatientId: pick('motherPatientId', 'mother_patient_id') ?? '',
      birthOrder: asInt(pick('birthOrder', 'birth_order')) ?? 1,
      bornAt: AppDateTimeUtils.parseToLocalRequired(pick('bornAt', 'born_at')),
      sex: NewbornSex.fromWire(map['sex']),
      outcome: BirthOutcome.fromWire(map['outcome']),
      weightG: asInt(pick('weightG', 'weight_g')),
      apgarMinuteOne: asInt(pick('apgarMinuteOne', 'apgar_minute_one')),
      apgarMinuteFive: asInt(pick('apgarMinuteFive', 'apgar_minute_five')),
      resuscitation: Resuscitation.fromWire(map['resuscitation']),
      breastfedWithinHour: pick('breastfedWithinHour', 'breastfed_within_hour'),
      vitaminK: pick('vitaminK', 'vitamin_k'),
      eyeProphylaxis: pick('eyeProphylaxis', 'eye_prophylaxis'),
      anomalies: map['anomalies'],
      notes: map['notes'],
      patientId: pick('patientId', 'patient_id'),
    );
  }
}

/// What a recorded delivery still needs attention for, most urgent first.
class DeliveryRules {
  DeliveryRules._();

  static const pphMl = 500;
  static const severePphMl = 1000;
  static const lowBirthWeightG = 2500;
  static const veryLowBirthWeightG = 1500;

  /// [motherBloodGroup] is the mother's group on her patient record ("O-").
  static List<PartographFinding> findings(Delivery d, List<Newborn> babies, {String? motherBloodGroup}) {
    final out = <PartographFinding>[];
    final loss = d.bloodLossMl;
    if (loss != null && loss >= severePphMl) {
      out.add(PartographFinding(FindingSeverity.critical, 'Blood loss $loss ml: severe postpartum haemorrhage.'));
    } else if (loss != null && loss >= pphMl) {
      out.add(PartographFinding(FindingSeverity.warning, 'Blood loss $loss ml: postpartum haemorrhage.'));
    }
    if (d.placenta == PlacentaDelivery.retained || d.placenta == PlacentaDelivery.incomplete) {
      out.add(PartographFinding(FindingSeverity.critical,
          'Placenta ${d.placenta!.displayName.toLowerCase()}: risk of haemorrhage and infection — remove.'));
    }
    if (d.uterotonic == null || d.uterotonic!.trim().isEmpty) {
      out.add(const PartographFinding(FindingSeverity.warning, 'No uterotonic recorded for the third stage.'));
    }
    if (d.perineum?.isSevere == true && d.perineumRepaired != true) {
      out.add(PartographFinding(FindingSeverity.warning, '${d.perineum!.displayName} not yet repaired.'));
    }
    if (Rhesus.ofBloodGroup(motherBloodGroup) == Rhesus.negative && babies.any((b) => b.outcome.isLiveBorn)) {
      out.add(const PartographFinding(FindingSeverity.warning,
          'Rh-negative mother: give anti-D within 72 hours unless the baby is Rh negative.'));
    }
    for (final b in babies) {
      final who = babies.length > 1 ? 'Baby ${b.birthOrder}' : 'Baby';
      final w = b.weightG;
      if (w != null && w < veryLowBirthWeightG) {
        out.add(PartographFinding(FindingSeverity.critical, '$who $w g: very low birth weight.'));
      } else if (w != null && w < lowBirthWeightG) {
        out.add(PartographFinding(FindingSeverity.warning, '$who $w g: low birth weight — keep warm, feed early.'));
      }
      final apgar = b.apgarMinuteFive;
      if (b.outcome.isLiveBorn && apgar != null && apgar < 4) {
        out.add(PartographFinding(FindingSeverity.critical, '$who Apgar $apgar at 5 minutes.'));
      } else if (b.outcome.isLiveBorn && apgar != null && apgar < 7) {
        out.add(PartographFinding(FindingSeverity.warning, '$who Apgar $apgar at 5 minutes: observe closely.'));
      }
      if (b.outcome == BirthOutcome.live && !b.isRegistered) {
        out.add(PartographFinding(FindingSeverity.warning, '$who not yet registered as a patient.'));
      }
    }
    out.sort((a, b) => b.severity.index.compareTo(a.severity.index));
    return out;
  }
}
