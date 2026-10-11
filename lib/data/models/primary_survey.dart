import '../../app/utils/app_datetime_utils.dart';

/// One coded value of a primary survey: what the database stores, and what
/// the clinician reads.
abstract interface class SurveyCode {
  String get wire;
  String get label;
}

T? _fromWire<T extends SurveyCode>(List<T> values, Object? raw) {
  if (raw == null) return null;
  final s = raw.toString();
  for (final v in values) {
    if (v.wire == s) return v;
  }
  return null;
}

List<T> _listFromWire<T extends SurveyCode>(List<T> values, Object? raw) => [
  if (raw is List)
    for (final x in raw)
      if (_fromWire(values, x) case final T v) v,
];

/// `<C>`: catastrophic haemorrhage, before the airway.
enum CatastrophicHaemorrhage implements SurveyCode {
  none('none', 'None'),
  controlledPressure('controlled_pressure', 'Controlled by pressure'),
  tourniquet('tourniquet', 'Tourniquet'),
  packing('packing', 'Wound packed'),
  uncontrolled('uncontrolled', 'Uncontrolled');

  const CatastrophicHaemorrhage(this.wire, this.label);
  @override
  final String wire;
  @override
  final String label;
}

enum SurveyAirway implements SurveyCode {
  patent('patent', 'Patent'),
  atRisk('at_risk', 'At risk'),
  obstructed('obstructed', 'Obstructed'),
  adjunct('adjunct', 'OPA / NPA'),
  sga('sga', 'Supraglottic airway'),
  ett('ett', 'Endotracheal tube'),
  surgical('surgical', 'Surgical airway');

  const SurveyAirway(this.wire, this.label);
  @override
  final String wire;
  @override
  final String label;
}

enum CSpine implements SurveyCode {
  immobilised('immobilised', 'Immobilised'),
  cleared('cleared', 'Cleared'),
  notIndicated('not_indicated', 'Not indicated');

  const CSpine(this.wire, this.label);
  @override
  final String wire;
  @override
  final String label;
}

enum BreathingFinding implements SurveyCode {
  normal('normal', 'Normal'),
  tensionPtx('tension_ptx', 'Tension pneumothorax'),
  openPtx('open_ptx', 'Open pneumothorax'),
  flail('flail', 'Flail chest'),
  haemothorax('haemothorax', 'Haemothorax'),
  reducedAirEntry('reduced_air_entry', 'Reduced air entry');

  const BreathingFinding(this.wire, this.label);
  @override
  final String wire;
  @override
  final String label;
}

enum BreathingIntervention implements SurveyCode {
  needleDecompression('needle_decompression', 'Needle decompression'),
  fingerThoracostomy('finger_thoracostomy', 'Finger thoracostomy'),
  chestDrain('chest_drain', 'Chest drain'),
  occlusiveDressing('occlusive_dressing', 'Occlusive dressing'),
  bvm('bvm', 'Bag-valve-mask');

  const BreathingIntervention(this.wire, this.label);
  @override
  final String wire;
  @override
  final String label;
}

enum SurveyCirculation implements SurveyCode {
  normal('normal', 'Normal'),
  compensatedShock('compensated_shock', 'Compensated shock'),
  decompensatedShock('decompensated_shock', 'Decompensated shock'),
  noCentralPulse('no_central_pulse', 'No central pulse');

  const SurveyCirculation(this.wire, this.label);
  @override
  final String wire;
  @override
  final String label;
}

enum VascularAccess implements SurveyCode {
  iv('iv', 'IV'),
  io('io', 'IO'),
  central('central', 'Central line');

  const VascularAccess(this.wire, this.label);
  @override
  final String wire;
  @override
  final String label;
}

enum Avpu implements SurveyCode {
  alert('alert', 'Alert'),
  voice('voice', 'Voice'),
  pain('pain', 'Pain'),
  unresponsive('unresponsive', 'Unresponsive');

  const Avpu(this.wire, this.label);
  @override
  final String wire;
  @override
  final String label;
}

enum ExposureFinding implements SurveyCode {
  fullyExposed('fully_exposed', 'Fully exposed'),
  logRolled('log_rolled', 'Log-rolled'),
  hypothermic('hypothermic', 'Hypothermic'),
  activeWarming('active_warming', 'Active warming');

  const ExposureFinding(this.wire, this.label);
  @override
  final String wire;
  @override
  final String label;
}

