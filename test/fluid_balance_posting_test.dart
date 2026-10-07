import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/fluid_posting.dart';
import 'package:icrc_fieldhospital/data/models/fluid_record.dart';
import 'package:icrc_fieldhospital/data/models/medication_models.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/medication_controller.dart';

final _day = DateTime(2026, 9, 11);

MedicationOrder _order({
  String id = 'o1',
  TherapyCategory therapy = TherapyCategory.ivFluid,
  FluidClass fluidClass = FluidClass.crystalloidIsotonic,
  ScheduleKind kind = ScheduleKind.oneTime,
  String dose = '500',
  String unit = 'mL',
  double? diluent,
  String name = "Ringer's Lactate",
}) {
  return MedicationOrder(
    id: id,
    patientId: 'p',
    encounterId: 'e',
    planId: 'plan',
    medicationId: name,
    medicationName: name,
    dose: dose,
    unit: unit,
    route: 'IV',
    schedule: MedicationSchedule(kind: kind),
    therapyCategory: therapy,
    fluidProfile: therapy == TherapyCategory.medication
        ? null
        : FluidProfile(purpose: FluidPurpose.bolus, fluidClass: fluidClass),
    diluentVolumeMl: diluent,
    startAt: _day,
    createdAt: _day,
    updatedAt: _day,
  );
}

MedicationAdministrationRecord _mar(
  String orderId, {
  AdministrationStatus status = AdministrationStatus.given,
  String dose = '500',
  String? unit,
}) {
  return MedicationAdministrationRecord(
    id: '',
    medicationOrderId: orderId,
    patientId: 'p',
    encounterId: 'e',
    administeredTime: _day.add(const Duration(hours: 10)),
    doseGiven: dose,
    administeredDoseUnit: unit,
    routeUsed: 'IV',
    status: status,
    createdAt: _day,
  );
}

