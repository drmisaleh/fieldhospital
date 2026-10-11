import 'clinical_service.dart';
import 'patient.dart';

/// A single casualty row on the emergency board.
class CasualtyRow {
  final ClinicalService encounter;
  final Patient? patient;
  final Duration waiting;

  const CasualtyRow({
    required this.encounter,
    required this.patient,
    required this.waiting,
  });

  /// Display tag: casualty tag if assigned, otherwise Visit ID, or fallback to encounter ID.
  String get tag {
    final casualtyTag = encounter.casualtyTag;
    if (casualtyTag != null && casualtyTag.trim().isNotEmpty) {
      return casualtyTag.trim();
    }
    final visitId = encounter.visitId;
    if (visitId != null && visitId.trim().isNotEmpty) {
      return visitId.trim();
    }
    return encounter.id.substring(0, encounter.id.length.clamp(0, 8));
  }

  /// Patient name or unknown placeholder.
  String get displayName {
    final name = patient?.name.trim();
    if (name != null && name.isNotEmpty) {
      return name;
    }
    return 'Unknown Casualty';
  }

  /// Acuity triage level.
  ErTriageLevel? get level => encounter.triageLevel;
}

/// Pure domain comparator and order calculator for casualties during emergency and surge flow.
class CasualtyBoard {
  CasualtyBoard._();

  /// Triage sort rank:
  /// - null (untriaged) -> 0 (highest clinical priority: unassessed)
  /// - immediate (RED) -> 1
  /// - expectant (BLUE) -> 2
  /// - urgent (YELLOW) -> 3
  /// - nonUrgent (GREEN) -> 4
  /// - deceased (BLACK) -> 5
  static int rank(ErTriageLevel? level) {
    if (level == null) return 0;
    switch (level) {
      case ErTriageLevel.immediate:
        return 1;
      case ErTriageLevel.expectant:
        return 2;
      case ErTriageLevel.urgent:
        return 3;
      case ErTriageLevel.nonUrgent:
        return 4;
      case ErTriageLevel.deceased:
        return 5;
    }
  }

  /// Compare two casualty rows for stable board presentation.
  /// 1. Triage acuity rank ascending.
  /// 2. Tiebreak 1: arrival timestamp ascending (longest waiting first).
  /// 3. Tiebreak 2: encounter id ascending (deterministic total ordering against CDC reshuffling).
  static int compare(CasualtyRow a, CasualtyRow b) {
    final rankA = rank(a.level);
    final rankB = rank(b.level);
    if (rankA != rankB) {
      return rankA.compareTo(rankB);
    }

    final timeCompare = a.encounter.timestamp.compareTo(b.encounter.timestamp);
    if (timeCompare != 0) {
      return timeCompare;
    }

    return a.encounter.id.compareTo(b.encounter.id);
  }

  /// Produce an acuity-ordered list of casualty rows from raw encounters.
  /// [now] can be injected for deterministic test assertions.
  static List<CasualtyRow> order(
    Iterable<ClinicalService> encounters, {
    required Map<String, Patient> patientsById,
    DateTime? now,
    bool includeCleared = false,
    bool includeDeceased = false,
  }) {
    final effectiveNow = now ?? DateTime.now();
    final rows = <CasualtyRow>[];

    for (final encounter in encounters) {
      // Filter out discharged / cleared patients unless requested
      if (!includeCleared && encounter.dischargeDateTime != null) {
        continue;
      }

      final level = encounter.triageLevel;
      // Filter out deceased patients unless requested
      if (!includeDeceased && level == ErTriageLevel.deceased) {
        continue;
      }

      final patient = patientsById[encounter.patientId];
      final waiting = effectiveNow.difference(encounter.timestamp);

      rows.add(CasualtyRow(
        encounter: encounter,
        patient: patient,
        waiting: waiting.isNegative ? Duration.zero : waiting,
      ));
    }

    rows.sort(compare);
    return rows;
  }

  /// Acuity counts for a set of encounters (active or total).
  static Map<ErTriageLevel?, int> counts(Iterable<ClinicalService> encounters) {
    final result = <ErTriageLevel?, int>{
      null: 0,
      ErTriageLevel.immediate: 0,
      ErTriageLevel.expectant: 0,
      ErTriageLevel.urgent: 0,
      ErTriageLevel.nonUrgent: 0,
      ErTriageLevel.deceased: 0,
    };

    for (final encounter in encounters) {
      final level = encounter.triageLevel;
      result[level] = (result[level] ?? 0) + 1;
    }

    return result;
  }
}
