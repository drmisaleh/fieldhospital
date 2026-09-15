import '../../app/utils/app_datetime_utils.dart';
import 'partograph.dart';
import 'pregnancy.dart';

// An antenatal contact of a pregnancy, and what it calls for.

T? _byWire<T>(List<T> values, String? wire, String Function(T) wireOf) {
  for (final v in values) {
    if (wireOf(v) == wire) return v;
  }
  return null;
}

enum FetalPresentation {
  cephalic('cephalic', 'Cephalic'),
  breech('breech', 'Breech'),
  transverse('transverse', 'Transverse'),
  oblique('oblique', 'Oblique'),
  unknown('unknown', 'Unknown');

  const FetalPresentation(this.wire, this.displayName);
  final String wire;
  final String displayName;

  bool get isMalpresentation => this == breech || this == transverse || this == oblique;

  static FetalPresentation? fromWire(String? w) => _byWire(FetalPresentation.values, w, (v) => v.wire);
}

enum FetalMovements {
  present('present', 'Present'),
  reduced('reduced', 'Reduced'),
  absent('absent', 'Absent');

  const FetalMovements(this.wire, this.displayName);
  final String wire;
  final String displayName;

  static FetalMovements? fromWire(String? w) => _byWire(FetalMovements.values, w, (v) => v.wire);
}

enum Oedema {
  none('none', 'None'),
  mild('mild', 'Mild'),
  severe('severe', 'Severe');

  const Oedema(this.wire, this.displayName);
  final String wire;
  final String displayName;

  static Oedema? fromWire(String? w) => _byWire(Oedema.values, w, (v) => v.wire);
}

enum TestResult {
  negative('negative', 'Negative'),
  positive('positive', 'Positive'),
  notDone('not_done', 'Not done');

  const TestResult(this.wire, this.displayName);
  final String wire;
  final String displayName;

  static TestResult? fromWire(String? w) => _byWire(TestResult.values, w, (v) => v.wire);
}

class AntenatalVisit {
  final String id;
  final String pregnancyId;
  final String encounterId;
  final String patientId;
  final DateTime visitedAt;
  final double? weightKg;
  final int? systolic;
  final int? diastolic;
  final double? fundalHeightCm;
  final int? fetalHeartRate;
  final FetalPresentation? presentation;
  final FetalMovements? fetalMovements;
  final Oedema? oedema;
  final String? urineProtein;
  final String? urineGlucose;
  final double? haemoglobin;
  final TestResult? hivResult;
  final TestResult? syphilisResult;
  final TestResult? malariaResult;

  /// Tetanus toxoid dose number given at this visit, and IPTp (SP) dose.
  final int? ttDose;
  final int? iptDose;
  final bool? ironFolate;
  final bool? deworming;
  final List<String> dangerSigns;
  final String? advice;

  /// Date only.
  final DateTime? nextVisitOn;
  final String? notes;
  final String? recordedByName;

  const AntenatalVisit({
    required this.id,
    required this.pregnancyId,
    required this.encounterId,
    required this.patientId,
    required this.visitedAt,
    this.weightKg,
    this.systolic,
    this.diastolic,
    this.fundalHeightCm,
    this.fetalHeartRate,
    this.presentation,
    this.fetalMovements,
    this.oedema,
    this.urineProtein,
    this.urineGlucose,
    this.haemoglobin,
    this.hivResult,
    this.syphilisResult,
    this.malariaResult,
    this.ttDose,
    this.iptDose,
    this.ironFolate,
    this.deworming,
    this.dangerSigns = const [],
    this.advice,
    this.nextVisitOn,
    this.notes,
    this.recordedByName,
  });

  String? get bloodPressure => systolic != null && diastolic != null ? '$systolic/$diastolic' : null;

  /// '+', '++' and so on count as proteinuria; 'trace' and 'neg' do not.
  bool get hasProteinuria => urineProtein != null && urineProtein!.contains('+');

