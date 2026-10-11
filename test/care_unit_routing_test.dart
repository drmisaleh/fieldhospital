import 'package:flutter_test/flutter_test.dart';
import 'package:fieldhospital/data/models/care_unit_routing.dart';
import 'package:fieldhospital/data/models/clinical_module.dart';
import 'package:fieldhospital/data/models/clinical_service.dart';
import 'package:fieldhospital/data/models/er_room.dart';
import 'package:fieldhospital/data/models/outpatient_clinic.dart';
import 'package:fieldhospital/data/models/patient.dart';
import 'package:fieldhospital/data/models/service_line.dart';
import 'package:fieldhospital/data/models/ward.dart';

final _created = DateTime(2026, 9, 15);
const _mat = 'sl-mat';

Patient _patient(Gender gender, int ageYears) {
  final now = DateTime.now();
  return Patient(
    id: 'p1',
    name: 'Test Patient',
    dateOfBirth: DateTime(now.year - ageYears, 1, 1),
    nationalId: 'N1',
    gender: gender,
    phoneNumbers: const [],
    createdAt: now,
    updatedAt: now,
  );
}

ServiceLine _line(String id, String name,
        {List<Gender> genders = const [], int? minAge, int? maxAge, int sort = 0, bool active = true}) =>
    ServiceLine(
      id: id,
      name: name,
      code: name.toUpperCase(),
      eligibleGenders: genders,
      minAge: minAge,
      maxAge: maxAge,
      sortOrder: sort,
      isActive: active,
      createdAt: _created,
    );

ErRoom _room(String id, {int capacity = 0, ErTriageLevel? triage, String? line, int sort = 0, bool active = true}) =>
    ErRoom(
      id: id,
      name: id,
      code: id.toUpperCase(),
      capacity: capacity,
      defaultTriage: triage,
      serviceLineId: line,
      sortOrder: sort,
      isActive: active,
      createdAt: _created,
    );

Ward _ward(String id, {int capacity = 10, String? line, Gender? only, List<String> overflow = const [], bool active = true}) =>
    Ward(
      id: id,
      name: id,
      code: id.toUpperCase(),
      capacity: capacity,
      createdAt: _created,
      serviceLineId: line,
      genderRestriction: only,
      overflowWardIds: overflow,
      isActive: active,
    );

OutpatientClinic _clinic(String id, {String? line, List<int> days = const [], bool active = true}) =>
    OutpatientClinic(
      id: id,
      name: id,
      code: id.toUpperCase(),
      availableDays: days,
      startTime: '08:00',
      endTime: '14:00',
      isActive: active,
      createdAt: _created,
      serviceLineId: line,
    );

ClinicalService _enc(ServiceType type, {String? erRoomId, String? wardId, bool discharged = false}) =>
    ClinicalService(
      id: 'e',
      patientId: 'p1',
      type: type,
      timestamp: _created,
      erRoomId: erRoomId,
      wardId: wardId,
      dischargeDateTime: discharged ? _created : null,
    );

