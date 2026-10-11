import 'clinical_module.dart';
import 'clinical_service.dart';
import 'er_room.dart';
import 'outpatient_clinic.dart';
import 'patient.dart';
import 'service_line.dart';
import 'ward.dart';

// Where a patient should go first. Pure rules over the configured units and
// their live occupancy — no I/O, no UI — so registration, admission and the
// portals all route the same way and the rules can be tested directly.
//
// A service line (e.g. Maternity) is chosen for the patient, never inferred
// from gender alone: gender only decides which lines are offered. Once a
// line is chosen its own units come first, general units after, and units of
// other lines are not offered at all.

/// How a ward relates to the patient being admitted.
enum WardFit {
  /// A ward of the patient's own service line — or, for a patient on no
  /// line, a general ward.
  primary,

  /// Listed as an overflow of a primary ward, for when the primaries are
  /// full. A line patient admitted here becomes an outlier.
  overflow,

  /// Any other ward the patient may be admitted to.
  other,
}

class WardOption {
  final Ward ward;
  final WardFit fit;
  final int occupied;

  const WardOption({required this.ward, required this.fit, required this.occupied});

  bool get isFull => ward.capacity > 0 && occupied >= ward.capacity;
}

class CareUnitRouter {
  CareUnitRouter._();

  /// Active lines [patient] may join, those whose advisory age range fits
  /// first, then in display order.
  static List<ServiceLine> eligibleLines(Patient patient, Iterable<ServiceLine> lines) {
    final eligible = lines.where((l) => l.isActive && l.admits(patient.gender)).toList();
    eligible.sort((a, b) {
      final fit = (b.suggests(patient) ? 1 : 0) - (a.suggests(patient) ? 1 : 0);
      if (fit != 0) return fit;
      final order = a.sortOrder.compareTo(b.sortOrder);
      return order != 0 ? order : a.name.compareTo(b.name);
    });
    return eligible;
  }

  /// The line to suggest for a visit whose complaints bring [modules]: of
  /// [eligible] (eligibleLines, in its order), the one whose capabilities
  /// share the most with them; null when none shares any, and the desk
  /// picks. A blast wound brings Trauma, which a surgical line that lists
  /// it takes; it used to stay on no line, and so went to the first ward
  /// with a bed (the medical ward) at disposition.
  static ServiceLine? lineForModules(List<ServiceLine> eligible, Iterable<ClinicalModule> modules) {
    final wanted = modules.toSet();
    if (wanted.isEmpty) return null;
    ServiceLine? best;
    var bestShared = 0;
    for (final line in eligible) {
      final shared = line.capabilities.where(wanted.contains).length;
      if (shared > bestShared) {
        best = line;
        bestShared = shared;
      }
    }
    return best;
  }

  // --- ER rooms -------------------------------------------------------------

  /// Active rooms to offer for [serviceLineId]: the line's own rooms, then
  /// general ones, each in display order. Rooms of other lines are left out.
  static List<ErRoom> erRoomsFor(String? serviceLineId, Iterable<ErRoom> rooms) {
    int byOrder(ErRoom a, ErRoom b) {
      final order = a.sortOrder.compareTo(b.sortOrder);
      return order != 0 ? order : a.name.compareTo(b.name);
    }

    final active = rooms.where((r) => r.isActive);
    final own = serviceLineId == null
        ? <ErRoom>[]
        : (active.where((r) => r.serviceLineId == serviceLineId).toList()..sort(byOrder));
    final general = active.where((r) => r.serviceLineId == null).toList()..sort(byOrder);
    return [...own, ...general];
  }

  static bool isErRoomFull(ErRoom room, Map<String, int> occupancy) =>
      room.capacity > 0 && (occupancy[room.id] ?? 0) >= room.capacity;

  /// The room to pre-select at registration, or null when there are none.
  ///
  /// A line patient stays in the line's rooms while one has space; otherwise,
  /// and for a patient on no line, an open general room. Among the open rooms
  /// the one meant for [triage] comes first, then a room meant for no triage,
  /// then the room meant for the nearest triage - a Green patient goes to
  /// Yellow, never to Red because Red sorts first. When everything is full it
  /// still suggests the room that fits the triage best.
  static ErRoom? suggestErRoom({
    required String? serviceLineId,
    required ErTriageLevel? triage,
    required Iterable<ErRoom> rooms,
    required Map<String, int> occupancy,
  }) {
    final offered = erRoomsFor(serviceLineId, rooms);
    if (offered.isEmpty) return null;
    bool open(ErRoom r) => !isErRoomFull(r, occupancy);

    if (serviceLineId != null) {
      final pick = _bestForTriage(
        offered.where((r) => r.serviceLineId == serviceLineId && open(r)),
        triage,
      );
      if (pick != null) return pick;
    }
    return _bestForTriage(offered.where((r) => r.serviceLineId == null && open(r)), triage) ??
        _bestForTriage(offered, triage);
  }

