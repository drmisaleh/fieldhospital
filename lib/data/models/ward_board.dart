import 'package:collection/collection.dart';

import '../../app/utils/app_datetime_utils.dart';
import 'clinical_action_models.dart';
import 'clinical_service.dart';
import 'clinical_value_interpretation.dart';
import 'diagnosis_model.dart';
import 'patient.dart';
import 'ward.dart';

// The inpatient board as pure rules over the visits the app holds - who is
// in a bed, who is expected, and what each ward and the hospital count -
// so the portal only draws it and the rules are tested directly.
//
// The board used to take every admission without a discharge as a patient
// in a bed: an admission opened in error, a no-show and an admission booked
// for next week all filled one. Its search fed the counts, so typing a name
// changed the occupancy and showed the other patients' beds as free; and
// the census counted inactive wards, ignored the service-line filter, and
// let "available" go below nothing.

/// What makes a ward patient need eyes now. The card used to take its
/// colour from the ER triage level, which an admission never has, so every
/// patient read green "Stable" whatever their vitals said.
enum WardAlert {
  /// Their latest vitals are past a critical limit.
  criticalVitals('Critical vitals'),

  /// A critical lab result nobody has signed off.
  criticalResult('Critical result');

  const WardAlert(this.label);
  final String label;
}

/// One ward's numbers, from the admissions in its beds.
class WardCount {
  final Ward ward;

  /// Admissions in the ward's beds.
  final int occupied;

  const WardCount({required this.ward, required this.occupied});

  int get capacity => ward.capacity;

  /// Beds free; never below nothing.
  int get available => capacity > occupied ? capacity - occupied : 0;

  /// Patients beyond the ward's beds.
  int get overCapacity => capacity > 0 && occupied > capacity ? occupied - capacity : 0;

  /// Of the beds, how full; 0 for a ward with none set up.
  double get occupancy => capacity > 0 ? occupied / capacity : 0;

  /// At or past the board's high-load mark.
  bool get isHighLoad => capacity > 0 && occupancy >= WardBoard.highLoad;
}

/// The hospital's numbers, over the wards on the board.
class WardCensus {
  final List<WardCount> wards;

  /// Admissions in a bed on none of the wards counted - no ward recorded,
  /// or one not on the board.
  final int unplaced;

  const WardCensus({required this.wards, required this.unplaced});

  int get capacity => wards.fold(0, (sum, w) => sum + w.capacity);
  int get occupied => wards.fold(0, (sum, w) => sum + w.occupied);
  int get available => wards.fold(0, (sum, w) => sum + w.available);
  int get overCapacity => wards.fold(0, (sum, w) => sum + w.overCapacity);
  int get highLoadWards => wards.where((w) => w.isHighLoad).length;
  double get occupancy => capacity > 0 ? occupied / capacity : 0;
}

class WardBoard {
  WardBoard._();

  /// A ward this full or more is shown as under high load.
  static const highLoad = 0.85;

  /// In a bed: an open admission the patient has arrived for. Not one
  /// closed, opened in error or missed, nor one booked for later.
  static bool inBed(ClinicalService e) =>
      e.type == ServiceType.admission && e.isOpen && e.isAdmissionScheduled != true;

  /// Booked and not yet arrived.
  static bool expected(ClinicalService e) =>
      e.type == ServiceType.admission && e.isOpen && e.isAdmissionScheduled == true;

  /// The wards the board shows: active ones, of [lineId] when the board is
  /// narrowed to a service line ('general' for wards of none).
  static List<Ward> wardsOnBoard(Iterable<Ward> wards, {String? lineId}) => [
        for (final w in wards)
          if (w.isActive &&
              (lineId == null || (w.serviceLineId ?? 'general') == lineId))
            w,
      ];

  /// The admissions in [ward]'s beds.
  static List<ClinicalService> inWard(Iterable<ClinicalService> encounters, Ward ward) =>
      [for (final e in encounters) if (inBed(e) && e.isOnWard(ward)) e];

  /// The admissions booked for [ward], soonest first.
  static List<ClinicalService> expectedOn(Iterable<ClinicalService> encounters, Ward ward) =>
      [for (final e in encounters) if (expected(e) && e.isOnWard(ward)) e]
        ..sort((a, b) => plannedFor(a).compareTo(plannedFor(b)));

  /// When a booked admission is planned to arrive: the date it was booked
  /// for, which a disposition keeps as the admission date.
  static DateTime plannedFor(ClinicalService e) => e.admissionDateTime ?? e.timestamp;

