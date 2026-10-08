import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/encounter_attending_line.dart';

/// Every encounter has an attending (20261108100000): whoever opened it until
/// it is handed over, the one a follow-up nobody closed is escalated to.
final _now = DateTime(2026, 10, 2, 8);

class _HandoverDb extends MockDatabaseService {
  final handovers = <(String, String)>[];

  @override
  Future<void> setEncounterAttending(String encounterId, String attendingId) async {
    handovers.add((encounterId, attendingId));
  }
}

ClinicalService _encounter({String? attendingId}) => ClinicalService(
      id: 'e1',
      patientId: 'p1',
      type: ServiceType.admission,
      timestamp: _now,
      createdBy: 'u1',
      attendingId: attendingId,
    );

void main() {
  tearDown(Get.reset);

  Future<(_HandoverDb, AuthController)> setUpAs(WidgetTester tester, String role) async {
    final db = _HandoverDb();
    Get.put<DatabaseService>(db);
    final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
    auth.user.value = UserProfile(uid: 'u1', name: 'Dr. Haddad', email: 'd@x.org', role: role);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    auth.userCache.addAll({
      'u1': UserProfile(uid: 'u1', name: 'Dr. Haddad', email: 'd@x.org', role: 'doctor'),
      'u2': UserProfile(uid: 'u2', name: 'Dr. Nasser', email: 'n@x.org', role: 'doctor'),
      'u3': UserProfile(uid: 'u3', name: 'Nurse Amal', email: 'a@x.org', role: 'nurse'),
      'u4': UserProfile(uid: 'u4', name: 'Dr. Left', email: 'l@x.org', role: 'doctor', isActive: false),
    });
    return (db, auth);
  }

  Future<void> pumpLine(WidgetTester tester, ClinicalService encounter) async {
    await tester.pumpWidget(GetMaterialApp(
      home: Scaffold(body: EncounterAttendingLine(encounter: encounter)),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('says who the attending is', (tester) async {
    await setUpAs(tester, 'doctor');
    await pumpLine(tester, _encounter(attendingId: 'u2'));
    expect(find.text('Attending'), findsOneWidget);
    expect(find.text('Dr. Nasser'), findsOneWidget);
  });

  testWidgets('a nurse sees the attending but cannot hand over', (tester) async {
    await setUpAs(tester, 'nurse');
    await pumpLine(tester, _encounter(attendingId: 'u1'));
    expect(find.text('Dr. Haddad'), findsOneWidget);
    expect(find.byKey(const Key('encounter-attending-change')), findsNothing);
  });

  testWidgets('hands over only to an active clinician who writes plans', (tester) async {
    final (db, auth) = await setUpAs(tester, 'doctor');
    final candidates = attendingCandidates(auth).map((u) => u.uid);
    expect(candidates, containsAll(['u1', 'u2']));
    expect(candidates, isNot(contains('u3')), reason: 'a nurse does not write plans');
    expect(candidates, isNot(contains('u4')), reason: 'no longer active');

    await pumpLine(tester, _encounter(attendingId: 'u1'));
    await tester.tap(find.byKey(const Key('encounter-attending-change')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('attending-option-u3')), findsNothing);
    expect(find.byKey(const Key('attending-option-u4')), findsNothing);
    // The current attending is no handover.
    expect(
      tester.widget<FilledButton>(find.byKey(const Key('attending-confirm'))).onPressed,
      isNull,
    );

    await tester.tap(find.byKey(const Key('attending-option-u2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('attending-confirm')));
    await tester.pumpAndSettle();

    expect(db.handovers, [('e1', 'u2')]);
  });

  test('the mock keeps the attending out of a whole-encounter update', () async {
    final db = MockDatabaseService();
    final id = await db.addEncounter(_encounter());
    final added = (await db.getEncountersStream('p1').first).firstWhere((e) => e.id == id);
    expect(added.attendingId, 'u1', reason: 'whoever opened it is its attending');

    await db.setEncounterAttending(id, 'u2');
    final stale = added.copyWith(wardNumber: 'W2');
    await db.patchEncounter(id, stale.toMap());
    final now = (await db.getEncountersStream('p1').first).firstWhere((e) => e.id == id);
    expect(now.attendingId, 'u2');
    expect(now.wardNumber, 'W2');
  });
}
