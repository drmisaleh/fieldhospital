import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/fluid_calculators.dart';
import 'package:icrc_fieldhospital/data/models/fluid_posting.dart';
import 'package:icrc_fieldhospital/data/models/fluid_record.dart';

final _now = DateTime(2026, 9, 11, 12);

FluidRecord _record(FluidDirection direction, FluidCategory category, double volume, Duration ago) {
  return FluidRecord(
    id: 'r${ago.inMinutes}$volume',
    patientId: 'p',
    encounterId: 'e',
    timestamp: _now.subtract(ago),
    direction: direction,
    category: category,
    volume: volume,
  );
}

MedicationOrder _toOrder(FluidOrderDraft d) => d.toOrder(
      id: 'o1',
      patientId: 'p',
      encounterId: 'e',
      planId: 'plan',
      startAt: _now,
    );

List<String> _blocks(FluidOrderDraft d, {bool? paediatric, List<MedicationOrder> active = const []}) =>
    FluidSafety.check(d, now: _now, isPaediatric: paediatric, activeOrders: active)
        .where((w) => w.blocks)
        .map((w) => w.message)
        .toList();

List<String> _warnings(FluidOrderDraft d,
        {bool? paediatric, List<FluidRecord> records = const [], List<MedicationOrder> active = const []}) =>
    FluidSafety.check(d, now: _now, isPaediatric: paediatric, recentRecords: records, activeOrders: active)
        .where((w) => w.level == FluidWarningLevel.warn)
        .map((w) => w.message)
        .toList();

final _saline = FluidFormulary.byName('0.9% Sodium Chloride')!;

