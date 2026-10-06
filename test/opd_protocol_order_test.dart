// A nurse places the clinic's protocol tests (the dipstick, the malaria RDT,
// the glucose) before the doctor sees the patient: only those the clinic
// marked, only on an open outpatient visit, in the attending's name. The
// mock mirrors place_protocol_order (20261123100000).

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/opd_quick_order.dart';
import 'package:icrc_fieldhospital/data/models/outpatient_clinic.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';

final _at = DateTime(2026, 10, 6, 9);

const _dipstick = OpdQuickOrder(
  id: 'urine-dipstick',
  kind: OpdQuickOrderKind.laboratory,
  label: 'Urine dipstick',
  tests: ['Urine dipstick'],
  nurseProtocol: true,
);
const _cbc = OpdQuickOrder(
  id: 'cbc',
  kind: OpdQuickOrderKind.laboratory,
  label: 'CBC',
  tests: ['CBC'],
);

void main() {
  group('the quick order', () {
    test('nurseProtocol is kept for a test, and means nothing on a drug', () {
      final back = OpdQuickOrder.fromMap(_dipstick.toMap());
      expect(back.nurseProtocol, isTrue);
      expect(back.isNurseProtocol, isTrue);
      expect(_cbc.toMap().containsKey('nurseProtocol'), isFalse);

      const drug = OpdQuickOrder(
        id: 'para',
        kind: OpdQuickOrderKind.medication,
        label: 'Paracetamol',
        dose: '1 g',
        nurseProtocol: true,
      );
      expect(drug.isNurseProtocol, isFalse);
      expect(drug.toMap().containsKey('nurseProtocol'), isFalse);
    });
  });

  group('placing one', () {
    late MockDatabaseService db;
    late String visitId;

    setUp(() async {
      db = MockDatabaseService();
      await db.addOutpatientClinic(OutpatientClinic(
        id: 'c1',
        name: 'General OPD',
        code: 'GOPD',
        availableDays: const [],
        startTime: '08:00',
        endTime: '14:00',
        createdAt: _at,
        quickOrders: const [_dipstick, _cbc],
      ));
      visitId = await db.addEncounter(ClinicalService(
        id: 'v1',
        patientId: 'p1',
        type: ServiceType.opd,
        timestamp: _at,
        clinicId: 'c1',
        attendingId: 'dr1',
      ));
    });

    Future<List<LabActionOrder>> labs() async =>
        (await db.getActionsForEncounterStream(visitId).first).whereType<LabActionOrder>().toList();

    test('a protocol test is placed in the attending\'s name, and says so', () async {
      final id = await db.placeProtocolOrder(encounterId: visitId, quickOrderId: 'urine-dipstick');
      final order = (await labs()).single;
      expect(order.id, id);
      expect(order.tests, ['Urine dipstick']);
      expect(order.requestedById, 'dr1');
      expect(order.protocol?.quickOrderId, 'urine-dipstick');
    });

    test('a second tap while it is open is the same order', () async {
      final first = await db.placeProtocolOrder(encounterId: visitId, quickOrderId: 'urine-dipstick');
      final second = await db.placeProtocolOrder(encounterId: visitId, quickOrderId: 'urine-dipstick');
      expect(second, first);
      expect(await labs(), hasLength(1));
    });

    test('a test not on the protocol is the doctor\'s to order', () async {
      await expectLater(
        db.placeProtocolOrder(encounterId: visitId, quickOrderId: 'cbc'),
        throwsA(isA<StateError>()),
      );
      expect(await labs(), isEmpty);
    });

    test('not on a visit that is over or not yet arrived at', () async {
      final booked = await db.addEncounter(ClinicalService(
        id: 'v2',
        patientId: 'p1',
        type: ServiceType.opd,
        timestamp: _at.add(const Duration(days: 1)),
        clinicId: 'c1',
        isAdmissionScheduled: true,
      ));
      await db.setOpdVisitState(booked, OpdVisitState.noShow);
      await expectLater(
        db.placeProtocolOrder(encounterId: booked, quickOrderId: 'urine-dipstick'),
        throwsA(isA<StateError>()),
      );
    });
  });
}