  static String? _dateOnly(DateTime? d) => d == null
      ? null
      : '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static DateTime? _parseDateOnly(dynamic v) {
    if (v == null) return null;
    final p = DateTime.tryParse(v.toString());
    return p == null ? null : DateTime(p.year, p.month, p.day);
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'pregnancyId': pregnancyId,
        'encounterId': encounterId,
        'patientId': patientId,
        'visitedAt': AppDateTimeUtils.toUtcIsoRequired(visitedAt),
        'weightKg': weightKg,
        'systolic': systolic,
        'diastolic': diastolic,
        'fundalHeightCm': fundalHeightCm,
        'fetalHeartRate': fetalHeartRate,
        'presentation': presentation?.wire,
        'fetalMovements': fetalMovements?.wire,
        'oedema': oedema?.wire,
        'urineProtein': urineProtein,
        'urineGlucose': urineGlucose,
        'haemoglobin': haemoglobin,
        'hivResult': hivResult?.wire,
        'syphilisResult': syphilisResult?.wire,
        'malariaResult': malariaResult?.wire,
        'ttDose': ttDose,
        'iptDose': iptDose,
        'ironFolate': ironFolate,
        'deworming': deworming,
        'dangerSigns': dangerSigns,
        'advice': advice,
        'nextVisitOn': _dateOnly(nextVisitOn),
        'notes': notes,
        'recordedByName': recordedByName,
      };

  factory AntenatalVisit.fromMap(Map<String, dynamic> map, {String? docId}) {
    dynamic pick(String camel, String snake) => map[camel] ?? map[snake];
    int? asInt(dynamic v) => (v as num?)?.toInt();
    double? asDouble(dynamic v) => v == null ? null : double.tryParse(v.toString());
    final rawSigns = pick('dangerSigns', 'danger_signs');
    return AntenatalVisit(
      id: docId ?? map['id'] ?? '',
      pregnancyId: pick('pregnancyId', 'pregnancy_id') ?? '',
      encounterId: pick('encounterId', 'encounter_id') ?? '',
      patientId: pick('patientId', 'patient_id') ?? '',
      visitedAt: AppDateTimeUtils.parseToLocalRequired(pick('visitedAt', 'visited_at')),
      weightKg: asDouble(pick('weightKg', 'weight_kg')),
      systolic: asInt(map['systolic']),
      diastolic: asInt(map['diastolic']),
      fundalHeightCm: asDouble(pick('fundalHeightCm', 'fundal_height_cm')),
      fetalHeartRate: asInt(pick('fetalHeartRate', 'fetal_heart_rate')),
      presentation: FetalPresentation.fromWire(map['presentation']),
      fetalMovements: FetalMovements.fromWire(pick('fetalMovements', 'fetal_movements')),
      oedema: Oedema.fromWire(map['oedema']),
      urineProtein: pick('urineProtein', 'urine_protein'),
      urineGlucose: pick('urineGlucose', 'urine_glucose'),
      haemoglobin: asDouble(map['haemoglobin']),
      hivResult: TestResult.fromWire(pick('hivResult', 'hiv_result')),
      syphilisResult: TestResult.fromWire(pick('syphilisResult', 'syphilis_result')),
      malariaResult: TestResult.fromWire(pick('malariaResult', 'malaria_result')),
      ttDose: asInt(pick('ttDose', 'tt_dose')),
      iptDose: asInt(pick('iptDose', 'ipt_dose')),
      ironFolate: pick('ironFolate', 'iron_folate'),
      deworming: map['deworming'],
      dangerSigns: rawSigns is List ? rawSigns.map((e) => e.toString()).toList() : const [],
      advice: map['advice'],
      nextVisitOn: _parseDateOnly(pick('nextVisitOn', 'next_visit_on')),
      notes: map['notes'],
      recordedByName: pick('recordedByName', 'recorded_by_name'),
    );
  }
}

/// What an antenatal visit calls for. Thresholds in one place so the card,
/// the bedside and the tests agree.
class AntenatalRules {
  AntenatalRules._();

  static const dangerSigns = [
    'Vaginal bleeding',
    'Severe headache',
    'Blurred vision',
    'Convulsions',
    'Severe abdominal pain',
    'Fever',
    'Fast or difficult breathing',
    'Leaking of fluid',
    'Swelling of face or hands',
  ];

  /// Fundal height in cm tracks gestational weeks, ±3 cm, from 20 to 36 weeks.
  static const fundalToleranceCm = 3.0;

