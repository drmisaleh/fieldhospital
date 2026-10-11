import '../../app/utils/app_datetime_utils.dart';
import 'blood_unit.dart';
import 'fluid_therapy.dart';

// ABO/RhD compatibility (docs/blood-bank-design.md §3.3) and the two-sample
// rule (§4.2).
//
// The server decides: check_blood_compatibility() runs inside the transaction
// that reserves or issues a unit, and nothing here can overrule it. This is
// the preview, so the blood bank sees the answer while choosing a unit rather
// than after asking for one. The rules are stated in both places for that
// reason, and blood_compatibility_test.dart pins the properties that define
// them - most importantly that plasma is the exact inverse of red cells.

/// What the check decided.
class CompatibilityDecision {
  final bool allowed;

  /// Allowed, but someone must record why. Never a silent pass.
  final bool requiresOverride;
  final String? reason;

  const CompatibilityDecision({
    required this.allowed,
    this.requiresOverride = false,
    this.reason,
  });

  static const CompatibilityDecision compatible =
      CompatibilityDecision(allowed: true);

  /// Safe to give without anyone signing anything.
  bool get isRoutine => allowed && !requiresOverride;
}

/// A blood group as people write it: "A+", "O neg", "AB, Rh -ve", "B−".
///
/// The laboratory's result field is free text with presets beside it, so a
/// grouping arrives in several spellings. [parse] reads the ones that say
/// both halves unambiguously and refuses the rest - an ABO group with no RhD
/// is not a determination record_blood_group can hold.
class ReportedBloodGroup {
  ReportedBloodGroup._();

  static final _abo = RegExp(r'^(AB|A|B|O)(?![A-Z])');

  static ({AboGroup abo, RhD rh})? parse(String text) {
    final t = text.toUpperCase().replaceAll('−', '-').trim();
    final match = _abo.firstMatch(t);
    if (match == null) return null;
    final abo = AboGroup.values.firstWhere((g) => g.label == match.group(1));
    final rest = t.substring(match.end);
    final positive = rest.contains('+') || rest.contains('POS');
    final negative = rest.contains('-') || rest.contains('NEG');
    if (positive == negative) return null;
    return (abo: abo, rh: positive ? RhD.positive : RhD.negative);
  }

  /// "A+" or "O-": the spelling of the presets, and of what the server
  /// writes on the patient record.
  static String label(AboGroup abo, RhD rh) =>
      '${abo.label}${rh == RhD.positive ? '+' : '-'}';
}

/// One ABO/RhD determination, from one specimen.
class BloodGroupResult {
  final String id;
  final String patientId;
  final AboGroup abo;
  final RhD rh;
  final bool antibodyScreenPositive;
  final String? antibodySpecificity;

  /// The tube this came from. Two determinations from one tube are one
  /// determination: the point of the rule is a second, independent draw.
  final String specimenId;
  final DateTime determinedAt;
  final String determinedBy;

  /// Set when the patient's group was changed to one this disagrees with
  /// (change_patient_blood_group): the tube is taken not to be this
  /// patient's, and the two-sample rule no longer counts it.
  final DateTime? voidedAt;
  final String? voidedByName;
  final String? voidReason;

  bool get isVoided => voidedAt != null;

  /// The group as the patient record spells it ("O-", with a hyphen), which
  /// is what change_patient_blood_group takes. [groupLabel] is for reading.
  String get recordLabel => ReportedBloodGroup.label(abo, rh);

  const BloodGroupResult({
    required this.id,
    required this.patientId,
    required this.abo,
    required this.rh,
    required this.specimenId,
    required this.determinedAt,
    this.determinedBy = 'Laboratory',
    this.antibodyScreenPositive = false,
    this.antibodySpecificity,
    this.voidedAt,
    this.voidedByName,
    this.voidReason,
  });

  String get groupLabel => '${abo.label}${rh.sign}';

