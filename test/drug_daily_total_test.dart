// A drug's 24-hour ceiling is across every form (20261112100000):
// DrugDailyTotal adds a patient's orders of it up, and the pharmacy queue
// says which patients are over.

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/drug.dart';
import 'package:icrc_fieldhospital/data/models/drug_daily_total.dart';
import 'package:icrc_fieldhospital/data/models/drug_product.dart';
import 'package:icrc_fieldhospital/data/models/pharmacy_queue.dart';

const paracetamol = Drug(id: 'drug_pct', name: 'Paracetamol', maxDailyDose: 4, maxDailyDoseUnit: 'g');
const tablet = DrugProduct(
  id: 'dp_tab', drugId: 'drug_pct', genericName: 'Paracetamol', form: DrugForm.tablet, strength: '500 mg',
  doseUnit: 'mg', routes: ['PO'], dispensingUnit: 'tablet',
);
const infusion = DrugProduct(
  id: 'dp_inf', drugId: 'drug_pct', genericName: 'Paracetamol', form: DrugForm.infusion, strength: '1 g/100 mL',
  doseUnit: 'g', routes: ['IV'], dispensingUnit: 'bottle',
);

MedicationOrder order(
  String id, {
  String dose = '1',
  String unit = 'g',
  MedicationSchedule schedule = const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 6),
  String? drugProductId = 'dp_inf',
  String name = 'Paracetamol',
  MedicationOrderStatus status = MedicationOrderStatus.active,
  MedicationOrderKind kind = MedicationOrderKind.administered,
  String encounterId = 'e1',
}) {
  final at = DateTime(2026, 10, 4, 8);
  return MedicationOrder(
    id: id, patientId: 'p1', encounterId: encounterId, planId: 'plan', medicationId: name, medicationName: name,
    dose: dose, unit: unit, route: 'IV', schedule: schedule, startAt: at, createdAt: at, updatedAt: at,
    status: status, drugProductId: drugProductId, orderKind: kind,
  );
}

void main() {
  group('amountIn24h', () {
    test('a scheduled dose times its doses a day, in the ceiling\'s unit', () {
      expect(DrugDailyTotal.amountIn24h(order('a'), 'g'), 4);
      expect(DrugDailyTotal.amountIn24h(order('a', dose: '500', unit: 'mg'), 'g'), 2);
      expect(DrugDailyTotal.amountIn24h(order('a', dose: '1', unit: 'tablets'), 'g'), isNull, reason: "tablets don't convert");
    });

    test("a PRN by its own limit, else its dose limit, else its minimum interval", () {
      MedicationOrder prn(MedicationSchedule s) => order('p', dose: '500', unit: 'mg', schedule: s);
      expect(DrugDailyTotal.amountIn24h(prn(const MedicationSchedule(
          kind: ScheduleKind.prn, maxDoseAmountPer24h: 3, maxDoseUnit: 'g', minIntervalMinutes: 240)), 'g'), 3);
      expect(DrugDailyTotal.amountIn24h(prn(const MedicationSchedule(kind: ScheduleKind.prn, maxDosesPer24h: 4)), 'g'), 2);
      expect(DrugDailyTotal.amountIn24h(prn(const MedicationSchedule(kind: ScheduleKind.prn, minIntervalMinutes: 360)), 'g'), 2);
      expect(DrugDailyTotal.amountIn24h(prn(const MedicationSchedule(kind: ScheduleKind.prn)), 'g'), isNull);
    });

    test('a single dose once; a continuous infusion cannot be known', () {
      expect(DrugDailyTotal.amountIn24h(order('s', schedule: const MedicationSchedule(kind: ScheduleKind.oneTime)), 'g'), 1);
      expect(DrugDailyTotal.amountIn24h(order('c', schedule: const MedicationSchedule(kind: ScheduleKind.continuous)), 'g'),
          isNull);
    });
  });

  group('DrugDailyTotal.of', () {
    test('adds every live form together, and says when that passes the ceiling', () {
      final total = DrugDailyTotal.of(paracetamol, [
        order('iv'), // 1 g Q6H = 4 g
        order('po', dose: '500', unit: 'mg', drugProductId: 'dp_tab',
            schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 12)), // 1 g
        order('stopped', status: MedicationOrderStatus.discontinued),
        order('home', kind: MedicationOrderKind.prescription),
        order('other', name: 'Ibuprofen', drugProductId: null),
      ], products: const [tablet, infusion])!;
      expect(total.counted.map((c) => c.$1.id), ['iv', 'po']);
      expect(total.total, 5);
      expect(total.isOver, isTrue);
      expect(DrugDailyTotal.format(total.total, total.unit), '5 g');
    });

    test('an order typed by name counts as the drug', () {
      final total = DrugDailyTotal.of(paracetamol, [order('typed', drugProductId: null, name: 'paracetamol')])!;
      expect(total.counted.single.$1.id, 'typed');
      expect(total.isOver, isFalse, reason: 'exactly at the ceiling is not over it');
    });

    test('a draft takes the place of the order it changes', () {
      final existing = order('iv');
      final draft = order('', dose: '500', unit: 'mg');
      final total = DrugDailyTotal.of(paracetamol, [existing], draft: draft, replacing: 'iv', products: const [infusion])!;
      expect(total.counted.single.$1, same(draft));
      expect(total.total, 2);
    });

    test('nothing without a ceiling, or without an order of the drug', () {
      expect(DrugDailyTotal.of(const Drug(name: 'Paracetamol'), [order('iv')]), isNull);
      expect(DrugDailyTotal.of(paracetamol, [order('x', name: 'Morphine', drugProductId: null)]), isNull);
    });
  });

  group('the pharmacy queue', () {
    final ward = ClinicalService(
      id: 'e1', patientId: 'p1', type: ServiceType.admission, timestamp: DateTime(2026, 10, 1),
      wardNumber: 'Surgical Ward', bedNumber: '3',
    );
    final items = PharmacyQueue.build(
      orders: [
        order('iv').copyWith(verificationStatus: VerificationStatus.pending),
        order('po', dose: '500', unit: 'mg', drugProductId: 'dp_tab',
                schedule: const MedicationSchedule(kind: ScheduleKind.fixedInterval, intervalHours: 6))
            .copyWith(verificationStatus: VerificationStatus.verified),
      ],
      patientNames: {'p1': 'Amina'},
      encounters: [ward],
      products: const [tablet, infusion],
    );

    test('flags a patient whose forms of a drug together pass its ceiling', () {
      final patient = PharmacyQueue.group(items, drugs: const [paracetamol], products: const [tablet, infusion])
          .single
          .patients
          .single;
      expect(patient.overCeiling.single.total, 6);
      expect(items.every(patient.isOverCeiling), isTrue);
    });

    test('a filter showing one order still adds up all of them', () {
      final shown = PharmacyQueue.apply(items, filter: PharmacyQueueFilter.needsVerification);
      expect(shown, hasLength(1));
      final patient = PharmacyQueue.group(
        shown,
        drugs: const [paracetamol],
        products: const [tablet, infusion],
        everything: items,
      ).single.patients.single;
      expect(patient.overCeiling.single.total, 6);
    });

    test('says nothing without the drugs', () {
      expect(PharmacyQueue.group(items).single.patients.single.overCeiling, isEmpty);
    });
  });
}
