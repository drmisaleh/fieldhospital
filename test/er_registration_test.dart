// The ER desk registers a visit, its first vitals and its measurements in
// one save, says when the patient is already in the ER, refuses an arrival
// in the future, and numbers the visit itself (start_er_visit,
// 20261222200002). The mock refuses and numbers as the database does.

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/anthropometric_measurement.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/models/vital_entry.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';

class _SignedIn extends MockAuthService {
  @override
  UserProfile? get currentUser =>
      UserProfile(uid: 'u1', name: 'Desk', email: 'd@x.org', role: 'admin');
}

ClinicalService _visit(String patientId, {DateTime? at, String? icrcId}) => ClinicalService(
      id: '',
      patientId: patientId,
      type: ServiceType.er,
      timestamp: at ?? DateTime.now(),
      triageLevel: ErTriageLevel.urgent,
      icrcId: icrcId,
    );

void main() {
  late MockDatabaseService db;
  setUp(() {
    Get.put<AuthService>(_SignedIn());
    db = MockDatabaseService();
  });
  tearDown(Get.reset);

  Future<ClinicalService> stored(String patientId, String id) async =>
      (await db.getEncountersStream(patientId).first).firstWhere((e) => e.id == id);

  test('the visit, its vitals and its measurements are saved together', () async {
    final id = await db.startErVisit(
      visit: _visit('p1'),
      vitals: VitalEntry(id: '', patientId: 'p1', encounterId: '', timestamp: DateTime.now(), heartRate: 96),
      measurement: AnthropometricMeasurement(id: '', patientId: 'p1', timestamp: DateTime.now(), weight: 64),
    );
    expect((await db.getVitalsForEncounterStream(id).first).single.heartRate, 96);
    final measures = await db.getAnthropometricsStream('p1').first;
    expect(measures.single.encounterId, id);
  });

  test('a patient already in the ER is pointed to that visit, unless a second is asked for', () async {
    final first = await db.startErVisit(visit: _visit('p1'));
    await expectLater(
      db.startErVisit(visit: _visit('p1')),
      throwsA(isA<OpenErVisitExists>().having((e) => e.encounterId, 'encounterId', first)),
    );
    final second = await db.startErVisit(visit: _visit('p1'), secondVisit: true);
    expect(second, isNot(first));
  });

  test('an arrival in the future is refused', () async {
    await expectLater(
      db.startErVisit(visit: _visit('p1', at: DateTime.now().add(const Duration(hours: 2)))),
      throwsStateError,
    );
  });

  test('a visit is numbered for its day, and a number stays with its patient', () async {
    final at = DateTime(2026, 10, 8, 9);
    final a = await db.startErVisit(visit: _visit('p1', at: at));
    final b = await db.startErVisit(visit: _visit('p2', at: at));
    expect((await stored('p1', a)).icrcId, '08.10.26.001');
    expect((await stored('p2', b)).icrcId, '08.10.26.002');

    await expectLater(
      db.startErVisit(visit: _visit('p3', at: at, icrcId: '08.10.26.001')),
      throwsStateError,
    );
  });

  test('the hospital that sent the patient is kept apart from where they went', () async {
    final id = await db.startErVisit(
      visit: _visit('p1').copyWith(referralSource: 'Other Hospital: Al Noor', referringFacility: 'Al Noor'),
    );
    final visit = await stored('p1', id);
    expect(visit.referringFacility, 'Al Noor');
    expect(visit.referredHospitalName, isNull);
    expect(ClinicalService.fromMap(visit.toMap(), docId: id).referringFacility, 'Al Noor');
  });

  test('the desk takes why the patient came', () async {
    final id = await db.startErVisit(visit: _visit('p1').copyWith(chiefComplaint: 'Fall from a roof'));
    expect((await stored('p1', id)).chiefComplaint, 'Fall from a roof');
  });
}
