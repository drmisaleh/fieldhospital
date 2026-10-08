// A patient in a bed moves to another bed or ward, and the move is kept
// (move_bed, 20261224200001). An internal transfer to another ward takes
// only the bed it names, never the old bed's number. The mock refuses and
// keeps moves as the database does.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_model.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/ward.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/move_bed_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

ClinicalService _adm(Ward ward, {String patientId = 'p1', String? bed, bool booked = false}) =>
    ClinicalService(
      id: '',
      patientId: patientId,
      type: ServiceType.admission,
      timestamp: DateTime.now(),
      wardId: ward.id,
      bedNumber: bed,
      isAdmissionScheduled: booked,
    );

void main() {
  late MockDatabaseService db;
  late Ward first;
  late Ward second;
  setUp(() async {
    db = MockDatabaseService();
    final wards = (await db.getWardsStream().first).where((w) => w.isActive).toList();
    first = wards[0];
    second = wards[1];
  });
  tearDown(Get.reset);

  Future<ClinicalService> stored(String patientId, String id) async =>
      (await db.getEncountersStream(patientId).first).firstWhere((e) => e.id == id);

  test('a move goes to a free bed and is kept, with who and why', () async {
    final id = await db.addEncounter(_adm(first, bed: '3'));
    await db.moveBed(encounterId: id, wardId: second.id, bed: 'Bed 5', reason: 'Needs isolation');
    final now = await stored('p1', id);
    expect(now.wardId, second.id);
    expect(now.bedNumber, '5');
    final moves = await db.getBedMovesStream(id).first;
    expect([moves.single.fromBed, moves.single.toBed, moves.single.reason], ['3', '5', 'Needs isolation']);
  });

  test('a held bed is refused; a booked admission is not moved', () async {
    await db.addEncounter(_adm(first, bed: '4'));
    final id = await db.addEncounter(_adm(first, patientId: 'p2', bed: '6'));
    await expectLater(db.moveBed(encounterId: id, wardId: first.id, bed: '4'), throwsStateError);
    final booked = await db.addEncounter(_adm(first, patientId: 'p3', booked: true));
    await expectLater(db.moveBed(encounterId: booked, wardId: first.id, bed: '7'), throwsStateError);
  });

  test('a transfer to another ward without a bed leaves the patient unplaced there, and is kept', () async {
    final id = await db.addEncounter(_adm(first, bed: '2'));
    await db.createClinicalPlanWithActions(
      plan: ClinicalPlan(
        id: 'plan1',
        patientId: 'p1',
        encounterId: id,
        title: 'Transfer',
        planType: PlanType.dispositionPlan,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
      actions: [
        DispositionActionOrder(
          id: 'd1',
          patientId: 'p1',
          encounterId: id,
          planId: 'plan1',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          disposition: EncounterDisposition.internalTransfer,
        ),
      ],
    );
    await db.executeEncounterDischarge(
      encounterId: id,
      patientId: 'p1',
      dispositionOrderId: 'd1',
      disposition: EncounterDisposition.internalTransfer,
      wardId: second.id,
      wardName: second.name,
      transferReason: 'Step-down',
      executedById: 'u1',
    );
    final now = await stored('p1', id);
    expect(now.wardId, second.id);
    expect(now.bedNumber, isNull, reason: "bed 2 of the old ward is not a bed of this one");
    expect((await db.getBedMovesStream(id).first).single.reason, 'Step-down');
  });

  testWidgets('the dialog offers only the beds nobody holds', (tester) async {
    late ClinicalService patient;
    await tester.runAsync(() async {
      await db.addEncounter(_adm(first, patientId: 'p9', bed: '1'));
      final id = await db.addEncounter(_adm(first, bed: '2'));
      patient = await stored('p1', id);
    });
    Get.put<DatabaseService>(db);
    Get.put(PatientController(PatientRepository(db)));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showMoveBedDialog(context, patient),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('move-bed-1')), findsNothing, reason: 'held by another patient');
    expect(find.byKey(const Key('move-bed-2')), findsOneWidget, reason: 'their own');
    expect(find.byKey(const Key('move-bed-3')), findsOneWidget);
    expect(find.byKey(const Key('move-bed-overflow')), findsOneWidget);
  });

  group('an admission arrives once, when it arrives (check_in_admission)', () {
    test('a booking is checked in now, into the bed chosen', () async {
      final booked = await db.addEncounter(_adm(first, booked: true).copyWith(
        admissionDateTime: DateTime.now().subtract(const Duration(days: 3)),
      ));
      await db.checkInAdmission(encounterId: booked, wardId: first.id, bed: 'Bed 8');
      final now = await stored('p1', booked);
      expect(now.isAdmissionScheduled, isFalse);
      expect(now.bedNumber, '8');
      expect(DateTime.now().difference(now.admissionDateTime!).inMinutes, lessThan(1),
          reason: 'arrived now, not on the day it was booked');
      await expectLater(db.checkInAdmission(encounterId: booked), throwsStateError, reason: 'once');
    });

    test('a patient already in a bed is not admitted into another', () async {
      await db.addEncounter(_adm(first, bed: '9'));
      final booked = await db.addEncounter(_adm(second, booked: true));
      await expectLater(db.checkInAdmission(encounterId: booked, wardId: second.id, bed: '1'), throwsStateError);
    });
  });
}
