// A patient moves between ER rooms, and every move is kept
// (move_er_room, 20261222200004). A full room is moved into only when the
// desk says it knows; a closed visit and another line's room are refused.
// The mock refuses as the database does.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/er_room.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/er_move_room_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

class _SignedIn extends MockAuthService {
  @override
  UserProfile? get currentUser =>
      UserProfile(uid: 'u1', name: 'Charge Nurse', email: 'c@x.org', role: 'admin');
}

ErRoom _room(String id, {int capacity = 0, ErTriageLevel? triage, String? line}) => ErRoom(
      id: id,
      name: id[0].toUpperCase() + id.substring(1),
      code: id.toUpperCase(),
      capacity: capacity,
      defaultTriage: triage,
      serviceLineId: line,
      createdAt: DateTime(2026, 10, 1),
    );

ClinicalService _visit(String patientId, {String? room}) => ClinicalService(
      id: '',
      patientId: patientId,
      type: ServiceType.er,
      timestamp: DateTime.now(),
      erRoomId: room,
    );

void main() {
  late MockDatabaseService db;
  setUp(() async {
    Get.put<AuthService>(_SignedIn());
    db = MockDatabaseService();
    await db.addErRoom(_room('red', capacity: 1, triage: ErTriageLevel.immediate));
    await db.addErRoom(_room('yellow', triage: ErTriageLevel.urgent));
    await db.addErRoom(_room('maternity', line: 'sl-mat'));
  });
  tearDown(Get.reset);

  Future<ClinicalService> stored(String patientId, String id) async =>
      (await db.getEncountersStream(patientId).first).firstWhere((e) => e.id == id);

  test('a move changes the room and is kept, with who and why', () async {
    final id = await db.addEncounter(_visit('p1', room: 'yellow'));
    await db.moveErRoom(encounterId: id, roomId: 'red', reason: 'Re-triaged Red');
    expect((await stored('p1', id)).erRoomId, 'red');
    final moves = await db.getErRoomMovesStream(id).first;
    expect(moves.single.fromRoomId, 'yellow');
    expect(moves.single.toRoomId, 'red');
    expect(moves.single.reason, 'Re-triaged Red');
    expect(moves.single.movedByName, 'Charge Nurse');
  });

  test('a full room is entered only when the desk says it knows', () async {
    await db.addEncounter(_visit('p1', room: 'red'));
    final id = await db.addEncounter(_visit('p2', room: 'yellow'));
    await expectLater(db.moveErRoom(encounterId: id, roomId: 'red'), throwsA(isA<ErRoomFull>()));
    await db.moveErRoom(encounterId: id, roomId: 'red', allowFull: true);
    expect((await stored('p2', id)).erRoomId, 'red');
  });

  test("another line's room and a closed visit are refused", () async {
    final id = await db.addEncounter(_visit('p1', room: 'yellow'));
    await expectLater(db.moveErRoom(encounterId: id, roomId: 'maternity'), throwsStateError);
    await db.markEncounterOpenedInError(id, 'Wrong patient');
    await expectLater(db.moveErRoom(encounterId: id, roomId: 'red'), throwsStateError);
  });

  testWidgets('the dialog asks before moving into a full room', (tester) async {
    late String id;
    await tester.runAsync(() async {
      await db.addEncounter(_visit('p1', room: 'red'));
      id = await db.addEncounter(_visit('p2', room: 'yellow'));
    });
    Get.put<DatabaseService>(db);
    final patients = Get.put(PatientController(PatientRepository(db)));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    final visit = patients.allEncounters.firstWhere((e) => e.id == id);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showErMoveRoomDialog(context, visit, suggestedRoomId: 'red'),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('er-move-room-save')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(find.text('Room full'), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('er-move-anyway')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect((await tester.runAsync(() => stored('p2', id)))!.erRoomId, 'red');
  });
}