  /// The room in [rooms] that best fits [triage], keeping display order
  /// between equals; null when there are none.
  static ErRoom? _bestForTriage(Iterable<ErRoom> rooms, ErTriageLevel? triage) {
    // Lower is better: the triage's own room, then a room for no triage, then
    // by distance in acuity, and between a room above and one below, the
    // more acute - a patient is safer over-triaged than under.
    int fit(ErRoom r) {
      final meant = r.defaultTriage;
      if (triage == null || meant == triage) return 0;
      if (meant == null) return 1;
      final distance = (meant.severityIndex - triage.severityIndex).abs();
      return 2 + distance * 2 + (meant.severityIndex < triage.severityIndex ? 1 : 0);
    }

    ErRoom? best;
    for (final r in rooms) {
      if (best == null || fit(r) < fit(best)) best = r;
    }
    return best;
  }

  // --- OPD clinics ----------------------------------------------------------

  /// Active clinics to offer for [serviceLineId]: the line's own, then
  /// general ones, each by name. Clinics of other lines are left out.
  static List<OutpatientClinic> clinicsFor(
    String? serviceLineId,
    Iterable<OutpatientClinic> clinics,
  ) {
    int byName(OutpatientClinic a, OutpatientClinic b) => a.name.compareTo(b.name);
    final active = clinics.where((c) => c.isActive);
    final own = serviceLineId == null
        ? <OutpatientClinic>[]
        : (active.where((c) => c.serviceLineId == serviceLineId).toList()..sort(byName));
    final general = active.where((c) => c.serviceLineId == null).toList()..sort(byName);
    return [...own, ...general];
  }

  /// The line's clinic to pre-select for a visit on [date]: one open that
  /// day, else the line's first. Null for a patient on no line — the general
  /// OPD stays the default there.
  static OutpatientClinic? suggestClinic(
    String? serviceLineId,
    Iterable<OutpatientClinic> clinics,
    DateTime date,
  ) {
    if (serviceLineId == null) return null;
    final own = clinicsFor(serviceLineId, clinics).where((c) => c.serviceLineId == serviceLineId);
    return _first(own, (c) => c.operatesOn(date)) ?? _first(own, (_) => true);
  }

  // --- Wards ----------------------------------------------------------------

  /// Every active ward a patient of [gender] may be admitted to, in the
  /// order to offer them: primary wards (open before full, then by name),
  /// their overflow wards in the configured order, then the rest by name.
  static List<WardOption> wardOptions({
    required Gender gender,
    required String? serviceLineId,
    required Iterable<Ward> wards,
    required Map<String, int> occupancy,
  }) {
    final eligible = wards.where((w) => w.isActive && w.admits(gender)).toList();
    WardOption option(Ward w, WardFit fit) =>
        WardOption(ward: w, fit: fit, occupied: occupancy[w.id] ?? 0);

    final primary = [
      for (final w in eligible)
        if (w.serviceLineId == serviceLineId) option(w, WardFit.primary),
    ]..sort((a, b) {
        if (a.isFull != b.isFull) return a.isFull ? 1 : -1;
        return a.ward.name.compareTo(b.ward.name);
      });

    final seen = {for (final o in primary) o.ward.id};
    final overflow = <WardOption>[];
    for (final p in primary) {
      for (final id in p.ward.overflowWardIds) {
        final w = _first(eligible, (w) => w.id == id);
        if (w != null && seen.add(w.id)) overflow.add(option(w, WardFit.overflow));
      }
    }

    final other = [
      for (final w in eligible)
        if (!seen.contains(w.id)) option(w, WardFit.other),
    ]..sort((a, b) => a.ward.name.compareTo(b.ward.name));

    return [...primary, ...overflow, ...other];
  }

  /// The ward to pre-select: the first with space among [options], which
  /// [wardOptions] already orders primary, overflow, other. Null when every
  /// ward is full.
  static WardOption? suggestWard(List<WardOption> options) => _first(options, (o) => !o.isFull);

  // --- Occupancy --------------------------------------------------------------

  /// Patients currently in each ER room: open ER visits by room id.
  static Map<String, int> erRoomOccupancy(Iterable<ClinicalService> encounters) {
    final counts = <String, int>{};
    for (final e in encounters) {
      final room = e.erRoomId;
      // Open visits only: one closed as opened in error has no discharge
      // but has left the room.
      if (e.type != ServiceType.er || !e.isOpen || room == null) continue;
      counts.update(room, (n) => n + 1, ifAbsent: () => 1);
    }
    return counts;
  }

  /// Beds taken on each ward: open admissions by ward id.
  static Map<String, int> wardOccupancy(
    Iterable<ClinicalService> encounters,
    Iterable<Ward> wards,
  ) {
    final wardList = wards.toList();
    final counts = <String, int>{};
    for (final e in encounters) {
      // In a bed: not one booked for later (WardBoard.inBed).
      if (e.type != ServiceType.admission || !e.isOpen || e.isAdmissionScheduled == true) continue;
      final ward = _first(wardList, e.isOnWard);
      if (ward != null) counts.update(ward.id, (n) => n + 1, ifAbsent: () => 1);
    }
    return counts;
  }

  static T? _first<T>(Iterable<T> items, bool Function(T) test) {
    for (final item in items) {
      if (test(item)) return item;
    }
    return null;
  }
}
