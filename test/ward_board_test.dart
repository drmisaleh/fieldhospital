// The inpatient board's rules (WardBoard): who is in a bed, who is
// expected, what each ward and the hospital count, and that the search
// narrows the lists without changing a count.

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/ward.dart';
import 'package:icrc_fieldhospital/data/models/ward_board.dart';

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
}