  Map<String, dynamic> toMap() => {
        'id': id,
        'patientId': patientId,
        'abo': abo.name,
        'rh': rh.name,
        'antibodyScreenPositive': antibodyScreenPositive,
        'antibodySpecificity': antibodySpecificity,
        'specimenId': specimenId,
        'determinedAt': AppDateTimeUtils.toUtcIsoRequired(determinedAt),
        'determinedBy': determinedBy,
        'voidedAt': AppDateTimeUtils.toUtcIso(voidedAt),
        'voidedByName': voidedByName,
        'voidReason': voidReason,
      };

  factory BloodGroupResult.fromMap(Map<String, dynamic> map) =>
      BloodGroupResult(
        id: map['id'] ?? '',
        patientId: map['patientId'] ?? '',
        abo: AboGroup.fromName(map['abo']),
        rh: RhD.fromName(map['rh']),
        antibodyScreenPositive: map['antibodyScreenPositive'] ?? false,
        antibodySpecificity: map['antibodySpecificity'],
        specimenId: map['specimenId'] ?? '',
        determinedAt:
            AppDateTimeUtils.parseToLocalRequired(map['determinedAt']),
        determinedBy: map['determinedBy'] ?? 'Laboratory',
        voidedAt: AppDateTimeUtils.parseToLocal(map['voidedAt']),
        voidedByName: map['voidedByName'],
        voidReason: map['voidReason'],
      );
}

/// A change to a patient's blood group, made with a reason
/// (change_patient_blood_group).
class BloodGroupChange {
  final String id;
  final String? fromGroup;

  /// Null when the group was cleared.
  final String? toGroup;
  final String reason;

  /// Groupings that disagreed with [toGroup], voided by this change.
  final int voidedDeterminations;
  final String changedByName;
  final DateTime changedAt;

  const BloodGroupChange({
    required this.id,
    required this.reason,
    required this.changedByName,
    required this.changedAt,
    this.fromGroup,
    this.toGroup,
    this.voidedDeterminations = 0,
  });

  factory BloodGroupChange.fromMap(Map<String, dynamic> map) => BloodGroupChange(
        id: map['id'] ?? '',
        fromGroup: map['fromGroup'],
        toGroup: map['toGroup'],
        reason: map['reason'] ?? '',
        voidedDeterminations: (map['voidedDeterminations'] as num?)?.toInt() ?? 0,
        changedByName: map['changedByName'] ?? '',
        changedAt: AppDateTimeUtils.parseToLocalRequired(map['changedAt']),
      );
}

/// Everything behind one patient's blood group: every grouping, voided ones
/// included, and every change made with a reason. Newest first.
class PatientBloodGroupRecord {
  final List<BloodGroupResult> determinations;
  final List<BloodGroupChange> changes;

  const PatientBloodGroupRecord({
    this.determinations = const [],
    this.changes = const [],
  });

  List<BloodGroupResult> get standing =>
      [for (final d in determinations) if (!d.isVoided) d];

  /// The groups a change may name: those a standing grouping found.
  List<String> get groupsFound => {for (final d in standing) d.recordLabel}.toList();
}

/// A patient's group as the blood bank may rely on it.
class ConfirmedGroup {
  final AboGroup abo;
  final RhD rh;
  final int determinations;
  final bool antibodyScreenPositive;

  const ConfirmedGroup({
    required this.abo,
    required this.rh,
    required this.determinations,
    this.antibodyScreenPositive = false,
  });

  String get groupLabel => '${abo.label}${rh.sign}';
}

class BloodCompatibility {
  BloodCompatibility._();

  /// How many agreeing determinations, from separate specimens, before a
  /// patient's group may be relied on.
  static const int requiredDeterminations = 2;

  /// The upper age the blood bank treats as childbearing potential. Mirrors
  /// patient_childbearing_potential().
  static const int childbearingUpperAge = 50;