void main() {
  group('eligibleLines', () {
    final lines = [
      _line('burns', 'Burns', sort: 2),
      _line(_mat, 'Maternity', genders: [Gender.female], minAge: 12, maxAge: 55, sort: 1),
      _line('old', 'Retired', active: false),
      _line('paed', 'Paediatrics', maxAge: 17, sort: 0),
    ];

    test('offers a woman the maternity line, a man never', () {
      expect(CareUnitRouter.eligibleLines(_patient(Gender.female, 28), lines).map((l) => l.id),
          contains(_mat));
      expect(CareUnitRouter.eligibleLines(_patient(Gender.male, 28), lines).map((l) => l.id),
          isNot(contains(_mat)));
    });

    test('drops archived lines and puts lines whose age range fits first', () {
      final ids = CareUnitRouter.eligibleLines(_patient(Gender.female, 28), lines).map((l) => l.id).toList();
      expect(ids, isNot(contains('old')));
      // Paediatrics sorts first by order but does not fit a 28-year-old.
      expect(ids, [_mat, 'burns', 'paed']);
    });
  });

  group('ER rooms', () {
    final rooms = [
      _room('yellow', triage: ErTriageLevel.urgent, sort: 2, capacity: 8),
      _room('red', triage: ErTriageLevel.immediate, sort: 1, capacity: 2),
      _room('mat-er', line: _mat, capacity: 3),
      _room('burns-er', line: 'burns'),
      _room('closed', active: false),
    ];

    test('offer the line\'s rooms, then general ones, never another line\'s', () {
      expect(CareUnitRouter.erRoomsFor(_mat, rooms).map((r) => r.id), ['mat-er', 'red', 'yellow']);
      expect(CareUnitRouter.erRoomsFor(null, rooms).map((r) => r.id), ['red', 'yellow']);
    });

    test('suggest the room meant for the triage', () {
      final room = CareUnitRouter.suggestErRoom(
          serviceLineId: null, triage: ErTriageLevel.immediate, rooms: rooms, occupancy: const {});
      expect(room?.id, 'red');
    });

    test('a full triage room gives way to the next open general room', () {
      final room = CareUnitRouter.suggestErRoom(
          serviceLineId: null, triage: ErTriageLevel.immediate, rooms: rooms, occupancy: const {'red': 2});
      expect(room?.id, 'yellow');
    });

    test('a Green patient with no Green room goes to Yellow, never Red', () {
      // Red sorts first; it used to be taken as "the first open room".
      final room = CareUnitRouter.suggestErRoom(
          serviceLineId: null, triage: ErTriageLevel.nonUrgent, rooms: rooms, occupancy: const {});
      expect(room?.id, 'yellow');
    });

    test('a Green patient goes to the Green room, and to Yellow when it is full', () {
      final withGreen = [...rooms, _room('green', triage: ErTriageLevel.nonUrgent, sort: 3, capacity: 4)];
      expect(
          CareUnitRouter.suggestErRoom(
                  serviceLineId: null, triage: ErTriageLevel.nonUrgent, rooms: withGreen, occupancy: const {})
              ?.id,
          'green');
      expect(
          CareUnitRouter.suggestErRoom(
                  serviceLineId: null,
                  triage: ErTriageLevel.nonUrgent,
                  rooms: withGreen,
                  occupancy: const {'green': 4})
              ?.id,
          'yellow');
    });

    test('a room meant for no triage comes before one meant for another', () {
      final withPlain = [...rooms, _room('corridor', sort: 9)];
      final room = CareUnitRouter.suggestErRoom(
          serviceLineId: null, triage: ErTriageLevel.nonUrgent, rooms: withPlain, occupancy: const {});
      expect(room?.id, 'corridor');
    });

    test('between a room above and one below, the more acute', () {
      final split = [
        _room('red', triage: ErTriageLevel.immediate, sort: 1),
        _room('green', triage: ErTriageLevel.nonUrgent, sort: 0),
      ];
      final room = CareUnitRouter.suggestErRoom(
          serviceLineId: null, triage: ErTriageLevel.urgent, rooms: split, occupancy: const {});
      expect(room?.id, 'red');
    });

    test('a line patient goes to the line\'s room whatever the triage', () {
      final room = CareUnitRouter.suggestErRoom(
          serviceLineId: _mat, triage: ErTriageLevel.immediate, rooms: rooms, occupancy: const {});
      expect(room?.id, 'mat-er');
    });

    test('when the line\'s room is full the triage room is next', () {
      final room = CareUnitRouter.suggestErRoom(
          serviceLineId: _mat, triage: ErTriageLevel.immediate, rooms: rooms, occupancy: const {'mat-er': 3});
      expect(room?.id, 'red');
    });

    test('everything full still suggests the triage room', () {
      final room = CareUnitRouter.suggestErRoom(
          serviceLineId: null,
          triage: ErTriageLevel.urgent,
          rooms: rooms,
          occupancy: const {'red': 2, 'yellow': 8});
      expect(room?.id, 'yellow');
    });

    test('no rooms configured suggests none', () {
      expect(
          CareUnitRouter.suggestErRoom(
              serviceLineId: null, triage: ErTriageLevel.urgent, rooms: const [], occupancy: const {}),
          isNull);
    });

    test('occupancy counts open ER visits by room', () {
      final occ = CareUnitRouter.erRoomOccupancy([
        _enc(ServiceType.er, erRoomId: 'red'),
        _enc(ServiceType.er, erRoomId: 'red'),
        _enc(ServiceType.er, erRoomId: 'red', discharged: true),
        // Closed as opened in error: no discharge, but not in the room.
        _enc(ServiceType.er, erRoomId: 'red').copyWith(cancelledAt: DateTime(2026, 9, 15)),
        _enc(ServiceType.er),
        _enc(ServiceType.opd, erRoomId: 'yellow'),
      ]);
      expect(occ, {'red': 2});
    });
  });

  group('OPD clinics', () {
    // 2026-09-15 is a Tuesday.
    final tuesday = DateTime(2026, 9, 15, 9);
    final clinics = [
      _clinic('general-opd'),
      _clinic('anc-mon', line: _mat, days: [1]),
      _clinic('anc-tue', line: _mat, days: [2]),
      _clinic('burns-opd', line: 'burns'),
      _clinic('closed', active: false),
    ];

    test('offer the line\'s clinics, then general ones', () {
      expect(CareUnitRouter.clinicsFor(_mat, clinics).map((c) => c.id),
          ['anc-mon', 'anc-tue', 'general-opd']);
      expect(CareUnitRouter.clinicsFor(null, clinics).map((c) => c.id), ['general-opd']);
    });

    test('suggest the line\'s clinic open that day; none without a line', () {
      expect(CareUnitRouter.suggestClinic(_mat, clinics, tuesday)?.id, 'anc-tue');
      expect(CareUnitRouter.suggestClinic(_mat, clinics, DateTime(2026, 9, 17))?.id, 'anc-mon');
      expect(CareUnitRouter.suggestClinic(null, clinics, tuesday), isNull);
    });
  });

  group('wards', () {
    final wards = [
      _ward('maternity', line: _mat, only: Gender.female, capacity: 2, overflow: ['female']),
      _ward('female', only: Gender.female),
      _ward('male', only: Gender.male),
      _ward('surgical'),
      _ward('retired', active: false),
    ];

    test('a maternity patient: maternity first, the female ward as overflow, the rest after', () {
      final options = CareUnitRouter.wardOptions(
          gender: Gender.female, serviceLineId: _mat, wards: wards, occupancy: const {});
      expect(options.map((o) => '${o.ward.id}:${o.fit.name}'),
          ['maternity:primary', 'female:overflow', 'surgical:other']);
    });

    test('a full maternity ward sends the suggestion to its overflow', () {
      final options = CareUnitRouter.wardOptions(
          gender: Gender.female, serviceLineId: _mat, wards: wards, occupancy: const {'maternity': 2});
      expect(options.first.isFull, isTrue);
      expect(CareUnitRouter.suggestWard(options)?.ward.id, 'female');
    });

    test('a man is never offered a female or maternity ward', () {
      final options = CareUnitRouter.wardOptions(
          gender: Gender.male, serviceLineId: null, wards: wards, occupancy: const {});
      expect(options.map((o) => o.ward.id), unorderedEquals(['male', 'surgical']));
      expect(options.every((o) => o.fit == WardFit.primary), isTrue);
    });

    test('a woman on no line gets general wards first, maternity only as other', () {
      final options = CareUnitRouter.wardOptions(
          gender: Gender.female, serviceLineId: null, wards: wards, occupancy: const {});
      expect(options.map((o) => '${o.ward.id}:${o.fit.name}'),
          ['female:primary', 'surgical:primary', 'maternity:other']);
    });

    test('full primaries sort after open ones; nothing open suggests none', () {
      final options = CareUnitRouter.wardOptions(
          gender: Gender.male, serviceLineId: null, wards: wards, occupancy: const {'male': 10});
      expect(options.map((o) => o.ward.id), ['surgical', 'male']);
      final allFull = CareUnitRouter.wardOptions(
          gender: Gender.male, serviceLineId: null, wards: wards, occupancy: const {'male': 10, 'surgical': 10});
      expect(CareUnitRouter.suggestWard(allFull), isNull);
    });

    test('occupancy counts open admissions by ward', () {
      final occ = CareUnitRouter.wardOccupancy([
        _enc(ServiceType.admission, wardId: 'maternity'),
        _enc(ServiceType.admission, wardId: 'maternity', discharged: true),
        // Booked for later: no bed held until the patient comes.
        _enc(ServiceType.admission, wardId: 'maternity').copyWith(isAdmissionScheduled: true),
        _enc(ServiceType.admission, wardId: 'female'),
        _enc(ServiceType.er, wardId: 'female'),
      ], wards);
      expect(occ, {'maternity': 1, 'female': 1});
    });
  });

  group('the line a visit\'s complaints suggest', () {
    // ER walkthrough, 2026-10-10: a blast wound stayed on no line, and its
    // admission was offered the medical ward first.
    // Wound care and chronic disease are composed modules, made by key.
    final medicine = _line('med', 'Medicine').copyWith(capabilities: [ClinicalModule.fromWire('chronic_disease')!]);
    final surgery = _line('surg', 'Surgery').copyWith(capabilities: [ClinicalModule.fromWire('wound_care')!, ClinicalModule.trauma]);
    final ortho = _line('ortho', 'Ortho').copyWith(capabilities: [ClinicalModule.orthopaedics]);

    test('the line that takes the most of the modules', () {
      expect(
        CareUnitRouter.lineForModules([medicine, ortho, surgery], [ClinicalModule.trauma, ClinicalModule.fromWire('wound_care')!])?.id,
        'surg',
      );
    });

    test('none when no line takes any, or nothing is brought', () {
      expect(CareUnitRouter.lineForModules([medicine, ortho], [ClinicalModule.trauma]), isNull);
      expect(CareUnitRouter.lineForModules([surgery], const []), isNull);
    });
  });
}
