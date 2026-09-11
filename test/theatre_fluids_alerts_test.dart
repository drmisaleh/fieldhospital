import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/fluid_calculators.dart';
import 'package:icrc_fieldhospital/data/models/fluid_integration.dart';
import 'package:icrc_fieldhospital/data/models/fluid_record.dart';
import 'package:icrc_fieldhospital/data/models/surgical_dossier_models.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';

final _end = DateTime(2026, 9, 11, 14, 30);

SurgicalAnesthesiaRecord _anaesthesia({String surgeryId = 'surg_1', int blood = 600}) => SurgicalAnesthesiaRecord(
      id: '',
      surgeryId: surgeryId,
      patientId: 'p',
      encounterId: 'e',
      anesthesiaEndTime: _end,
      crystalloidsMl: 1500,
      colloidsMl: 500,
      bloodProductsMl: blood,
      estimatedBloodLossMl: 900,
      urineOutputMl: 300,
      createdAt: _end,
      updatedAt: _end,
    );

FluidRecord _rec(DateTime at, double ml, {FluidDirection direction = FluidDirection.input, FluidCategory? category}) =>
    FluidRecord(
      id: 'f${at.millisecondsSinceEpoch}$ml',
      patientId: 'p',
      encounterId: 'e',
      timestamp: at,
      direction: direction,
      category: category ?? (direction == FluidDirection.input ? FluidCategory.ivFluid : FluidCategory.urine),
      volume: ml,
    );

void main() {
  group('TheatreFluids', () {
    test('posts fluids and blood in, blood loss and urine out, at the end of anaesthesia', () {
      final entries = TheatreFluids.entries(_anaesthesia());
      expect(entries.map((e) => (e.direction, e.category, e.volume, e.fluidClass)), [
        (FluidDirection.input, FluidCategory.ivFluid, 1500.0, 'crystalloidIsotonic'),
        (FluidDirection.input, FluidCategory.ivFluid, 500.0, null),
        (FluidDirection.input, FluidCategory.bloodProduct, 600.0, 'bloodComponent'),
        (FluidDirection.output, FluidCategory.other, 900.0, null),
        (FluidDirection.output, FluidCategory.urine, 300.0, null),
      ]);
      expect(entries.every((e) => e.source == FluidRecordSource.theatre && e.surgeryId == 'surg_1'), isTrue);
      expect(entries.every((e) => e.timestamp == _end), isTrue);
      expect(TheatreFluids.entries(_anaesthesia(blood: 0)).length, 4, reason: 'a total of 0 posts nothing');
    });
  });

  group('Closing a case, in the mock', () {
    test('posts the totals once; reopening takes them back', () async {
      final db = MockDatabaseService();
      final surgery = SurgeryActionOrder(
        id: 'surg_1',
        patientId: 'p',
        encounterId: 'e',
        planId: 'plan',
        requestedBy: 'Dr. Test',
        procedureName: 'Exploratory Laparotomy',
        status: 'inProgress',
        createdAt: _end,
        updatedAt: _end,
        priority: ActionPriority.urgent,
        urgency: 'urgent',
      );
      await db.addSurgicalRecord(surgery);
      await db.saveSurgicalAnesthesiaRecord(_anaesthesia());

      Future<List<FluidRecord>> theatre({bool activeOnly = true}) async =>
          (await db.getFluidRecordsForEncounterStream('e').first)
              .where((r) => r.source == FluidRecordSource.theatre)
              .where((r) => !activeOnly || r.status == FluidRecordStatus.active)
              .toList();

      await db.updateSurgicalRecord(surgery.copyWith(status: 'completed'));
      var posted = await theatre();
      expect(posted.length, 5);
      expect(FluidBalanceAlerts.cumulativeNetMl(posted), 1400);

      await db.updateSurgicalRecord(surgery.copyWith(status: 'completed'));
      expect((await theatre()).length, 5, reason: 'saving a closed case again posts nothing more');

      await db.updateSurgicalRecord(surgery.copyWith(status: 'postOpRecovery'));
      expect(await theatre(), isEmpty, reason: 'reopening takes the totals back');

      await db.updateSurgicalRecord(surgery.copyWith(status: 'completed'));
      posted = await theatre();
      expect(posted.length, 5);
      expect((await theatre(activeOnly: false)).length, 10);
    });
  });

  group('FluidBalanceAlerts', () {
    final now = DateTime(2026, 9, 11, 20);
    final start = now.subtract(const Duration(hours: 8));

    test('fluid overload at 5% and 10% of body weight', () {
      expect(FluidBalanceAlerts.of([_rec(start, 2000)], weightKg: 70, now: start), isEmpty);

      final warn = FluidBalanceAlerts.of([_rec(start, 4000)], weightKg: 70, now: start);
      expect(warn.single.level, FluidAlertLevel.warn);
      expect(warn.single.message, contains('5.7% of body weight'));

      final severe = FluidBalanceAlerts.of([_rec(start, 7500)], weightKg: 70, now: start);
      expect(severe.single.level, FluidAlertLevel.severe);
    });

    test('with no weight, a large balance asks for one', () {
      final alerts = FluidBalanceAlerts.of([_rec(start, 3500)], now: start);
      expect(alerts.single.message, contains('no weight'));
      expect(FluidBalanceAlerts.of([_rec(start, 2500)], now: start), isEmpty);
    });

    test('low urine output over the last 6 hours, once charted that long', () {
      final charted = [
        _rec(start, 500),
        _rec(now.subtract(const Duration(hours: 3)), 100, direction: FluidDirection.output),
      ];
      final low = FluidBalanceAlerts.of(charted, weightKg: 70, now: now);
      expect(low.single.message, contains('0.24 mL/kg/h'));

      final enough = [...charted, _rec(now.subtract(const Duration(hours: 1)), 200, direction: FluidDirection.output)];
      expect(FluidBalanceAlerts.of(enough, weightKg: 70, now: now), isEmpty);

      final recent = [_rec(now.subtract(const Duration(hours: 2)), 500)];
      expect(FluidBalanceAlerts.of(recent, weightKg: 70, now: now), isEmpty,
          reason: 'not yet charted for 6 hours');
    });
  });

  test('prescribing warns when the patient is already overloaded', () {
    final now = DateTime(2026, 9, 11, 20);
    final draft = FluidOrderDraft(
      purpose: FluidPurpose.maintenance,
      product: FluidFormulary.byName('0.9% Sodium Chloride'),
      volumeMl: 1000,
      rateMlPerHr: 80,
      weightKg: 70,
    );
    final warnings = FluidSafety.check(
      draft,
      now: now,
      recentRecords: [_rec(now.subtract(const Duration(days: 2)), 4500)],
    );
    expect(warnings.map((w) => w.message), contains(contains('6.4% fluid overloaded')));
  });
}