  static List<PartographFinding> findings(AntenatalVisit v, Pregnancy pregnancy) {
    final out = <PartographFinding>[];
    final days = pregnancy.gestationDaysOn(v.visitedAt);
    final weeks = days == null ? null : days ~/ 7;

    if (v.dangerSigns.isNotEmpty) {
      out.add(PartographFinding(FindingSeverity.critical, 'Danger signs: ${v.dangerSigns.join(', ')} — assess now.'));
    }

    final s = v.systolic, d = v.diastolic;
    if (s != null && d != null) {
      final severe = s >= 160 || d >= 110;
      final raised = severe || s >= 140 || d >= 90;
      if (raised && v.hasProteinuria) {
        out.add(PartographFinding(severe ? FindingSeverity.critical : FindingSeverity.warning,
            'Blood pressure ${v.bloodPressure} with proteinuria: pre-eclampsia${severe ? ' with severe features' : ''}.'));
      } else if (severe) {
        out.add(PartographFinding(FindingSeverity.critical, 'Blood pressure ${v.bloodPressure}: severe hypertension.'));
      } else if (raised) {
        out.add(PartographFinding(FindingSeverity.warning, 'Blood pressure ${v.bloodPressure}: hypertension.'));
      }
    }

    final hb = v.haemoglobin;
    if (hb != null && hb < 7) {
      out.add(PartographFinding(FindingSeverity.critical, 'Haemoglobin $hb g/dL: severe anaemia.'));
    } else if (hb != null && hb < 11) {
      out.add(PartographFinding(FindingSeverity.warning, 'Haemoglobin $hb g/dL: anaemia — iron and folate.'));
    }

    if (v.fetalMovements == FetalMovements.absent) {
      out.add(const PartographFinding(FindingSeverity.critical, 'No fetal movements: check the fetal heart now.'));
    } else if (v.fetalMovements == FetalMovements.reduced) {
      out.add(const PartographFinding(FindingSeverity.warning, 'Reduced fetal movements: check fetal wellbeing.'));
    }

    final fhr = v.fetalHeartRate;
    if (fhr != null && (fhr < Partograph.fhrNormalLow || fhr > Partograph.fhrNormalHigh)) {
      out.add(PartographFinding(FindingSeverity.warning, 'Fetal heart rate $fhr/min is outside 110–160.'));
    }

    final fh = v.fundalHeightCm;
    if (fh != null && weeks != null && weeks >= 20 && weeks <= 36 && (fh - weeks).abs() > fundalToleranceCm) {
      out.add(PartographFinding(FindingSeverity.warning,
          'Fundal height ${fh.toStringAsFixed(0)} cm at $weeks weeks (expected about $weeks ± 3): '
          '${fh < weeks ? 'check growth and dates' : 'check dates, multiple pregnancy or polyhydramnios'}.'));
    }

    if (v.presentation?.isMalpresentation == true && weeks != null && weeks >= 36) {
      out.add(PartographFinding(FindingSeverity.warning,
          '${v.presentation!.displayName} presentation at $weeks weeks: plan the delivery.'));
    }

    if (v.oedema == Oedema.severe) {
      out.add(const PartographFinding(FindingSeverity.warning, 'Severe oedema: check blood pressure and urine protein.'));
    }

    if (v.hivResult == TestResult.positive) {
      out.add(const PartographFinding(FindingSeverity.warning, 'HIV positive: start or continue ART, plan PMTCT.'));
    }
    if (v.syphilisResult == TestResult.positive) {
      out.add(const PartographFinding(FindingSeverity.warning, 'Syphilis positive: benzathine penicillin; treat the partner.'));
    }
    if (v.malariaResult == TestResult.positive) {
      out.add(const PartographFinding(FindingSeverity.warning, 'Malaria positive: treat according to trimester.'));
    }

    out.sort((a, b) => b.severity.index.compareTo(a.severity.index));
    return out;
  }

  /// The visit schedule: the latest visit's next date passed with no visit since.
  static List<PartographFinding> scheduleFindings(Iterable<AntenatalVisit> visits, DateTime today) {
    if (visits.isEmpty) return const [];
    final latest = visits.reduce((a, b) => a.visitedAt.isAfter(b.visitedAt) ? a : b);
    final due = latest.nextVisitOn;
    if (due == null) return const [];
    final day = DateTime(today.year, today.month, today.day);
    final overdue = day.difference(DateTime(due.year, due.month, due.day)).inDays;
    if (overdue <= 0) return const [];
    return [
      PartographFinding(FindingSeverity.warning,
          'Antenatal visit overdue by $overdue day${overdue == 1 ? '' : 's'} (due ${AntenatalVisit._dateOnly(due)}).'),
    ];
  }
}
