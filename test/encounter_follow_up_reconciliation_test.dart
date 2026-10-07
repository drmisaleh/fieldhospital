import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_model.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';

/// Every encounter ends one way: a clinician orders the disposition, and it is
/// carried out through executeEncounterDischarge, which records the bedside
/// record on the order and the discharge on the encounter.
void main() {
  late MockDatabaseService db;
  late String erId;

  Future<ClinicalService> encounter(String id) async =>
      (await db.getAllEncountersStream().first).firstWhere((e) => e.id == id);

  Future<List<ClinicalService>> followUps() async =>
      (await db.getAllEncountersStream().first)
          .where((e) => e.parentEncounterId == erId)
          .toList();

  Future<void> placeOrder(
    String id, {
    String? onEncounter,
    EncounterDisposition disposition = EncounterDisposition.dischargeHome,
    String? receivingFacility,
    List<String>? checklistItems,
  }) async {
    final encounterId = onEncounter ?? erId;
    await db.createClinicalPlanWithActions(
      plan: ClinicalPlan(
        id: 'plan_$id',
        patientId: 'patient_1',
        encounterId: encounterId,
        title: 'Disposition Plan',
        planType: PlanType.dispositionPlan,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
      actions: [
        DispositionActionOrder(
          id: id,
          patientId: 'patient_1',
          encounterId: encounterId,
          planId: 'plan_$id',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          disposition: disposition,
          receivingFacility: receivingFacility,
          checklistItems: checklistItems,
        ),
      ],
    );
  }

  Future<void> executeOrder(
    String id, {
    EncounterDisposition disposition = EncounterDisposition.dischargeHome,
    DispositionExecution? execution,
    String? wardId,
    DateTime? opdDate,
    String? opdReason,
  }) =>
      db.executeEncounterDischarge(
        encounterId: erId,
        patientId: 'patient_1',
        dispositionOrderId: id,
        disposition: disposition,
        execution: execution,
        wardId: wardId,
        opdFollowUpDate: opdDate,
        opdReason: opdReason,
        executedById: 'nurse_1',
      );

  Future<DispositionActionOrder> order(String id) async =>
      (await db.getActionsForEncounterStream(erId).first)
          .whereType<DispositionActionOrder>()
          .firstWhere((a) => a.id == id);

  setUp(() async {
    db = MockDatabaseService();
    erId = await db.addEncounter(
      ClinicalService(
        id: '',
        patientId: 'patient_1',
        type: ServiceType.er,
        timestamp: DateTime(2026, 9, 10, 8),
      ),
    );
  });

  test('a discharge carries out an order; without one nothing is recorded',
      () async {
    await expectLater(
      db.executeEncounterDischarge(
        encounterId: erId,
        patientId: 'patient_1',
        dispositionOrderId: 'no_such_order',
        disposition: EncounterDisposition.scheduleOpd,
        opdFollowUpDate: DateTime(2026, 9, 13),
        executedById: 'nurse_1',
      ),
      throwsStateError,
    );

    expect(await followUps(), isEmpty);
    expect((await encounter(erId)).dischargeDateTime, isNull);
  });

  test('carrying out an order records the discharge', () async {
    await placeOrder('disp_1');

    await executeOrder('disp_1');

    final enc = await encounter(erId);
    expect(enc.disposition, EncounterDisposition.dischargeHome);
    expect(enc.dischargeDateTime, isNotNull);
    expect(enc.dischargedById, 'nurse_1');
    expect((await order('disp_1')).status, 'executed');
  });

  test('an admission order creates the admission it orders', () async {
    await placeOrder('disp_12', disposition: EncounterDisposition.inpatientAdmission);

    await executeOrder('disp_12',
        disposition: EncounterDisposition.inpatientAdmission, wardId: 'ward_a');

    final admission = (await followUps()).single;
    expect(admission.type, ServiceType.admission);
    expect(admission.wardNumber, 'ward_a');
    expect((await encounter(erId)).followUpEncounterId, admission.id);
  });

  test('setting a disposition order executed is refused; it takes a discharge',
      () async {
    await placeOrder('disp_2');

    await expectLater(
      db.updateActionStatus(
        collectionName: ActionCategory.disposition.collectionName,
        actionId: 'disp_2',
        newStatus: 'executed',
      ),
      throwsStateError,
    );

    expect((await encounter(erId)).dischargeDateTime, isNull);
    // Still open, so it can be carried out properly.
    await executeOrder('disp_2');
    expect((await encounter(erId)).dischargeDateTime, isNotNull);
  });

  test('an order from another encounter cannot discharge this one', () async {
    await placeOrder('disp_3', onEncounter: 'enc_elsewhere');

    await expectLater(executeOrder('disp_3'), throwsStateError);
    expect((await encounter(erId)).dischargeDateTime, isNull);
  });

  test('an order is executed once', () async {
    await placeOrder('disp_4');
    await executeOrder('disp_4');

    await expectLater(executeOrder('disp_4'), throwsStateError);
  });

  test('the bedside record is kept beside the order, not over it', () async {
    await placeOrder('disp_5', checklistItems: ['Vitals Stable (<2h)']);
    await executeOrder(
      'disp_5',
      execution: const DispositionExecution(
        conditionAtDischarge: 'Improved',
        takeHomeMedications: ['Paracetamol 1 g PO'],
        verifiedChecklist: ['Vital signs checked and clinically stable'],
        checklistExceptions: 'Belongings collected by family earlier',
      ),
    );

    final done = await order('disp_5');
    expect(done.status, 'executed');
    // What the clinician ordered is left as ordered.
    expect(done.checklistItems, ['Vitals Stable (<2h)']);
    expect(done.execution?.conditionAtDischarge, 'Improved');
    expect(done.execution?.takeHomeMedications, ['Paracetamol 1 g PO']);
    expect(done.execution?.checklistExceptions,
        'Belongings collected by family earlier');
  });

  test('a referral is dispatched once, then handed over through a discharge',
      () async {
    await placeOrder(
      'ref_1',
      disposition: EncounterDisposition.referToHospital,
      receivingFacility: 'Al-Shifa Hospital',
    );

    await db.dispatchDispositionOrder('ref_1');
    expect((await order('ref_1')).status, 'dispatched');
    await expectLater(db.dispatchDispositionOrder('ref_1'), throwsStateError);

    await executeOrder('ref_1', disposition: EncounterDisposition.referToHospital);
    final enc = await encounter(erId);
    expect(enc.disposition, EncounterDisposition.referToHospital);
    // The handover named no facility, so the order's is recorded.
    expect(enc.referredHospitalName, 'Al-Shifa Hospital');
    expect((await order('ref_1')).status, 'executed');
  });

  test('only a referral is dispatched', () async {
    await placeOrder('disp_6');

    await expectLater(db.dispatchDispositionOrder('disp_6'), throwsStateError);
  });

  test('a referral keeps its facility apart from its department', () {
    final original = DispositionActionOrder(
      id: 'ref_2',
      patientId: 'patient_1',
      encounterId: 'enc_1',
      planId: 'plan_1',
      createdAt: DateTime(2026, 9, 11),
      updatedAt: DateTime(2026, 9, 11),
      disposition: EncounterDisposition.referToHospital,
      receivingFacility: 'Al-Shifa Hospital',
      targetDepartment: 'Neurosurgery',
      transportMode: 'ICRC Ambulance',
      execution: const DispositionExecution(escortPersonnel: 'Nurse Only'),
    );

    final copy = DispositionActionOrder.fromMap(original.toMap());
    expect(copy.receivingFacility, 'Al-Shifa Hospital');
    expect(copy.targetDepartment, 'Neurosurgery');
    expect(copy.transportMode, 'ICRC Ambulance');
    expect(copy.execution?.escortPersonnel, 'Nurse Only');
    expect(copy.title, 'Disposition: External Referral to Al-Shifa Hospital');

    // Before receivingFacility, a referral's hospital was kept as destination,
    // which was read as a ward.
    final older = DispositionActionOrder.fromMap({
      ...original.toMap(),
      'receivingFacility': null,
      'destination': 'Old Hospital',
    });
    expect(older.receivingFacility, 'Old Hospital');
    expect(older.targetWardName, isNull);
  });

  test('an encounter holds one open disposition order', () async {
    await placeOrder('disp_7');

    await expectLater(placeOrder('disp_8'), throwsStateError);

    // Cancelled, the first no longer stands in the way.
    await db.updateActionStatus(
      collectionName: ActionCategory.disposition.collectionName,
      actionId: 'disp_7',
      newStatus: 'cancelled',
    );
    await placeOrder('disp_8');
    expect((await order('disp_7')).isOpen, isFalse);
    expect((await order('disp_8')).isOpen, isTrue);
  });

  test('reverting a visit end removes its follow-up and reopens its order',
      () async {
    await placeOrder('disp_10', disposition: EncounterDisposition.scheduleOpd);
    await executeOrder(
      'disp_10',
      disposition: EncounterDisposition.scheduleOpd,
      opdDate: DateTime(2026, 9, 14),
      // Written onto the follow-up with it, so it goes with it.
      opdReason: 'Wound check',
      execution: const DispositionExecution(conditionAtDischarge: 'Stable'),
    );
    expect(await followUps(), hasLength(1));

    await db.revertEncounterDischarge(erId, reason: 'Ended in error');

    final enc = await encounter(erId);
    expect(enc.dischargeDateTime, isNull);
    expect(enc.disposition, isNull);
    expect(enc.followUpEncounterId, isNull);
    expect(await followUps(), isEmpty);
    final reopened = await order('disp_10');
    expect(reopened.status, 'ordered');
    expect(reopened.execution, isNull);
  });

  test('a follow-up with records of its own stops the revert', () async {
    await placeOrder('disp_11', disposition: EncounterDisposition.inpatientAdmission);
    await executeOrder('disp_11',
        disposition: EncounterDisposition.inpatientAdmission, wardId: 'ward_a');
    final admission = (await followUps()).single;
    await placeOrder('disp_13', onEncounter: admission.id);

    await expectLater(db.revertEncounterDischarge(erId, reason: 'Ended in error'), throwsStateError);

    // Nothing was reverted.
    expect((await encounter(erId)).dischargeDateTime, isNotNull);
    expect(await followUps(), hasLength(1));
  });

  test('a visit that has not ended has nothing to revert', () async {
    await expectLater(db.revertEncounterDischarge(erId, reason: 'Ended in error'), throwsStateError);
  });
}
