import '../../app/utils/app_datetime_utils.dart';
import 'master_data_audit_event.dart';
import 'standing_order_schedule.dart' show DueState;

// A fracture, what holds it, and the checks it needs (20261128200000).
//
// Patient-scoped like a stump: a fracture is treated across the ER visit,
// the admission and the clinic visits that follow, and a blast injury leaves
// several open at once. Every enum's wire value is its Dart name, which is
// what the database's check constraints list - except the Gustilo grade,
// which is written the way surgeons write it.

T _byName<T extends Enum>(List<T> values, Object? raw, T fallback) {
  for (final v in values) {
    if (v.name == raw) return v;
  }
  return fallback;
}

T? _byNameOrNull<T extends Enum>(List<T> values, Object? raw) {
  for (final v in values) {
    if (v.name == raw) return v;
  }
  return null;
}

Object? _pick(Map<String, dynamic> map, String camel, String snake) =>
    map[camel] ?? map[snake];

enum FractureBone {
  clavicle('Clavicle'),
  scapula('Scapula'),
  humerus('Humerus'),
  radius('Radius'),
  ulna('Ulna'),
  wrist('Wrist'),
  hand('Hand'),
  pelvis('Pelvis'),
  acetabulum('Acetabulum'),
  femur('Femur'),
  patella('Patella'),
  tibia('Tibia'),
  fibula('Fibula'),
  ankle('Ankle'),
  foot('Foot'),
  spine('Spine'),
  ribs('Ribs'),
  other('Other');

  const FractureBone(this.label);
  final String label;

  /// Whether this bone has a left and a right.
  bool get isPaired => this != pelvis && this != spine && this != other;
}

enum FractureSegment {
  proximal('Proximal'),
  shaft('Shaft'),
  distal('Distal'),
  intraArticular('Intra-articular');

  const FractureSegment(this.label);
  final String label;
}

enum FractureSide {
  na(''),
  left('Left'),
  right('Right');

  const FractureSide(this.label);
  final String label;
}

/// Gustilo-Anderson grade of an open fracture.
enum GustiloGrade {
  i('I', 'Wound under 1 cm, clean'),
  ii('II', 'Wound 1-10 cm, moderate soft-tissue damage'),
  iiiA('IIIA', 'Extensive damage, bone still covered'),
  iiiB('IIIB', 'Periosteal stripping, needs soft-tissue cover'),
  iiiC('IIIC', 'Arterial injury needing repair');

  const GustiloGrade(this.wire, this.description);

  /// What the database holds ('IIIA'); not the Dart name.
  final String wire;
  final String description;

  static GustiloGrade? fromWire(Object? raw) {
    for (final g in values) {
      if (g.wire == raw) return g;
    }
    return null;
  }
}

enum FractureMechanism {
  gunshot('Gunshot'),
  blast('Blast'),
  fall('Fall'),
  roadTraffic('Road traffic'),
  crush('Crush'),
  other('Other');

  const FractureMechanism(this.label);
  final String label;
}

enum FractureStatus {
  acute('Acute'),
  stabilised('Stabilised'),
  healing('Healing'),
  united('United'),
  delayedUnion('Delayed union'),
  nonUnion('Non-union'),
  malunion('Malunion'),
  amputated('Amputated');

  const FractureStatus(this.label);
  final String label;

  /// The end of this fracture's course; the database closes it then.
  bool get isEnd => this == united || this == amputated;
}

enum WeightBearing {
  nonWeightBearing('Non-weight-bearing', 'NWB'),
  touchToe('Touch-toe weight-bearing', 'TTWB'),
  partial('Partial weight-bearing', 'PWB'),
  asTolerated('Weight-bearing as tolerated', 'WBAT'),
  full('Full weight-bearing', 'FWB');

  const WeightBearing(this.label, this.short);
  final String label;
  final String short;
}

enum FixationMethod {
  backslab('Backslab'),
  cast('Cast'),
  splint('Splint'),
  skinTraction('Skin traction'),
  skeletalTraction('Skeletal traction'),
  externalFixator('External fixator'),
  plate('Plate'),
  intramedullaryNail('Intramedullary nail'),
  kWires('K-wires'),
  other('Other');