void main() {
  group('FluidCalc', () {
    test('Holliday–Segar 4-2-1', () {
      expect(FluidCalc.hollidaySegarMlPerHr(8), 32);
      expect(FluidCalc.hollidaySegarMlPerHr(15), 50);
      expect(FluidCalc.hollidaySegarMlPerHr(70), 110);
    });

    test('adult maintenance, bolus rate, weight, deficit, albumin', () {
      expect(FluidCalc.adultMaintenanceMlPerHr(72), 75);
      expect(FluidCalc.rateMlPerHr(500, 30), 1000);
      expect(FluidCalc.weightBasedVolumeMl(30, 70), 2100);
      expect(FluidCalc.deficitVolumeMl(5, 20), 1000);
      expect(FluidCalc.albuminGramsForParacentesis(6), 48);
      expect(FluidCalc.albuminVolumeMl(48, 20), 240);
    });

    test('replacement counts only that output within the window', () {
      final records = [
        _record(FluidDirection.output, FluidCategory.nasogastric, 200, const Duration(hours: 1)),
        _record(FluidDirection.output, FluidCategory.nasogastric, 120, const Duration(hours: 3)),
        _record(FluidDirection.output, FluidCategory.nasogastric, 500, const Duration(hours: 6)),
        _record(FluidDirection.output, FluidCategory.urine, 400, const Duration(hours: 1)),
      ];
      expect(
        FluidCalc.replacementVolumeMl(records,
            output: FluidCategory.nasogastric, hours: 4, until: _now),
        320,
      );
    });
  });

  group('FluidOrderDraft becomes an order', () {
    test('a weight-based bolus is one dose of mL/kg x weight, at its pump rate', () {
      final draft = FluidOrderDraft(
        purpose: FluidPurpose.bolus,
        product: _saline,
        doseMlPerKg: 30,
        weightKg: 70,
        durationMinutes: 30,
      );
      expect(draft.effectiveVolumeMl, 2100);
      expect(draft.effectiveRateMlPerHr, 4200);

      final order = _toOrder(draft);
      expect(order.therapyCategory, TherapyCategory.ivFluid);
      expect(order.schedule.kind, ScheduleKind.oneTime);
      expect(order.course.kind, CourseKind.singleDose);
      expect(order.dose, '2100');
      expect(order.unit, 'mL');
      expect(order.fluidProfile?.purpose, FluidPurpose.bolus);
      expect(order.fluidProfile?.bolusDurationMinutes, 30);
      expect(order.fluidProfile?.doseMlPerKg, 30);
      expect(order.fluidProfile?.weightKgUsed, 70);
      expect(order.instructions, contains('4200 mL/hr'));

      final back = FluidOrderDraft.fromOrder(order);
      expect(back.purpose, FluidPurpose.bolus);
      expect(back.effectiveVolumeMl, 2100);
      expect(back.durationMinutes, 30);
    });

    test('maintenance is a continuous infusion waiting on hold at its rate', () {
      final order = _toOrder(FluidOrderDraft(
        purpose: FluidPurpose.maintenance,
        product: _saline,
        volumeMl: 1000,
        rateMlPerHr: 110,
      ));
      expect(order.schedule.kind, ScheduleKind.continuous);
      expect(order.infusionRate, '110 mL/hr');
      expect(order.status, MedicationOrderStatus.onHold);
      expect(order.currentInfusionStatus, 'paused');
      expect(MedicationInfusionState.mlPerHour(order.infusionRate), 110);
    });

    test('a transfusion is a blood product whose given dose posts its volume', () {
      final order = _toOrder(FluidOrderDraft(
        purpose: FluidPurpose.transfusion,
        product: FluidFormulary.forComponent(BloodComponent.prbc),
        durationMinutes: 120,
        blood: const BloodProductDetails(
          component: BloodComponent.prbc,
          units: 2,
          volumeMlPerUnit: 280,
          maxDurationMinutes: 120,
          indication: 'Hb 6.1 g/dL',
          consentRecorded: true,
        ),
      ));
      expect(order.therapyCategory, TherapyCategory.bloodProduct);
      expect(order.fluidProfile?.fluidClass, FluidClass.bloodComponent);
      expect(order.fluidProfile?.blood?.units, 2);
      expect(order.dose, '560');

      final restored = MedicationOrder.fromMap(order.toMap(), docId: 'o1');
      expect(restored.fluidProfile?.blood?.maxDurationMinutes, 120);
      expect(restored.fluidProfile?.blood?.consentRecorded, isTrue);

      final given = MedicationAdministrationRecord(
        id: 'm1',
        medicationOrderId: 'o1',
        patientId: 'p',
        encounterId: 'e',
        doseGiven: order.dose,
        routeUsed: 'IV',
        status: AdministrationStatus.given,
        createdAt: _now,
      );
      expect(FluidPosting.discreteVolumeMl(order, given), 560);
      expect(FluidPosting.categoryFor(order), FluidCategory.bloodProduct);
    });

    test('replacement is given every window hours', () {
      final order = _toOrder(const FluidOrderDraft(
        purpose: FluidPurpose.replacement,
        product: FluidProduct('0.9% Sodium Chloride', FluidClass.crystalloidIsotonic, [1000]),
        volumeMl: 320,
        replaceOutput: FluidCategory.nasogastric,
        replacementRatio: 1,
        replacementWindowHours: 4,
      ));
      expect(order.schedule.kind, ScheduleKind.fixedInterval);
      expect(order.schedule.intervalHours, 4);
      expect(order.instructions, contains('nasogastric'));
      expect(order.fluidProfile?.replaceOutput, 'nasogastric');
    });
  });

  group('FluidSafety', () {
    test('a weight-based dose with no weight is blocked', () {
      expect(
        _blocks(FluidOrderDraft(
            purpose: FluidPurpose.bolus, product: _saline, doseMlPerKg: 20, durationMinutes: 30)),
        contains(startsWith('A weight is needed')),
      );
    });

    test('a complete bolus has nothing blocking', () {
      expect(
        _blocks(FluidOrderDraft(
            purpose: FluidPurpose.bolus, product: _saline, volumeMl: 500, durationMinutes: 30)),
        isEmpty,
      );
    });

    test('HES needs a written justification', () {
      final hes = FluidFormulary.byName('Hydroxyethyl Starch 6% (HES)');
      final draft = FluidOrderDraft(
          purpose: FluidPurpose.volumeExpansion, product: hes, volumeMl: 500, durationMinutes: 60);
      expect(_blocks(draft), contains(startsWith('HES is contraindicated')));
      final justified = FluidOrderDraft(
          purpose: FluidPurpose.volumeExpansion,
          product: hes,
          volumeMl: 500,
          durationMinutes: 60,
          justification: 'Only colloid in stock, haemorrhagic shock');
      expect(_blocks(justified), isEmpty);
      expect(_warnings(justified), isNotEmpty);
    });

    test('hypotonic maintenance in a child is warned about', () {
      final draft = FluidOrderDraft(
        purpose: FluidPurpose.maintenance,
        product: FluidFormulary.byName('0.18% Sodium Chloride + 4% Dextrose'),
        volumeMl: 500,
        rateMlPerHr: 40,
      );
      expect(_warnings(draft, paediatric: true), contains(startsWith('Hypotonic maintenance')));
      expect(_warnings(draft, paediatric: false), isEmpty);
    });

    test('potassium over the peripheral limit or rate is warned about', () {
      final draft = FluidOrderDraft(
        purpose: FluidPurpose.maintenance,
        product: _saline,
        volumeMl: 1000,
        rateMlPerHr: 250,
        potassiumMmolPerL: 60,
      );
      final w = _warnings(draft);
      expect(w, contains(startsWith('Potassium over 40')));
      expect(w, contains(startsWith('Potassium would run at 15.0')));
    });

    test('blood: no more than 240 minutes a unit, consent, and a reason for emergency blood', () {
      FluidOrderDraft blood({int minutes = 120, bool consent = true, CrossmatchStatus xm = CrossmatchStatus.crossmatched, String? reason}) =>
          FluidOrderDraft(
            purpose: FluidPurpose.transfusion,
            product: FluidFormulary.forComponent(BloodComponent.prbc),
            durationMinutes: minutes,
            blood: BloodProductDetails(
              component: BloodComponent.prbc,
              units: 1,
              volumeMlPerUnit: 280,
              maxDurationMinutes: minutes,
              crossmatchStatus: xm,
              indication: 'Active bleeding',
              consentRecorded: consent,
              emergencyReason: reason,
            ),
          );
      expect(_blocks(blood()), isEmpty);
      expect(_blocks(blood(minutes: 300)), contains(startsWith('Each unit must be completed within 240')));
      expect(_blocks(blood(consent: false)), contains(startsWith('Record that consent')));
      expect(_blocks(blood(xm: CrossmatchStatus.emergencyUncrossmatchedONeg)),
          contains(startsWith('Give the reason for emergency')));
      expect(_blocks(blood(xm: CrossmatchStatus.emergencyUncrossmatchedONeg, reason: 'Exsanguinating')),
          isEmpty);
    });

    test('a second maintenance fluid and a heavy day are warned about', () {
      final existing = _toOrder(FluidOrderDraft(
          purpose: FluidPurpose.maintenance, product: _saline, volumeMl: 1000, rateMlPerHr: 100));
      final draft = FluidOrderDraft(
          purpose: FluidPurpose.maintenance, product: _saline, volumeMl: 1000, rateMlPerHr: 125, weightKg: 60);
      final records = [
        _record(FluidDirection.input, FluidCategory.ivFluid, 2000, const Duration(hours: 6)),
      ];
      final w = _warnings(draft, records: records, active: [existing]);
      expect(w, contains(contains('already ordered as maintenance fluid')));
      expect(w, contains(startsWith('Projected intake over 24 h is about 5000 mL')));
    });
  });

  test('PrescribingMode follows the order', () {
    final albumin = _toOrder(FluidOrderDraft(
      purpose: FluidPurpose.volumeExpansion,
      product: FluidFormulary.byName('Albumin 20%'),
      volumeMl: 100,
      durationMinutes: 30,
    ));
    expect(PrescribingMode.of(albumin), PrescribingMode.bloodAndColloids);
    expect(albumin.therapyCategory, TherapyCategory.ivFluid);
    expect(PrescribingMode.of(null), PrescribingMode.medication);
  });
}