enum EfastResult implements SurveyCode {
  notDone('not_done', 'Not done'),
  negative('negative', 'Negative'),
  positive('positive', 'Positive'),
  equivocal('equivocal', 'Equivocal');

  const EfastResult(this.wire, this.label);
  @override
  final String wire;
  @override
  final String label;

  /// Whether the result names where fluid was seen.
  bool get hasSites => this == positive || this == equivocal;
}

enum EfastSite implements SurveyCode {
  ruq('ruq', 'RUQ'),
  luq('luq', 'LUQ'),
  pelvis('pelvis', 'Pelvis'),
  pericardium('pericardium', 'Pericardium'),
  leftChest('left_chest', 'Left chest'),
  rightChest('right_chest', 'Right chest');

  const EfastSite(this.wire, this.label);
  @override
  final String wire;
  @override
  final String label;
}

/// One pupil: its size and whether it reacts. Either may be unknown.
class PupilReading {
  final double? mm;
  final bool? reactive;

  const PupilReading({this.mm, this.reactive});

  bool get isEmpty => mm == null && reactive == null;

  Map<String, dynamic> toMap() => {
    if (mm != null) 'mm': mm,
    if (reactive != null) 'reactive': reactive,
  };

  static PupilReading? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final reading = PupilReading(
      mm: (raw['mm'] as num?)?.toDouble(),
      reactive: raw['reactive'] as bool?,
    );
    return reading.isEmpty ? null : reading;
  }

  String get text {
    final size = mm == null ? null : '${mm! % 1 == 0 ? mm!.toInt() : mm} mm';
    final reacts = reactive == null ? null : (reactive! ? 'reactive' : 'fixed');
    return [size, reacts].whereType<String>().join(' ');
  }
}

/// The letters of the survey, in the order it is done.
enum SurveyLetter {
  haemorrhage('<C>', 'Catastrophic haemorrhage'),
  airway('A', 'Airway'),
  breathing('B', 'Breathing'),
  circulation('C', 'Circulation'),
  disability('D', 'Disability'),
  exposure('E', 'Exposure'),
  efast('eFAST', 'eFAST');

  const SurveyLetter(this.letter, this.label);
  final String letter;
  final String label;

  /// "A  Airway"; said once where the letter is the name: it read
  /// "eFAST eFAST".
  String get heading => letter == label ? label : '$letter  $label';
}

/// A `<C>ABCDE` primary survey of a trauma patient, at a moment
/// (primary_surveys, 20261231500000). Written once; a wrong one is marked
/// entered in error and the survey is recorded again.
class PrimarySurvey {
  /// Made by the app before the save, so a resend is the same survey.
  final String id;
  final String patientId;
  final String encounterId;
  final DateTime surveyedAt;
  final String? surveyedBy;
  final String? surveyedByName;

  final CatastrophicHaemorrhage? haemorrhage;
  final DateTime? tourniquetAt;
  final SurveyAirway? airway;
  final CSpine? cSpine;
  final List<BreathingFinding> breathing;
  final List<BreathingIntervention> breathingInterventions;
  final SurveyCirculation? circulation;
  final List<VascularAccess> access;
  final bool? pelvicBinder;
  final int? gcsEye;
  final int? gcsVerbal;
  final bool gcsVerbalUntestable;
  final int? gcsMotor;
  final Avpu? avpu;
  final PupilReading? leftPupil;
  final PupilReading? rightPupil;
  final List<ExposureFinding> exposure;
  final EfastResult? efast;
  final List<EfastSite> efastSites;
  final String? notes;

  /// The server's judgement (primary_survey_is_critical). Null on a survey
  /// not yet saved; read [isCriticalNow] for the app's own.
  final bool? isCritical;

  final DateTime? enteredInErrorAt;
  final String? enteredInErrorBy;
  final String? enteredInErrorReason;

  const PrimarySurvey({
    required this.id,
    required this.patientId,
    required this.encounterId,
    required this.surveyedAt,
    this.surveyedBy,
    this.surveyedByName,
    this.haemorrhage,
    this.tourniquetAt,
    this.airway,
    this.cSpine,
    this.breathing = const [],
    this.breathingInterventions = const [],
    this.circulation,
    this.access = const [],
    this.pelvicBinder,
    this.gcsEye,
    this.gcsVerbal,
    this.gcsVerbalUntestable = false,
    this.gcsMotor,
    this.avpu,
    this.leftPupil,
    this.rightPupil,
    this.exposure = const [],
    this.efast,
    this.efastSites = const [],
    this.notes,
    this.isCritical,
    this.enteredInErrorAt,
    this.enteredInErrorBy,
    this.enteredInErrorReason,
  });