  /// [results] reduced to a group the blood bank may rely on, or null.
  ///
  /// Null is the safe answer and is returned in three cases: too few
  /// determinations, determinations from too few distinct specimens, and any
  /// disagreement at all. One dissenting result means a tube is mislabelled,
  /// and until that is resolved the patient has no group - not a majority
  /// verdict.
  static ConfirmedGroup? confirm(Iterable<BloodGroupResult> results) {
    final list = results.toList();
    if (list.length < requiredDeterminations) return null;
    final specimens = <String>{
      for (final r in list) r.specimenId.trim().toLowerCase(),
    };
    if (specimens.length < requiredDeterminations) return null;
    final first = list.first;
    for (final r in list) {
      if (r.abo != first.abo || r.rh != first.rh) return null;
    }
    return ConfirmedGroup(
      abo: first.abo,
      rh: first.rh,
      determinations: list.length,
      antibodyScreenPositive: list.any((r) => r.antibodyScreenPositive),
    );
  }

  /// Whether a recipient of [abo] may receive red cells of [donor]: the
  /// donor's cells must carry no antigen the recipient has an antibody to. O
  /// gives to everyone; AB receives from everyone.
  static bool redCellsAllowed(AboGroup recipient, AboGroup donor) =>
      switch (recipient) {
        AboGroup.o => donor == AboGroup.o,
        AboGroup.a => donor == AboGroup.a || donor == AboGroup.o,
        AboGroup.b => donor == AboGroup.b || donor == AboGroup.o,
        AboGroup.ab => true,
      };

  /// The inverse: plasma carries the antibodies, so AB gives to everyone and
  /// O receives from everyone. Inverting this is the classic 03:00 error.
  static bool plasmaAllowed(AboGroup recipient, AboGroup donor) =>
      redCellsAllowed(donor, recipient);

  /// Whether [component] carries enough red cells for RhD to matter.
  static bool isCellular(BloodComponent component) => component.isCellular;

  /// Whether a unit may be given, and whether someone must record why.
  ///
  /// [recipientChildbearing] turns the RhD rule from a warning into a
  /// refusal: sensitising a woman who may yet be pregnant is haemolytic
  /// disease in a future newborn, not an inconvenience.
  static CompatibilityDecision check({
    required BloodComponent component,
    required AboGroup recipientAbo,
    required RhD recipientRh,
    required AboGroup donorAbo,
    required RhD donorRh,
    bool recipientChildbearing = false,
  }) {
    // ABO first, then RhD, in that order and never short-circuiting past the
    // second: check_blood_compatibility() does the same, and a platelet unit
    // that is merely not ABO-identical must still face the RhD rule.
    final bool aboAllowed;
    var aboNeedsReason = false;
    String? aboReason;

    if (component == BloodComponent.platelets) {
      // Any group may be given - the red cell content is small and a falling
      // platelet count will not wait - but not ABO-identical needs a reason.
      aboAllowed = true;
      aboNeedsReason = recipientAbo != donorAbo;
      if (aboNeedsReason) {
        aboReason = 'Not ABO-identical; record the reason.';
      }
    } else {
      aboAllowed = component.isFrozen
          ? plasmaAllowed(recipientAbo, donorAbo)
          : redCellsAllowed(recipientAbo, donorAbo);
    }

    if (!aboAllowed) {
      return CompatibilityDecision(
        allowed: false,
        reason: 'ABO incompatible: ${donorAbo.label} '
            '${component.displayName} cannot be given to '
            '${recipientAbo.label}.',
      );
    }

    if (isCellular(component) &&
        recipientRh == RhD.negative &&
        donorRh == RhD.positive) {
      if (recipientChildbearing) {
        return const CompatibilityDecision(
          allowed: false,
          reason: 'RhD positive cannot be given to an RhD negative patient '
              'of childbearing potential.',
        );
      }
      return const CompatibilityDecision(
        allowed: true,
        requiresOverride: true,
        reason: 'RhD positive to an RhD negative patient: record the reason.',
      );
    }

    return CompatibilityDecision(
      allowed: true,
      requiresOverride: aboNeedsReason,
      reason: aboReason,
    );
  }

