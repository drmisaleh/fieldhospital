import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';

/// Re-saving an ER visit's end-of-visit form runs executeEncounterDischarge
/// again. It has to update the follow-up the first save made, replace it when
/// the disposition changed kind, and never leave two.
void main() {
  late MockDatabaseService db;
  late String erId;

  Future<ClinicalService> encounter(String id) async =>
      (await db.getAllEncountersStream().first).firstWhere((e) => e.id == id);

  Future<List<ClinicalService>> followUps() async =>
      (await db.getAllEncountersStream().first)
          .where((e) => e.parentEncounterId == erId)
          .toList();

  Future<void> endVisit(
    EncounterDisposition disposition, {
    bool isImmediate = true,
    DateTime? opdDate,
    DateTime? scheduledDate,
    String? wardId,
    DateTime? dischargeDateTime,
  }) =>
      db.executeEncounterDischarge(
        encounterId: erId,
        patientId: 'patient_1',
        disposition: disposition,
        isImmediate: isImmediate,
        opdFollowUpDate: opdDate,
        scheduledAdmissionDate: scheduledDate,
        wardId: wardId,
        dischargeDateTime: dischargeDateTime,
        executedById: 'nurse_1',
      );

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

  test('re-saving an OPD follow-up moves it rather than booking a second',
      () async {
    await endVisit(EncounterDisposition.scheduleOpd, opdDate: DateTime(2026, 9, 13));
    await endVisit(EncounterDisposition.scheduleOpd, opdDate: DateTime(2026, 9, 20));

    final opd = (await followUps()).single;
    expect(opd.type, ServiceType.opd);
    expect(opd.admissionDateTime, DateTime(2026, 9, 20));
    expect((await encounter(erId)).followUpEncounterId, opd.id);
  });

  test('re-saving an admission changes its ward rather than admitting twice',
      () async {
    await endVisit(EncounterDisposition.inpatientAdmission, wardId: 'ward_a');
    await endVisit(EncounterDisposition.inpatientAdmission, wardId: 'ward_b');

    final admission = (await followUps()).single;
    expect(admission.type, ServiceType.admission);
    expect(admission.isAdmissionScheduled, isFalse);
    expect(admission.wardNumber, 'ward_b');
  });

  test('changing the disposition replaces the follow-up with the new kind',
      () async {
    await endVisit(EncounterDisposition.scheduleOpd, opdDate: DateTime(2026, 9, 13));
    await endVisit(
      EncounterDisposition.inpatientAdmission,
      isImmediate: false,
      scheduledDate: DateTime(2026, 9, 17),
    );

    final scheduled = (await followUps()).single;
    expect(scheduled.type, ServiceType.admission);
    expect(scheduled.isAdmissionScheduled, isTrue);
    expect(scheduled.admissionDateTime, DateTime(2026, 9, 17));
    expect((await encounter(erId)).followUpEncounterId, scheduled.id);
  });

  test('a disposition with no follow-up removes the one a previous save made',
      () async {
    await endVisit(EncounterDisposition.scheduleOpd, opdDate: DateTime(2026, 9, 13));
    await endVisit(EncounterDisposition.dischargeHome);

    expect(await followUps(), isEmpty);
    expect((await encounter(erId)).followUpEncounterId, isNull);
  });

  test('a re-save keeps the time the patient actually left', () async {
    final leftAt = DateTime(2026, 9, 10, 12, 30);
    await endVisit(EncounterDisposition.dischargeHome, dischargeDateTime: leftAt);
    await endVisit(EncounterDisposition.dischargeHome);

    expect((await encounter(erId)).dischargeDateTime, leftAt);
  });

  test('an order that cannot be marked executed stops the discharge',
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
}