  static WardCensus census(Iterable<ClinicalService> encounters, Iterable<Ward> wards) {
    final inBeds = encounters.where(inBed).toList();
    final counts = [
      for (final w in wards) WardCount(ward: w, occupied: inBeds.where((e) => e.isOnWard(w)).length),
    ];
    final unplaced = inBeds.where((e) => !wards.any(e.isOnWard)).length;
    return WardCensus(wards: counts, unplaced: unplaced);
  }

  /// A bed as the database keeps it (normalise_bed, 20261224200000): a
  /// ward's beds are numbered 1 to its capacity, so "Bed 12", "#12" and
  /// "12" are bed 12; a trolley or corridor place is Overflow, which holds
  /// no bed. Anything else is returned as given, and refused on saving.
  static String? normaliseBed(String? bed) {
    final b = bed?.trim() ?? '';
    if (b.isEmpty) return null;
    if (const {'overflow', 'corridor', 'trolley'}.contains(b.toLowerCase())) return overflow;
    final digits = b.toLowerCase().replaceFirst(RegExp(r'^(bed|#)\s*#?\s*'), '');
    final n = int.tryParse(digits);
    return n != null && RegExp(r'^[0-9]+$').hasMatch(digits) ? '$n' : b;
  }

  /// The place for a patient when every bed is taken; it holds no bed.
  static const overflow = 'Overflow';

  /// The number of the bed [e] holds, or null for none, Overflow or a bed
  /// that is not a number.
  static int? bedOf(ClinicalService e) => int.tryParse(normaliseBed(e.bedNumber) ?? '');

  /// Each admission's latest vitals, in one pass over [vitals].
  static Map<String, VitalEntry> latestVitals(Iterable<VitalEntry> vitals) {
    final latest = <String, VitalEntry>{};
    for (final v in vitals) {
      final held = latest[v.encounterId];
      if (held == null || v.timestamp.isAfter(held.timestamp)) latest[v.encounterId] = v;
    }
    return latest;
  }

  /// What needs eyes on [e] now: critical latest vitals, and a critical lab
  /// result not yet signed off.
  static List<WardAlert> alertsFor(
    ClinicalService e, {
    VitalEntry? latestVitals,
    Iterable<LabActionOrder> labs = const [],
  }) =>
      [
        if (latestVitals != null && VitalCriticality.isCritical(latestVitals)) WardAlert.criticalVitals,
        if (labs.any((l) => l.encounterId == e.id && l.criticalResult && l.resultReview == null))
          WardAlert.criticalResult,
      ];

  /// The diagnosis a ward card names: the visit's primary one still in
  /// force, else its newest in force; null when none is. The card used to
  /// name a surgery's pre-op note or an OPD clinic's name, and "Under
  /// Evaluation" for everyone else.
  static DiagnosisModel? primaryDiagnosis(Iterable<DiagnosisModel> diagnoses) {
    final current = diagnoses
        .where((d) =>
            d.status == DiagnosisClinicalStatus.active || d.status == DiagnosisClinicalStatus.improving)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return current.firstWhereOrNull((d) => d.isPrimary) ?? current.firstOrNull;
  }

  /// Whether [e] answers the board's search: the patient's name, the ICRC
  /// ID, or the bed. The search narrows what is listed; it never changes
  /// what is counted.
  static bool matches(ClinicalService e, Patient? patient, String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return [patient?.name, e.icrcId, e.bedNumber]
        .any((s) => s != null && s.toLowerCase().contains(q));
  }
}

/// A patient moved between beds or wards (bed_moves, 20261224200001): by
/// Move bed, or by an internal transfer carried out from its order.
class BedMove {
  final String id;
  final String encounterId;
  final String? fromWardId;
  final String? fromBed;
  final String? toWardId;
  final String? toBed;
  final String? reason;
  final DateTime movedAt;
  final String movedByName;

  const BedMove({
    required this.id,
    required this.encounterId,
    this.fromWardId,
    this.fromBed,
    this.toWardId,
    this.toBed,
    this.reason,
    required this.movedAt,
    this.movedByName = 'Staff',
  });

  factory BedMove.fromMap(Map<String, dynamic> map, {String? docId}) => BedMove(
        id: docId ?? map['id'] as String,
        encounterId: map['encounterId'] as String,
        fromWardId: map['fromWardId'] as String?,
        fromBed: map['fromBed'] as String?,
        toWardId: map['toWardId'] as String?,
        toBed: map['toBed'] as String?,
        reason: map['reason'] as String?,
        movedAt: AppDateTimeUtils.parseToLocalRequired(map['movedAt']),
        movedByName: (map['movedByName'] as String?) ?? 'Staff',
      );
}