  /// The units among [units] that may be given to this recipient, soonest
  /// use-by first: what the blood bank should reach for, and in what order.
  /// Units needing an override are included but flagged by [check].
  static List<BloodUnit> selectableFor({
    required Iterable<BloodUnit> units,
    required ConfirmedGroup recipient,
    required BloodComponent component,
    bool recipientChildbearing = false,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final matches = [
      for (final u in units)
        if (u.status == BloodUnitStatus.available &&
            !u.expiredAt(at) &&
            u.component == component &&
            check(
              component: component,
              recipientAbo: recipient.abo,
              recipientRh: recipient.rh,
              donorAbo: u.abo,
              donorRh: u.rh,
              recipientChildbearing: recipientChildbearing,
            ).allowed)
          u,
    ];
    matches.sort((a, b) => a.useBy.compareTo(b.useBy));
    return matches;
  }
}

/// How long a crossmatch specimen stays valid. Mirrors
/// blood_specimen_validity(). A patient transfused or pregnant within three
/// months can form new antibodies quickly, and in a field hospital that is
/// most of them, so the short window is the default rather than the
/// exception.
const Duration bloodSpecimenValidity = Duration(hours: 72);

/// How long an issued unit may be out of controlled storage before it can no
/// longer go back on the shelf. Mirrors blood_issue_window().
const Duration bloodIssueWindow = Duration(minutes: 30);

/// One unit tested against one patient's specimen.
class BloodCrossmatch {
  final String id;
  final String bloodUnitId;
  final String patientId;
  final String specimenId;
  final DateTime specimenCollectedAt;
  final bool compatible;
  final String? method;
  final DateTime performedAt;
  final String performedBy;

  const BloodCrossmatch({
    required this.id,
    required this.bloodUnitId,
    required this.patientId,
    required this.specimenId,
    required this.specimenCollectedAt,
    required this.compatible,
    required this.performedAt,
    this.method,
    this.performedBy = 'Laboratory',
  });

  /// When the specimen stops being usable.
  DateTime get specimenValidUntil =>
      specimenCollectedAt.add(bloodSpecimenValidity);

  bool specimenValidAt(DateTime now) => now.isBefore(specimenValidUntil);

  Map<String, dynamic> toMap() => {
        'id': id,
        'bloodUnitId': bloodUnitId,
        'patientId': patientId,
        'specimenId': specimenId,
        'specimenCollectedAt':
            AppDateTimeUtils.toUtcIsoRequired(specimenCollectedAt),
        'compatible': compatible,
        'method': method,
        'performedAt': AppDateTimeUtils.toUtcIsoRequired(performedAt),
        'performedBy': performedBy,
      };

  factory BloodCrossmatch.fromMap(Map<String, dynamic> map) => BloodCrossmatch(
        id: map['id'] ?? '',
        bloodUnitId: map['bloodUnitId'] ?? '',
        patientId: map['patientId'] ?? '',
        specimenId: map['specimenId'] ?? '',
        specimenCollectedAt:
            AppDateTimeUtils.parseToLocalRequired(map['specimenCollectedAt']),
        compatible: map['compatible'] ?? false,
        method: map['method'],
        performedAt: AppDateTimeUtils.parseToLocalRequired(map['performedAt']),
        performedBy: map['performedBy'] ?? 'Laboratory',
      );
}

/// What a patient without a confirmed group may still be given: the universal
/// options, and nothing else. Mirrors the branch in issue_blood_unit().
///
/// This is the two-sample rule doing its work rather than being waived - an
/// ungrouped patient is not stuck, but they only get blood that cannot be the
/// wrong group.
bool isUniversalFor(BloodComponent component, AboGroup abo, RhD rh) =>
    switch (component) {
      BloodComponent.prbc ||
      BloodComponent.wholeBlood =>
        abo == AboGroup.o && rh == RhD.negative,
      BloodComponent.ffp || BloodComponent.cryoprecipitate => abo == AboGroup.ab,
      // Platelets take any group, so there is no universal option to fall back
      // on; an ungrouped patient needs a group before they get platelets.
      BloodComponent.platelets => false,
    };
