import '../../app/utils/app_datetime_utils.dart';
import 'blood_unit.dart';

// The walking donor panel (docs/blood-bank-design.md §3.5). Fresh whole blood
// from a pre-screened on-call panel is the real supply in most deployments,
// so the panel is modelled rather than assumed away.
//
// Donor identity is personal data. The server reads blood_donors only with
// manage_blood_bank, and nothing joins a donor into anything a clinician sees
// at the bedside. Nothing here should widen that.

/// How long between whole blood donations. Mirrors blood_donation_interval().
const Duration bloodDonationInterval = Duration(days: 90);

class BloodDonor {
  final String id;
  final String name;
  final AboGroup abo;
  final RhD rh;
  final String? contact;

  /// A deferral with no [deferredUntil] is permanent; with one, it lapses on
  /// its own rather than needing anybody to remember.
  final bool isDeferred;
  final String? deferralReason;
  final DateTime? deferredUntil;
  final DateTime? lastDonatedAt;
  final String? notes;

  const BloodDonor({
    required this.id,
    required this.name,
    required this.abo,
    required this.rh,
    this.contact,
    this.isDeferred = false,
    this.deferralReason,
    this.deferredUntil,
    this.lastDonatedAt,
    this.notes,
  });

  String get groupLabel => '${abo.label}${rh.sign}';

  /// When they may give again, or null if they never have.
  DateTime? get nextEligibleAt => lastDonatedAt?.add(bloodDonationInterval);

  /// Whether the deferral is still in force at [now]. A dated one lapses.
  bool deferredAt(DateTime now) =>
      isDeferred && (deferredUntil == null || deferredUntil!.isAfter(now));

  /// Whether they can be called in. Derived, never stored: a flag saying
  /// "eligible" is wrong the moment a clock ticks past it.
  bool eligibleAt(DateTime now) =>
      !deferredAt(now) &&
      (nextEligibleAt == null || !nextEligibleAt!.isAfter(now));

  /// Why they cannot be called in, or null when they can.
  String? ineligibilityAt(DateTime now) {
    if (deferredAt(now)) {
      final reason = deferralReason ?? 'Deferred';
      return deferredUntil == null
          ? '$reason (permanent)'
          : '$reason until ${AppDateTimeUtils.toDateOnlyIsoRequired(deferredUntil!)}';
    }
    final next = nextEligibleAt;
    if (next != null && next.isAfter(now)) {
      return 'Gave recently; eligible from '
          '${AppDateTimeUtils.toDateOnlyIsoRequired(next)}';
    }
    return null;
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'abo': abo.name,
        'rh': rh.name,
        'contact': contact,
        'isDeferred': isDeferred,
        'deferralReason': deferralReason,
        'deferredUntil': AppDateTimeUtils.toUtcIso(deferredUntil),
        'lastDonatedAt': AppDateTimeUtils.toUtcIso(lastDonatedAt),
        'notes': notes,
      };

  factory BloodDonor.fromMap(Map<String, dynamic> map) => BloodDonor(
        // The eligibility view names the key donorId; the table names it id.
        id: map['id'] ?? map['donorId'] ?? '',
        name: map['name'] ?? '',
        abo: AboGroup.fromName(map['abo']),
        rh: RhD.fromName(map['rh']),
        contact: map['contact'],
        isDeferred: map['isDeferred'] ?? false,
        deferralReason: map['deferralReason'],
        deferredUntil: AppDateTimeUtils.parseToLocal(map['deferredUntil']),
        lastDonatedAt: AppDateTimeUtils.parseToLocal(map['lastDonatedAt']),
        notes: map['notes'],
      );
}

/// Who to call, for a group that is running short.
class DonorCallOut {
  DonorCallOut._();

  /// The donors who could give red cells to someone of [recipientAbo] and
  /// [recipientRh] right now.
  ///
  /// Only routinely compatible donors are offered - no overrides. An RhD
  /// positive unit to an RhD negative patient is a decision to make about
  /// blood already in the fridge, when there is nothing else and no time; it
  /// is not a reason to call somebody in, because if there is time to make a
  /// phone call there is time to call the right person.
  static List<BloodDonor> forRedCells(
    Iterable<BloodDonor> panel, {
    required AboGroup recipientAbo,
    required RhD recipientRh,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final matches = [
      for (final d in panel)
        if (d.eligibleAt(at) && _redCellsWork(d, recipientAbo, recipientRh)) d,
    ];
    // O negative last: a universal donor is worth keeping for the patient
    // whose group nobody knows yet.
    matches.sort((a, b) {
      final aUniversal = a.abo == AboGroup.o && a.rh == RhD.negative;
      final bUniversal = b.abo == AboGroup.o && b.rh == RhD.negative;
      if (aUniversal != bUniversal) return aUniversal ? 1 : -1;
      return a.name.compareTo(b.name);
    });
    return matches;
  }

  static bool _redCellsWork(
    BloodDonor donor,
    AboGroup recipientAbo,
    RhD recipientRh,
  ) {
    final aboOk = switch (recipientAbo) {
      AboGroup.o => donor.abo == AboGroup.o,
      AboGroup.a => donor.abo == AboGroup.a || donor.abo == AboGroup.o,
      AboGroup.b => donor.abo == AboGroup.b || donor.abo == AboGroup.o,
      AboGroup.ab => true,
    };
    // An RhD negative patient is called blood that cannot sensitise them,
    // whoever they are. Childbearing potential does not enter into it here,
    // because the answer is already the strict one.
    return aboOk && (recipientRh == RhD.positive || donor.rh == RhD.negative);
  }

  /// The eligible panel grouped by what they are, for a board showing how
  /// thin each group is.
  static Map<String, List<BloodDonor>> byGroup(
    Iterable<BloodDonor> panel, {
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final result = <String, List<BloodDonor>>{};
    for (final d in panel) {
      if (!d.eligibleAt(at)) continue;
      result.putIfAbsent(d.groupLabel, () => []).add(d);
    }
    for (final list in result.values) {
      list.sort((a, b) => a.name.compareTo(b.name));
    }
    return result;
  }
}
