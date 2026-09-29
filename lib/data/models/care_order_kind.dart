import 'package:intl/intl.dart';

import '../../app/utils/app_datetime_utils.dart';
import 'clinical_action_models.dart';
import 'clinical_action_step.dart';

// How the patient is to be cared for, as standing orders: code status,
// isolation, precautions, restraint, diet, activity, weight-bearing, oxygen
// and a device in place.
//
// Code status and isolation were recorded nowhere, and the rest only as free
// text - "NPO" was a nursing instruction nothing could tell from "turn
// two-hourly". Each is now a nursing instruction with a kind, so it keeps the
// standing lifecycle - acknowledged, in force until discontinued, with its
// history - and the chart can say at a glance what is in force. Only one of
// each is: a new diet replaces the diet, a new weight-bearing order the one
// for the same limb (care_orders_have_a_kind closes the old one).

/// One choice on a care order: what is stored, what is shown, and the
/// short form for the chart's header.
class CareOption {
  final String wire;
  final String label;
  final String short;

  const CareOption(this.wire, this.label, [String? short]) : short = short ?? label;

  static CareOption? find(List<CareOption> options, Object? wire) {
    for (final o in options) {
      if (o.wire == wire) return o;
    }
    return null;
  }
}

enum CareOrderKind {
  codeStatus('codeStatus', 'Code status', prescriberOnly: true),
  isolation('isolation', 'Isolation'),
  precaution('precaution', 'Precautions'),
  restraint('restraint', 'Restraint', prescriberOnly: true),
  diet('diet', 'Diet', prescriberOnly: true),
  activity('activity', 'Activity', prescriberOnly: true, inHeader: false),
  weightBearing('weightBearing', 'Weight-bearing', prescriberOnly: true),
  oxygen('oxygen', 'Oxygen', prescriberOnly: true, inHeader: false),
  device('device', 'Device in place');

  const CareOrderKind(
    this.wire,
    this.label, {
    this.prescriberOnly = false,
    this.inHeader = true,
  });

  final String wire;
  final String label;

  /// Ordered by whoever may place orders - or taken from them as a verbal
  /// order - never started by nursing on its own. The server refuses anyone
  /// else (guard_care_order_kind).
  final bool prescriberOnly;

  /// Shown in the chart's header while in force.
  final bool inHeader;

  /// The kind [wire] names, or null for a plain instruction - including one
  /// a newer build wrote, which then reads as the instruction it says.
  static CareOrderKind? fromWire(String? wire) {
    for (final k in values) {
      if (k.wire == wire) return k;
    }
    return null;
  }

  /// The one thing the order is: a code status, a precaution, a diet, a
  /// device. Empty for isolation, which is only its [extras].
  List<CareOption> get choices => switch (this) {
        codeStatus => const [
            CareOption('full', 'Full resuscitation', 'Full code'),
            CareOption('dnr', 'Do not resuscitate (no CPR)', 'DNR'),
            CareOption('dni', 'Do not intubate', 'DNI'),
            CareOption('dnrDni', 'No CPR, no intubation', 'DNR/DNI'),
            CareOption('comfort', 'Comfort care only', 'Comfort care'),
          ],
        isolation => const [],
        precaution => const [
            CareOption('falls', 'Falls precautions', 'Falls'),
            CareOption('seizure', 'Seizure precautions', 'Seizure'),
            CareOption('aspiration', 'Aspiration precautions', 'Aspiration'),
            CareOption('spinal', 'Spinal precautions - log roll', 'Log roll'),
            CareOption('suicide', 'Suicide precautions - 1:1 observation', '1:1 obs'),
          ],
        restraint => const [
            CareOption('softLimb', 'Soft limb restraints', 'Soft limb'),
            CareOption('mittens', 'Mittens'),
          ],
        diet => const [
            CareOption('npo', 'Nil by mouth', 'NPO'),
            CareOption('sips', 'Sips only'),
            CareOption('clear', 'Clear fluids'),
            CareOption('full', 'Full fluids'),
            CareOption('soft', 'Soft diet'),
            CareOption('regular', 'Regular diet'),
          ],
        activity => const [
            CareOption('strictBedRest', 'Strict bed rest', 'Bed rest'),
            CareOption('bedRestToilet', 'Bed rest, up to the toilet'),
            CareOption('chair', 'Out of bed to chair'),
            CareOption('walkAssisted', 'Walk with assistance'),
            CareOption('walk', 'Walk as tolerated'),
          ],
        weightBearing => const [
            CareOption('nwb', 'Non-weight-bearing', 'NWB'),
            CareOption('ttwb', 'Toe-touch weight-bearing', 'TTWB'),
            CareOption('pwb', 'Partial weight-bearing', 'PWB'),
            CareOption('wbat', 'Weight-bearing as tolerated', 'WBAT'),
            CareOption('fwb', 'Full weight-bearing', 'FWB'),
          ],
        oxygen => const [
            CareOption('nasalCannula', 'Nasal cannula'),
            CareOption('faceMask', 'Face mask'),
            CareOption('nonRebreather', 'Non-rebreather mask'),
            CareOption('hfnc', 'High-flow nasal cannula', 'HFNC'),
            CareOption('cpap', 'CPAP'),
            CareOption('bipap', 'BiPAP'),
          ],
        device => const [
            CareOption('cCollar', 'Cervical collar', 'C-collar'),
            CareOption('pelvicBinder', 'Pelvic binder'),
            CareOption('abdominalBinder', 'Abdominal binder'),
            CareOption('splint', 'Splint or brace', 'Splint'),
            CareOption('traction', 'Traction'),
            CareOption('airMattress', 'Pressure-relieving mattress', 'Air mattress'),
            CareOption('ipc', 'Intermittent pneumatic compression', 'IPC'),
            CareOption('stockings', 'Compression stockings', 'Stockings'),
          ],
      };

