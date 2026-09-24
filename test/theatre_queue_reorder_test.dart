import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/repositories/surgery_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/surgery/controllers/surgery_controller.dart';

/// Reordering the queue changes positions, not the times cases were booked
/// for. It used to rewrite every case to a 30-minute cadence from the first.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final nine = DateTime(2026, 9, 25, 9);

  SurgeryActionOrder booked(String id, DateTime at, {int sequence = 0}) => SurgeryActionOrder(
    id: id,
    patientId: 'p-$id',
    encounterId: 'e-$id',
    planId: '',
    createdAt: nine,
    updatedAt: nine,
    procedureName: 'Case $id',
    preferredDate: at,
    operatingRoom: 'OT-1',
    status: 'scheduled',
    sequence: sequence,
  );

  late SurgeryController ctrl;

  setUp(() {
    Get.reset();
    Get.put<DatabaseService>(MockDatabaseService());
    ctrl = SurgeryController(SurgeryRepository(Get.find<DatabaseService>()));
  });

  tearDown(() => ctrl.onClose());

  test('the queue is ordered by sequence first, then by time', () {
    final list = [
      booked('late', nine.add(const Duration(hours: 4))),
      booked('third', nine, sequence: 3),
      booked('first', nine.add(const Duration(hours: 2)), sequence: 1),
      booked('early', nine.subtract(const Duration(hours: 1))),
    ]..sort(SurgeryController.compareQueueOrder);
    expect(list.map((s) => s.id), ['first', 'third', 'early', 'late']);
  });

  test('dragging a case to the top keeps every booked time', () async {
    final a = booked('a', nine);
    final b = booked('b', nine.add(const Duration(hours: 1)));
    final c = booked('c', nine.add(const Duration(hours: 2)));
    ctrl.surgeries.assignAll([a, b, c]);

    await ctrl.reorderOTSurgeries([c, a, b]);

    final byId = {for (final s in ctrl.surgeries) s.id: s};
    expect(byId['c']!.sequence, 1);
    expect(byId['a']!.sequence, 2);
    expect(byId['b']!.sequence, 3);
    expect(byId['c']!.scheduledDateTime, nine.add(const Duration(hours: 2)));
    expect(byId['a']!.scheduledDateTime, nine);
    expect(byId['b']!.scheduledDateTime, nine.add(const Duration(hours: 1)));
  });
}