  const FixationMethod(this.label);
  final String label;

  /// Pins through the skin, whose sites need regular care.
  bool get hasPins =>
      this == externalFixator || this == skeletalTraction || this == kWires;

  bool get isTraction => this == skinTraction || this == skeletalTraction;

  /// A plaster that can be checked for fit and condition.
  bool get isCast => this == backslab || this == cast;
}

enum FractureObservationKind {
  neurovascular('Neurovascular check'),
  pinSite('Pin-site care'),
  castCheck('Cast check');

  const FractureObservationKind(this.label);
  final String label;
}

enum LimbColour {
  pink('Pink'),
  pale('Pale'),
  dusky('Dusky'),
  cyanosed('Cyanosed');

  const LimbColour(this.label);
  final String label;
}

enum LimbWarmth {
  warm('Warm'),
  cool('Cool'),
  cold('Cold');

  const LimbWarmth(this.label);
  final String label;
}

enum DistalPulse {
  present('Present'),
  weak('Weak'),
  doppler('Doppler only'),
  absent('Absent');

  const DistalPulse(this.label);
  final String label;
}

/// Sensation or movement distal to the injury.
enum NerveFunction {
  normal('Normal'),
  reduced('Reduced'),
  absent('Absent');

  const NerveFunction(this.label);
  final String label;
}

enum LimbSwelling {
  none('None'),
  mild('Mild'),
  moderate('Moderate'),
  severe('Severe');

  const LimbSwelling(this.label);
  final String label;
}

enum PinDischarge {
  none('None'),
  serous('Serous'),
  purulent('Purulent');

  const PinDischarge(this.label);
  final String label;
}

enum CastCondition {
  intact('Intact'),
  tight('Tight'),
  loose('Loose'),
  soiled('Soiled'),
  cracked('Cracked');

  const CastCondition(this.label);
  final String label;
}

/// Checketts-Otterburn pin-site grades, 0 for a clean site.
const pinSiteGradeLabels = <int, String>{
  0: 'Clean',
  1: 'Slight redness, little discharge',
  2: 'Redness, discharge, tender soft tissue',
  3: 'Grade 2 not improving on antibiotics',
  4: 'Severe soft-tissue infection, pins loosening',
  5: 'As grade 4, with bone involved',
  6: 'Infection after the fixator came off',
};

class Fracture {
  final String id;
  final String patientId;
  final String? encounterId;
  final FractureBone bone;
  final FractureSegment? segment;
  final FractureSide side;
  final bool isOpen;

  /// Only for an open fracture; the database drops it on a closed one.
  final GustiloGrade? gustiloGrade;
  final FractureMechanism? mechanism;
  final DateTime? injuredOn;
  final FractureStatus status;
  final WeightBearing weightBearing;

  /// How often the limb's circulation is checked, or null when nobody has
  /// asked for checks.
  final int? neurovascularEveryHours;
  final String? notes;
  final String? createdBy;
  final DateTime createdAt;
  final DateTime? updatedAt;

  /// Set by the database when the fracture unites or the limb comes off.
  final DateTime? endedAt;
  final List<MasterDataAuditEvent> history;

  const Fracture({
    required this.id,
    required this.patientId,
    this.encounterId,
    required this.bone,
    this.segment,
    this.side = FractureSide.na,
    this.isOpen = false,
    this.gustiloGrade,
    this.mechanism,
    this.injuredOn,
    this.status = FractureStatus.acute,
    this.weightBearing = WeightBearing.nonWeightBearing,
    this.neurovascularEveryHours,
    this.notes,
    this.createdBy,
    required this.createdAt,
    this.updatedAt,
    this.endedAt,
    this.history = const [],
  });

  bool get isActive => endedAt == null && !status.isEnd;

  /// e.g. 'Left femur, shaft'.
  String get label {
    final where = side == FractureSide.na
        ? bone.label
        : '${side.label} ${bone.label.toLowerCase()}';
    return segment == null ? where : '$where, ${segment!.label.toLowerCase()}';
  }