  /// What may be added: a code status's limitations, the isolation types,
  /// a diet's therapeutic needs and texture.
  List<CareOption> get extras => switch (this) {
        codeStatus => const [
            CareOption('noIcu', 'No ICU transfer'),
            CareOption('noVasopressors', 'No vasopressors'),
            CareOption('noSurgery', 'No surgery'),
            CareOption('noDialysis', 'No dialysis'),
            CareOption('noTransfusion', 'No blood products'),
          ],
        isolation => const [
            CareOption('contact', 'Contact'),
            CareOption('droplet', 'Droplet'),
            CareOption('airborne', 'Airborne'),
            CareOption('protective', 'Protective (reverse)', 'Protective'),
          ],
        diet => const [
            CareOption('diabetic', 'Diabetic'),
            CareOption('renal', 'Renal'),
            CareOption('lowSalt', 'Low salt'),
            CareOption('highProtein', 'High protein, high calorie'),
            CareOption('lowResidue', 'Low residue'),
            CareOption('glutenFree', 'Gluten-free'),
            CareOption('pureed', 'Pureed'),
            CareOption('minced', 'Minced and moist'),
            CareOption('thickened', 'Thickened fluids'),
          ],
        _ => const [],
      };

  static const limbs = [
    CareOption('leftLeg', 'Left leg', 'L leg'),
    CareOption('rightLeg', 'Right leg', 'R leg'),
    CareOption('leftArm', 'Left arm', 'L arm'),
    CareOption('rightArm', 'Right arm', 'R arm'),
  ];
}

/// What a care order says, stored as its details.spec.
class CareSpec {
  final CareOrderKind kind;
  final String? choice;
  final List<String> extras;
  final String? limb;
  final String? site;

  /// From when a nil-by-mouth order runs, when it is not from now.
  final DateTime? from;

  /// When a restraint or a device is to be reviewed.
  final DateTime? reviewBy;
  final int? fluidRestrictionMl;
  final double? flowLpm;
  final int? fio2Percent;
  final int? spo2Low;
  final int? spo2High;

  const CareSpec(
    this.kind, {
    this.choice,
    this.extras = const [],
    this.limb,
    this.site,
    this.from,
    this.reviewBy,
    this.fluidRestrictionMl,
    this.flowLpm,
    this.fio2Percent,
    this.spo2Low,
    this.spo2High,
  });

  Map<String, dynamic> toMap() => {
        'choice': ?choice,
        if (extras.isNotEmpty) 'extras': extras,
        'limb': ?limb,
        if (site != null && site!.trim().isNotEmpty) 'site': site!.trim(),
        'from': ?AppDateTimeUtils.toUtcIso(from),
        'reviewBy': ?AppDateTimeUtils.toUtcIso(reviewBy),
        'fluidRestrictionMl': ?fluidRestrictionMl,
        'flowLpm': ?flowLpm,
        'fio2Percent': ?fio2Percent,
        'spo2Low': ?spo2Low,
        'spo2High': ?spo2High,
      };

