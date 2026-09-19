import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/casualty_board.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';

// The ER list was previously unsorted, causing CDC updates to reshuffle rows
// and allowing RED casualties to render beneath GREEN ones.
//
// CasualtyBoard provides a pure, deterministic priority comparator:
// untriaged (null) -> immediate (RED) -> expectant (BLUE) -> urgent (YELLOW) -> nonUrgent (GREEN) -> deceased (BLACK)
// with longest wait first, and encounter.id as the deterministic tiebreaker.

void main() {
  final now = DateTime(2026, 9, 19, 10, 0, 0);

  Patient makePatient(String id, String name) {
    return Patient(
      id: id,
      name: name,
      dateOfBirth: DateTime(1990, 1, 1),
      gender: Gender.male,
      phoneNumbers: const ['123456'],
      nationalId: 'NAT-$id',
      createdAt: now,
      updatedAt: now,
    );
  }

  ClinicalService makeEncounter({
    required String id,
    required String patientId,
    required DateTime timestamp,
    ErTriageLevel? triageLevel,
    DateTime? dischargeDateTime,
    String? casualtyTag,
    String? icrcId,
  }) {
    return ClinicalService(
      id: id,
      patientId: patientId,
      type: ServiceType.er,
      timestamp: timestamp,
      triageLevel: triageLevel,
      dischargeDateTime: dischargeDateTime,
      casualtyTag: casualtyTag,
      icrcId: icrcId,
    );
  }

  group('CasualtyBoard acuity sorting and invariants', () {
    test('an untriaged casualty sorts above a red one', () {
      final untriaged = makeEncounter(
        id: 'enc-1',
        patientId: 'p-1',
        timestamp: now.subtract(const Duration(minutes: 5)),
        triageLevel: null,
      );
      final red = makeEncounter(
        id: 'enc-2',
        patientId: 'p-2',
        timestamp: now.subtract(const Duration(minutes: 10)),
        triageLevel: ErTriageLevel.immediate,
      );

      final rowUntriaged = CasualtyRow(
        encounter: untriaged,
        patient: makePatient('p-1', 'Unknown'),
        waiting: const Duration(minutes: 5),
      );
      final rowRed = CasualtyRow(
        encounter: red,
        patient: makePatient('p-2', 'Patient Red'),
        waiting: const Duration(minutes: 10),
      );

      expect(CasualtyBoard.compare(rowUntriaged, rowRed), lessThan(0));
    });

    test('expectant sorts directly below red, not under green', () {
      expect(CasualtyBoard.rank(null), equals(0));
      expect(CasualtyBoard.rank(ErTriageLevel.immediate), equals(1));
      expect(CasualtyBoard.rank(ErTriageLevel.expectant), equals(2));
      expect(CasualtyBoard.rank(ErTriageLevel.urgent), equals(3));
      expect(CasualtyBoard.rank(ErTriageLevel.nonUrgent), equals(4));
      expect(CasualtyBoard.rank(ErTriageLevel.deceased), equals(5));

      final red = CasualtyRow(
        encounter: makeEncounter(id: '1', patientId: 'p1', timestamp: now, triageLevel: ErTriageLevel.immediate),
        patient: null,
        waiting: Duration.zero,
      );
      final blue = CasualtyRow(
        encounter: makeEncounter(id: '2', patientId: 'p2', timestamp: now, triageLevel: ErTriageLevel.expectant),
        patient: null,
        waiting: Duration.zero,
      );
      final yellow = CasualtyRow(
        encounter: makeEncounter(id: '3', patientId: 'p3', timestamp: now, triageLevel: ErTriageLevel.urgent),
        patient: null,
        waiting: Duration.zero,
      );
      final green = CasualtyRow(
        encounter: makeEncounter(id: '4', patientId: 'p4', timestamp: now, triageLevel: ErTriageLevel.nonUrgent),
        patient: null,
        waiting: Duration.zero,
      );

      expect(CasualtyBoard.compare(red, blue), lessThan(0));
      expect(CasualtyBoard.compare(blue, yellow), lessThan(0));
      expect(CasualtyBoard.compare(yellow, green), lessThan(0));
    });

    test('within a colour the longest wait is first', () {
      final waitLonger = makeEncounter(
        id: 'enc-a',
        patientId: 'p-a',
        timestamp: now.subtract(const Duration(minutes: 30)),
        triageLevel: ErTriageLevel.urgent,
      );
      final waitShorter = makeEncounter(
        id: 'enc-b',
        patientId: 'p-b',
        timestamp: now.subtract(const Duration(minutes: 5)),
        triageLevel: ErTriageLevel.urgent,
      );

      final rowLonger = CasualtyRow(
        encounter: waitLonger,
        patient: null,
        waiting: const Duration(minutes: 30),
      );
      final rowShorter = CasualtyRow(
        encounter: waitShorter,
        patient: null,
        waiting: const Duration(minutes: 5),
      );

      // Longest wait arrives earlier, so timestamp is smaller -> sorts first
      expect(CasualtyBoard.compare(rowLonger, rowShorter), lessThan(0));
    });

    test('two casualties registered in the same second keep a stable order', () {
      final arrivalTime = now.subtract(const Duration(minutes: 15));
      final enc1 = makeEncounter(
        id: 'enc-001',
        patientId: 'p-1',
        timestamp: arrivalTime,
        triageLevel: ErTriageLevel.immediate,
      );
      final enc2 = makeEncounter(
        id: 'enc-002',
        patientId: 'p-2',
        timestamp: arrivalTime,
        triageLevel: ErTriageLevel.immediate,
      );

      final row1 = CasualtyRow(encounter: enc1, patient: null, waiting: const Duration(minutes: 15));
      final row2 = CasualtyRow(encounter: enc2, patient: null, waiting: const Duration(minutes: 15));

      expect(CasualtyBoard.compare(row1, row2), lessThan(0));
      expect(CasualtyBoard.compare(row2, row1), greaterThan(0));
    });

    test('a discharged casualty leaves the board by default', () {
      final active = makeEncounter(
        id: 'active',
        patientId: 'p1',
        timestamp: now.subtract(const Duration(minutes: 10)),
        triageLevel: ErTriageLevel.urgent,
      );
      final discharged = makeEncounter(
        id: 'discharged',
        patientId: 'p2',
        timestamp: now.subtract(const Duration(minutes: 20)),
        triageLevel: ErTriageLevel.urgent,
        dischargeDateTime: now.subtract(const Duration(minutes: 5)),
      );

      final patients = {'p1': makePatient('p1', 'Active'), 'p2': makePatient('p2', 'Discharged')};

      final ordered = CasualtyBoard.order(
        [active, discharged],
        patientsById: patients,
        now: now,
      );

      expect(ordered, hasLength(1));
      expect(ordered.first.encounter.id, equals('active'));
    });

    test('deceased casualties are excluded by default, but included when requested', () {
      final alive = makeEncounter(
        id: 'alive',
        patientId: 'p1',
        timestamp: now.subtract(const Duration(minutes: 10)),
        triageLevel: ErTriageLevel.immediate,
      );
      final deceased = makeEncounter(
        id: 'deceased',
        patientId: 'p2',
        timestamp: now.subtract(const Duration(minutes: 15)),
        triageLevel: ErTriageLevel.deceased,
      );

      final patients = {'p1': makePatient('p1', 'Alive'), 'p2': makePatient('p2', 'Deceased')};

      final normalBoard = CasualtyBoard.order([alive, deceased], patientsById: patients, now: now);
      expect(normalBoard, hasLength(1));
      expect(normalBoard.first.encounter.id, equals('alive'));

      final withDeceased = CasualtyBoard.order(
        [alive, deceased],
        patientsById: patients,
        now: now,
        includeDeceased: true,
      );
      expect(withDeceased, hasLength(2));
      expect(withDeceased.last.encounter.id, equals('deceased'));
    });

    test('the colour counts add up to the total encounters', () {
      final encounters = [
        makeEncounter(id: '1', patientId: 'p1', timestamp: now, triageLevel: null),
        makeEncounter(id: '2', patientId: 'p2', timestamp: now, triageLevel: ErTriageLevel.immediate),
        makeEncounter(id: '3', patientId: 'p3', timestamp: now, triageLevel: ErTriageLevel.immediate),
        makeEncounter(id: '4', patientId: 'p4', timestamp: now, triageLevel: ErTriageLevel.urgent),
        makeEncounter(id: '5', patientId: 'p5', timestamp: now, triageLevel: ErTriageLevel.nonUrgent),
      ];

      final counts = CasualtyBoard.counts(encounters);
      expect(counts[null], equals(1));
      expect(counts[ErTriageLevel.immediate], equals(2));
      expect(counts[ErTriageLevel.urgent], equals(1));
      expect(counts[ErTriageLevel.nonUrgent], equals(1));
      expect(counts[ErTriageLevel.deceased], equals(0));

      final sum = counts.values.reduce((a, b) => a + b);
      expect(sum, equals(encounters.length));
    });

    test('waiting is measured accurately from the injected clock', () {
      final enc = makeEncounter(
        id: 'enc-1',
        patientId: 'p-1',
        timestamp: now.subtract(const Duration(minutes: 42, seconds: 15)),
        triageLevel: ErTriageLevel.urgent,
      );

      final rows = CasualtyBoard.order(
        [enc],
        patientsById: {'p-1': makePatient('p-1', 'Test')},
        now: now,
      );

      expect(rows.first.waiting.inMinutes, equals(42));
      expect(rows.first.waiting.inSeconds, equals(42 * 60 + 15));
    });
  });
}