  /// e.g. 'Open, Gustilo IIIA' or 'Closed'.
  String get openSummary => !isOpen
      ? 'Closed'
      : gustiloGrade == null
          ? 'Open'
          : 'Open, Gustilo ${gustiloGrade!.wire}';

  Fracture copyWith({
    FractureBone? bone,
    FractureSegment? segment,
    bool clearSegment = false,
    FractureSide? side,
    bool? isOpen,
    GustiloGrade? gustiloGrade,
    bool clearGustiloGrade = false,
    FractureMechanism? mechanism,
    bool clearMechanism = false,
    DateTime? injuredOn,
    FractureStatus? status,
    WeightBearing? weightBearing,
    int? neurovascularEveryHours,
    bool clearNeurovascularEveryHours = false,
    String? notes,
    List<MasterDataAuditEvent>? history,
  }) {
    return Fracture(
      id: id,
      patientId: patientId,
      encounterId: encounterId,
      bone: bone ?? this.bone,
      segment: clearSegment ? null : (segment ?? this.segment),
      side: side ?? this.side,
      isOpen: isOpen ?? this.isOpen,
      gustiloGrade:
          clearGustiloGrade ? null : (gustiloGrade ?? this.gustiloGrade),
      mechanism: clearMechanism ? null : (mechanism ?? this.mechanism),
      injuredOn: injuredOn ?? this.injuredOn,
      status: status ?? this.status,
      weightBearing: weightBearing ?? this.weightBearing,
      neurovascularEveryHours: clearNeurovascularEveryHours
          ? null
          : (neurovascularEveryHours ?? this.neurovascularEveryHours),
      notes: notes ?? this.notes,
      createdBy: createdBy,
      createdAt: createdAt,
      updatedAt: updatedAt,
      endedAt: endedAt,
      history: history ?? this.history,
    );
  }

  /// endedAt, updatedAt and createdAt are the database's, so never sent.
  Map<String, dynamic> toMap() => {
        'id': id,
        'patientId': patientId,
        'encounterId': encounterId,
        'bone': bone.name,
        'segment': segment?.name,
        'side': side.name,
        'isOpen': isOpen,
        'gustiloGrade': isOpen ? gustiloGrade?.wire : null,
        'mechanism': mechanism?.name,
        'injuredOn': AppDateTimeUtils.toDateOnlyIso(injuredOn),
        'status': status.name,
        'weightBearing': weightBearing.name,
        'neurovascularEveryHours': neurovascularEveryHours,
        'notes': notes,
        'history': history.map((e) => e.toMap()).toList(),
      };

  factory Fracture.fromMap(Map<String, dynamic> map, {String? docId}) {
    final rawHistory = map['history'];
    return Fracture(
      id: docId ?? map['id']?.toString() ?? '',
      patientId: (_pick(map, 'patientId', 'patient_id') ?? '').toString(),
      encounterId: _pick(map, 'encounterId', 'encounter_id')?.toString(),
      bone: _byName(FractureBone.values, map['bone'], FractureBone.other),
      segment: _byNameOrNull(FractureSegment.values, map['segment']),
      side: _byName(FractureSide.values, map['side'], FractureSide.na),
      isOpen: _pick(map, 'isOpen', 'is_open') == true,
      gustiloGrade:
          GustiloGrade.fromWire(_pick(map, 'gustiloGrade', 'gustilo_grade')),
      mechanism: _byNameOrNull(FractureMechanism.values, map['mechanism']),
      injuredOn:
          AppDateTimeUtils.parseDateOnly(_pick(map, 'injuredOn', 'injured_on')),
      status:
          _byName(FractureStatus.values, map['status'], FractureStatus.acute),
      weightBearing: _byName(
        WeightBearing.values,
        _pick(map, 'weightBearing', 'weight_bearing'),
        WeightBearing.nonWeightBearing,
      ),
      neurovascularEveryHours: (_pick(map, 'neurovascularEveryHours',
              'neurovascular_every_hours') as num?)
          ?.toInt(),
      notes: map['notes']?.toString(),
      createdBy: _pick(map, 'createdBy', 'created_by')?.toString(),
      createdAt: AppDateTimeUtils.parseToLocalRequired(
          _pick(map, 'createdAt', 'created_at')),
      updatedAt:
          AppDateTimeUtils.parseToLocal(_pick(map, 'updatedAt', 'updated_at')),
      endedAt: AppDateTimeUtils.parseToLocal(_pick(map, 'endedAt', 'ended_at')),
      history: rawHistory is List
          ? rawHistory
              .whereType<Map>()
              .map((e) =>
                  MasterDataAuditEvent.fromMap(Map<String, dynamic>.from(e)))
              .toList()
          : const [],
    );
  }
}