  static CareSpec fromMap(CareOrderKind kind, Object? value) {
    final map = value is Map ? Map<String, dynamic>.from(value) : const <String, dynamic>{};
    return CareSpec(
      kind,
      choice: map['choice']?.toString(),
      extras: [for (final e in (map['extras'] as List?) ?? const []) e.toString()],
      limb: map['limb']?.toString(),
      site: map['site']?.toString(),
      from: AppDateTimeUtils.parseToLocal(map['from']),
      reviewBy: AppDateTimeUtils.parseToLocal(map['reviewBy']),
      fluidRestrictionMl: (map['fluidRestrictionMl'] as num?)?.toInt(),
      flowLpm: (map['flowLpm'] as num?)?.toDouble(),
      fio2Percent: (map['fio2Percent'] as num?)?.toInt(),
      spo2Low: (map['spo2Low'] as num?)?.toInt(),
      spo2High: (map['spo2High'] as num?)?.toInt(),
    );
  }

  CareOption? get _choice => CareOption.find(kind.choices, choice);
  List<CareOption> get _extras =>
      [for (final e in extras) ?CareOption.find(kind.extras, e)];
  CareOption? get _limb => CareOption.find(CareOrderKind.limbs, limb);

  /// What one order of this kind is in force for: a precaution per type,
  /// weight-bearing per limb, a device per device and site, the rest one
  /// per patient. A new order closes the open one with the same scope.
  String get scope => switch (kind) {
        CareOrderKind.precaution => choice ?? '',
        CareOrderKind.weightBearing => limb ?? '',
        CareOrderKind.device => '${choice ?? ''}|${(site ?? '').trim().toLowerCase()}',
        _ => '',
      };

  /// What the form still needs before the order can be placed.
  List<String> get missing => [
        if (kind.choices.isNotEmpty && _choice == null) 'Choose the ${kind.label.toLowerCase()}.',
        if (kind == CareOrderKind.isolation && _extras.isEmpty) 'Choose the type of isolation.',
        if (kind == CareOrderKind.weightBearing && _limb == null) 'Choose the limb.',
        if (kind == CareOrderKind.restraint && reviewBy == null)
          'A restraint is reviewed: say by when.',
        if (kind == CareOrderKind.oxygen &&
            (spo2Low == null || spo2High == null || spo2Low! >= spo2High!))
          'Give the target SpO2 range.',
      ];

  static final _when = DateFormat('d MMM HH:mm');

  static String _num(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  /// The order's title, as the Action Centre lists it.
  String get title {
    final choice = _choice;
    final extras = _extras.map((e) => e.label).toList();
    final review = reviewBy == null ? '' : ', review by ${_when.format(reviewBy!)}';
    switch (kind) {
      case CareOrderKind.codeStatus:
        final limits = extras.isEmpty ? '' : ' - ${extras.join(', ')}';
        return 'Code status: ${choice?.label ?? 'not stated'}$limits';
      case CareOrderKind.isolation:
        return extras.isEmpty ? 'Isolation' : '${extras.join(' + ')} isolation';
      case CareOrderKind.precaution:
        return choice?.label ?? 'Precautions';
      case CareOrderKind.restraint:
        return 'Restraint: ${choice?.label.toLowerCase() ?? 'type not stated'}$review';
      case CareOrderKind.diet:
        if (this.choice == 'npo') {
          return from == null ? 'Nil by mouth' : 'Nil by mouth from ${_when.format(from!)}';
        }
        final parts = [
          if (extras.isNotEmpty) extras.join(', ').toLowerCase(),
          if (fluidRestrictionMl != null) 'fluid restriction $fluidRestrictionMl mL/day',
        ];
        return '${choice?.label ?? 'Diet'}${parts.isEmpty ? '' : ' - ${parts.join('; ')}'}';
      case CareOrderKind.activity:
        return choice?.label ?? 'Activity';
      case CareOrderKind.weightBearing:
        return '${choice?.label ?? 'Weight-bearing'} - ${_limb?.label.toLowerCase() ?? 'limb not stated'}';
      case CareOrderKind.oxygen:
        final setting = [
          if (flowLpm != null) '${_num(flowLpm!)} L/min',
          if (fio2Percent != null) 'FiO2 $fio2Percent%',
        ];
        final target =
            spo2Low != null && spo2High != null ? ' - target SpO2 $spo2Low-$spo2High%' : '';
        return 'Oxygen by ${choice?.label.toLowerCase() ?? 'device not stated'}'
            '${setting.isEmpty ? '' : ', ${setting.join(', ')}'}$target';
      case CareOrderKind.device:
        final where = site == null || site!.trim().isEmpty ? '' : ' - ${site!.trim()}';
        return '${choice?.label ?? 'Device'}$where$review';
    }
  }

  /// The chip's words in the chart's header.
  String get headerLabel {
    final choice = _choice;
    switch (kind) {
      case CareOrderKind.codeStatus:
        return choice?.short ?? 'Code status';
      case CareOrderKind.isolation:
        final types = _extras.map((e) => e.short.toLowerCase()).join(' + ');
        return 'Isolation: $types';
      case CareOrderKind.weightBearing:
        return '${choice?.short ?? 'WB'} ${_limb?.short ?? ''}'.trim();
      case CareOrderKind.restraint:
        return 'Restrained';
      default:
        return choice?.short ?? kind.label;
    }
  }

  /// Whether the header shows it as a warning rather than a fact: any
  /// limit on resuscitation, nil by mouth, isolation, restraint, and
  /// suicide precautions.
  bool get isWarning => switch (kind) {
        CareOrderKind.codeStatus => choice != null && choice != 'full',
        CareOrderKind.diet => choice == 'npo',
        CareOrderKind.isolation || CareOrderKind.restraint => true,
        CareOrderKind.precaution => choice == 'suicide',
        _ => false,
      };
}

extension CareOrderOf on NursingInstructionActionOrder {
  /// This instruction's kind, or null when it is a plain instruction.
  CareOrderKind? get careKind => CareOrderKind.fromWire(kind);