  bool get isEnteredInError => enteredInErrorAt != null;

  /// The GCS total when every part is scored; with the verbal untestable,
  /// eye and motor (written "9T").
  int? get gcsTotal {
    if (gcsEye == null || gcsMotor == null) return null;
    if (gcsVerbalUntestable) return gcsEye! + gcsMotor!;
    if (gcsVerbal == null) return null;
    return gcsEye! + gcsVerbal! + gcsMotor!;
  }

  String? get gcsText {
    final total = gcsTotal;
    if (total == null) return null;
    final v = gcsVerbalUntestable ? 'VT' : 'V$gcsVerbal';
    return 'GCS $total${gcsVerbalUntestable ? 'T' : ''} (E$gcsEye $v M$gcsMotor)';
  }

  /// What makes this survey critical, by letter, in the order of the
  /// survey. Mirrors primary_survey_is_critical in 20261231500000; change
  /// both together.
  Map<SurveyLetter, List<String>> get criticalByLetter {
    final byLetter = <SurveyLetter, List<String>>{
      SurveyLetter.haemorrhage: [
        if (haemorrhage == CatastrophicHaemorrhage.tourniquet) 'Tourniquet on',
        if (haemorrhage == CatastrophicHaemorrhage.uncontrolled)
          'Uncontrolled haemorrhage',
      ],
      SurveyLetter.airway: [
        if (airway == SurveyAirway.atRisk) 'Airway at risk',
        if (airway == SurveyAirway.obstructed) 'Airway obstructed',
      ],
      SurveyLetter.breathing: [
        for (final b in breathing)
          if (b != BreathingFinding.normal &&
              b != BreathingFinding.reducedAirEntry)
            b.label,
      ],
      SurveyLetter.circulation: [
        if (circulation == SurveyCirculation.decompensatedShock)
          'Decompensated shock',
        if (circulation == SurveyCirculation.noCentralPulse) 'No central pulse',
      ],
      SurveyLetter.disability: [
        if (!gcsVerbalUntestable && gcsTotal != null && gcsTotal! <= 8)
          'GCS $gcsTotal',
        if (gcsVerbalUntestable && gcsMotor != null && gcsMotor! <= 4)
          'Motor score $gcsMotor',
        if (avpu == Avpu.pain) 'Responds to pain only',
        if (avpu == Avpu.unresponsive) 'Unresponsive',
        if (leftPupil?.reactive == false || rightPupil?.reactive == false)
          'Fixed pupil',
        if (leftPupil?.mm != null &&
            rightPupil?.mm != null &&
            (leftPupil!.mm! - rightPupil!.mm!).abs() > 1)
          'Unequal pupils',
      ],
      SurveyLetter.exposure: [
        if (exposure.contains(ExposureFinding.hypothermic)) 'Hypothermic',
      ],
      SurveyLetter.efast: [if (efast == EfastResult.positive) 'eFAST positive'],
    };
    byLetter.removeWhere((_, v) => v.isEmpty);
    return byLetter;
  }

  /// [criticalByLetter], one list.
  List<String> get criticalFindings => [
    for (final v in criticalByLetter.values) ...v,
  ];

  bool get isCriticalNow => criticalFindings.isNotEmpty;

  /// A line per letter that was assessed, for a card or a note.
  Map<SurveyLetter, String> get letterSummaries {
    String join(Iterable<String?> parts) =>
        parts.whereType<String>().where((s) => s.isNotEmpty).join(' · ');
    final pupils = [
      if (leftPupil != null) 'L ${leftPupil!.text}',
      if (rightPupil != null) 'R ${rightPupil!.text}',
    ];
    final lines = <SurveyLetter, String>{
      SurveyLetter.haemorrhage: join([haemorrhage?.label]),
      SurveyLetter.airway: join([
        airway?.label,
        if (cSpine != null) 'C-spine ${cSpine!.label.toLowerCase()}',
      ]),
      SurveyLetter.breathing: join([
        ...breathing.map((b) => b.label),
        ...breathingInterventions.map((i) => i.label),
      ]),
      SurveyLetter.circulation: join([
        circulation?.label,
        if (access.isNotEmpty) access.map((a) => a.label).join(', '),
        if (pelvicBinder == true) 'Pelvic binder',
      ]),
      SurveyLetter.disability: join([
        gcsText,
        avpu?.label,
        if (pupils.isNotEmpty) 'Pupils ${pupils.join(', ')}',
      ]),
      SurveyLetter.exposure: join(exposure.map((e) => e.label)),
      SurveyLetter.efast: join([
        efast?.label,
        if (efastSites.isNotEmpty) efastSites.map((s) => s.label).join(', '),
      ]),
    };
    lines.removeWhere((_, v) => v.isEmpty);
    return lines;
  }

