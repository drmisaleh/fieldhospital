import 'package:collection/collection.dart';

import 'clinical_service.dart';
import 'mci_incident.dart';
import 'patient.dart';

/// The hospital-wide list of patients whose identity is not yet confirmed,
/// wherever they came in: the ER, an MCI, a ward. Built from what the app
/// already holds (every patient, the working set of visits, the incidents).

/// The registry's views, one per question staff ask of it.
enum UnidentifiedView {
  notIdentified('Not identified'),
  possibleMatch('Possible match'),
  awaitingCheck('Awaiting check'),
  disputed('Disputed'),
  deceased('Deceased'),
  identified('Identified, 30 days');

  const UnidentifiedView(this.label);
  final String label;
}

enum UnidentifiedPlace {
  er('In the ER'),
  ward('On a ward'),
  noVisit('No open visit');

  const UnidentifiedPlace(this.label);
  final String label;
}

enum UnidentifiedAgeBand {
  child('Child, under 18'),
  adult('Adult, 18 to 64'),
  older('65 and over');

  const UnidentifiedAgeBand(this.label);
  final String label;

  bool holds(int age) => switch (this) {
        UnidentifiedAgeBand.child => age < 18,
        UnidentifiedAgeBand.adult => age >= 18 && age < 65,
        UnidentifiedAgeBand.older => age >= 65,
      };
}

enum UnidentifiedArrival {
  today('Today', Duration(days: 1)),
  week('Last 7 days', Duration(days: 7)),
  month('Last 30 days', Duration(days: 30));

  const UnidentifiedArrival(this.label, this.window);
  final String label;
  final Duration window;
}

/// One unknown (or lately identified) patient, with what the list shows.
class UnidentifiedRow {
  final Patient patient;

  /// The visit they are in now, if any: where they are.
  final ClinicalService? openVisit;

  /// The MCI they came in with, if any.
  final MciIncident? incident;

  /// A visit ended in death, or they were tagged black at triage.
  final bool deceased;

  /// When they were registered: for an unknown patient, their arrival.
  final DateTime arrivedAt;

  /// Paper or MCI tags on their visits, for search.
  final List<String> tags;

  const UnidentifiedRow({
    required this.patient,
    this.openVisit,
    this.incident,
    this.deceased = false,
    required this.arrivedAt,
    this.tags = const [],
  });

  PatientIdentityStatus get status =>
      patient.identityStatus ??
      (patient.isUnidentified ? PatientIdentityStatus.unidentified : PatientIdentityStatus.confirmed);

  UnidentifiedPlace get place => switch (openVisit?.type) {
        ServiceType.er => UnidentifiedPlace.er,
        ServiceType.admission => UnidentifiedPlace.ward,
        null => UnidentifiedPlace.noVisit,
        _ => UnidentifiedPlace.er,
      };

  bool inView(UnidentifiedView view) => switch (view) {
        UnidentifiedView.notIdentified => patient.isUnidentified && !deceased,
        UnidentifiedView.possibleMatch => status == PatientIdentityStatus.suspected,
        UnidentifiedView.awaitingCheck => status == PatientIdentityStatus.verificationPending,
        UnidentifiedView.disputed => status == PatientIdentityStatus.disputed,
        UnidentifiedView.deceased => patient.isUnidentified && deceased,
        UnidentifiedView.identified => !patient.isUnidentified,
      };

  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    if (patient.matchesSearch(q)) return true;
    if ((patient.unidentifiedLabel ?? '').toLowerCase().contains(q)) return true;
    return tags.any((t) => t.toLowerCase().contains(q));
  }
}

/// The filters on top of a view. Null means any.
class UnidentifiedQuery {
  final UnidentifiedView view;

  /// An incident's id, or [noIncident] for those who came in outside one.
  final String? incident;
  final UnidentifiedPlace? place;
  final Gender? sex;
  final UnidentifiedAgeBand? age;
  final UnidentifiedArrival? arrival;