  CareSpec? get careSpec {
    final k = careKind;
    return k == null ? null : CareSpec.fromMap(k, spec);
  }
}

/// A new care order, titled from what it says.
NursingInstructionActionOrder careOrder(
  CareSpec spec, {
  required String patientId,
  required String encounterId,
  String planId = '',
  String? requestedBy,
  String? requestedById,
  String? notes,
  String? frequency,
  ActionPriority priority = ActionPriority.routine,
  DateTime? now,
}) {
  final at = now ?? DateTime.now();
  return NursingInstructionActionOrder(
    id: '',
    patientId: patientId,
    encounterId: encounterId,
    planId: planId,
    requestedBy: requestedBy,
    requestedById: requestedById,
    createdAt: at,
    updatedAt: at,
    priority: priority,
    instruction: spec.title,
    notes: notes,
    frequency: frequency,
    kind: spec.kind.wire,
    spec: spec.toMap(),
    careScope: spec.scope,
  );
}

/// The care orders in force on an encounter: one per kind and scope, the
/// newest where two are - which the server allows only until it has closed
/// the older. A held order is not yet in force.
class CareInForce {
  final List<NursingInstructionActionOrder> orders;

  const CareInForce(this.orders);

  factory CareInForce.of(Iterable<ClinicalAction> actions) {
    final latest = <String, NursingInstructionActionOrder>{};
    for (final a in actions.whereType<NursingInstructionActionOrder>()) {
      final kind = a.careKind;
      if (kind == null || actionStanding(a).isClosed || a.isHeld) continue;
      final key = '${kind.wire}/${a.careScope ?? a.careSpec!.scope}';
      final other = latest[key];
      if (other == null || a.createdAt.isAfter(other.createdAt)) latest[key] = a;
    }
    // By kind, then as the kind lists them: limbs legs first, precautions
    // and devices in their own order.
    int rank(NursingInstructionActionOrder o) {
      final spec = o.careSpec!;
      final options = spec.kind == CareOrderKind.weightBearing ? CareOrderKind.limbs : spec.kind.choices;
      final wire = spec.kind == CareOrderKind.weightBearing ? spec.limb : spec.choice;
      final i = options.indexWhere((c) => c.wire == wire);
      return i < 0 ? options.length : i;
    }

    final orders = latest.values.toList()
      ..sort((a, b) {
        final byKind = a.careKind!.index.compareTo(b.careKind!.index);
        if (byKind != 0) return byKind;
        final byRank = rank(a).compareTo(rank(b));
        return byRank != 0 ? byRank : a.title.compareTo(b.title);
      });
    return CareInForce(orders);
  }

  /// The code status in force, or null when none has been ordered.
  NursingInstructionActionOrder? get codeStatus =>
      orders.where((o) => o.careKind == CareOrderKind.codeStatus).firstOrNull;

  List<NursingInstructionActionOrder> of(CareOrderKind kind) =>
      orders.where((o) => o.careKind == kind).toList();

  /// What the chart's header shows, code status first.
  List<NursingInstructionActionOrder> get inHeader =>
      orders.where((o) => o.careKind!.inHeader).toList();
}
