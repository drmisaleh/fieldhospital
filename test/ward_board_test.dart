// The inpatient board's rules (WardBoard): who is in a bed, who is
// expected, what each ward and the hospital count, and that the search
// narrows the lists without changing a count.

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/vital_entry.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/ward.dart';
import 'package:icrc_fieldhospital/data/models/standing_order_schedule.dart';
import 'package:icrc_fieldhospital/data/models/ward_board.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';

final _t = DateTime(2026, 10, 8, 9);

Ward _ward(String id, {int capacity = 4, bool active = true, String? line}) => Ward(
      id: id,
      name: id,
      code: id.toUpperCase(),
      capacity: capacity,
      isActive: active,
      serviceLineId: line,
      createdAt: _t,
    );

ClinicalService _adm(String id, String ward, {String patientId = 'p1', String? bed}) => ClinicalService(
      id: id,
      patientId: patientId,
      type: ServiceType.admission,
      timestamp: _t,
      wardId: ward,
      bedNumber: bed,
    );

void main() {
  test('a bed is held by an open admission the patient has arrived for, and no other', () {
    final visits = [
      _adm('in', 'w1'),
      _adm('left', 'w1').copyWith(dischargeDateTime: _t),
      _adm('error', 'w1').copyWith(cancelledAt: _t),
      _adm('missed', 'w1').copyWith(isNoShow: true),
      _adm('booked', 'w1').copyWith(isAdmissionScheduled: true),
      ClinicalService(id: 'er', patientId: 'p2', type: ServiceType.er, timestamp: _t, wardId: 'w1'),
    ];
    final ward = _ward('w1');
    expect(WardBoard.inWard(visits, ward).map((e) => e.id), ['in']);
    expect(WardBoard.expectedOn(visits, ward).map((e) => e.id), ['booked']);
  });

  test('the board shows active wards, of the service line when narrowed to one', () {
    final wards = [_ward('a'), _ward('b', active: false), _ward('mat', line: 'sl-mat')];
    expect(WardBoard.wardsOnBoard(wards).map((w) => w.id), ['a', 'mat']);
    expect(WardBoard.wardsOnBoard(wards, lineId: 'sl-mat').map((w) => w.id), ['mat']);
    expect(WardBoard.wardsOnBoard(wards, lineId: 'general').map((w) => w.id), ['a']);
  });

  test('the census never has fewer than no beds free, and says how far over a ward is', () {
    final wards = [_ward('small', capacity: 1), _ward('big', capacity: 4)];
    final census = WardBoard.census([
      _adm('a', 'small'),
      _adm('b', 'small'),
      _adm('c', 'big'),
      _adm('d', 'nowhere'),
    ], wards);
    expect(census.wards.first.available, 0);
    expect(census.wards.first.overCapacity, 1);
    expect(census.available, 3);
    expect(census.overCapacity, 1);
    expect(census.occupied, 3);
    expect(census.unplaced, 1, reason: 'on no ward on the board');
    expect(census.highLoadWards, 1);
  });

  test('the search finds a patient by name, ICRC ID or bed', () {
    final p = Patient(
      id: 'p1',
      name: 'Amina Yusuf',
      dateOfBirth: DateTime(1990, 1, 1),
      nationalId: '',
      gender: Gender.female,
      phoneNumbers: const [],
      createdAt: _t,
      updatedAt: _t,
    );
    final e = _adm('a', 'w1', bed: '12').copyWith(icrcId: '08.10.26.004');
    expect(WardBoard.matches(e, p, 'amina'), isTrue);
    expect(WardBoard.matches(e, p, '26.004'), isTrue);
    expect(WardBoard.matches(e, p, '12'), isTrue);
    expect(WardBoard.matches(e, p, 'halima'), isFalse);
    expect(WardBoard.matches(e, p, ''), isTrue);
  });

  test('a bed is its number on the ward, or Overflow (normalise_bed)', () {
    expect(WardBoard.normaliseBed('Bed 12'), '12');
    expect(WardBoard.normaliseBed('#07'), '7');
    expect(WardBoard.normaliseBed(' corridor '), WardBoard.overflow);
    expect(WardBoard.normaliseBed('A3'), 'A3');
    expect(WardBoard.normaliseBed('  '), isNull);
    expect(WardBoard.bedOf(_adm('a', 'w1', bed: 'A3')), isNull, reason: 'A3 is not bed 3');
  });

  group('the mock refuses a bed as encounters_take_bed does', () {
    late MockDatabaseService db;
    late Ward ward;
    setUp(() async {
      db = MockDatabaseService();
      ward = (await db.getWardsStream().first).first;
    });

    test('a second patient in a held bed, a bed past the ward, and a bed that is no number', () async {
      await db.addEncounter(_adm('', ward.id, bed: 'Bed 3'));
      await expectLater(db.addEncounter(_adm('', ward.id, patientId: 'p2', bed: '3')), throwsStateError);
      await expectLater(
        db.addEncounter(_adm('', ward.id, patientId: 'p2', bed: '${ward.capacity + 1}')),
        throwsStateError,
      );
      await expectLater(db.addEncounter(_adm('', ward.id, patientId: 'p2', bed: 'A3')), throwsStateError);
    });

    test('Overflow is never refused, and a booking may name a held bed', () async {
      await db.addEncounter(_adm('', ward.id, bed: '3'));
      await db.addEncounter(_adm('', ward.id, patientId: 'p2', bed: 'corridor'));
      await db.addEncounter(_adm('', ward.id, patientId: 'p3', bed: 'overflow'));
      await db.addEncounter(_adm('', ward.id, patientId: 'p4', bed: '3').copyWith(isAdmissionScheduled: true));
    });
  });

  test('a patient needs eyes for critical vitals or an unsigned critical result, and only then', () {
    final e = _adm('a', 'w1');
    VitalEntry vitals(int spo2, int hour) =>
        VitalEntry(id: 'v$hour', patientId: 'p1', encounterId: 'a', timestamp: DateTime(2026, 10, 8, hour), spo2: spo2);
    final latest = WardBoard.latestVitals([vitals(80, 8), vitals(97, 10)]);
    expect(latest['a']!.spo2, 97, reason: 'the latest set, not the first');
    expect(WardBoard.alertsFor(e, latestVitals: latest['a']), isEmpty);
    expect(WardBoard.alertsFor(e, latestVitals: vitals(80, 11)), [WardAlert.criticalVitals]);

    LabActionOrder lab({bool critical = true}) => LabActionOrder(
          id: 'l1',
          patientId: 'p1',
          encounterId: 'a',
          planId: 'plan',
          createdAt: _t,
          updatedAt: _t,
          status: 'completed',
          tests: const ['K'],
          criticalResult: critical,
        );
    expect(WardBoard.alertsFor(e, labs: [lab()]), [WardAlert.criticalResult]);
    expect(WardBoard.alertsFor(e, labs: [lab(critical: false)]), isEmpty);
  });

  group('vitals are owed by the vital-signs order, not four hours after the last set', () {
    final now = DateTime(2026, 10, 8, 12);
    ClinicalAction vitalsOrder(String frequency) => parseClinicalActionFromMap({
          'id': 'obs',
          'patientId': 'p1',
          'encounterId': 'a',
          'planId': 'plan1',
          'actionCategory': ActionCategory.monitoring.name,
          'createdAt': now.subtract(const Duration(days: 1)).toUtc().toIso8601String(),
          'updatedAt': now.subtract(const Duration(days: 1)).toUtc().toIso8601String(),
          'requestedBy': 'Dr. Haddad',
          'parameter': 'Vital signs',
          'frequency': frequency,
        });
    VitalEntry taken(Duration ago) =>
        VitalEntry(id: 'v', patientId: 'p1', encounterId: 'a', timestamp: now.subtract(ago), heartRate: 80);

    test('six-hourly vitals five hours after the last set are not overdue', () {
      final due = WardBoard.vitalsDue(actions: [vitalsOrder('q6h')], latest: taken(const Duration(hours: 5)), now: now);
      expect(due.state, DueState.upcoming);
      expect(due.dueAt, now.add(const Duration(hours: 1)));
    });

    test('hourly vitals two hours after the last set are overdue', () {
      final due = WardBoard.vitalsDue(actions: [vitalsOrder('q1h')], latest: taken(const Duration(hours: 2)), now: now);
      expect(due.isOverdue, isTrue);
    });

    test('no vital-signs order: nothing is owed, and nobody is called overdue', () {
      final due = WardBoard.vitalsDue(actions: const [], latest: null, now: now);
      expect(due.isOrdered, isFalse);
      expect(due.isOverdue, isFalse);
    });
  });
}
