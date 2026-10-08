// An edit to a visit writes only what it changed. It used to write back the
// whole row it was opened with: undoing a re-triage made since (and logging
// that as a new one), triaging an untriaged visit Urgent on any save, and
// closing the form as saved when the server had refused it.

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

ClinicalService _visit({ErTriageLevel? triage}) => ClinicalService(
      id: '',
      patientId: 'p1',
      type: ServiceType.er,
      timestamp: DateTime(2026, 10, 8, 9),
      triageLevel: triage,
      wardNumber: 'ER',
      bedNumber: '2',
    );

class _SignedIn extends MockAuthService {
  @override
  UserProfile? get currentUser =>
      UserProfile(uid: 'u1', name: 'Dr Admin', email: 'a@x.org', role: 'admin');
}

/// A database that refuses every edit, as the server does a closed visit.
class _Refusing extends MockDatabaseService {
  @override
  Future<void> patchEncounter(String encounterId, Map<String, dynamic> changes) async =>
      throw StateError('This visit is closed.');
}

void main() {
  tearDown(Get.reset);

  group('changesFrom', () {
    final before = _visit(triage: ErTriageLevel.urgent).copyWith(id: 'e1');

    test('is only what changed', () {
      expect(before.copyWith(bedNumber: '5').changesFrom(before), {'bedNumber': '5'});
      expect(before.changesFrom(before), isEmpty);
    });

    test('a cleared field is written as null', () {
      final after = ClinicalService.fromMap({...before.toMap()}..remove('bedNumber'), docId: 'e1');
      expect(after.changesFrom(before), {'bedNumber': null});
    });
  });

  test('the database refuses a triage change outside re-triage', () async {
    final db = MockDatabaseService();
    final id = await db.addEncounter(_visit(triage: ErTriageLevel.urgent));
    await expectLater(
      db.patchEncounter(id, {'triageLevel': ErTriageLevel.immediate.name}),
      throwsArgumentError,
    );
  });

  group('an edit from a copy read earlier', () {
    late MockDatabaseService db;
    late PatientController patients;

    Future<ClinicalService> stored(String id) async =>
        (await db.getEncountersStream('p1').first).firstWhere((e) => e.id == id);

    setUp(() {
      db = MockDatabaseService();
      patients = PatientController(PatientRepository(db))..onInit();
    });

    test('keeps a re-triage somebody made since', () async {
      final id = await db.addEncounter(_visit(triage: ErTriageLevel.urgent));
      final opened = await stored(id);

      await db.retriageEncounter(encounterId: id, newLevel: ErTriageLevel.immediate, reason: 'Dropping BP');
      final before = (await db.getTriageEventsStream(id).first).length;
      await patients.updateEncounter(opened.copyWith(bedNumber: '7'), before: opened);

      final now = await stored(id);
      expect(now.bedNumber, '7');
      expect(now.triageLevel, ErTriageLevel.immediate);
      expect(await db.getTriageEventsStream(id).first, hasLength(before),
          reason: 'the edit logged no triage of its own');
    });

    test('leaves an untriaged visit untriaged', () async {
      final id = await db.addEncounter(_visit());
      final opened = await stored(id);
      await patients.updateEncounter(opened.copyWith(bedNumber: '3'), before: opened);
      expect((await stored(id)).triageLevel, isNull);
    });

    test('changes triage through re-triage, keeping the reason', () async {
      final id = await db.addEncounter(_visit(triage: ErTriageLevel.nonUrgent));
      final opened = await stored(id);
      await patients.updateEncounter(
        opened.copyWith(triageLevel: ErTriageLevel.urgent),
        before: opened,
        triageReason: 'Pain worse',
      );
      expect((await stored(id)).triageLevel, ErTriageLevel.urgent);
      final events = await db.getTriageEventsStream(id).first;
      expect(events.map((e) => e.reason), contains('Pain worse'));
    });
  });

  test('a refused edit is reported to the form, which stays open', () async {
    final db = _Refusing();
    final id = await db.addEncounter(_visit());
    final opened = (await db.getEncountersStream('p1').first).single;
    expect(opened.id, id);
    final patients = PatientController(PatientRepository(db))..onInit();
    await expectLater(
      patients.updateEncounter(opened.copyWith(bedNumber: '9'), before: opened),
      throwsStateError,
    );
  });

  group('a closed visit is kept as it closed (20261222200001)', () {
    late MockDatabaseService db;
    setUp(() {
      Get.put<AuthService>(_SignedIn());
      db = MockDatabaseService();
    });

    test('takes no edit and no re-triage', () async {
      final id = await db.addEncounter(_visit(triage: ErTriageLevel.urgent));
      await db.markEncounterOpenedInError(id, 'Wrong patient');
      await expectLater(db.patchEncounter(id, {'bedNumber': '4'}), throwsStateError);
      await expectLater(
        db.retriageEncounter(encounterId: id, newLevel: ErTriageLevel.immediate),
        throwsStateError,
      );
    });

    test('an open ER visit is re-triaged Green; a ward stay is not triaged', () async {
      final er = await db.addEncounter(_visit(triage: ErTriageLevel.urgent));
      await db.retriageEncounter(encounterId: er, newLevel: ErTriageLevel.nonUrgent);
      final ward = await db.addEncounter(_visit().copyWith(type: ServiceType.admission));
      await expectLater(
        db.retriageEncounter(encounterId: ward, newLevel: ErTriageLevel.urgent),
        throwsStateError,
      );
    });
  });
}