void main() {
  group('FluidPosting.discreteVolumeMl', () {
    test('a given fluid dose in mL counts its dose', () {
      expect(FluidPosting.discreteVolumeMl(_order(), _mar('o1')), 500);
    });

    test('a dose that was not given counts nothing', () {
      for (final status in [
        AdministrationStatus.held,
        AdministrationStatus.refused,
        AdministrationStatus.missed,
      ]) {
        expect(FluidPosting.discreteVolumeMl(_order(), _mar('o1', status: status)), isNull);
      }
    });

    test('a dose not in plain mL counts nothing', () {
      expect(
        FluidPosting.discreteVolumeMl(
            _order(dose: '30', unit: 'mL/kg'), _mar('o1', dose: '30', unit: 'mL/kg')),
        isNull,
      );
      expect(FluidPosting.discreteVolumeMl(_order(), _mar('o1', dose: '500 mL')), isNull);
    });

    test('a drug counts only its diluent', () {
      final drug = _order(therapy: TherapyCategory.medication, dose: '2', unit: 'g');
      expect(FluidPosting.discreteVolumeMl(drug, _mar('o1', dose: '2', unit: 'g')), isNull);
      final diluted = _order(
          therapy: TherapyCategory.medication, dose: '2', unit: 'g', diluent: 100);
      expect(FluidPosting.discreteVolumeMl(diluted, _mar('o1', dose: '2', unit: 'g')), 100);
    });

    test('a continuous infusion is counted by its events instead', () {
      expect(
        FluidPosting.discreteVolumeMl(_order(kind: ScheduleKind.continuous), _mar('o1')),
        isNull,
      );
    });

    test('categories follow the therapy', () {
      expect(FluidPosting.categoryFor(_order()), FluidCategory.ivFluid);
      expect(FluidPosting.categoryFor(_order(fluidClass: FluidClass.parenteralNutrition)),
          FluidCategory.parenteralNutrition);
      expect(
          FluidPosting.categoryFor(_order(
              therapy: TherapyCategory.bloodProduct, fluidClass: FluidClass.bloodComponent)),
          FluidCategory.bloodProduct);
      expect(FluidPosting.categoryFor(_order(therapy: TherapyCategory.medication)),
          FluidCategory.medicationFluid);
    });
  });

  group('Orders and fluid records keep their fluid fields', () {
    test('a fluid order survives a round trip through its map', () {
      final restored = MedicationOrder.fromMap(
          _order(diluent: null).copyWith(diluentVolumeMl: 50).toMap(),
          docId: 'o1');
      expect(restored.therapyCategory, TherapyCategory.ivFluid);
      expect(restored.fluidProfile?.purpose, FluidPurpose.bolus);
      expect(restored.fluidProfile?.fluidClass, FluidClass.crystalloidIsotonic);
      expect(restored.diluentVolumeMl, 50);
    });

    test('an order with no therapy category reads as a medication', () {
      final map = _order(therapy: TherapyCategory.medication).toMap()
        ..remove('therapyCategory');
      expect(MedicationOrder.fromMap(map, docId: 'o1').therapyCategory,
          TherapyCategory.medication);
    });

    test('a posted fluid record survives a round trip through its map', () {
      final from = _day.add(const Duration(hours: 8));
      final record = FluidPosting.entry(
        _order(kind: ScheduleKind.continuous),
        volume: 100,
        timestamp: from.add(const Duration(hours: 1)),
        continuous: true,
        administrationId: 'mar1',
        coversFrom: from,
        coversTo: from.add(const Duration(hours: 1)),
      );
      final restored = FluidRecord.fromMap(record.toMap(), docId: 'f1');
      expect(restored.source, FluidRecordSource.infusion);
      expect(restored.isAutomatic, isTrue);
      expect(restored.medicationOrderId, 'o1');
      expect(restored.medicationAdministrationId, 'mar1');
      expect(restored.fluidClass, 'crystalloidIsotonic');
      expect(restored.coversFrom, from);
    });
  });

  group('The mock posts what the MAR gives to the fluid balance', () {
    setUp(Get.reset);

    Future<List<FluidRecord>> balance(MockDatabaseService db) =>
        db.getFluidRecordsForEncounterStream('e').first;

    test('a given fluid dose posts once, linked to its MAR record', () async {
      final db = MockDatabaseService();
      final orderId = await db.createMedicationOrder(_order(id: ''));
      final adminId = await db.recordMedicationAdministration(_mar(orderId));

      final records = await balance(db);
      expect(records, hasLength(1));
      expect(records.single.volume, 500);
      expect(records.single.category, FluidCategory.ivFluid);
      expect(records.single.source, FluidRecordSource.mar);
      expect(records.single.medicationAdministrationId, adminId);
    });

    test('amending a dose to refused cancels its entry; back to given restores it', () async {
      final db = MockDatabaseService();
      final orderId = await db.createMedicationOrder(_order(id: ''));
      final adminId = await db.recordMedicationAdministration(_mar(orderId));

      await db.amendMedicationAdministration(adminId, to: AdministrationStatus.refused, reason: 'Charted in error');
      expect((await balance(db)).single.status, FluidRecordStatus.cancelled);

      await db.amendMedicationAdministration(adminId, to: AdministrationStatus.given, reason: 'It was given');
      expect((await balance(db)).single.status, FluidRecordStatus.active);
    });

    test('a held dose posts nothing until it is amended to given', () async {
      final db = MockDatabaseService();
      final orderId = await db.createMedicationOrder(_order(id: ''));
      final adminId = await db.recordMedicationAdministration(
          _mar(orderId, status: AdministrationStatus.held));
      expect(await balance(db), isEmpty);

      await db.amendMedicationAdministration(adminId, to: AdministrationStatus.given, reason: 'Given late');
      expect((await balance(db)).single.volume, 500);
    });

    test('a drug posts its diluent as medication fluid', () async {
      final db = MockDatabaseService();
      final orderId = await db.createMedicationOrder(_order(
          id: '', therapy: TherapyCategory.medication, name: 'Ceftriaxone',
          dose: '2', unit: 'g', diluent: 100));
      await db.recordMedicationAdministration(_mar(orderId, dose: '2', unit: 'g'));

      final entry = (await balance(db)).single;
      expect(entry.volume, 100);
      expect(entry.category, FluidCategory.medicationFluid);
      expect(entry.notes, 'Ceftriaxone (diluent)');
    });

    test('an infusion posts each counted span once, hourly counts included, '
        'and an event charted late takes back what was counted past it', () async {
      final db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      final medCtrl = Get.put<MedicationController>(MedicationController());
      medCtrl.bindEncounter(patientId: 'p', encounterId: 'e');
      final orderId = await medCtrl.prescribeMedication(_order(
        id: '',
        kind: ScheduleKind.continuous,
        dose: '1000',
        name: 'Maintenance 0.9% Saline',
      ).copyWith(
        schedule: const MedicationSchedule(
          kind: ScheduleKind.continuous,
          infusionRate: '100 mL/hr',
          dosingUnit: 'mL/hr',
          carrierFluid: 'None / Neat',
        ),
      ));
      final t0 = DateTime.now().subtract(const Duration(hours: 5));

      Future<void> event(String type, Duration at) =>
          medCtrl.recordContinuousInfusionAction(
            medicationOrderId: orderId,
            patientId: 'p',
            encounterId: 'e',
            actionType: type,
            rate: '100 mL/hr',
            actionTime: t0.add(at),
          );
      Future<MedicationOrder> reload() async =>
          (await db.getMedicationOrdersForEncounterOnce('e')).firstWhere((o) => o.id == orderId);
      Future<double> counted() async => (await balance(db))
          .where((r) => r.status == FluidRecordStatus.active)
          .fold<double>(0, (sum, r) => sum + r.volume);

      await event('start', Duration.zero);
      expect(await balance(db), isEmpty);

      // The hourly count books the first hour.
      expect(db.accrueRunningInfusions(t0.add(const Duration(hours: 1))), 1);
      expect(await counted(), closeTo(100, 1e-6));
      expect((await reload()).totalVolumeInfusedMl, closeTo(100, 1e-6));

      // A pause charted late, at 30 minutes: the count past it is taken back.
      await event('pause', const Duration(minutes: 30));
      expect(await counted(), closeTo(50, 1e-6));
      expect((await reload()).totalVolumeInfusedMl, closeTo(50, 1e-6));

      // Paused: the hourly count books nothing.
      expect(db.accrueRunningInfusions(t0.add(const Duration(hours: 2))), 0);

      await event('resume', const Duration(hours: 2));
      await event('stop', const Duration(hours: 3));
      expect(await counted(), closeTo(150, 1e-6));
      expect((await reload()).totalVolumeInfusedMl, closeTo(150, 1e-6));

      final stopEntry = (await balance(db))
          .firstWhere((r) => r.medicationAdministrationId != null);
      expect(stopEntry.source, FluidRecordSource.infusion);
      expect(stopEntry.coversFrom, t0.add(const Duration(hours: 2)));
      expect(stopEntry.coversTo, t0.add(const Duration(hours: 3)));
    });
  });
}
