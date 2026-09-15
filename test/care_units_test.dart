import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/er_room.dart';
import 'package:icrc_fieldhospital/data/models/outpatient_clinic.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/service_line.dart';
import 'package:icrc_fieldhospital/data/models/ward.dart';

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

Ward _ward(String id, String name, {String? serviceLineId, Gender? restriction}) => Ward(
      id: id,
      name: name,
      code: name.substring(0, 2).toUpperCase(),
      capacity: 10,
      createdAt: DateTime(2026, 9, 15),
      serviceLineId: serviceLineId,
      genderRestriction: restriction,
    );

ClinicalService _admission({String? wardId, String? wardNumber}) => ClinicalService(
      id: 'e1',
      patientId: 'p1',
      type: ServiceType.admission,
      timestamp: DateTime(2026, 9, 15),
      wardId: wardId,
      wardNumber: wardNumber,
    );

void main() {
  group('ServiceLine', () {
    final maternity = ServiceLine(
      id: 'sl1',
      name: 'Maternity',
      code: 'MAT',
      eligibleGenders: const [Gender.female],
      minAge: 12,
      maxAge: 55,
      color: '#DB2777',
      createdAt: DateTime(2026, 9, 15),
    );

    test('round-trips through toMap/fromMap', () {
      final restored = ServiceLine.fromMap(maternity.toMap());
      expect(restored.name, 'Maternity');
      expect(restored.eligibleGenders, [Gender.female]);
      expect(restored.minAge, 12);
      expect(restored.maxAge, 55);
      expect(restored.color, '#DB2777');
      expect(restored.isActive, isTrue);
    });

    test('reads snake_case rows', () {
      final line = ServiceLine.fromMap({
        'id': 'sl2',
        'name': 'Paediatrics',
        'code': 'PAED',
        'eligible_genders': <String>[],
        'min_age': null,
        'max_age': 17,
        'sort_order': 2,
        'is_active': false,
        'created_at': '2026-09-15T10:00:00Z',
      });
      expect(line.eligibleGenders, isEmpty);
      expect(line.maxAge, 17);
      expect(line.sortOrder, 2);
      expect(line.isActive, isFalse);
    });

    test('admits by gender; empty eligibility admits anyone', () {
      expect(maternity.admits(Gender.female), isTrue);
      expect(maternity.admits(Gender.male), isFalse);
      final open = maternity.copyWith(eligibleGenders: const []);
      expect(open.admits(Gender.male), isTrue);
    });

    test('suggests only within the advisory age range and when active', () {
      expect(maternity.suggests(_patient(Gender.female, 28)), isTrue);
      expect(maternity.suggests(_patient(Gender.female, 8)), isFalse);
      expect(maternity.suggests(_patient(Gender.female, 70)), isFalse);
      expect(maternity.suggests(_patient(Gender.male, 28)), isFalse);
      expect(maternity.copyWith(isActive: false).suggests(_patient(Gender.female, 28)), isFalse);
    });

    test('summarises eligibility', () {
      expect(maternity.eligibilitySummary, 'Female • 12–55 yrs');
      expect(
        maternity.copyWith(eligibleGenders: const [], clearMinAge: true, clearMaxAge: true).eligibilitySummary,
        'All patients',
      );
    });

    test('clear flags null out optional fields', () {
      final cleared = maternity.copyWith(clearMinAge: true, clearColor: true);
      expect(cleared.minAge, isNull);
      expect(cleared.color, isNull);
      expect(cleared.maxAge, 55);
    });
  });

  group('hex colours', () {
    test('parse and format round-trip', () {
      expect(parseHexColor('#DB2777'), const Color(0xFFDB2777));
      expect(parseHexColor('db2777'), const Color(0xFFDB2777));
      expect(parseHexColor('#12'), isNull);
      expect(parseHexColor(null), isNull);
      expect(toHexColor(const Color(0xFFDB2777)), '#DB2777');
    });
  });

  group('ErRoom', () {
    test('round-trips and reads snake_case', () {
      final room = ErRoom(
        id: 'r1',
        name: 'Red',
        code: 'RED',
        capacity: 6,
        defaultTriage: ErTriageLevel.immediate,
        serviceLineId: 'sl1',
        createdAt: DateTime(2026, 9, 15),
      );
      final restored = ErRoom.fromMap(room.toMap());
      expect(restored.defaultTriage, ErTriageLevel.immediate);
      expect(restored.capacity, 6);
      expect(restored.serviceLineId, 'sl1');

      final fromRow = ErRoom.fromMap({
        'id': 'r2',
        'name': 'Yellow',
        'code': 'YEL',
        'default_triage': 'urgent',
        'service_line_id': null,
        'created_at': '2026-09-15T10:00:00Z',
      });
      expect(fromRow.defaultTriage, ErTriageLevel.urgent);
      expect(fromRow.capacity, 0);
    });

    test('colour falls back to the default triage colour', () {
      final room = ErRoom(
        id: 'r1',
        name: 'Red',
        code: 'RED',
        defaultTriage: ErTriageLevel.immediate,
        createdAt: DateTime(2026, 9, 15),
      );
      expect(room.displayColor, ErTriageLevel.immediate.color);
      expect(room.copyWith(color: '#2563EB').displayColor, const Color(0xFF2563EB));
      expect(room.copyWith(clearDefaultTriage: true).displayColor, isNull);
    });
  });

  group('Ward care-unit fields', () {
    test('round-trip service line, gender restriction and overflow', () {
      final ward = _ward('w1', 'Maternity Ward', serviceLineId: 'sl1', restriction: Gender.female)
          .copyWith(overflowWardIds: ['w2']);
      final map = ward.toMap();
      expect(map['genderRestriction'], 'female');
      final restored = Ward.fromMap(map);
      expect(restored.serviceLineId, 'sl1');
      expect(restored.genderRestriction, Gender.female);
      expect(restored.overflowWardIds, ['w2']);
    });

    test('a legacy row without the new columns is a general mixed ward', () {
      final ward = Ward.fromMap({
        'id': 'w9',
        'name': 'Old Ward',
        'code': 'OW',
        'capacity': 5,
        'created_at': '2026-09-15T10:00:00Z',
      });
      expect(ward.serviceLineId, isNull);
      expect(ward.genderRestriction, isNull);
      expect(ward.overflowWardIds, isEmpty);
      expect(ward.admits(Gender.male), isTrue);
    });

    test('admits only the restricted gender', () {
      final female = _ward('w2', 'Female Ward', restriction: Gender.female);
      expect(female.admits(Gender.female), isTrue);
      expect(female.admits(Gender.male), isFalse);
      expect(female.copyWith(clearGenderRestriction: true).admits(Gender.male), isTrue);
    });
  });

  group('OutpatientClinic service line', () {
    test('round-trips and clears', () {
      final clinic = OutpatientClinic(
        id: 'c1',
        name: 'Antenatal Clinic',
        code: 'ANC',
        availableDays: const [1, 3],
        startTime: '08:00',
        endTime: '14:00',
        createdAt: DateTime(2026, 9, 15),
        serviceLineId: 'sl1',
      );
      expect(OutpatientClinic.fromMap(clinic.toMap()).serviceLineId, 'sl1');
      expect(clinic.copyWith(clearServiceLineId: true).serviceLineId, isNull);
      expect(OutpatientClinic.fromMap({...clinic.toMap(), 'serviceLineId': null}).serviceLineId, isNull);
    });
  });

  group('ClinicalService.isOnWard', () {
    final surgical = _ward('w-surg', 'Surgical Ward');
    final female = _ward('w-fem', 'Female Ward');

    test('uses the resolved ward id when present', () {
      final enc = _admission(wardId: 'w-surg', wardNumber: 'Female Ward');
      expect(enc.isOnWard(surgical), isTrue);
      expect(enc.isOnWard(female), isFalse, reason: 'ward_id outranks a stale ward_number');
    });

    test('falls back to ward_number holding the id', () {
      expect(_admission(wardNumber: 'w-surg').isOnWard(surgical), isTrue);
    });

    test('falls back to ward_number holding the name, ignoring case and spaces', () {
      expect(_admission(wardNumber: '  surgical ward ').isOnWard(surgical), isTrue);
      expect(_admission(wardNumber: 'Surgical Ward').isOnWard(female), isFalse);
    });

    test('an encounter without a ward is on none', () {
      expect(_admission().isOnWard(surgical), isFalse);
      expect(_admission(wardNumber: '  ').isOnWard(surgical), isFalse);
    });
  });

  group('ClinicalService care-unit fields', () {
    test('round-trip and read-only outlier flag', () {
      final enc = ClinicalService.fromMap({
        'id': 'e1',
        'patientId': 'p1',
        'type': 'er',
        'timestamp': '2026-09-15T10:00:00Z',
        'wardId': 'w1',
        'erRoomId': 'r1',
        'serviceLineId': 'sl1',
        'isOutlier': true,
      });
      expect(enc.wardId, 'w1');
      expect(enc.erRoomId, 'r1');
      expect(enc.serviceLineId, 'sl1');
      expect(enc.isOutlier, isTrue);
      expect(enc.copyWith(clearErRoomId: true, clearServiceLineId: true).erRoomId, isNull);

      final legacy = ClinicalService.fromMap({
        'id': 'e2',
        'patientId': 'p1',
        'type': 'opd',
        'timestamp': '2026-09-15T10:00:00Z',
      });
      expect(legacy.isOutlier, isFalse);
      expect(legacy.serviceLineId, isNull);
    });
  });
}
