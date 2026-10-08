// A dose comes off the shelf as it is charted, once, and goes back when the
// charting is corrected (medication_administration_stock, 20261220200002):
// the patient's own supply first, else the ward's shelf.

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/pharmacy_stock.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';

void main() {
  setUp(Get.reset);
  final now = DateTime.now();
  final nextYear = now.add(const Duration(days: 365));
  const ward = 'ward_1';

  late MockDatabaseService db;
  late String encounterId;
  late String patientId;

  setUp(() async {
    db = MockDatabaseService();
    patientId = (await db.getPatientsOnce()).first.id;
    encounterId = await db.addEncounter(ClinicalService(
      id: '', patientId: patientId, type: ServiceType.admission, timestamp: now, wardId: ward,
    ));
  });

  // Paracetamol 500 mg tablets: a 1 g dose is two tablets.
  Future<String> paracetamol() => db.createMedicationOrder(MedicationOrder(
        id: '',
        patientId: patientId,
        encounterId: encounterId,
        planId: 'plan1',
        medicationId: 'Paracetamol 500 mg',
        medicationName: 'Paracetamol 500 mg',
        dose: '1000',
        unit: 'mg',
        route: 'PO',
        schedule: const MedicationSchedule(kind: ScheduleKind.oneTime),
        startAt: now.subtract(const Duration(minutes: 10)),
        createdAt: now,
        updatedAt: now,
        drugProductId: 'dp_2',
      ));

  Future<String> give(String orderId, {String dose = '1000'}) => db.recordMedicationAdministration(
        MedicationAdministrationRecord(
          id: '',
          medicationOrderId: orderId,
          patientId: patientId,
          encounterId: encounterId,
          administeredTime: now.subtract(const Duration(minutes: 5)),
          doseGiven: dose,
          administeredDoseUnit: 'mg',
          routeUsed: 'PO',
          status: AdministrationStatus.given,
          createdAt: now,
        ),
      );

  Future<double> onShelf() async => (await db.getStockItemsStream().first)
      .where((i) => i.location == wardLocation(ward))
      .fold<double>(0, (sum, i) => sum + i.quantityOnHand);

  /// The pharmacy's batch, with [quantity] of it moved to the ward's shelf.
  Future<String> stockTheWard(double quantity) async {
    final id = await db.receiveStock(drugProductId: 'dp_2', batchNumber: 'PCM-1', expiryDate: nextYear, quantity: 100);
    await db.transferStock(stockItemId: id, toLocation: wardLocation(ward), quantity: quantity);
    return id;
  }

  Future<double?> supplyOf(String orderId) async =>
      (await db.getMedicationOrdersForEncounterOnce(encounterId))
          .firstWhere((o) => o.id == orderId)
          .supply
          ?.quantityOnWard;

  test('a dose comes off the ward shelf as it is charted, and goes back when entered in error', () async {
    await stockTheWard(20);
    final orderId = await paracetamol();
    final adminId = await give(orderId);
    expect(await onShelf(), 18, reason: 'two tablets, once, with no second call');

    await db.amendMedicationAdministration(adminId, to: AdministrationStatus.enteredInError, reason: 'Wrong patient');
    expect(await onShelf(), 20);
  });

  test("a dose from the patient's own supply leaves the ward shelf alone", () async {
    final pharmacyBatch = await stockTheWard(20);
    final orderId = await paracetamol();
    await db.dispenseMedication(
        orderId: orderId, kind: DispenseKind.initial, quantity: 10, unit: 'tablet', stockItemId: pharmacyBatch);
    final adminId = await give(orderId);
    expect(await supplyOf(orderId), 8);
    expect(await onShelf(), 20);

    await db.amendMedicationAdministration(adminId,
        to: AdministrationStatus.given, reason: 'Half the dose was given', doseGiven: '500');
    expect(await supplyOf(orderId), 9, reason: 'two back, one taken');
  });

  test('a ward that holds too little does not stop the dose, and takes nothing', () async {
    await stockTheWard(1);
    final orderId = await paracetamol();
    await give(orderId);
    expect(await onShelf(), 1);
  });
}