class FractureFixation {
  final String id;
  final String fractureId;
  final String patientId;
  final String? encounterId;
  final FixationMethod method;
  final DateTime appliedAt;
  final DateTime? removedAt;

  /// Only on traction; the database drops it otherwise.
  final double? tractionKg;
  final int? pinCount;

  /// How often the pin sites are cared for, on a device with pins.
  final int? pinCareEveryHours;
  final String? notes;
  final String? appliedByName;

  /// When the pin sites were last cared for, and the grade found, kept on
  /// the row by the database (20261129200000) so the ward can list what is
  /// due without every observation. Read, never written.
  final DateTime? lastPinCareAt;
  final int? lastPinSiteGrade;

  const FractureFixation({
    required this.id,
    required this.fractureId,
    required this.patientId,
    this.encounterId,
    required this.method,
    required this.appliedAt,
    this.removedAt,
    this.tractionKg,
    this.pinCount,
    this.pinCareEveryHours,
    this.notes,
    this.appliedByName,
    this.lastPinCareAt,
    this.lastPinSiteGrade,
  });

  bool get isOn => removedAt == null;

  /// Still on, with pins whose care has an interval.
  bool get owesPinCare =>
      isOn && method.hasPins && pinCareEveryHours != null;

  /// When the next pin-site care falls due, counted from the last.
  DateTime? get pinCareDueAt => owesPinCare
      ? (lastPinCareAt ?? appliedAt).add(Duration(hours: pinCareEveryHours!))
      : null;

  /// e.g. 'External fixator, 6 pins' or 'Skeletal traction, 5 kg'.
  String get summary => [
        method.label,
        if (method.isTraction && tractionKg != null) '${_trim(tractionKg!)} kg',
        if (method.hasPins && pinCount != null)
          '$pinCount ${pinCount == 1 ? 'pin' : 'pins'}',
      ].join(', ');

  static String _trim(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  FractureFixation removed(DateTime at) => FractureFixation(
        id: id,
        fractureId: fractureId,
        patientId: patientId,
        encounterId: encounterId,
        method: method,
        appliedAt: appliedAt,
        removedAt: at,
        tractionKg: tractionKg,
        pinCount: pinCount,
        pinCareEveryHours: pinCareEveryHours,
        notes: notes,
        appliedByName: appliedByName,
        lastPinCareAt: lastPinCareAt,
        lastPinSiteGrade: lastPinSiteGrade,
      );

  /// The database keeps lastPinCareAt and lastPinSiteGrade; never sent.
  Map<String, dynamic> toMap() => {
        'id': id,
        'fractureId': fractureId,
        'patientId': patientId,
        'encounterId': encounterId,
        'method': method.name,
        'appliedAt': AppDateTimeUtils.toUtcIsoRequired(appliedAt),
        'removedAt': AppDateTimeUtils.toUtcIso(removedAt),
        'tractionKg': method.isTraction ? tractionKg : null,
        'pinCount': method.hasPins ? pinCount : null,
        'pinCareEveryHours': method.hasPins ? pinCareEveryHours : null,
        'notes': notes,
        'appliedByName': appliedByName,
      };

  factory FractureFixation.fromMap(Map<String, dynamic> map, {String? docId}) {
    return FractureFixation(
      id: docId ?? map['id']?.toString() ?? '',
      fractureId: (_pick(map, 'fractureId', 'fracture_id') ?? '').toString(),
      patientId: (_pick(map, 'patientId', 'patient_id') ?? '').toString(),
      encounterId: _pick(map, 'encounterId', 'encounter_id')?.toString(),
      method:
          _byName(FixationMethod.values, map['method'], FixationMethod.other),
      appliedAt: AppDateTimeUtils.parseToLocalRequired(
          _pick(map, 'appliedAt', 'applied_at')),
      removedAt:
          AppDateTimeUtils.parseToLocal(_pick(map, 'removedAt', 'removed_at')),
      tractionKg: (_pick(map, 'tractionKg', 'traction_kg') as num?)?.toDouble(),
      pinCount: (_pick(map, 'pinCount', 'pin_count') as num?)?.toInt(),
      pinCareEveryHours:
          (_pick(map, 'pinCareEveryHours', 'pin_care_every_hours') as num?)
              ?.toInt(),
      notes: map['notes']?.toString(),
      appliedByName:
          _pick(map, 'appliedByName', 'applied_by_name')?.toString(),
      lastPinCareAt: AppDateTimeUtils.parseToLocal(
          _pick(map, 'lastPinCareAt', 'last_pin_care_at')),
      lastPinSiteGrade:
          (_pick(map, 'lastPinSiteGrade', 'last_pin_site_grade') as num?)
              ?.toInt(),
    );
  }
}

/// How worrying a finding is. A flag for the clinician holding the tablet,
/// never a decision: the reasons always come with it.
enum FindingLevel { normal, concern, urgent }

class FractureFinding {
  final FindingLevel level;
  final List<String> reasons;

