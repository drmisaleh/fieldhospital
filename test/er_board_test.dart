// The ER board's rules (ErBoard): everyone in the ER now, whatever day
// they arrived, sickest first; a day's arrivals on the hospital's
// calendar; the filters; what is counted; and the URL it keeps.

import 'package:flutter_test/flutter_test.dart';
import 'package:fieldhospital/data/models/clinical_service.dart';
import 'package:fieldhospital/data/models/er_board.dart';
import 'package:fieldhospital/data/models/patient.dart';

final _now = DateTime.utc(2026, 10, 8, 10);

ClinicalService _er(
  String id, {
  required DateTime at,
  ErTriageLevel? triage,
  bool discharged = false,
  String? room,
  String? line,
  String? visitId,
  String patientId = 'p1',
}) =>
    ClinicalService(
      id: id,
      patientId: patientId,
      type: ServiceType.er,
      timestamp: at,
      triageLevel: triage,
      dischargeDateTime: discharged ? at.add(const Duration(hours: 1)) : null,
      erRoomId: room,
      serviceLineId: line,
      visitId: visitId,
    );

Patient _patient(String id, String name) => Patient(
      id: id,
      name: name,
      dateOfBirth: DateTime(1990, 1, 1),
      nationalId: '',
      gender: Gender.female,
      phoneNumbers: const [],
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

List<String> _ids(Iterable<ClinicalService> visits, ErBoardQuery query, {Duration? offset, Map<String, Patient> patients = const {}}) =>
    ErBoard.rows(visits, patientsById: patients, query: query, now: _now, offset: offset)
        .map((r) => r.encounter.id)
        .toList();

void main() {
  group('in the ER now', () {
    test('keeps a patient who arrived yesterday and is still here, and nobody who has left', () {
      final visits = [
        _er('yesterday', at: _now.subtract(const Duration(hours: 12)), triage: ErTriageLevel.urgent),
        _er('left', at: _now.subtract(const Duration(hours: 2)), discharged: true),
        ClinicalService(id: 'ward', patientId: 'p2', type: ServiceType.admission, timestamp: _now),
      ];
      expect(_ids(visits, const ErBoardQuery()), ['yesterday']);
    });

    test('is sickest first, untriaged before all, the longest waiting first within a level', () {
      DateTime h(int n) => _now.subtract(Duration(hours: n));
      final visits = [
        _er('green', at: h(5), triage: ErTriageLevel.nonUrgent),
        _er('red-new', at: h(1), triage: ErTriageLevel.immediate),
        _er('red-old', at: h(3), triage: ErTriageLevel.immediate),
        _er('untriaged', at: h(0), triage: null),
        _er('yellow', at: h(2), triage: ErTriageLevel.urgent),
        _er('blue', at: h(2), triage: ErTriageLevel.expectant),
      ];
      expect(_ids(visits, const ErBoardQuery()),
          ['untriaged', 'red-old', 'red-new', 'blue', 'yellow', 'green']);
    });
  });

  group('a day\'s arrivals', () {
    test('are on the hospital\'s calendar, open or not, newest first', () {
      // 22:30 UTC is 01:30 the next day at UTC+3.
      final late = _er('late', at: DateTime.utc(2026, 10, 7, 22, 30));
      final morning = _er('morning', at: DateTime.utc(2026, 10, 8, 6), discharged: true);
      final query = ErBoardQuery(view: ErBoardView.day, day: DateTime(2026, 10, 8));
      expect(_ids([late, morning], query, offset: const Duration(hours: 3)), ['morning', 'late']);
      expect(_ids([late, morning], query, offset: Duration.zero), ['morning']);
    });

    test('default to the hospital\'s today', () {
      final visits = [_er('today', at: _now.subtract(const Duration(hours: 1)))];
      expect(_ids(visits, const ErBoardQuery(view: ErBoardView.day), offset: Duration.zero), ['today']);
    });
  });

  test('the filters narrow by triage, room, line and search', () {
    final at = _now.subtract(const Duration(hours: 1));
    final visits = [
      _er('a', at: at, triage: ErTriageLevel.urgent, room: 'yellow', visitId: '08.10.26.001', patientId: 'pa'),
      _er('b', at: at, triage: ErTriageLevel.immediate, line: 'sl-mat', patientId: 'pb'),
    ];
    final patients = {'pa': _patient('pa', 'Amina Yusuf'), 'pb': _patient('pb', 'Halima Musa')};
    expect(_ids(visits, const ErBoardQuery(triage: ErTriageLevel.urgent)), ['a']);
    expect(_ids(visits, const ErBoardQuery(room: 'none')), ['b']);
    expect(_ids(visits, const ErBoardQuery(line: 'general')), ['a']);
    expect(_ids(visits, const ErBoardQuery(search: 'halima'), patients: patients), ['b']);
    expect(_ids(visits, const ErBoardQuery(search: '26.001'), patients: patients), ['a']);
    final withComplaint = [visits.first.copyWith(chiefComplaint: 'Chest pain since dawn'), visits.last];
    expect(_ids(withComplaint, const ErBoardQuery(search: 'chest'), patients: patients), ['a']);
  });

  test('counts who is untriaged, who has been here four hours, who is in and who left', () {
    final visits = [
      _er('long', at: _now.subtract(const Duration(hours: 5)), triage: ErTriageLevel.urgent),
      _er('new', at: _now.subtract(const Duration(minutes: 10))),
      _er('left', at: _now.subtract(const Duration(hours: 6)), discharged: true),
    ];
    final s = ErBoard.summary(ErBoard.rows(visits,
        patientsById: const {},
        query: const ErBoardQuery(view: ErBoardView.day),
        now: _now,
        offset: Duration.zero));
    expect([s.total, s.untriaged, s.longStays, s.stillIn, s.left], [3, 1, 1, 2, 1]);
  });

  test('an open visit past a day is counted as probably never closed', () {
    final visits = [
      _er('days', at: _now.subtract(const Duration(hours: 70))),
      _er('hours', at: _now.subtract(const Duration(hours: 6))),
      _er('gone', at: _now.subtract(const Duration(hours: 30)), discharged: true),
    ];
    final s = ErBoard.summary(ErBoard.rows(visits,
        patientsById: const {},
        query: const ErBoardQuery(view: ErBoardView.now),
        now: _now,
        offset: Duration.zero));
    expect(s.longStays, 2);
    expect(s.overADay, 1);
  });

  group('the URL', () {
    test('keeps the view, the day and the filters, never the search', () {
      final q = ErBoardQuery(
        view: ErBoardView.day,
        day: DateTime(2026, 10, 7),
        triage: ErTriageLevel.immediate,
        room: 'none',
        search: 'Amina',
      );
      expect(q.toParams(), {'view': 'day', 'date': '2026-10-07', 'triage': 'immediate', 'room': 'none'});
      final back = ErBoardQuery.fromParams(q.toParams());
      expect([back.view, back.day, back.triage, back.room, back.search],
          [ErBoardView.day, DateTime(2026, 10, 7), ErTriageLevel.immediate, 'none', '']);
    });

    test('opens on everyone in the ER, and an old link with only a date opens that day', () {
      expect(ErBoardQuery.fromParams(const {}).view, ErBoardView.now);
      expect(ErBoardQuery.fromParams(const {'date': '2026-10-01'}).view, ErBoardView.day);
    });
  });

  test('a stay is banded as the ER reads it: under two hours, to four, and past', () {
    expect(ErBoard.stayBand(const Duration(minutes: 119)), ErStayBand.short);
    expect(ErBoard.stayBand(const Duration(hours: 2)), ErStayBand.long);
    expect(ErBoard.stayBand(const Duration(hours: 4)), ErStayBand.overLimit);
    expect(ErBoard.formatStay(const Duration(minutes: 45)), '45 min');
    expect(ErBoard.formatStay(const Duration(hours: 2, minutes: 5)), '2 h 05 min');
  });

  test('counts who is not yet seen, and the middle door-to-doctor and stay', () {
    final arrived = _now.subtract(const Duration(hours: 6));
    final visits = [
      _er('a', at: arrived).copyWith(seenAt: arrived.add(const Duration(minutes: 20))),
      _er('b', at: arrived).copyWith(seenAt: arrived.add(const Duration(minutes: 40))),
      _er('c', at: arrived, discharged: true).copyWith(seenAt: arrived.add(const Duration(minutes: 30))),
      _er('d', at: _now.subtract(const Duration(minutes: 5))),
    ];
    final s = ErBoard.summary(ErBoard.rows(visits,
        patientsById: const {},
        query: const ErBoardQuery(view: ErBoardView.day),
        now: _now,
        offset: Duration.zero));
    expect(s.notSeen, 1);
    expect(s.medianToDoctor, const Duration(minutes: 30));
    expect(s.medianStay, const Duration(hours: 1));
  });

  test('"My patients" keeps the visits I am the attending of; "Not yet seen" the open ones nobody saw', () {
    final at = _now.subtract(const Duration(hours: 1));
    final visits = [
      _er('mine', at: at).copyWith(attendingId: 'u1'),
      _er('theirs', at: at).copyWith(attendingId: 'u2', seenAt: at.add(const Duration(minutes: 9))),
    ];
    List<String> ids(ErBoardQuery q, {String? me}) =>
        ErBoard.rows(visits, patientsById: const {}, query: q, now: _now, me: me)
            .map((r) => r.encounter.id)
            .toList();
    expect(ids(const ErBoardQuery(mine: true), me: 'u1'), ['mine']);
    expect(ids(const ErBoardQuery(mine: true)), isEmpty, reason: 'nobody signed in owns nothing');
    expect(ids(const ErBoardQuery(notSeen: true)), ['mine']);
    final back = ErBoardQuery.fromParams(const ErBoardQuery(mine: true, notSeen: true).toParams());
    expect([back.mine, back.notSeen], [true, true]);
  });
}