  /// The arguments record_primary_survey takes, under its column names.
  Map<String, dynamic> toRpc() => {
    'id': id,
    'encounter_id': encounterId,
    'surveyed_at': surveyedAt.toUtc().toIso8601String(),
    'surveyed_by_name': surveyedByName,
    'catastrophic_haemorrhage': haemorrhage?.wire,
    'tourniquet_at': tourniquetAt?.toUtc().toIso8601String(),
    'airway': airway?.wire,
    'c_spine': cSpine?.wire,
    'breathing': [for (final b in breathing) b.wire],
    'breathing_interventions': [for (final i in breathingInterventions) i.wire],
    'circulation': circulation?.wire,
    'access': [for (final a in access) a.wire],
    'pelvic_binder': pelvicBinder,
    'gcs_eye': gcsEye,
    'gcs_verbal': gcsVerbal,
    'gcs_verbal_untestable': gcsVerbalUntestable,
    'gcs_motor': gcsMotor,
    'avpu': avpu?.wire,
    'pupils': _pupilsMap,
    'exposure': [for (final e in exposure) e.wire],
    'efast': efast?.wire,
    'efast_sites': [for (final s in efastSites) s.wire],
    'notes': notes,
  };

  Map<String, dynamic>? get _pupilsMap {
    final m = <String, dynamic>{
      if (leftPupil != null && !leftPupil!.isEmpty) 'left': leftPupil!.toMap(),
      if (rightPupil != null && !rightPupil!.isEmpty)
        'right': rightPupil!.toMap(),
    };
    return m.isEmpty ? null : m;
  }

  /// A stored row: [toRpc] plus what the server sets.
  Map<String, dynamic> toMap() => {
    ...toRpc(),
    'patient_id': patientId,
    'surveyed_by': surveyedBy,
    'is_critical': isCritical,
    'entered_in_error_at': enteredInErrorAt?.toUtc().toIso8601String(),
    'entered_in_error_by': enteredInErrorBy,
    'entered_in_error_reason': enteredInErrorReason,
  };