  const FractureFinding(this.level, this.reasons);

  static const normal = FractureFinding(FindingLevel.normal, []);
}

class FractureObservation {
  final String id;
  final String fractureId;
  final String? fixationId;
  final String patientId;
  final String? encounterId;
  final FractureObservationKind kind;
  final DateTime observedAt;

  final LimbColour? colour;
  final LimbWarmth? warmth;
  final double? capillaryRefillSeconds;
  final DistalPulse? pulse;
  final NerveFunction? sensation;
  final NerveFunction? movement;
  final int? painScore;
  final LimbSwelling? swelling;
  final bool? painOnPassiveStretch;

  final int? pinSiteGrade;
  final PinDischarge? discharge;

  final CastCondition? castCondition;

  final String? notes;
  final String? recordedByName;

  const FractureObservation({
    required this.id,
    required this.fractureId,
    this.fixationId,
    required this.patientId,
    this.encounterId,
    required this.kind,
    required this.observedAt,
    this.colour,
    this.warmth,
    this.capillaryRefillSeconds,
    this.pulse,
    this.sensation,
    this.movement,
    this.painScore,
    this.swelling,
    this.painOnPassiveStretch,
    this.pinSiteGrade,
    this.discharge,
    this.castCondition,
    this.notes,
    this.recordedByName,
  });