  static const noIncident = '-';

  const UnidentifiedQuery({
    this.view = UnidentifiedView.notIdentified,
    this.incident,
    this.place,
    this.sex,
    this.age,
    this.arrival,
  });

  /// How many filters narrow the view.
  int get narrowing => [incident, place, sex, age, arrival].where((f) => f != null).length;
  bool get isNarrowed => narrowing > 0;

  UnidentifiedQuery get cleared => UnidentifiedQuery(view: view);

  UnidentifiedQuery copyWith({
    UnidentifiedView? view,
    String? incident,
    bool clearIncident = false,
    UnidentifiedPlace? place,
    bool clearPlace = false,
    Gender? sex,
    bool clearSex = false,
    UnidentifiedAgeBand? age,
    bool clearAge = false,
    UnidentifiedArrival? arrival,
    bool clearArrival = false,
  }) =>
      UnidentifiedQuery(
        view: view ?? this.view,
        incident: clearIncident ? null : (incident ?? this.incident),
        place: clearPlace ? null : (place ?? this.place),
        sex: clearSex ? null : (sex ?? this.sex),
        age: clearAge ? null : (age ?? this.age),
        arrival: clearArrival ? null : (arrival ?? this.arrival),
      );

  bool admits(UnidentifiedRow row, DateTime now) {
    if (!row.inView(view)) return false;
    if (incident == noIncident && row.incident != null) return false;
    if (incident != null && incident != noIncident && row.incident?.id != incident) return false;
    if (place != null && row.place != place) return false;
    if (sex != null && row.patient.gender != sex) return false;
    if (age != null && !age!.holds(row.patient.age)) return false;
    if (arrival != null && now.difference(row.arrivedAt) > arrival!.window) return false;
    return true;
  }
}

abstract final class UnidentifiedRegistry {
  /// How long an identified patient stays on the list, for whoever is still
  /// looking for them under their old alias.
  static const identifiedFor = Duration(days: 30);

  /// Everyone the registry is about, newest arrival first: open records not
  /// yet identified, and those identified in the last [identifiedFor].
  static List<UnidentifiedRow> rows({
    required Iterable<Patient> patients,
    required Iterable<ClinicalService> encounters,
    Iterable<MciIncident> incidents = const [],
    required DateTime now,
  }) {
    final visits = groupBy(encounters, (ClinicalService e) => e.patientId);
    final incidentsById = {for (final i in incidents) i.id: i};
    final rows = <UnidentifiedRow>[];
    for (final p in patients) {
      if (p.isMerged) continue;
      final lately = !p.isUnidentified &&
          p.identifiedAt != null &&
          now.difference(p.identifiedAt!) <= identifiedFor;
      if (!p.isUnidentified && !lately) continue;
      final mine = visits[p.id] ?? const <ClinicalService>[];
      final open = mine.where((e) => e.isOpen).sortedBy((e) => e.timestamp).lastOrNull;
      final incidentId = p.mciIncidentId ?? mine.map((e) => e.mciIncidentId).nonNulls.firstOrNull;
      rows.add(UnidentifiedRow(
        patient: p,
        openVisit: open,
        incident: incidentId == null ? null : incidentsById[incidentId],
        deceased: mine.any((e) =>
            e.disposition == EncounterDisposition.deceased || e.triageLevel == ErTriageLevel.deceased),
        arrivedAt: p.createdAt,
        tags: [for (final e in mine) if ((e.casualtyTag ?? '').trim().isNotEmpty) e.casualtyTag!.trim()],
      ));
    }
    rows.sort((a, b) => b.arrivedAt.compareTo(a.arrivedAt));
    return rows;
  }

  static Map<UnidentifiedView, int> counts(Iterable<UnidentifiedRow> rows) => {
        for (final v in UnidentifiedView.values) v: rows.where((r) => r.inView(v)).length,
      };
}
