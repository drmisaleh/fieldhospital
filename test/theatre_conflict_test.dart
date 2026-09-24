import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/repositories/surgery_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/surgery/controllers/surgery_controller.dart';

/// A theatre takes one case at a time. Nothing in the scheduling paths
/// checked that, so two cases could be booked to one theatre for the same
/// slot and the second was only found out when a patient was wheeled in.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final nine = DateTime(2026, 9, 25, 9);

  SurgeryActionOrder booked({
    required String id,
    required String room,
    required DateTime at,
    String status = 'scheduled',
    bool timeTbd = false,
  }) => SurgeryActionOrder(
    id: id,
    patientId: 'p-$id',
    encounterId: 'e-$id',
    planId: '',
    createdAt: nine,
    updatedAt: nine,
    procedureName: 'Laparotomy $id',
    preferredDate: at,
    operatingRoom: room,
    status: status,
    isTimeTBD: timeTbd,
  );

  late SurgeryController ctrl;
  late MockDatabaseService db;

  setUp(() {
    Get.reset();
    db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    ctrl = SurgeryController(SurgeryRepository(db));
    ctrl.surgeries.assignAll([booked(id: 'a', room: 'OT-2', at: nine)]);
  });

  tearDown(() => ctrl.onClose());

  test('the same theatre inside one slot is a conflict; outside it, another room, or TBD is not', () {
    expect(ctrl.findTheatreConflict(operatingRoom: 'OT-2', scheduledAt: nine)?.id, 'a');
    expect(ctrl.findTheatreConflict(operatingRoom: 'ot-2', scheduledAt: nine.add(const Duration(minutes: 20)))?.id, 'a');
    expect(ctrl.findTheatreConflict(operatingRoom: 'OT-2', scheduledAt: nine.add(const Duration(minutes: 30))), isNull);
    expect(ctrl.findTheatreConflict(operatingRoom: 'OT-1', scheduledAt: nine), isNull);
    expect(ctrl.findTheatreConflict(operatingRoom: 'OT-2', scheduledAt: nine, isTimeTBD: true), isNull);
    expect(ctrl.findTheatreConflict(operatingRoom: 'TBD', scheduledAt: nine), isNull);
    expect(ctrl.findTheatreConflict(operatingRoom: 'OT-2', scheduledAt: nine, excludeSurgeryId: 'a'), isNull);
  });

  test('a case that no longer holds the theatre does not block it', () {
    ctrl.surgeries.assignAll([
      booked(id: 'done', room: 'OT-2', at: nine, status: 'completed'),
      booked(id: 'gone', room: 'OT-2', at: nine, status: 'cancelled'),
      booked(id: 'later', room: 'OT-2', at: nine, timeTbd: true),
    ]);
    expect(ctrl.findTheatreConflict(operatingRoom: 'OT-2', scheduledAt: nine), isNull);
  });

  test('booking into an occupied slot is refused and writes nothing', () async {
    final before = (await db.getSurgicalQueueStream().first).length;
    final id = await ctrl.scheduleSurgery(
      patientId: 'p-b',
      encounterId: 'e-b',
      surgeonName: 'Dr B',
      operationName: 'Debridement',
      scheduledDateTime: nine.add(const Duration(minutes: 10)),
      operatingRoom: 'OT-2',
      providerName: 'Dr B',
    );
    expect(id, isNull);
    expect((await db.getSurgicalQueueStream().first).length, before);

    final ok = await ctrl.scheduleSurgery(
      patientId: 'p-b',
      encounterId: 'e-b',
      surgeonName: 'Dr B',
      operationName: 'Debridement',
      scheduledDateTime: nine.add(const Duration(hours: 2)),
      operatingRoom: 'OT-2',
      providerName: 'Dr B',
    );
    expect(ok, isNotNull);
  });

  test('moving a case onto an occupied slot is refused', () async {
    final b = booked(id: 'b', room: 'OT-1', at: nine);
    ctrl.surgeries.add(b);
    await ctrl.updateSurgeryRoomAndSequence(b, operatingRoom: 'OT-2', sequence: 2);
    // The controller reports the refusal as a toast and keeps the record.
    final stored = await db.getSurgicalQueueStream().first;
    expect(stored.where((s) => s.id == 'b' && s.operatingRoom == 'OT-2'), isEmpty);
  });
}