  /// What in this record should make somebody look again, and how soon.
  ///
  /// Neurovascular: the signs of a limb losing its blood supply or of
  /// compartment syndrome - no pulse, a pale, dusky or cold limb, a slow
  /// refill, a numb or paralysed limb, and above all pain on passive stretch,
  /// which comes first. Pin site: Checketts-Otterburn 4 and up is a major
  /// infection, 1-3 or pus a minor one. Cast: tight is a pressure risk.
  FractureFinding get finding {
    final urgent = <String>[];
    final concern = <String>[];
    switch (kind) {
      case FractureObservationKind.neurovascular:
        if (pulse == DistalPulse.absent) urgent.add('No distal pulse');
        if (pulse == DistalPulse.weak || pulse == DistalPulse.doppler) {
          concern.add('Pulse ${pulse!.label.toLowerCase()}');
        }
        if (colour != null && colour != LimbColour.pink) {
          urgent.add('Limb ${colour!.label.toLowerCase()}');
        }
        if (warmth == LimbWarmth.cold) urgent.add('Limb cold');
        if (warmth == LimbWarmth.cool) concern.add('Limb cool');
        if ((capillaryRefillSeconds ?? 0) > 2) {
          concern.add('Capillary refill over 2 s');
        }
        if (sensation == NerveFunction.absent) urgent.add('No sensation');
        if (sensation == NerveFunction.reduced) {
          concern.add('Sensation reduced');
        }
        if (movement == NerveFunction.absent) urgent.add('No movement');
        if (movement == NerveFunction.reduced) concern.add('Movement reduced');
        if (painOnPassiveStretch == true) {
          urgent.add('Pain on passive stretch');
        }
        if (swelling == LimbSwelling.severe) concern.add('Severe swelling');
      case FractureObservationKind.pinSite:
        final grade = pinSiteGrade ?? 0;
        if (grade >= 4) {
          urgent.add('Pin-site infection, grade $grade');
        } else if (grade >= 1) {
          concern.add('Pin-site infection, grade $grade');
        }
        if (discharge == PinDischarge.purulent) {
          concern.add('Purulent discharge');
        }
      case FractureObservationKind.castCheck:
        if (castCondition == CastCondition.tight) urgent.add('Cast tight');
        if (castCondition == CastCondition.cracked ||
            castCondition == CastCondition.loose ||
            castCondition == CastCondition.soiled) {
          concern.add('Cast ${castCondition!.label.toLowerCase()}');
        }
    }
    if (urgent.isNotEmpty) {
      return FractureFinding(FindingLevel.urgent, [...urgent, ...concern]);
    }
    if (concern.isNotEmpty) {
      return FractureFinding(FindingLevel.concern, concern);
    }
    return FractureFinding.normal;
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'fractureId': fractureId,
        'fixationId': fixationId,
        'patientId': patientId,
        'encounterId': encounterId,
        'kind': kind.name,
        'observedAt': AppDateTimeUtils.toUtcIsoRequired(observedAt),
        'colour': colour?.name,
        'warmth': warmth?.name,
        'capillaryRefillSeconds': capillaryRefillSeconds,
        'pulse': pulse?.name,
        'sensation': sensation?.name,
        'movement': movement?.name,
        'painScore': painScore,
        'swelling': swelling?.name,
        'painOnPassiveStretch': painOnPassiveStretch,
        'pinSiteGrade': pinSiteGrade,
        'discharge': discharge?.name,
        'castCondition': castCondition?.name,
        'notes': notes,
        'recordedByName': recordedByName,
      };

  factory FractureObservation.fromMap(Map<String, dynamic> map,
      {String? docId}) {
    return FractureObservation(
      id: docId ?? map['id']?.toString() ?? '',
      fractureId: (_pick(map, 'fractureId', 'fracture_id') ?? '').toString(),
      fixationId: _pick(map, 'fixationId', 'fixation_id')?.toString(),
      patientId: (_pick(map, 'patientId', 'patient_id') ?? '').toString(),
      encounterId: _pick(map, 'encounterId', 'encounter_id')?.toString(),
      kind: _byName(FractureObservationKind.values, map['kind'],
          FractureObservationKind.neurovascular),
      observedAt: AppDateTimeUtils.parseToLocalRequired(
          _pick(map, 'observedAt', 'observed_at')),
      colour: _byNameOrNull(LimbColour.values, map['colour']),
      warmth: _byNameOrNull(LimbWarmth.values, map['warmth']),
      capillaryRefillSeconds: (_pick(map, 'capillaryRefillSeconds',
              'capillary_refill_seconds') as num?)
          ?.toDouble(),
      pulse: _byNameOrNull(DistalPulse.values, map['pulse']),
      sensation: _byNameOrNull(NerveFunction.values, map['sensation']),
      movement: _byNameOrNull(NerveFunction.values, map['movement']),
      painScore: (_pick(map, 'painScore', 'pain_score') as num?)?.toInt(),
      swelling: _byNameOrNull(LimbSwelling.values, map['swelling']),
      painOnPassiveStretch:
          _pick(map, 'painOnPassiveStretch', 'pain_on_passive_stretch')
              as bool?,
      pinSiteGrade:
          (_pick(map, 'pinSiteGrade', 'pin_site_grade') as num?)?.toInt(),
      discharge: _byNameOrNull(PinDischarge.values, map['discharge']),
      castCondition: _byNameOrNull(
          CastCondition.values, _pick(map, 'castCondition', 'cast_condition')),
      notes: map['notes']?.toString(),
      recordedByName:
          _pick(map, 'recordedByName', 'recorded_by_name')?.toString(),
    );
  }
}

/// A check that falls due on a schedule: when, and whether it is late.
class FractureCheckDue {
  final FractureObservationKind kind;