  /// From a row, under its column names or the camelCase the service maps
  /// them to.
  factory PrimarySurvey.fromMap(Map<String, dynamic> map, {String? docId}) {
    Object? pick(String camel, String snake) => map[camel] ?? map[snake];
    final pupils = map['pupils'];
    return PrimarySurvey(
      id: docId ?? map['id']?.toString() ?? '',
      patientId: (pick('patientId', 'patient_id') ?? '').toString(),
      encounterId: (pick('encounterId', 'encounter_id') ?? '').toString(),
      surveyedAt: AppDateTimeUtils.parseToLocalRequired(
        pick('surveyedAt', 'surveyed_at'),
      ),
      surveyedBy: pick('surveyedBy', 'surveyed_by')?.toString(),
      surveyedByName: pick('surveyedByName', 'surveyed_by_name')?.toString(),
      haemorrhage: _fromWire(
        CatastrophicHaemorrhage.values,
        pick('catastrophicHaemorrhage', 'catastrophic_haemorrhage'),
      ),
      tourniquetAt: AppDateTimeUtils.parseToLocal(
        pick('tourniquetAt', 'tourniquet_at'),
      ),
      airway: _fromWire(SurveyAirway.values, map['airway']),
      cSpine: _fromWire(CSpine.values, pick('cSpine', 'c_spine')),
      breathing: _listFromWire(BreathingFinding.values, map['breathing']),
      breathingInterventions: _listFromWire(
        BreathingIntervention.values,
        pick('breathingInterventions', 'breathing_interventions'),
      ),
      circulation: _fromWire(SurveyCirculation.values, map['circulation']),
      access: _listFromWire(VascularAccess.values, map['access']),
      pelvicBinder: pick('pelvicBinder', 'pelvic_binder') as bool?,
      gcsEye: (pick('gcsEye', 'gcs_eye') as num?)?.toInt(),
      gcsVerbal: (pick('gcsVerbal', 'gcs_verbal') as num?)?.toInt(),
      gcsVerbalUntestable:
          pick('gcsVerbalUntestable', 'gcs_verbal_untestable') == true,
      gcsMotor: (pick('gcsMotor', 'gcs_motor') as num?)?.toInt(),
      avpu: _fromWire(Avpu.values, map['avpu']),
      leftPupil: pupils is Map ? PupilReading.fromMap(pupils['left']) : null,
      rightPupil: pupils is Map ? PupilReading.fromMap(pupils['right']) : null,
      exposure: _listFromWire(ExposureFinding.values, map['exposure']),
      efast: _fromWire(EfastResult.values, map['efast']),
      efastSites: _listFromWire(
        EfastSite.values,
        pick('efastSites', 'efast_sites'),
      ),
      notes: map['notes']?.toString(),
      isCritical: pick('isCritical', 'is_critical') as bool?,
      enteredInErrorAt: AppDateTimeUtils.parseToLocal(
        pick('enteredInErrorAt', 'entered_in_error_at'),
      ),
      enteredInErrorBy: pick(
        'enteredInErrorBy',
        'entered_in_error_by',
      )?.toString(),
      enteredInErrorReason: pick(
        'enteredInErrorReason',
        'entered_in_error_reason',
      )?.toString(),
    );
  }

  PrimarySurvey copyWith({
    String? patientId,
    bool? isCritical,
    DateTime? enteredInErrorAt,
    String? enteredInErrorBy,
    String? enteredInErrorReason,
  }) => PrimarySurvey.fromMap({
    ...toMap(),
    'patient_id': patientId ?? this.patientId,
    'is_critical': isCritical ?? this.isCritical,
    'entered_in_error_at': (enteredInErrorAt ?? this.enteredInErrorAt)
        ?.toUtc()
        .toIso8601String(),
    'entered_in_error_by': enteredInErrorBy ?? this.enteredInErrorBy,
    'entered_in_error_reason':
        enteredInErrorReason ?? this.enteredInErrorReason,
  });

  /// What record_primary_survey would refuse, or null.
  String? get error {
    if (haemorrhage == CatastrophicHaemorrhage.tourniquet &&
        tourniquetAt == null) {
      return 'Say when the tourniquet went on.';
    }
    if (tourniquetAt != null && tourniquetAt!.isAfter(surveyedAt)) {
      return 'The tourniquet cannot go on after the survey.';
    }
    if (gcsVerbalUntestable && gcsVerbal != null) {
      return 'The verbal score is either scored or untestable.';
    }
    if (efastSites.isNotEmpty && !(efast?.hasSites ?? false)) {
      return 'Sites are given only for a positive or equivocal eFAST.';
    }
    return null;
  }
}

/// The surveys of a visit, newest first, without those entered in error.
List<PrimarySurvey> currentSurveys(Iterable<PrimarySurvey> surveys) =>
    surveys.where((s) => !s.isEnteredInError).toList()
      ..sort((a, b) => b.surveyedAt.compareTo(a.surveyedAt));

/// Each visit's latest survey not entered in error, by encounter id: what
/// a board shows of a trauma patient's survey.
Map<String, PrimarySurvey> latestSurveyByEncounter(
  Iterable<PrimarySurvey> surveys,
) {
  final latest = <String, PrimarySurvey>{};
  for (final s in surveys) {
    if (s.isEnteredInError) continue;
    final held = latest[s.encounterId];
    if (held == null || s.surveyedAt.isAfter(held.surveyedAt)) {
      latest[s.encounterId] = s;
    }
  }
  return latest;
}

/// When the tourniquet in force went on: from the latest survey that says
/// what the haemorrhage was. A later survey without a tourniquet means it
/// came off.
DateTime? tourniquetOnSince(Iterable<PrimarySurvey> surveys) {
  for (final s in currentSurveys(surveys)) {
    if (s.haemorrhage == null) continue;
    return s.haemorrhage == CatastrophicHaemorrhage.tourniquet
        ? s.tourniquetAt
        : null;
  }
  return null;
}