  /// The device the check is for (pin-site care), or null for the limb.
  final FractureFixation? fixation;
  final DateTime dueAt;

  const FractureCheckDue({
    required this.kind,
    this.fixation,
    required this.dueAt,
  });

  bool isOverdueAt(DateTime now) => now.isAfter(dueAt);
}

/// The scheduled checks [fracture] owes: its neurovascular checks, and the
/// pin-site care of each device still on with pins. Each is due its
/// interval after the last such record, or - before the first - after the
/// fracture was recorded or the device went on.
///
/// Counted from the last check, never from an edit: changing the weight
/// bearing must not quietly push a check back.
List<FractureCheckDue> fractureChecksDue(
  Fracture fracture,
  List<FractureFixation> fixations,
  List<FractureObservation> observations,
) {
  if (!fracture.isActive) return const [];
  DateTime? lastOf(bool Function(FractureObservation o) test) {
    DateTime? last;
    for (final o in observations) {
      if (o.fractureId != fracture.id || !test(o)) continue;
      if (last == null || o.observedAt.isAfter(last)) last = o.observedAt;
    }
    return last;
  }

  final due = <FractureCheckDue>[];
  final every = fracture.neurovascularEveryHours;
  if (every != null) {
    final from =
        lastOf((o) => o.kind == FractureObservationKind.neurovascular) ??
            fracture.createdAt;
    due.add(FractureCheckDue(
      kind: FractureObservationKind.neurovascular,
      dueAt: from.add(Duration(hours: every)),
    ));
  }
  for (final x in fixations) {
    if (x.fractureId != fracture.id || !x.isOn || !x.method.hasPins) continue;
    final pinEvery = x.pinCareEveryHours;
    if (pinEvery == null) continue;
    // The device's own record of its last care, or a later one this
    // device has seen and the row has not caught up with.
    final seen = lastOf((o) =>
        o.kind == FractureObservationKind.pinSite && o.fixationId == x.id);
    final kept = x.lastPinCareAt;
    final from = [?seen, ?kept].fold<DateTime?>(
            null, (a, b) => a == null || b.isAfter(a) ? b : a) ??
        x.appliedAt;
    due.add(FractureCheckDue(
      kind: FractureObservationKind.pinSite,
      fixation: x,
      dueAt: from.add(Duration(hours: pinEvery)),
    ));
  }
  return due..sort((a, b) => a.dueAt.compareTo(b.dueAt));
}


/// One device on the ward whose pin sites fall due for care.
class PinCareDue {
  final FractureFixation fixation;
  final Fracture fracture;
  final DateTime dueAt;

  const PinCareDue({
    required this.fixation,
    required this.fracture,
    required this.dueAt,
  });

  /// How soon before it falls due a device is "due", so the nurse doing
  /// the morning pin care takes the ones due at 10:00 in the same pass.
  static const dueWindow = Duration(hours: 2);

  DueState stateAt(DateTime now) {
    if (now.isAfter(dueAt)) return DueState.overdue;
    if (!dueAt.subtract(dueWindow).isAfter(now)) return DueState.due;
    return DueState.upcoming;
  }
}

/// The pin-site care [fixations] owe within [horizon] of [now], soonest
/// first: devices still on, with pins and a care interval, on a fracture
/// still being treated.
List<PinCareDue> pinCareDue(
  Iterable<FractureFixation> fixations,
  Iterable<Fracture> fractures, {
  required DateTime now,
  Duration horizon = const Duration(hours: 12),
}) {
  final active = {
    for (final f in fractures)
      if (f.isActive) f.id: f,
  };
  final out = <PinCareDue>[];
  for (final x in fixations) {
    final dueAt = x.pinCareDueAt;
    final fracture = active[x.fractureId];
    if (dueAt == null || fracture == null) continue;
    if (dueAt.difference(now) > horizon) continue;
    out.add(PinCareDue(fixation: x, fracture: fracture, dueAt: dueAt));
  }
  return out..sort((a, b) => a.dueAt.compareTo(b.dueAt));
}
